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
    var entryFocusNonce: Int = 0
    var entryFocusHasActiveQuery: Bool = false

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

    func requestEntryFocus(hasActiveQuery: Bool) {
        entryFocusHasActiveQuery = hasActiveQuery
        entryFocusNonce &+= 1
    }
}

/// Pure SwiftUI results container mounted below the fixed `NativeTVSearchHost` header.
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
    let onClearSearchKeepingFieldFocus: @MainActor () -> Void
    let onFocusSearchBarAfterClearRecent: @MainActor () -> Void
    var onFocusSearchBar: @MainActor () -> Void = {}
    let onSelectCard: @MainActor (TvMediaCard, [String]) -> Void
    let onSelectPerson: @MainActor (TvCastMember) -> Void

    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var focusHandoff = CardFocusHandoffState()
    @State private var isCardFocused: Bool = false
    @FocusState private var controlFocus: SearchControlFocus?
    @Namespace private var searchKindFocusNamespace

    private let columns = Array(
        repeating: GridItem(.fixed(412), spacing: 30, alignment: .top),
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
                spacing: trimmedQuery.isEmpty ? SearchView.idleSearchSectionSpacing : SearchView.activeSearchSectionSpacing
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
               !viewModel.trimmedQuery.isEmpty,
               controlFocus == nil {
                controlFocus = .kindFilter(.all)
            }
        }
        .onChange(of: controlFocus) { _, newFocus in
            if newFocus != nil {
                isCardFocused = false
                focusHandoff.clear()
            }
        }
        .onChange(of: focusSignal.clearControlFocusNonce) { _, _ in
            isCardFocused = false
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
                focusHandoff.handoff(to: cardID, clearAfterNs: focusSignal.handoffCardClearAfterNs)
            }
        }
        .onChange(of: focusSignal.focusKindAllNonce) { _, _ in
            isCardFocused = false
            controlFocus = .kindFilter(.all)
        }
        .onChange(of: focusSignal.entryFocusNonce) { _, _ in
            scrollPosition.scrollTo(edge: .top)
            if focusSignal.entryFocusHasActiveQuery && SearchView.shouldShowKindFilterRow(trimmedQuery: trimmedQuery) {
                isCardFocused = false
                focusHandoff.clear()
                controlFocus = .kindFilter(viewModel.selectedKind)
            } else if let firstRecent = viewModel.recentSearches.first {
                isCardFocused = false
                focusHandoff.clear()
                controlFocus = .recent(firstRecent)
            } else if let firstPopularID = viewModel.popularItems.first?.id {
                controlFocus = nil
                focusHandoff.handoff(to: firstPopularID)
            } else if viewModel.errorMessage != nil {
                controlFocus = .retry
            } else if viewModel.hasCompletedSearchForCurrentQuery && !viewModel.isSearching && results.isEmpty && people.isEmpty {
                controlFocus = .emptyReset
            }
        }
        .onExitCommand(perform: (isCardFocused || controlFocus != nil) ? {
            handleExitCommand(trimmedQuery: trimmedQuery)
        } : nil)
        .onDisappear {
            isCardFocused = false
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
            isCardFocused = false
            focusHandoff.clear()
            controlFocus = nil
            onFocusSearchBar()
            return
        }
        if SearchView.shouldShowKindFilterRow(trimmedQuery: trimmedQuery) {
            isCardFocused = false
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
            controlFocus = .kindFilter(viewModel.selectedKind)
        } else {
            isCardFocused = false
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
        .onMoveCommand { direction in
            if direction == .up {
                isCardFocused = false
                focusHandoff.clear()
                controlFocus = nil
                onFocusSearchBar()
            }
        }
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
            .onMoveCommand { direction in
                if direction == .up, !SearchView.shouldShowKindFilterRow(trimmedQuery: viewModel.trimmedQuery) {
                    isCardFocused = false
                    focusHandoff.clear()
                    controlFocus = nil
                    onFocusSearchBar()
                }
            }
        }
    }

    private func popularShelfSection(items: [TvMediaCard], client: LunaCoreClient?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            LunaSectionHeader(title: "Populært akkurat nå", usesSerif: true)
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
                                if focused {
                                    isCardFocused = true
                                    if let target = focusHandoff.targetID, target != card.id {
                                        focusHandoff.clear()
                                    }
                                } else {
                                    isCardFocused = false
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
            .onMoveCommand { direction in
                if direction == .up, viewModel.recentSearches.isEmpty && !SearchView.shouldShowKindFilterRow(trimmedQuery: viewModel.trimmedQuery) {
                    isCardFocused = false
                    focusHandoff.clear()
                    controlFocus = nil
                    onFocusSearchBar()
                }
            }
        }
    }

    private func peopleSection(people: [TvCastMember], client: LunaCoreClient?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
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
        VStack(alignment: .leading, spacing: 6) {
            LunaSectionHeader(
                title: LunaCopy.searchTitlesSectionTitle,
                metaText: viewModel.resultsSummaryText,
                usesSerif: true
            )
            .padding(.horizontal, LunaTheme.horizontalGutter)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                ForEach(results) { card in
                    BackdropCardView(
                        card: card,
                        client: client,
                        variant: .standard,
                        width: 412,
                        focusRequestNonce: focusHandoff.nonce(for: card.id),
                        onFocusChanged: { focused in
                            if focused {
                                isCardFocused = true
                                if let target = focusHandoff.targetID, target != card.id {
                                    focusHandoff.clear()
                                }
                            } else {
                                isCardFocused = false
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
            .padding(.top, 2)
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .padding(.bottom, 72)
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
    }
}
