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
    @Environment(\.lunaSearchTopBarRevealed) private var isSearchTopBarRevealed

    nonisolated static func shouldForceKindFilterEntryFocus(trimmedQuery: String) -> Bool {
        !trimmedQuery.isEmpty
    }

    nonisolated static func shouldRevealTopBarOnUpMove(
        isRootTab: Bool,
        isActiveTab: Bool,
        directionIsUp: Bool,
        hasInternalControlFocus: Bool
    ) -> Bool {
        isRootTab && isActiveTab && directionIsUp && !hasInternalControlFocus
    }

    static func topInsetForSearchContainer(
        isRootTab: Bool,
        isSearchTopBarRevealed: Bool
    ) -> CGFloat {
        (isRootTab && isSearchTopBarRevealed) ? LunaTopBarView.contentTopPadding : 0
    }

    let isRootTab: Bool
    let isActiveTab: Bool
    let previewFocusFirstResult: Bool

    @State private var viewModel: SearchViewModel
    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var subpageToken = UUID()
    @State private var selectedCard: TvMediaCard?
    @State private var selectedPerson: TvCastMember?

    @State private var entryCardID: String?
    @State private var cardFocusNonce: Int = 0
    @State private var entryCardResetTask: Task<Void, Never>?
    @State private var didApplyPreviewResultFocus: Bool = false

    @FocusState private var controlFocus: SearchControlFocus?
    @Namespace private var searchKindFocusNamespace

    private let columns = LunaTheme.posterGridColumns

    init(
        viewModel: SearchViewModel? = nil,
        initialQuery: String = "",
        isRootTab: Bool = false,
        isActiveTab: Bool = true,
        previewFocusFirstResult: Bool = false
    ) {
        self.isRootTab = isRootTab
        self.isActiveTab = isActiveTab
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

        Group {
            #if os(tvOS)
            // System-owned search (field, inline keyboard, iPhone Continuity & Siri dictation):
            // results live in the same SwiftUI hierarchy, so focus, layout and artwork stay stable.
            let topInset = Self.topInsetForSearchContainer(
                isRootTab: isRootTab,
                isSearchTopBarRevealed: isSearchTopBarRevealed
            )
            resultsScrollBody(trimmedQuery: trimmedQuery)
                .searchable(text: $viewModel.query, prompt: LunaCopy.searchPlaceholder)
                .autocorrectionDisabled()
                .preferredColorScheme(.dark)
                .onSubmit(of: .search) {
                    viewModel.commitRecentSearch(session: sessionStore)
                    viewModel.triggerRetry()
                }
                .padding(.top, topInset)
                .animation(
                    LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion),
                    value: topInset
                )
            #else
            resultsScrollBody(trimmedQuery: trimmedQuery)
                .padding(.top, isRootTab ? LunaTokens.Layout.contentTop : LunaTokens.Layout.subpageTop)
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onMoveCommand { direction in
            guard Self.shouldRevealTopBarOnUpMove(
                isRootTab: isRootTab,
                isActiveTab: isActiveTab,
                directionIsUp: direction == .up,
                hasInternalControlFocus: controlFocus != nil
            ) else { return }
            subpageVisibility.revealTopBar()
        }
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
            isActive: isRootTab && isActiveTab && Self.shouldForceKindFilterEntryFocus(trimmedQuery: trimmedQuery),
            focus: $controlFocus,
            target: { .kindFilter(viewModel.selectedKind) },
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
        }
        .task(id: "\(trimmedQuery)#\(viewModel.selectedKind.rawValue)#\(viewModel.searchRetryNonce)#\(sessionStore.homeRefreshNonce)#active:\(isActiveTab)") {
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
    private func resultsScrollBody(trimmedQuery: String) -> some View {
        let client = sessionStore.makeClient()
        let results = viewModel.results
        let people = viewModel.people

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: LunaTokens.Layout.blockGap) {
                kindFilterRow(trimmedQuery: trimmedQuery)

                if trimmedQuery.count < 2 {
                    recentSearchesSection
                } else if let errorMessage = viewModel.errorMessage, results.isEmpty && people.isEmpty {
                    LunaInlineError(message: errorMessage) {
                        viewModel.triggerRetry()
                    }
                    .focused($controlFocus, equals: .retry)
                    .padding(.horizontal, LunaTheme.horizontalGutter)
                    .padding(.top, 12)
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
                    .padding(.top, 48)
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
            .padding(.top, 16)
            .padding(.bottom, 72)
        }
        .scrollPosition($scrollPosition)
        .contentMargins(.zero, for: .scrollContent)
        .ignoresSafeArea(.container, edges: .horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            AmbientBackdropView(isPaused: sessionStore.activePlaybackTarget != nil)
                .ignoresSafeArea()
        }
        .focusSection()
    }

    private func kindFilterRow(trimmedQuery: String) -> some View {
        HStack(spacing: 10) {
            ForEach(TvSearchKindFilter.allCases) { kind in
                let isSelected = viewModel.selectedKind == kind
                LunaPillButton(
                    kind.label,
                    isSelected: isSelected,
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
        .frame(minHeight: LunaTokens.Layout.compactControlH)
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .focusScope(searchKindFocusNamespace)
        .focusSection()
    }

    @ViewBuilder
    private var recentSearchesSection: some View {
        if !viewModel.recentSearches.isEmpty {
            VStack(alignment: .leading, spacing: LunaTokens.Layout.headerGap) {
                LunaSectionHeader(title: LunaCopy.searchRecentSectionTitle)
                    .padding(.horizontal, LunaTheme.horizontalGutter)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(viewModel.recentSearches, id: \.self) { term in
                            LunaPillButton(term, prominence: .glassPill, size: .compact) {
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
                    .padding(.vertical, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentMargins(.zero, for: .scrollContent)
                .scrollClipDisabled()
                .focusSection()
            }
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
                LazyHStack(alignment: .top, spacing: 24) {
                    ForEach(people) { person in
                        SearchPersonCardButton(
                            person: person,
                            client: client,
                            isFocused: controlFocus == .person(person.id)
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
            .contentMargins(.zero, for: .scrollContent)
            .scrollClipDisabled()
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
                        showStorageLabel: true,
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
                                    return
                                }
                            },
                            onToggleWatchlist: {
                                Task { @MainActor in
                                    await viewModel.toggleWatchlist(card, session: sessionStore)
                                    return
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
            return
        }
    }

    private func clearPendingCardFocusHandoff() {
        entryCardResetTask?.cancel()
        entryCardResetTask = nil
        entryCardID = nil
    }

    private func clearSearchKeepingFieldFocus() {
        clearPendingCardFocusHandoff()
        controlFocus = .kindFilter(viewModel.selectedKind)
        viewModel.clearQuery()
    }
}

private struct SearchPersonCardButton: View {
    let person: TvCastMember
    let client: LunaCoreClient?
    let isFocused: Bool
    let action: () -> Void

    private static let cardWidth: CGFloat = 160
    private static let cardHeight: CGFloat = 240

    var body: some View {
        let profileURL = client?.resolveArtworkURL(person.profileUrl, target: .poster2x)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    LunaTheme.surface

                    CachedArtworkView(
                        url: profileURL,
                        client: client,
                        maxPixelSize: 480,
                        placeholderSymbol: "person.fill",
                        contentMode: .fill
                    )
                    .equatable()
                    .frame(width: Self.cardWidth, height: Self.cardHeight)
                    .opacity(isFocused ? 1.0 : LunaTokens.Layout.restPosterBrightness)
                    .clipped()
                }
                .frame(width: Self.cardWidth, height: Self.cardHeight)
                .lunaCardFocusFrame(
                    cornerRadius: LunaTheme.posterRadius,
                    isFocused: isFocused
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(isFocused ? LunaTheme.linen : LunaTheme.moonlight)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let role = person.character?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !role.isEmpty {
                        Text(role)
                            .font(LunaTheme.Font.badge)
                            .foregroundStyle(LunaTheme.muted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(width: Self.cardWidth, alignment: .leading)
            }
        }
        .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTheme.posterRadius, style: .continuous))
        .lunaCardLampGlow(isFocused: isFocused, cornerRadius: LunaTheme.posterRadius)
        .accessibilityLabel(
            person.character.map { "\(person.name), \($0)" } ?? person.name
        )
    }
}
