import SwiftUI

@MainActor
private final class LibraryCardFocusBox {
    var lastFocusedCardID: String?
}

struct LibraryHubView: View {
    private enum LibraryFallbackFocus: Hashable {
        case retry
        case empty
    }

    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaScrollToTopNonce) private var scrollToTopNonce
    @Environment(\.lunaContentEntryFocusNonce) private var contentEntryFocusNonce
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    let isActiveTab: Bool
    var onSelectTab: ((MainNavigationTab) -> Void)? = nil

    @State private var viewModel: LibraryViewModel
    @State private var scrollPosition = ScrollPosition(idType: String.self)

    @State private var selectedCard: TvMediaCard?
    @State private var selectedCustomList: TvLibraryCustomList?
    @State private var pendingDeleteTarget: TvDeleteRequestTarget?
    @State private var modalToken = UUID()
    @State private var mountedTracker = MountedEntryCardTracker()
    @State private var cardFocusBox = LibraryCardFocusBox()
    @State private var entryCardID: String?
    @State private var cardFocusNonce: Int = 0
    @State private var entryCardResetTask: Task<Void, Never>?
    @State private var sortRestoreFocusNonce: Int = 0
    @State private var showSortSheet: Bool = false
    @State private var sortModalToken = UUID()

    @FocusState private var focusedCustomListID: String?
    @FocusState private var fallbackFocus: LibraryFallbackFocus?
    @Namespace private var libraryGridNamespace

    private let columns = LunaTheme.posterGridColumns

    init(
        viewModel: LibraryViewModel? = nil,
        isActiveTab: Bool = true,
        onSelectTab: ((MainNavigationTab) -> Void)? = nil
    ) {
        self.isActiveTab = isActiveTab
        self.onSelectTab = onSelectTab
        _viewModel = State(initialValue: viewModel ?? LibraryViewModel())
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        let client = sessionStore.makeClient()
        let counts = viewModel.effectiveCounts

        VStack(alignment: .leading, spacing: 0) {
            LibraryFilterStripsView(
                viewModel: viewModel,
                counts: counts,
                entryFocusNonce: contentEntryFocusNonce,
                sortRestoreFocusNonce: sortRestoreFocusNonce,
                isEntryActive: isActiveTab,
                onFocusPresenceChanged: { isFocused in
                    if isFocused {
                        clearEntryCardHandoff()
                    }
                },
                onScrollToTop: {
                    scrollPosition.scrollTo(edge: .top)
                },
                onOpenSortSheet: {
                    showSortSheet = true
                },
                onFocusGridContent: {
                    focusFirstLibraryContentItem()
                }
            )
            .padding(.top, LunaTopBarView.contentTopPadding)
            .padding(.bottom, 10)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    if viewModel.isLoading && viewModel.libraryPayload == nil {
                        LunaLoadingRow(message: "Henter samlingen…")
                    } else if let errorMessage = viewModel.errorMessage, viewModel.libraryPayload == nil {
                        LunaInlineError(message: errorMessage) {
                            viewModel.scheduleReloadLibrary(forceNetwork: true, session: sessionStore)
                        }
                        .focused($fallbackFocus, equals: .retry)
                    } else if viewModel.activeSection == .lists {
                        customListsSection()
                            .focusSection()
                    } else {
                        sectionGrid(client: client)
                            .focusSection()
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.top, 14)
                .padding(.bottom, 84)
            }
            .scrollPosition($scrollPosition)
            .contentMargins(.zero, for: .scrollContent)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .onChange(of: scrollToTopNonce) { _, _ in
            guard isActiveTab else { return }
            withAnimation(LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .lunaBottomToast(message: $viewModel.mutationErrorBanner, tone: .danger)
        .navigationDestination(item: $selectedCard) { card in
            MediaDetailView(mediaType: card.mediaType, itemId: card.itemId, initialTitle: card.title)
        }
        .navigationDestination(item: $selectedCustomList) { list in
            CustomRowBrowseView(
                title: list.name,
                pathOrRowId: list.browsePath,
                isOngoingList: CustomRowContextPolicy.isOngoingList(
                    explicitFlag: false,
                    rowId: list.id,
                    sourceKind: list.sourceType
                )
            )
        }
        .fullScreenCover(isPresented: $showSortSheet, onDismiss: {
            sortRestoreFocusNonce &+= 1
        }) {
            LibrarySortPickerSheetView(
                selectedSort: viewModel.activeSortOption,
                onSelectSort: { nextSort in
                    showSortSheet = false
                    if viewModel.activeSortOption != nextSort {
                        viewModel.activeSortOption = nextSort
                    }
                },
                onClose: {
                    showSortSheet = false
                }
            )
            .preferredColorScheme(.dark)
        }
        .onChange(of: showSortSheet) { _, isPresented in
            if isPresented {
                subpageVisibility.enterModal(sortModalToken)
            } else {
                subpageVisibility.leaveModal(sortModalToken)
            }
        }
        .fullScreenCover(item: $pendingDeleteTarget) { target in
            DetailDeleteSheetView(
                target: target,
                onDeleted: { _ in
                    let beforeIDs = viewModel.activeMediaCards.map(\.id)
                    let focusedBeforeDelete = cardFocusBox.lastFocusedCardID
                    viewModel.removeOptimisticLocalItem(itemId: target.itemId)
                    pendingDeleteTarget = nil
                    restoreNeighborFocusIfNeeded(removedID: target.itemId, focusedID: focusedBeforeDelete, beforeIDs: beforeIDs)
                    Task { await viewModel.markLocalMutationAndReload(session: sessionStore) }
                },
                onCancel: {
                    pendingDeleteTarget = nil
                }
            )
            .environment(sessionStore)
            .preferredColorScheme(.dark)
        }
        .onChange(of: pendingDeleteTarget != nil) { _, isShowingModal in
            if isShowingModal {
                subpageVisibility.enterModal(modalToken)
            } else {
                subpageVisibility.leaveModal(modalToken)
            }
        }
        .onChange(of: viewModel.activeSection) { _, _ in
            clearEntryCardHandoff()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.selectedTier) { _, _ in
            clearEntryCardHandoff()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.selectedSort) { _, _ in
            clearEntryCardHandoff()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.watchlistSort) { _, _ in
            clearEntryCardHandoff()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.hideWatchedInWatchlist) { _, _ in
            clearEntryCardHandoff()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.isLoading) { _, isLoading in
            if Self.shouldScrollToTopOnLoadCompletion(isLoading: isLoading, entryCardID: entryCardID) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .task(id: "\(viewModel.queryKey(for: sessionStore))#active:\(isActiveTab)") {
            await viewModel.handleActivation(session: sessionStore, isActiveTab: isActiveTab)
        }
        .onChange(of: sessionStore.libraryRefreshNonce) { _, newNonce in
            viewModel.handleHomeRefreshNonceChange(
                newNonce,
                isActiveTab: isActiveTab && selectedCard == nil && selectedCustomList == nil,
                session: sessionStore
            )
        }
        .onChange(of: selectedCard == nil && selectedCustomList == nil) { wasVisibleOnTop, isVisibleOnTop in
            if !wasVisibleOnTop && isVisibleOnTop {
                viewModel.handleHomeRefreshNonceChange(
                    sessionStore.libraryRefreshNonce,
                    isActiveTab: isActiveTab,
                    session: sessionStore
                )
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            showSortSheet = false
            pendingDeleteTarget = nil
            selectedCard = nil
            selectedCustomList = nil
        }
        .onChange(of: viewModel.activeSection) { oldSection, _ in
            ArtworkPipeline.shared.cancelPrefetch(scope: "library:\(oldSection.rawValue)")
        }
        .onDisappear {
            ArtworkPipeline.shared.cancelPrefetch(scope: "library:\(viewModel.activeSection.rawValue)")
            clearEntryCardHandoff()
            viewModel.cancelAllTasks()
            if pendingDeleteTarget == nil && !showSortSheet {
                subpageVisibility.leaveModal(modalToken)
                subpageVisibility.leaveModal(sortModalToken)
            }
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

    private func clearEntryCardHandoff() {
        entryCardResetTask?.cancel()
        entryCardResetTask = nil
        entryCardID = nil
    }

    private func restoreNeighborFocusIfNeeded(removedID: String, focusedID: String?, beforeIDs: [String]) {
        let afterIDs = viewModel.activeMediaCards.map(\.id)
        guard !afterIDs.contains(removedID), (focusedID == nil || focusedID == removedID || !afterIDs.contains(focusedID ?? "")) else {
            return
        }
        if let neighbor = LibraryViewModel.neighborCardID(afterRemoving: removedID, from: beforeIDs),
           afterIDs.contains(neighbor) {
            cardFocusBox.lastFocusedCardID = neighbor
            handoffFocusToCard(neighbor)
        }
    }

    nonisolated static func shouldScrollToTopOnLoadCompletion(
        isLoading: Bool,
        entryCardID: String?
    ) -> Bool {
        !isLoading && entryCardID == nil
    }

    private func focusFirstLibraryContentItem() {
        if viewModel.activeSection == .lists {
            if let firstList = viewModel.customLists.first {
                scrollPosition.scrollTo(id: firstList.id, anchor: .top)
                focusedCustomListID = firstList.id
            } else if viewModel.errorMessage != nil && viewModel.libraryPayload == nil {
                fallbackFocus = .retry
            }
            return
        }
        let activeItems = viewModel.activeMediaCards
        if !activeItems.isEmpty {
            if !mountedTracker.hasAnyMounted, let firstID = activeItems.first?.id {
                scrollPosition.scrollTo(id: firstID, anchor: .top)
            }
            if let resolvedID = mountedTracker.resolveEntryID(orderedIDs: activeItems.map(\.id)) {
                handoffFocusToCard(resolvedID)
            }
        } else if viewModel.errorMessage != nil && viewModel.libraryPayload == nil {
            fallbackFocus = .retry
        } else if onSelectTab != nil, viewModel.activeSection.emptyActionTitle != nil {
            fallbackFocus = .empty
        }
    }

    @ViewBuilder
    private func customListsSection() -> some View {
        let lists = viewModel.customLists
        if lists.isEmpty {
            emptyStateCard
        } else {
            LunaListGroup {
                ForEach(Array(lists.enumerated()), id: \.element.id) { idx, list in
                    LunaListRow(
                        title: list.name,
                        subtitle: customListSubtitle(for: list),
                        trailingText: LunaCopy.plural(list.itemCount, "tittel", "titler"),
                        showsChevron: true,
                        externalIsFocused: focusedCustomListID == list.id
                    ) {
                        selectedCustomList = list
                    }
                    .id(list.id)
                    .focused($focusedCustomListID, equals: list.id)

                    if idx < lists.count - 1 {
                        LunaListDivider()
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.bottom, 32)
        }
    }

    private func customListSubtitle(for list: TvLibraryCustomList) -> String? {
        switch list.mediaType?.lowercased() {
        case "movie": return "Filmer"
        case "series", "tv": return "Serier"
        default: return nil
        }
    }

    @ViewBuilder
    private func sectionGrid(client: LunaCoreClient?) -> some View {
        let activeItems = viewModel.activeMediaCards

        if activeItems.isEmpty {
            emptyStateCard
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: LunaTokens.Layout.gridRowGap) {
                let prefetchThreshold = max(0, viewModel.localItems.count - 6)
                ForEach(Array(activeItems.enumerated()), id: \.element.id) { idx, card in
                    PosterCardView(
                        card: card,
                        client: client,
                        width: LunaTokens.Layout.gridPosterW,
                        showStorageBadge: true,
                        showStorageLabel: true,
                        showRestingTitle: true,
                        focusRequestNonce: card.id == entryCardID ? cardFocusNonce : 0,
                        onFocusChanged: { focused in
                            if focused {
                                cardFocusBox.lastFocusedCardID = card.id
                            }
                        },
                        onSelect: {
                            selectedCard = card
                        },
                        onPlayShortcut: {
                            MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                        }
                    )
                    .id(card.id)
                    .lunaTrackMountedCard(id: card.id, in: mountedTracker)
                    .contextMenu {
                        StandardPosterContextMenuItems(
                            card: card,
                            onPlay: {
                                MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                            },
                            onOpenDetails: {
                                selectedCard = card
                            },
                            onToggleWatched: {
                                let beforeIDs = viewModel.activeMediaCards.map(\.id)
                                let focusedBefore = cardFocusBox.lastFocusedCardID
                                Task {
                                    await viewModel.toggleWatched(card, session: sessionStore)
                                    restoreNeighborFocusIfNeeded(removedID: card.id, focusedID: focusedBefore, beforeIDs: beforeIDs)
                                }
                            },
                            onToggleWatchlist: {
                                let beforeIDs = viewModel.activeMediaCards.map(\.id)
                                let focusedBefore = cardFocusBox.lastFocusedCardID
                                Task {
                                    await viewModel.toggleWatchlist(card, session: sessionStore)
                                    restoreNeighborFocusIfNeeded(removedID: card.id, focusedID: focusedBefore, beforeIDs: beforeIDs)
                                }
                            },
                            onRequestDelete: viewModel.activeSection != .watchlist ? {
                                pendingDeleteTarget = TvDeleteRequestTarget(
                                    kind: card.mediaType,
                                    itemId: card.itemId,
                                    tmdbId: card.ids.tmdb,
                                    tvdbId: card.ids.tvdb,
                                    title: card.title,
                                    subtitle: card.year.map(String.init),
                                    scope: card.mediaType == "series" ? .series : .title
                                )
                            } : nil
                        )
                    }
                    .onAppear {
                        ArtworkPipeline.shared.prefetchUpcomingCards(
                            in: activeItems,
                            afterIndex: idx,
                            scope: "library:\(viewModel.activeSection.rawValue)",
                            client: client
                        )
                        if (viewModel.activeSection == .movies || viewModel.activeSection == .series),
                           idx >= prefetchThreshold,
                           viewModel.localHasMore,
                           !viewModel.isLoadingMoreLocal {
                            viewModel.scheduleLoadMoreLocalItems(session: sessionStore)
                        }
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.top, 8)
            .focusScope(libraryGridNamespace)

            if (viewModel.activeSection == .movies || viewModel.activeSection == .series) && viewModel.isLoadingMoreLocal {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 24)
            }
        }
    }

    @ViewBuilder
    private var emptyStateCard: some View {
        let buttonTitle = onSelectTab != nil ? viewModel.activeSection.emptyActionTitle : nil
        let view = LunaEmptyState(
            headline: viewModel.activeSection.emptyHeadline,
            actionTitle: buttonTitle,
            actionSymbol: viewModel.activeSection.emptyActionSymbol,
            onAction: buttonTitle == nil ? nil : {
                onSelectTab?(viewModel.activeSection.emptyTargetTab)
            }
        )
        if buttonTitle != nil {
            view.focused($fallbackFocus, equals: .empty)
        } else {
            view
        }
    }
}

private struct LibrarySortPickerSheetView: View {
    let selectedSort: LibrarySortOption
    let onSelectSort: (LibrarySortOption) -> Void
    let onClose: () -> Void

    @FocusState private var focusedSort: LibrarySortOption?
    @Namespace private var sortSheetNamespace

    var body: some View {
        LunaSheetContainer(
            title: "Sortering",
            subtitle: "Bibliotek",
            width: .narrow,
            maxHeight: 620,
            onClose: onClose
        ) {
            LunaListGroup(showsSurface: false) {
                let options = LibrarySortOption.allCases
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    let isSelected = option == selectedSort
                    LunaListRow(
                        title: option.label,
                        isSelected: isSelected,
                        externalIsFocused: focusedSort == option
                    ) {
                        onSelectSort(option)
                    }
                    .focused($focusedSort, equals: option)
                    .prefersDefaultFocus(isSelected, in: sortSheetNamespace)

                    if index < options.count - 1 {
                        LunaListDivider()
                    }
                }
            }
            .padding(.vertical, 4)
            .defaultFocus($focusedSort, selectedSort, priority: .userInitiated)
            .focusScope(sortSheetNamespace)
            .onAppear {
                focusedSort = selectedSort
            }
        }
    }
}
