import SwiftUI

private enum SearchControlFocus: Hashable {
    case searchField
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

    @State private var entryCardID: String?
    @State private var cardFocusNonce: Int = 0
    @State private var entryCardResetTask: Task<Void, Never>?
    @State private var didApplyPreviewFieldFocus: Bool = false
    @State private var didApplyPreviewResultFocus: Bool = false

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

        resultsScrollBody(trimmedQuery: trimmedQuery, topPadding: topPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
            .onChange(of: controlFocus) { _, newFocus in
                if newFocus != nil {
                    clearPendingCardFocusHandoff()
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
                target: { .searchField },
                onTrigger: {
                    clearPendingCardFocusHandoff()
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
                    Task { @MainActor in
                        controlFocus = .searchField
                        await Task.yield()
                        if controlFocus == nil {
                            controlFocus = .searchField
                        }
                        for delayNs: UInt64 in [20_000_000, 80_000_000] {
                            try? await Task.sleep(nanoseconds: delayNs)
                            guard !Task.isCancelled else { return }
                            if controlFocus != .searchField {
                                controlFocus = .searchField
                            }
                        }
                    }
                }
            }
            .task(id: "\(trimmedQuery)#\(viewModel.selectedKind.rawValue)#\(viewModel.searchRetryNonce)#\(sessionStore.homeRefreshNonce)#active:\(isActiveTab)") {
                if isActiveTab || !isRootTab {
                    await viewModel.loadPopularIfNeeded(session: sessionStore)
                }
                await viewModel.handleSearchTrigger(session: sessionStore, isActiveTab: isActiveTab)
                if previewFocusFirstResult, !didApplyPreviewResultFocus, let firstID = viewModel.results.first?.id {
                    didApplyPreviewResultFocus = true
                    handoffFocusToCard(firstID)
                }
            }
            .onChange(of: handoffDismissNonce) { _, _ in
                selectedCard = nil
                selectedPerson = nil
            }
            .onDisappear {
                clearPendingCardFocusHandoff()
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
    private func resultsScrollBody(trimmedQuery: String, topPadding: CGFloat) -> some View {
        @Bindable var viewModel = viewModel
        let client = sessionStore.makeClient()
        let results = viewModel.results
        let people = viewModel.people

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                LunaTextField(
                    LunaCopy.searchPlaceholder,
                    text: $viewModel.query,
                    leadingSystemImage: "magnifyingglass",
                    returnKeyType: .search,
                    font: LunaTheme.Font.sectionTitle,
                    minHeight: 74,
                    showsCursorWhenFocused: true
                ) {
                    controlFocus = .searchField
                    viewModel.commitRecentSearch(session: sessionStore)
                    viewModel.triggerRetry()
                }
                .focused($controlFocus, equals: .searchField)
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
                .onMoveCommand { direction in
                    if Self.shouldRevealTopBarOnUpMove(
                        isRootTab: isRootTab,
                        isActiveTab: isActiveTab,
                        directionIsUp: direction == .up,
                        isOnTopSearchField: controlFocus == .searchField
                    ) {
                        subpageVisibility.revealTopBar()
                    }
                }

                VStack(alignment: .leading, spacing: 18) {
                    SearchInlineKeyboardView(
                        onAppend: { char in
                            viewModel.appendCharacter(char)
                        },
                        onBackspace: {
                            viewModel.deleteLastCharacter()
                        }
                    )

                    Rectangle()
                        .fill(LunaTheme.warmBorderSubtle)
                        .frame(height: 1)
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                }

                kindFilterRow(trimmedQuery: trimmedQuery)

                if trimmedQuery.count < 2 {
                    if !viewModel.recentSearches.isEmpty {
                        recentSearchesSection
                    }
                    if !viewModel.popularItems.isEmpty {
                        popularShelfSection(items: viewModel.popularItems, client: client)
                    }
                } else if let errorMessage = viewModel.errorMessage, results.isEmpty && people.isEmpty {
                    LunaInlineError(message: errorMessage) {
                        viewModel.triggerRetry()
                    }
                    .focused($controlFocus, equals: .retry)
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
                        actionProminence: .glassPill
                    ) {
                        clearSearchKeepingFieldFocus()
                    }
                    .focused($controlFocus, equals: .emptyReset)
                    .padding(.horizontal, LunaTheme.horizontalGutter)
                    .padding(.top, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
                } else {
                    if !people.isEmpty {
                        peopleSection(people: people, client: client)
                    }
                    if !results.isEmpty {
                        titlesGridSection(results: results, client: client)
                    }
                }
            }
            .padding(.top, topPadding + 10)
            .padding(.bottom, 72)
        }
        .scrollPosition($scrollPosition)
        .contentMargins(.zero, for: .scrollContent)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            AmbientBackdropView(isPaused: sessionStore.activePlaybackTarget != nil)
                .ignoresSafeArea()
        }
    }

    private func kindFilterRow(trimmedQuery: String) -> some View {
        HStack(spacing: 12) {
            ForEach(TvSearchKindFilter.allCases) { kind in
                let isSelected = viewModel.selectedKind == kind
                LunaPillButton(
                    kind.label,
                    isSelected: isSelected,
                    emphasizedSelection: true,
                    prominence: .glassPill,
                    size: .compact
                ) {
                    guard viewModel.selectedKind != kind else { return }
                    viewModel.selectedKind = kind
                }
                .focused($controlFocus, equals: .kindFilter(kind))
                .prefersDefaultFocus(isSelected, in: searchKindFocusNamespace)
            }
            if !trimmedQuery.isEmpty {
                LunaPillButton(
                    LunaCopy.searchClearActionTitle,
                    systemImage: "xmark.circle",
                    prominence: .subtleChip,
                    size: .compact
                ) {
                    clearSearchKeepingFieldFocus()
                }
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
            Text(LunaCopy.searchRecentSectionTitle)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.muted)
                .padding(.horizontal, LunaTheme.horizontalGutter)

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
                    LunaPillButton(
                        LunaCopy.inlineKeyClear,
                        systemImage: "trash",
                        prominence: .subtleChip,
                        size: .compact
                    ) {
                        controlFocus = .kindFilter(viewModel.selectedKind)
                        viewModel.clearRecentSearches(session: sessionStore)
                    }
                    .focused($controlFocus, equals: .clearRecent)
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
            LunaSectionHeader(title: "Populært akkurat nå")
                .padding(.horizontal, LunaTheme.horizontalGutter)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 24) {
                    ForEach(items) { card in
                        BackdropCardView(
                            card: card,
                            client: client,
                            variant: .standard,
                            width: 328,
                            showStorageBadge: false,
                            focusRequestNonce: card.id == entryCardID ? cardFocusNonce : 0,
                            onPrimaryAction: {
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
            .lunaTrailingEdgeFade(width: 96, verticalBleed: 64, leadingBleed: 48)
            .focusSection()
        }
    }

    private func peopleSection(people: [TvCastMember], client: LunaCoreClient?) -> some View {
        VStack(alignment: .leading, spacing: LunaTokens.Layout.headerGap) {
            LunaSectionHeader(
                title: LunaCopy.searchPeopleSectionTitle,
                metaText: LunaCopy.plural(people.count, "person", "personer")
            )
            .padding(.horizontal, LunaTheme.horizontalGutter)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 20) {
                    ForEach(people) { person in
                        PersonPillButton(
                            member: person,
                            client: client,
                            avatarSize: 64
                        ) {
                            viewModel.commitRecentSearch(term: person.name, session: sessionStore)
                            selectedPerson = person
                        }
                        .focused($controlFocus, equals: .person(person.id))
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentMargins(.zero, for: .scrollContent)
            .scrollClipDisabled()
            .lunaTrailingEdgeFade(width: 96, verticalBleed: 64, leadingBleed: 48)
            .focusSection()
        }
    }

    private func titlesGridSection(results: [TvMediaCard], client: LunaCoreClient?) -> some View {
        VStack(alignment: .leading, spacing: LunaTokens.Layout.headerGap) {
            LunaSectionHeader(
                title: LunaCopy.searchTitlesSectionTitle,
                metaText: viewModel.resultsSummaryText
            )
            .padding(.horizontal, LunaTheme.horizontalGutter)

            LazyVGrid(columns: columns, alignment: .leading, spacing: LunaTokens.Layout.gridRowGap) {
                ForEach(results) { card in
                    PosterCardView(
                        card: card,
                        client: client,
                        width: LunaTokens.Layout.gridPosterW,
                        showStorageBadge: true,
                        showStorageLabel: false,
                        showRestingTitle: true,
                        focusRequestNonce: card.id == entryCardID ? cardFocusNonce : 0,
                        onSelect: {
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
                }
            }
            .scrollTargetLayout()
            .padding(.top, 8)
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .padding(.bottom, 72)
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
    }

    private func handoffFocusToCard(_ targetID: String) {
        entryCardResetTask?.cancel()
        entryCardID = targetID
        cardFocusNonce &+= 1
        entryCardResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }
            entryCardID = nil
            entryCardResetTask = nil
        }
    }

    private func clearPendingCardFocusHandoff() {
        entryCardResetTask?.cancel()
        entryCardResetTask = nil
        entryCardID = nil
    }

    private func clearSearchKeepingFieldFocus() {
        clearPendingCardFocusHandoff()
        controlFocus = .searchField
        viewModel.clearQuery()
    }
}
