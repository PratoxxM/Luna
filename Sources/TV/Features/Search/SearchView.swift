import SwiftUI

@MainActor
@Observable
final class SearchTopBarCoordinationState {
    var isFocusInResults: Bool = false
    var isTopBarManuallyRevealed: Bool = false
    var isResultsScrolledDown: Bool = false

    /// Scroll is a second, focus-independent signal. The mid band keeps the current value (hysteresis).
    /// Not cleared on tab change: the results keep their offset and will not report it again.
    func updateResultsScrollZone(_ zone: ScrollTopZone) {
        switch zone {
        case .atTop:
            if isResultsScrolledDown { isResultsScrolledDown = false }
        case .scrolledDown:
            if !isResultsScrolledDown { isResultsScrolledDown = true }
            clearManualReveal()
        case .midBand:
            break
        }
    }

    func updateResultsFocus(_ inResults: Bool) {
        if isFocusInResults != inResults {
            isFocusInResults = inResults
        }
        if inResults && isTopBarManuallyRevealed {
            isTopBarManuallyRevealed = false
        }
    }

    func handleQueryChanged(trimmedQuery: String) {
        if !trimmedQuery.isEmpty && isTopBarManuallyRevealed {
            isTopBarManuallyRevealed = false
        }
    }

    func revealTopBarForSearch() {
        if isFocusInResults {
            isFocusInResults = false
        }
        if !isTopBarManuallyRevealed {
            isTopBarManuallyRevealed = true
        }
    }

    func clearManualReveal() {
        if isTopBarManuallyRevealed {
            isTopBarManuallyRevealed = false
        }
    }

    func resetForTabChange() {
        if isFocusInResults {
            isFocusInResults = false
        }
        if isTopBarManuallyRevealed {
            isTopBarManuallyRevealed = false
        }
    }
}

struct SearchView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaScrollToTopNonce) private var scrollToTopNonce
    @Environment(\.lunaContentEntryFocusNonce) private var contentEntryFocusNonce
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    nonisolated static let rootHostTopOffsetAdjustment: CGFloat = 30.0
    nonisolated static let activeSearchSectionSpacing: CGFloat = 10.0
    nonisolated static let idleSearchSectionSpacing: CGFloat = 16.0
    /// Room for the focus lift of the first pill row inside the `.clipped()` results scroll view.
    nonisolated static let resultsFocusLiftInset: CGFloat = 8.0
    nonisolated static let clearRecentHistoryIconName: String = "xmark.circle"

    nonisolated static func shouldShowKindFilterRow(trimmedQuery: String) -> Bool {
        trimmedQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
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
    var onSearchResultsFocusChanged: @MainActor (Bool) -> Void = { _ in }
    var onSearchResultsScrollZoneChanged: @MainActor (ScrollTopZone) -> Void = { _ in }
    var onSearchRevealTopBar: @MainActor () -> Void = {}
    var onSearchQueryChanged: @MainActor (String) -> Void = { _ in }

    @State private var viewModel: SearchViewModel
    @State private var focusSignal = SearchResultsFocusSignal()
    @State private var subpageToken = UUID()
    @State private var selectedCard: TvMediaCard?
    @State private var selectedPerson: TvCastMember?

    @State private var searchBarFocusRequestNonce: Int = 0
    @State private var focusResultsRequestNonce: Int = 0
    @State private var didApplyPreviewFieldFocus: Bool = false
    @State private var didApplyPreviewResultFocus: Bool = false
    @State private var lastOpenedCardID: String?
    @State private var lastOpenedSnapshotIDs: [String] = []
    @State private var lastOpenedPersonID: String?

    init(
        viewModel: SearchViewModel? = nil,
        initialQuery: String = "",
        isRootTab: Bool = false,
        isActiveTab: Bool = true,
        previewFocusSearchField: Bool = false,
        previewFocusFirstResult: Bool = false,
        onSearchResultsFocusChanged: @escaping @MainActor (Bool) -> Void = { _ in },
        onSearchResultsScrollZoneChanged: @escaping @MainActor (ScrollTopZone) -> Void = { _ in },
        onSearchRevealTopBar: @escaping @MainActor () -> Void = {},
        onSearchQueryChanged: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.isRootTab = isRootTab
        self.isActiveTab = isActiveTab
        self.previewFocusSearchField = previewFocusSearchField
        self.previewFocusFirstResult = previewFocusFirstResult
        self.onSearchResultsFocusChanged = onSearchResultsFocusChanged
        self.onSearchResultsScrollZoneChanged = onSearchResultsScrollZoneChanged
        self.onSearchRevealTopBar = onSearchRevealTopBar
        self.onSearchQueryChanged = onSearchQueryChanged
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
        .onChange(of: scrollToTopNonce) { _, _ in
            guard isRootTab, isActiveTab else { return }
            focusSignal.requestScrollToTop()
        }
        .onChange(of: contentEntryFocusNonce) { _, newNonce in
            guard newNonce > 0, isRootTab, isActiveTab else { return }
            focusSignal.requestClearControlFocus()
            searchBarFocusRequestNonce &+= 1
            focusSignal.requestScrollToTop()
        }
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
                    focusSignal.requestCardHandoff(id: resolvedID, clearAfterNs: 520_000_000)
                }
            }
        }
        .navigationDestination(item: $selectedPerson) { person in
            CustomRowBrowseView(title: person.name, pathOrRowId: person.filmographyRowPath)
        }
        .onChange(of: selectedPerson == nil) { wasVisibleOnTop, isVisibleOnTop in
            if !wasVisibleOnTop && isVisibleOnTop, let personID = lastOpenedPersonID {
                lastOpenedPersonID = nil
                focusSignal.requestPersonFocus(id: personID)
            }
        }
        .onChange(of: viewModel.trimmedQuery) { _, newTrimmed in
            onSearchQueryChanged(newTrimmed)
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
                      !previewFocusFirstResult,
                      !viewModel.trimmedQuery.isEmpty {
                focusSignal.requestFocusKindAll()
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
                onSearchResultsFocusChanged(true)
                await Task.yield()
                guard !Task.isCancelled else { return }
                focusResultsRequestNonce &+= 1
                focusSignal.requestCardHandoff(id: firstID, clearAfterNs: 600_000_000)
            } else if PreviewLaunchConfiguration.current?.screen == .search,
                      !previewFocusSearchField,
                      !previewFocusFirstResult,
                      !didApplyPreviewResultFocus,
                      !trimmedQuery.isEmpty {
                didApplyPreviewResultFocus = true
                await Task.yield()
                guard !Task.isCancelled else { return }
                focusSignal.requestFocusKindAll()
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            selectedCard = nil
            selectedPerson = nil
        }
        .onDisappear {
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
            focusResultsRequestNonce: focusResultsRequestNonce,
            previewFocusSearchField: previewFocusSearchField,
            previewFocusResults: previewFocusFirstResult || (
                PreviewLaunchConfiguration.current?.screen == .search
                    && !previewFocusSearchField
                    && !trimmedQuery.isEmpty
            ),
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
                    focusSignal.requestClearControlFocus()
                    onSearchRevealTopBar()
                    subpageVisibility.revealTopBar()
                }
            },
            onResultsFocusChanged: onSearchResultsFocusChanged
        ) {
            SearchResultsContentView(
                viewModel: viewModel,
                sessionStore: sessionStore,
                focusSignal: focusSignal,
                topInset: Self.resultsFocusLiftInset,
                previewFocusSearchField: previewFocusSearchField,
                previewFocusFirstResult: previewFocusFirstResult,
                onClearSearchKeepingFieldFocus: {
                    searchBarFocusRequestNonce &+= 1
                    viewModel.clearQuery()
                },
                onFocusSearchBarAfterClearRecent: {
                    searchBarFocusRequestNonce &+= 1
                },
                onFocusSearchBar: {
                    searchBarFocusRequestNonce &+= 1
                },
                onSelectCard: { card, snapshot in
                    lastOpenedCardID = card.id
                    lastOpenedSnapshotIDs = snapshot
                    selectedCard = card
                },
                onSelectPerson: { person in
                    lastOpenedPersonID = person.id
                    selectedPerson = person
                },
                onResultsFocusChanged: onSearchResultsFocusChanged,
                onResultsScrollZoneChanged: onSearchResultsScrollZoneChanged
            )
            .environment(sessionStore)
            .environment(sessionStore.comfort)
        }
        .padding(.top, tvSearchHostTopInset)
        #else
        SearchResultsContentView(
            viewModel: viewModel,
            sessionStore: sessionStore,
            focusSignal: focusSignal,
            topInset: topPadding + 10,
            previewFocusSearchField: previewFocusSearchField,
            onClearSearchKeepingFieldFocus: {
                searchBarFocusRequestNonce &+= 1
                viewModel.clearQuery()
            },
            onFocusSearchBarAfterClearRecent: {
                searchBarFocusRequestNonce &+= 1
            },
            onSelectCard: { card, snapshot in
                lastOpenedCardID = card.id
                lastOpenedSnapshotIDs = snapshot
                selectedCard = card
            },
            onSelectPerson: { person in
                selectedPerson = person
            }
        )
        #endif
    }
}
