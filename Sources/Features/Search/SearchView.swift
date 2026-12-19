import SwiftUI

private enum SearchControlFocus: Hashable {
    case kindFilter(TvSearchKindFilter)
    case clearQuery
    case recent(String)
    case clearRecent
    case person(String)
    case retry
    case emptyReset
}

struct SearchView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaScrollToTopNonce) private var scrollToTopNonce
    @Environment(\.lunaContentEntryFocusNonce) private var contentEntryFocusNonce
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    nonisolated static let rootHostTopOffsetAdjustment: CGFloat = 74.0
    nonisolated static let activeSearchSectionSpacing: CGFloat = 10.0
    nonisolated static let idleSearchSectionSpacing: CGFloat = 16.0
    nonisolated static let clearRecentHistoryIconName: String = "xmark.circle"
    nonisolated static let clearRecentHistoryInHeader: Bool = true

    nonisolated static func shouldShowKindFilterRow(trimmedQuery: String) -> Bool {
        !trimmedQuery.isEmpty
    }

    nonisolated static func shouldForceKindFilterEntryFocus(trimmedQuery: String) -> Bool {
        !trimmedQuery.isEmpty
    }

    nonisolated static func shouldRevealTopBarOnUpMove(
        isRootTab: Bool,
        isActiveTab: Bool,
        directionIsUp: Bool,
        isOnTopSearchField: Bool
    ) -> Bool {
        isRootTab && isActiveTab && directionIsUp && isOnTopSearchField
    }

    let isRootTab: Bool
    let isActiveTab: Bool
    let previewFocusSearchField: Bool
    let previewFocusFirstResult: Bool

    @State private var viewModel: SearchViewModel
    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var subpageToken = UUID()
    @State private var selectedCard: TvMediaCard?
    @State private var selectedPerson: TvCastMember?

    @State private var focusHandoff = CardFocusHandoffState()
    @State private var searchBarFocusRequestNonce: Int = 0
    @State private var didApplyPreviewFieldFocus: Bool = false
    @State private var didApplyPreviewResultFocus: Bool = false
    @State private var lastOpenedCardID: String?
    @State private var lastOpenedSnapshotIDs: [String] = []

    @FocusState private var controlFocus: SearchControlFocus?
    @Namespace private var searchKindFocusNamespace

    private let columns = LunaTheme.posterGridColumns

    init(
        viewModel: SearchViewModel? = nil,
        initialQuery: String = "",
        isRootTab: Bool = false,
        isActiveTab: Bool = true,
        previewFocusSearchField: Bool = false,
        previewFocusFirstResult: Bool = false
    ) {
        self.isRootTab = isRootTab
        self.isActiveTab = isActiveTab
        self.previewFocusSearchField = previewFocusSearchField
        self.previewFocusFirstResult = previewFocusFirstResult
        let resolvedVM = viewModel ?? SearchViewModel(
            initialQuery: initialQuery,
            isRootTab: isRootTab
        )
        _viewModel = State(initialValue: resolvedVM)
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        let trimmedQuery = viewModel.trimmedQuery
        let topPadding = isRootTab ? LunaTopBarView.contentTopPadding : LunaTokens.Layout.subpageTop
        let tvSearchHostTopInset = isRootTab
            ? max(0, LunaTopBarView.contentTopPadding - Self.rootHostTopOffsetAdjustment)
            : max(0, LunaTokens.Layout.subpageTop - 16)

        searchScreenContent(
            trimmedQuery: trimmedQuery,
            topPadding: topPadding,
            tvSearchHostTopInset: tvSearchHostTopInset
        )
        .environment(\.locale, Locale(identifier: "nb_NO"))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
            .onChange(of: controlFocus) { _, newFocus in
                if newFocus != nil {
                    focusHandoff.clear()
                }
            }
            .onChange(of: scrollToTopNonce) { _, _ in
                guard isRootTab, isActiveTab else { return }
                withAnimation(LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion)) {
                    scrollPosition.scrollTo(edge: .top)
                }
            }
            .lunaEntryFocusTarget(
                nonce: contentEntryFocusNonce,
                isActive: isRootTab && isActiveTab,
                focus: $controlFocus,
                target: { nil },
                onTrigger: {
                    focusHandoff.clear()
                    controlFocus = nil
                    searchBarFocusRequestNonce &+= 1
                    scrollPosition.scrollTo(edge: .top)
                }
            )
            .lunaBottomToast(message: $viewModel.mutationErrorBanner, tone: .danger)
            .lunaNavigationContainerBackdrop(
                isEnabled: !isRootTab,
                mode: .ambient(isPaused: !isRootTab && sessionStore.activePlaybackTarget != nil)
            )
            .toolbar(.hidden, for: .tabBar)
            .navigationDestination(item: $selectedCard) { card in
                MediaDetailView(mediaType: card.mediaType, itemId: card.itemId, initialTitle: card.title)
                    .lunaDetailFallbackTransition(enabled: true)
            }
            .onChange(of: selectedCard == nil) { wasVisibleOnTop, isVisibleOnTop in
                if !wasVisibleOnTop && isVisibleOnTop, let returnID = lastOpenedCardID {
                    let activeItems = viewModel.trimmedQuery.count < 2 ? viewModel.popularItems : viewModel.results
                    let availableIDs = activeItems.map(\.id)
                    let snapshot = lastOpenedSnapshotIDs
                    lastOpenedCardID = nil
                    lastOpenedSnapshotIDs = []
                    if let resolvedID = DetailReturnFocusPolicy.resolveReturnCardID(
                        lastOpenedID: returnID,
                        availableIDs: availableIDs,
                        beforeIDs: snapshot
                    ) {
                        focusHandoff.handoff(to: resolvedID, clearAfterNs: 520_000_000)
                    }
                }
            }
            .navigationDestination(item: $selectedPerson) { person in
                CustomRowBrowseView(title: person.name, pathOrRowId: person.filmographyRowPath)
            }
            .onAppear {
                viewModel.loadRecentSearches(session: sessionStore)
                if !isRootTab {
                    subpageVisibility.enterSubpage(subpageToken)
                }
                if previewFocusSearchField && !didApplyPreviewFieldFocus {
                    didApplyPreviewFieldFocus = true
                    searchBarFocusRequestNonce &+= 1
                } else if PreviewLaunchConfiguration.current?.screen == .search,
                          !previewFocusSearchField,
                          !viewModel.trimmedQuery.isEmpty,
                          controlFocus == nil {
                    controlFocus = .kindFilter(.all)
                }
            }
            .task(id: "popular#\(sessionStore.homeRefreshNonce)#active:\(isActiveTab)") {
                if isActiveTab || !isRootTab {
                    await viewModel.loadPopularIfNeeded(session: sessionStore)
                }
            }
            .task(id: "\(trimmedQuery)#\(viewModel.selectedKind.rawValue)#\(viewModel.searchRetryNonce)#\(sessionStore.homeRefreshNonce)#active:\(isActiveTab)") {
                await viewModel.handleSearchTrigger(session: sessionStore, isActiveTab: isActiveTab)
                if previewFocusFirstResult, !didApplyPreviewResultFocus, let firstID = viewModel.results.first?.id {
                    didApplyPreviewResultFocus = true
                    focusHandoff.handoff(to: firstID)
                } else if PreviewLaunchConfiguration.current?.screen == .search,
                          !previewFocusSearchField,
                          !didApplyPreviewResultFocus,
                          !trimmedQuery.isEmpty {
                    didApplyPreviewResultFocus = true
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    controlFocus = .kindFilter(.all)
                }
            }
            .onChange(of: handoffDismissNonce) { _, _ in
                selectedCard = nil
                selectedPerson = nil
            }
            .onDisappear {
                focusHandoff.clear()
                viewModel.cancelAllTasks()
                if SubpageVisibilityPolicy.shouldLeaveSubpageOnDisappear(
                    isRootTab: isRootTab,
                    hasPushedChildDestination: selectedCard != nil || selectedPerson != nil,
                    hasActivePlayback: sessionStore.activePlaybackTarget != nil
                ) {
                    subpageVisibility.leaveSubpage(subpageToken)
                }
            }
    }

    @ViewBuilder
    private func searchScreenContent(
        trimmedQuery: String,
        topPadding: CGFloat,
        tvSearchHostTopInset: CGFloat
    ) -> some View {
        @Bindable var viewModel = viewModel
        #if os(tvOS)
        NativeTVSearchHost(
            query: $viewModel.query,
            placeholder: LunaCopy.searchPlaceholder,
            isRootTab: isRootTab,
            isActiveTab: isActiveTab,
            focusRequestNonce: searchBarFocusRequestNonce,
            previewFocusSearchField: previewFocusSearchField,
            previewFocusResults: PreviewLaunchConfiguration.current?.screen == .search
                && !previewFocusSearchField
                && !trimmedQuery.isEmpty,
            onSubmit: {
                viewModel.commitRecentSearch(session: sessionStore)
                viewModel.triggerRetry()
            },
            onRevealTopBar: {
                if Self.shouldRevealTopBarOnUpMove(
                    isRootTab: isRootTab,
                    isActiveTab: isActiveTab,
                    directionIsUp: true,
                    isOnTopSearchField: true
                ) {
                    controlFocus = nil
                    subpageVisibility.revealTopBar()
                }
            }
        ) {
            resultsScrollBody(trimmedQuery: trimmedQuery, topInset: 0)
        }
        .padding(.top, tvSearchHostTopInset)
        #else
        resultsScrollBody(trimmedQuery: trimmedQuery, topInset: topPadding + 10)
        #endif
    }

    @ViewBuilder
    private func resultsScrollBody(trimmedQuery: String, topInset: CGFloat) -> some View {
        @Bindable var viewModel = viewModel
        let client = sessionStore.makeClient()
        let results = viewModel.results
        let people = viewModel.people

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: trimmedQuery.isEmpty ? Self.idleSearchSectionSpacing : Self.activeSearchSectionSpacing) {
                if Self.shouldShowKindFilterRow(trimmedQuery: trimmedQuery) {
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
                        clearSearchKeepingFieldFocus()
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
                    if !people.isEmpty {
                        peopleSection(people: people, client: client)
                    }
                    if !results.isEmpty {
                        titlesGridSection(results: results, client: client)
                    }
                }
            }
            .padding(.top, topInset)
            .padding(.bottom, 72)
        }
        .scrollPosition($scrollPosition)
        .contentMargins(.zero, for: .scrollContent)
        .scrollClipDisabled()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        .background {
            #if !os(tvOS)
            AmbientBackdropView(isPaused: sessionStore.activePlaybackTarget != nil)
                .ignoresSafeArea()
            #endif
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
                    clearSearchKeepingFieldFocus()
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
                    systemImage: Self.clearRecentHistoryIconName,
                    prominence: .subtleChip,
                    size: .compact
                ) {
                    viewModel.clearRecentSearches(session: sessionStore)
                    if let firstPopularID = viewModel.popularItems.first?.id {
                        focusHandoff.handoff(to: firstPopularID)
                    } else {
                        controlFocus = nil
                        searchBarFocusRequestNonce &+= 1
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
                                if focused, let target = focusHandoff.targetID, target != card.id {
                                    focusHandoff.clear()
                                }
                            },
                            onPrimaryAction: {
                                lastOpenedCardID = card.id
                                lastOpenedSnapshotIDs = items.map(\.id)
                                viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                                selectedCard = card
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
                            selectedPerson = person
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

            LazyVGrid(columns: columns, alignment: .leading, spacing: LunaTokens.Layout.gridRowGap) {
                ForEach(Array(results.enumerated()), id: \.element.id) { idx, card in
                    PosterCardView(
                        card: card,
                        client: client,
                        width: LunaTokens.Layout.gridPosterW,
                        showRestingTitle: true,
                        focusRequestNonce: focusHandoff.nonce(for: card.id),
                        onFocusChanged: { focused in
                            if focused, let target = focusHandoff.targetID, target != card.id {
                                focusHandoff.clear()
                            }
                        },
                        onSelect: {
                            lastOpenedCardID = card.id
                            lastOpenedSnapshotIDs = results.map(\.id)
                            viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                            selectedCard = card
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
                                lastOpenedCardID = card.id
                                lastOpenedSnapshotIDs = results.map(\.id)
                                viewModel.commitRecentSearch(term: card.title, session: sessionStore)
                                selectedCard = card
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
                        ArtworkPipeline.shared.prefetchUpcomingCards(
                            in: results,
                            afterIndex: idx,
                            scope: "search:\(viewModel.selectedKind.rawValue)",
                            client: client
                        )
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

    private func clearSearchKeepingFieldFocus() {
        focusHandoff.clear()
        controlFocus = nil
        searchBarFocusRequestNonce &+= 1
        viewModel.clearQuery()
    }
}
