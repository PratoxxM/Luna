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
    @State private var mountedTracker = MountedEntryCardTracker()
    @State private var cardFocusBox = LibraryCardFocusBox()
    @State private var focusHandoff = CardFocusHandoffState()
    @State private var ambientGlowBox = FocusedArtworkGlowBox()
    @State private var sortRestoreFocusNonce: Int = 0
    @State private var filterRestoreFocusNonce: Int = 0
    @State private var isFilterBarFocused: Bool = false
    @State private var showSortSheet: Bool = false
    @State private var sortModalToken = UUID()
    @State private var lastOpenedCardID: String?
    @State private var lastOpenedSnapshotIDs: [String] = []

    @FocusState private var fallbackFocus: LibraryFallbackFocus?
    @Namespace private var libraryGridNamespace
    @Namespace private var detailZoomNamespace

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
        let activeItems = viewModel.activeMediaCards

        VStack(alignment: .leading, spacing: 0) {
            LibraryFilterStripsView(
                viewModel: viewModel,
                resultCountText: (viewModel.libraryPayload != nil && !activeItems.isEmpty)
                    ? LunaCopy.titlesCount(activeItems.count)
                    : nil,
                entryFocusNonce: contentEntryFocusNonce,
                sortRestoreFocusNonce: sortRestoreFocusNonce,
                filterRestoreFocusNonce: filterRestoreFocusNonce,
                isEntryActive: isActiveTab,
                onFocusPresenceChanged: { isFocused in
                    if isFilterBarFocused != isFocused {
                        isFilterBarFocused = isFocused
                    }
                    if isFocused {
                        focusHandoff.clear()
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
                        LunaLoadingRow(message: "Henter huskelisten…")
                    } else if let errorMessage = viewModel.errorMessage, viewModel.libraryPayload == nil {
                        LunaInlineError(
                            message: errorMessage,
                            focused: $fallbackFocus,
                            equals: .retry
                        ) {
                            viewModel.scheduleReloadLibrary(forceNetwork: true, session: sessionStore)
                        }
                    } else {
                        sectionGrid(activeItems: activeItems, client: client)
                            .focusSection()
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.top, 14)
                .padding(.bottom, 84)
            }
            .scrollPosition($scrollPosition)
            .contentMargins(.zero, for: .scrollContent)
            .scrollClipDisabled()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .lunaTopScrollFade()
            .overlay(alignment: .bottom) {
                LunaScrollEdgeVignette(edge: .bottom, height: LunaScrollEdgeVignette.scrollableBottomHeight)
            }
            .onExitCommand(perform: !isFilterBarFocused ? {
                focusHandoff.clear()
                fallbackFocus = nil
                filterRestoreFocusNonce &+= 1
            } : nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            LunaFocusAmbientGlowView(
                glowBox: ambientGlowBox,
                isPaused: sessionStore.activePlaybackTarget != nil,
                client: client
            )
        }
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
                .lunaZoomNavigationTransition(sourceID: card.id, in: detailZoomNamespace)
        }
        .fullScreenCover(isPresented: $showSortSheet, onDismiss: {
            sortRestoreFocusNonce &+= 1
        }) {
            LunaSortPickerSheetView(
                subtitle: "Huskeliste",
                options: LibrarySortOption.allCases.map {
                    LunaSortOptionItem(id: $0.id, label: $0.label, subtitle: nil)
                },
                selectedID: viewModel.activeSortOption.id,
                maxHeight: 620,
                onSelect: { nextID in
                    showSortSheet = false
                    if let nextSort = LibrarySortOption(rawValue: nextID),
                       viewModel.activeSortOption != nextSort {
                        viewModel.activeSortOption = nextSort
                    }
                },
                onClose: {
                    showSortSheet = false
                }
            )
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .onChange(of: showSortSheet) { _, isPresented in
            if isPresented {
                subpageVisibility.enterModal(sortModalToken)
            } else {
                subpageVisibility.leaveModal(sortModalToken)
            }
        }
        .onChange(of: viewModel.activeSection) { oldSection, _ in
            ArtworkPipeline.shared.cancelPrefetch(scope: "library:\(oldSection.rawValue)")
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.hideWatched) { _, _ in
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.watchlistSort) { _, _ in
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.isLoading) { _, isLoading in
            if Self.shouldScrollToTopOnLoadCompletion(isLoading: isLoading, entryCardID: focusHandoff.targetID) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .task(id: "\(viewModel.queryKey(for: sessionStore))#active:\(isActiveTab)") {
            await viewModel.handleActivation(session: sessionStore, isActiveTab: isActiveTab)
        }
        .onChange(of: sessionStore.libraryRefreshNonce) { _, newNonce in
            viewModel.handleHomeRefreshNonceChange(
                newNonce,
                isActiveTab: isActiveTab && selectedCard == nil,
                session: sessionStore
            )
        }
        .onChange(of: selectedCard == nil) { wasVisibleOnTop, isVisibleOnTop in
            if !wasVisibleOnTop && isVisibleOnTop {
                viewModel.handleHomeRefreshNonceChange(
                    sessionStore.libraryRefreshNonce,
                    isActiveTab: isActiveTab,
                    session: sessionStore
                )
                if let returnID = lastOpenedCardID {
                    let availableIDs = viewModel.activeMediaCards.map(\.id)
                    let snapshot = lastOpenedSnapshotIDs
                    lastOpenedCardID = nil
                    lastOpenedSnapshotIDs = []
                    if let resolvedID = DetailReturnFocusPolicy.resolveReturnCardID(
                        lastOpenedID: returnID,
                        availableIDs: availableIDs,
                        beforeIDs: snapshot,
                        fallbackMountedID: mountedTracker.resolveEntryID(orderedIDs: availableIDs)
                    ) {
                        cardFocusBox.lastFocusedCardID = resolvedID
                        focusHandoff.handoff(to: resolvedID, clearAfterNs: 520_000_000)
                    }
                }
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            showSortSheet = false
            selectedCard = nil
        }
        .onDisappear {
            ArtworkPipeline.shared.cancelPrefetch(scope: "library:\(viewModel.activeSection.rawValue)")
            focusHandoff.clear()
            viewModel.cancelAllTasks()
            if !showSortSheet {
                subpageVisibility.leaveModal(sortModalToken)
            }
        }
    }

    private func restoreNeighborFocusIfNeeded(removedID: String, focusedID: String?, beforeIDs: [String]) {
        let afterIDs = viewModel.activeMediaCards.map(\.id)
        guard !afterIDs.contains(removedID), (focusedID == nil || focusedID == removedID || !afterIDs.contains(focusedID ?? "")) else {
            return
        }
        if let neighbor = LibraryViewModel.neighborCardID(afterRemoving: removedID, from: beforeIDs),
           afterIDs.contains(neighbor) {
            cardFocusBox.lastFocusedCardID = neighbor
            focusHandoff.handoff(to: neighbor)
        }
    }

    nonisolated static func shouldScrollToTopOnLoadCompletion(
        isLoading: Bool,
        entryCardID: String?
    ) -> Bool {
        !isLoading && entryCardID == nil
    }

    private func focusFirstLibraryContentItem() {
        let activeItems = viewModel.activeMediaCards
        if !activeItems.isEmpty {
            if !mountedTracker.hasAnyMounted, let firstID = activeItems.first?.id {
                scrollPosition.scrollTo(id: firstID, anchor: .top)
            }
            if let resolvedID = mountedTracker.resolveEntryID(orderedIDs: activeItems.map(\.id)) {
                focusHandoff.handoff(to: resolvedID)
            }
        } else if viewModel.errorMessage != nil && viewModel.libraryPayload == nil {
            fallbackFocus = .retry
        } else if viewModel.hasItemsHiddenByWatchedFilter || (onSelectTab != nil && viewModel.activeSection.emptyActionTitle != nil) {
            fallbackFocus = .empty
        }
    }

    @ViewBuilder
    private func sectionGrid(activeItems: [TvMediaCard], client: LunaCoreClient?) -> some View {
        if activeItems.isEmpty {
            emptyStateCard
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: LunaTokens.Layout.gridRowGap) {
                ForEach(activeItems) { card in
                    PosterCardView(
                        card: card,
                        client: client,
                        width: LunaTokens.Layout.gridPosterW,
                        showTechnicalMeta: false,
                        showRestingTitle: true,
                        focusRequestNonce: focusHandoff.nonce(for: card.id),
                        zoomTransitionID: card.id,
                        zoomTransitionNamespace: detailZoomNamespace,
                        onFocusChanged: { focused in
                            if focused {
                                if let target = focusHandoff.targetID, target != card.id {
                                    focusHandoff.clear()
                                }
                                cardFocusBox.lastFocusedCardID = card.id
                                ambientGlowBox.artworkURL = client?.resolveArtworkURL(
                                    card.preferredPosterPath,
                                    target: .poster2x
                                )
                            }
                        },
                        onSelect: {
                            lastOpenedCardID = card.id
                            lastOpenedSnapshotIDs = activeItems.map(\.id)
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
                                lastOpenedCardID = card.id
                                lastOpenedSnapshotIDs = activeItems.map(\.id)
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
                            onRequestDelete: nil
                        )
                    }
                    .onAppear {
                        if let idx = activeItems.firstIndex(where: { $0.id == card.id }) {
                            ArtworkPipeline.shared.prefetchUpcomingCards(
                                in: activeItems,
                                afterIndex: idx,
                                scope: "library:\(viewModel.activeSection.rawValue)",
                                client: client
                            )
                        }
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.top, 8)
            .focusScope(libraryGridNamespace)
        }
    }

    @ViewBuilder
    private var emptyStateCard: some View {
        if viewModel.hasItemsHiddenByWatchedFilter {
            LunaEmptyState(
                headline: "Alle titlene er markert som sett",
                actionTitle: "Vis sette",
                actionSymbol: "eye",
                focused: $fallbackFocus,
                equals: .empty
            ) {
                fallbackFocus = nil
                viewModel.hideWatched = false
            }
        } else if let onSelectTab, let buttonTitle = viewModel.activeSection.emptyActionTitle {
            LunaEmptyState(
                headline: viewModel.activeSection.emptyHeadline,
                actionTitle: buttonTitle,
                actionSymbol: viewModel.activeSection.emptyActionSymbol,
                focused: $fallbackFocus,
                equals: .empty
            ) {
                onSelectTab(viewModel.activeSection.emptyTargetTab)
            }
        } else {
            LunaEmptyState(headline: viewModel.activeSection.emptyHeadline)
        }
    }
}
