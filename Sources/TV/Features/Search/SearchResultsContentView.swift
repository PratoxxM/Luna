import SwiftUI

enum SearchControlFocus: Hashable {
    case kindFilter(TvSearchKindFilter)
    case clearQuery
    case recent(String)
    case clearRecent
    case person(String)
    case retry
    case emptyReset
}

/// Non-parent-invalidating focus signal channel so `SearchView` can push one-shot focus
/// requests (entry focus, detail return focus, preview focus) into `SearchResultsContentView`
/// without holding `@FocusState` on `SearchView` or triggering `NativeTVSearchHost.updateUIViewController`.
@MainActor
@Observable
final class SearchResultsFocusSignal {
    var clearControlFocusNonce: Int = 0
    var scrollToTopNonce: Int = 0
    var handoffCardID: String?
    var handoffCardNonce: Int = 0
    var handoffCardClearAfterNs: UInt64 = 90_000_000
    var focusKindAllNonce: Int = 0
    var personFocusID: String?
    var personFocusNonce: Int = 0

    func requestPersonFocus(id: String) {
        personFocusID = id
        personFocusNonce &+= 1
    }

    func requestClearControlFocus() {
        clearControlFocusNonce &+= 1
    }

    func requestScrollToTop() {
        scrollToTopNonce &+= 1
    }

    func requestCardHandoff(id: String, clearAfterNs: UInt64 = 90_000_000) {
        handoffCardID = id
        handoffCardClearAfterNs = clearAfterNs
        handoffCardNonce &+= 1
    }

    func requestFocusKindAll() {
        focusKindAllNonce &+= 1
    }
}

/// Pure SwiftUI results container hosted inside `NativeTVSearchHost`'s `SearchResultsHostingController`.
/// Owns `@FocusState controlFocus`, `scrollPosition`, and `focusHandoff` so D-pad navigation
/// across search pills, recent searches, people, and result cards never re-renders `SearchView`
/// or triggers `NativeTVSearchHost.updateUIViewController`.
struct SearchResultsContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable var viewModel: SearchViewModel
    let sessionStore: AppSessionStore
    let focusSignal: SearchResultsFocusSignal
    let topInset: CGFloat
    let previewFocusSearchField: Bool
    var previewFocusFirstResult: Bool = false
    let onClearSearchKeepingFieldFocus: @MainActor () -> Void
    let onFocusSearchBarAfterClearRecent: @MainActor () -> Void
    var onFocusSearchBar: @MainActor () -> Void = {}
    let onSelectCard: @MainActor (TvMediaCard, [String]) -> Void
    let onSelectPerson: @MainActor (TvCastMember) -> Void
    var onResultsFocusChanged: @MainActor (Bool) -> Void = { _ in }
    var onResultsScrollZoneChanged: @MainActor (ScrollTopZone) -> Void = { _ in }

    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var focusHandoff = CardFocusHandoffState()
    @State private var cardFocus = LunaRowFocusTracker()
    @FocusState private var controlFocus: SearchControlFocus?
    @Namespace private var searchKindFocusNamespace

    private let columns = Array(
        repeating: GridItem(
            .fixed(ShelfRowView.compactBackdropWidth),
            spacing: ShelfRowView.compactBackdropSpacing,
            alignment: .top
        ),
        count: 4
    )

    var body: some View {
        let trimmedQuery = viewModel.trimmedQuery
        let client = sessionStore.makeClient()
        let results = viewModel.results
        let people = viewModel.people

        ScrollView(.vertical, showsIndicators: false) {
            VStack(
                alignment: .leading,
                spacing: SearchView.shouldShowKindFilterRow(trimmedQuery: trimmedQuery)
                    ? SearchView.activeSearchSectionSpacing
                    : SearchView.idleSearchSectionSpacing
            ) {
                if SearchView.shouldShowKindFilterRow(trimmedQuery: trimmedQuery) {
                    kindFilterRow(trimmedQuery: trimmedQuery)
                }

                if trimmedQuery.count < 2 {
                    if !viewModel.recentSearches.isEmpty {
                        recentSearchesSection
                    }
                    if !viewModel.popularItems.isEmpty {
                        popularShelfSection(items: viewModel.popularItems, client: client)
                    }
                } else if let errorMessage = viewModel.errorMessage, results.isEmpty && people.isEmpty {
                    LunaInlineError(
                        message: errorMessage,
                        focused: $controlFocus,
                        equals: .retry
                    ) {
                        viewModel.triggerRetry()
                    }
                    .padding(.horizontal, LunaTheme.horizontalGutter)
                    .padding(.top, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
                } else if (viewModel.isSearching || !viewModel.hasCompletedSearchForCurrentQuery) && results.isEmpty && people.isEmpty {
                    LunaLoadingRow(message: "Søker…")
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                } else if viewModel.hasCompletedSearchForCurrentQuery && !viewModel.isSearching && results.isEmpty && people.isEmpty {
                    LunaEmptyState(
                        headline: "Fant ikke «\(trimmedQuery)»",
                        actionTitle: LunaCopy.searchClearActionTitle,
                        actionSymbol: "xmark.circle",
                        actionProminence: .glassPill,
                        focused: $controlFocus,
                        equals: .emptyReset
                    ) {
                        focusHandoff.clear()
                        controlFocus = nil
                        onClearSearchKeepingFieldFocus()
                    }
                    .padding(.horizontal, LunaTheme.horizontalGutter)
                    .padding(.top, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
                } else {
                    if viewModel.isSearching {
                        LunaLoadingRow(message: "Oppdaterer søk…")
                            .padding(.horizontal, LunaTheme.horizontalGutter)
                    } else if let errorMessage = viewModel.errorMessage {
                        LunaInlineError(
                            message: errorMessage,
                            focused: $controlFocus,
                            equals: .retry
                        ) {
                            viewModel.triggerRetry()
                        }
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                        .focusSection()
                    }
                    if viewModel.selectedKind == .person {
                        if !people.isEmpty {
                            peopleSection(people: people, client: client)
                        }
                    } else {
                        if !results.isEmpty {
                            titlesGridSection(results: results, client: client)
                        }
                        if !people.isEmpty {
                            peopleSection(people: people, client: client)
                        }
                    }
                }
            }
            .padding(.top, topInset)
            .padding(.bottom, 72)
        }
        .scrollPosition($scrollPosition)
        .contentMargins(.zero, for: .scrollContent)
        .onScrollGeometryChange(for: ScrollTopZone.self) { geo in
            ScrollTopZone.classify(scrolledOffsetY: geo.contentOffset.y + geo.contentInsets.top)
        } action: { _, zone in
            onResultsScrollZoneChanged(zone)
        }
        .onChange(of: cardFocus.hasFocus || controlFocus != nil) { _, hasFocus in
            onResultsFocusChanged(hasFocus)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        .background {
            #if !os(tvOS)
            AmbientBackdropView(isPaused: sessionStore.activePlaybackTarget != nil)
                .ignoresSafeArea()
            #endif
        }
        .onAppear {
            if PreviewLaunchConfiguration.current?.screen == .search,
               !previewFocusSearchField,
               !previewFocusFirstResult,
               !viewModel.trimmedQuery.isEmpty,
               controlFocus == nil {
                controlFocus = .kindFilter(.all)
            }
        }
        .onChange(of: controlFocus) { _, newFocus in
            if newFocus != nil {
                cardFocus.clear()
                focusHandoff.clear()
            }
        }
        .onChange(of: focusSignal.clearControlFocusNonce) { _, _ in
            cardFocus.clear()
            focusHandoff.clear()
            controlFocus = nil
        }
        .onChange(of: focusSignal.scrollToTopNonce) { _, _ in
            withAnimation(LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .onChange(of: focusSignal.handoffCardNonce) { _, _ in
            if let cardID = focusSignal.handoffCardID {
                controlFocus = nil
                focusHandoff.handoff(to: cardID, clearAfterNs: focusSignal.handoffCardClearAfterNs)
            }
        }
        .onChange(of: focusSignal.focusKindAllNonce) { _, _ in
            cardFocus.clear()
            controlFocus = .kindFilter(.all)
        }
        .onChange(of: focusSignal.personFocusNonce) { _, _ in
            guard let personID = focusSignal.personFocusID else { return }
            cardFocus.clear()
            controlFocus = .person(personID)
        }
        .onExitCommand(perform: (cardFocus.hasFocus || controlFocus != nil) ? {
            handleExitCommand(trimmedQuery: trimmedQuery)
        } : nil)
        .onDisappear {
            cardFocus.clear()
            focusHandoff.clear()
        }
    }

    private func handleExitCommand(trimmedQuery: String) {
        let isOnKindRow: Bool = {
            switch controlFocus {
            case .kindFilter, .clearQuery:
                return true
            default:
                return false
            }
        }()
        if isOnKindRow {
            cardFocus.clear()
            focusHandoff.clear()
            controlFocus = nil
            onFocusSearchBar()
            return
        }
        if SearchView.shouldShowKindFilterRow(trimmedQuery: trimmedQuery) {
            cardFocus.clear()
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
            controlFocus = .kindFilter(viewModel.selectedKind)
        } else {
            cardFocus.clear()
            focusHandoff.clear()
            controlFocus = nil
            onFocusSearchBar()
        }
    }

    private func kindFilterRow(trimmedQuery: String) -> some View {
        HStack(spacing: 14) {
            LunaFilterSegmentedRail(
                options: TvSearchKindFilter.allCases.map {
                    LunaSegmentedOption($0, title: viewModel.filterSegmentTitle(for: $0))
                },
                selection: viewModel.selectedKind,
                focused: $controlFocus,
                focusValue: { .kindFilter($0) },
                defaultFocusValue: .kindFilter(viewModel.selectedKind),
                focusNamespace: searchKindFocusNamespace
            ) { kind in
                guard viewModel.selectedKind != kind else { return }
                viewModel.selectedKind = kind
            }
            .fixedSize(horizontal: true, vertical: false)

            if !trimmedQuery.isEmpty {
                Button {
                    focusHandoff.clear()
                    controlFocus = nil
                    onClearSearchKeepingFieldFocus()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "xmark.circle")
                            .font(LunaTheme.Font.pillIcon)
                        Text(LunaCopy.searchClearActionTitle)
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(LunaFilterPillButtonStyle(isSelected: false))
                .focusEffectDisabled(true)
                .focused($controlFocus, equals: .clearQuery)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: LunaTokens.Layout.compactControlH, alignment: .leading)
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .focusScope(searchKindFocusNamespace)
        .focusSection()
    }

    private var recentSearchesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            LunaSectionHeader(title: LunaCopy.searchRecentSectionTitle, usesSerif: true) {
                LunaPillButton(
                    LunaCopy.searchClearHistoryActionTitle,
                    systemImage: SearchView.clearRecentHistoryIconName,
                    prominence: .subtleChip,
                    size: .compact
                ) {
                    viewModel.clearRecentSearches(session: sessionStore)
                    if let firstPopularID = viewModel.popularItems.first?.id {
                        focusHandoff.handoff(to: firstPopularID)
                    } else {
                        controlFocus = nil
                        onFocusSearchBarAfterClearRecent()
                    }
                }
                .focused($controlFocus, equals: .clearRecent)
            }
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .focusSection()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(viewModel.recentSearches, id: \.self) { term in
                        LunaPillButton(
                            term,
                            systemImage: "clock",
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            controlFocus = .kindFilter(viewModel.selectedKind)
                            viewModel.selectRecentSearch(term, session: sessionStore)
                        }
                        .focused($controlFocus, equals: .recent(term))
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.vertical, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentMargins(.zero, for: .scrollContent)
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func popularShelfSection(items: [TvMediaCard], client: LunaCoreClient?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            LunaSectionHeader(title: LunaCopy.popularNowTitle, usesSerif: true)
                .padding(.horizontal, LunaTheme.horizontalGutter)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: ShelfRowView.compactBackdropSpacing) {
                    ForEach(items) { card in
                        BackdropCardView(
                            card: card,
                            client: client,
                            variant: .standard,
                            width: ShelfRowView.compactBackdropWidth,
                            focusRequestNonce: focusHandoff.nonce(for: card.id),
                            onFocusChanged: { focused in
                                cardFocus.update(key: card.id, isFocused: focused)
                                if focused, let target = focusHandoff.targetID, target != card.id {
                                    focusHandoff.clear()
                                }
                            },
                            onPrimaryAction: {
                                let snapshot = items.map(\.id)
                                viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                                onSelectCard(card, snapshot)
                            },
                            onPlayShortcut: {
                                viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                                MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                            }
                        )
                        .id(card.id)
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentMargins(.zero, for: .scrollContent)
            .scrollClipDisabled()
            .lunaTrailingEdgeFade(
                width: ShelfRowView.backdropTrailingFadeWidth,
                clearTailWidth: ShelfRowView.backdropTrailingClearTailWidth,
                verticalBleed: 64,
                leadingBleed: 48
            )
            .focusSection()
        }
    }

    private func peopleSection(people: [TvCastMember], client: LunaCoreClient?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LunaSectionHeader(
                title: LunaCopy.searchPeopleSectionTitle,
                metaText: LunaCopy.plural(people.count, "person", "personer"),
                usesSerif: true
            )
            .padding(.horizontal, LunaTheme.horizontalGutter)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 20) {
                    ForEach(people) { person in
                        PersonPillButton(
                            member: person,
                            client: client,
                            avatarSize: 52,
                            compact: true
                        ) {
                            viewModel.commitRecentSearch(term: person.name, session: sessionStore)
                            onSelectPerson(person)
                        }
                        .focused($controlFocus, equals: .person(person.id))
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.vertical, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentMargins(.zero, for: .scrollContent)
            .scrollClipDisabled()
            .lunaTrailingEdgeFade(width: 96, verticalBleed: 64, leadingBleed: 48)
            .focusSection()
        }
    }

    private func titlesGridSection(results: [TvMediaCard], client: LunaCoreClient?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            LunaSectionHeader(
                title: LunaCopy.searchResultsSectionTitle(query: viewModel.trimmedQuery),
                metaText: LunaCopy.titlesCount(results.count),
                usesSerif: true
            )
            .padding(.horizontal, LunaTheme.horizontalGutter)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                ForEach(results) { card in
                    BackdropCardView(
                        card: card,
                        client: client,
                        variant: .standard,
                        width: ShelfRowView.compactBackdropWidth,
                        focusRequestNonce: focusHandoff.nonce(for: card.id),
                        onFocusChanged: { focused in
                            cardFocus.update(key: card.id, isFocused: focused)
                            if focused, let target = focusHandoff.targetID, target != card.id {
                                focusHandoff.clear()
                            }
                        },
                        onPrimaryAction: {
                            let snapshot = results.map(\.id)
                            viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                            onSelectCard(card, snapshot)
                        },
                        onPlayShortcut: {
                            viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                            MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                        }
                    )
                    .id(card.id)
                    .contextMenu {
                        StandardPosterContextMenuItems(
                            card: card,
                            onPlay: {
                                viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                                MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                            },
                            onOpenDetails: {
                                let snapshot = results.map(\.id)
                                viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                                onSelectCard(card, snapshot)
                            },
                            onToggleWatched: {
                                Task { @MainActor in
                                    await viewModel.toggleWatched(card, session: sessionStore)
                                }
                            },
                            onToggleWatchlist: {
                                Task { @MainActor in
                                    await viewModel.toggleWatchlist(card, session: sessionStore)
                                }
                            }
                        )
                    }
                    .onAppear {
                        if let idx = results.firstIndex(where: { $0.id == card.id }) {
                            ArtworkPipeline.shared.prefetchUpcomingCards(
                                in: results,
                                afterIndex: idx,
                                scope: "search:\(viewModel.selectedKind.rawValue)",
                                client: client
                            )
                        }
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
    }
}
