import SwiftUI

@MainActor
private final class FilterBarFocusBox {
    var isFocused: Bool = false
}

struct CatalogBrowseView: View {
    private enum CatalogFallbackFocus: Hashable {
        case retry
        case emptyReset
    }

    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaScrollToTopNonce) private var scrollToTopNonce
    @Environment(\.lunaContentEntryFocusNonce) private var contentEntryFocusNonce
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    let isActiveTab: Bool
    let isRootTab: Bool

    @State private var viewModel: CatalogBrowseViewModel
    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var subpageToken = UUID()
    @State private var selectedCard: TvMediaCard?
    @State private var mountedTracker = MountedEntryCardTracker()
    @State private var focusHandoff = CardFocusHandoffState()
    @State private var filterBarFocusBox = FilterBarFocusBox()
    @State private var isFilterBarFocused: Bool = false
    @State private var didInitialSubpageFocus: Bool = false
    @State private var filterRestoreFocusNonce: Int = 0
    @State private var lastOpenedCardID: String?
    @State private var lastOpenedSnapshotIDs: [String] = []
    @FocusState private var fallbackFocus: CatalogFallbackFocus?
    @Namespace private var catalogGridNamespace
    @Namespace private var detailZoomNamespace

    private let columns = LunaTheme.posterGridColumns

    init(
        viewModel: CatalogBrowseViewModel? = nil,
        mediaType: String,
        initialGenre: TvGenreChip?,
        isActiveTab: Bool = true,
        isRootTab: Bool = false
    ) {
        self.isActiveTab = isActiveTab
        self.isRootTab = isRootTab
        _viewModel = State(
            initialValue: viewModel ?? CatalogBrowseViewModel(
                mediaType: mediaType,
                initialGenre: initialGenre,
                isRootTab: isRootTab
            )
        )
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        let client = sessionStore.makeClient()
        let items = viewModel.items

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: LunaTokens.Layout.blockGap) {
                if !isRootTab {
                    Text(viewModel.headerTitle)
                        .font(LunaTheme.Font.titleSerif)
                        .foregroundStyle(LunaTheme.linen)
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                }

                CatalogFilterBarView(
                    categoryTitle: viewModel.headerTitle,
                    realGenres: viewModel.realGenres,
                    selectedSort: $viewModel.selectedSort,
                    localOnly: $viewModel.localOnly,
                    unwatchedOnly: $viewModel.unwatchedOnly,
                    norskOnly: $viewModel.norskOnly,
                    selectedGenreSlug: $viewModel.selectedGenreSlug,
                    selectedGenreLabel: $viewModel.selectedGenreLabel,
                    genreCounts: viewModel.genreCounts,
                    allGenresTitleCount: viewModel.allGenresTitleCount,
                    resultCountText: (viewModel.isLoading && items.isEmpty)
                        ? nil
                        : CatalogFilterBarView.formattedResultCount(count: items.count, hasMore: viewModel.hasMore),
                    entryFocusNonce: contentEntryFocusNonce,
                    isEntryActive: isRootTab && isActiveTab,
                    onScrollToTop: {
                        scrollPosition.scrollTo(edge: .top)
                    },
                    onMoveDown: {
                        if !items.isEmpty {
                            if !mountedTracker.hasAnyMounted, let firstID = items.first?.id {
                                scrollPosition.scrollTo(id: firstID, anchor: .top)
                            }
                            if let resolvedID = mountedTracker.resolveEntryID(orderedIDs: items.map(\.id)) {
                                focusHandoff.handoff(to: resolvedID)
                            }
                        } else if viewModel.errorMessage != nil {
                            fallbackFocus = .retry
                        } else {
                            fallbackFocus = .emptyReset
                        }
                    },
                    onFocusPresenceChanged: { isFocused in
                        filterBarFocusBox.isFocused = isFocused
                        if isFilterBarFocused != isFocused {
                            isFilterBarFocused = isFocused
                        }
                        if isFocused {
                            focusHandoff.clear()
                        }
                    },
                    onLoadGenreCounts: {
                        await viewModel.loadGenreCountsIfNeeded(session: sessionStore)
                    },
                    onResetFilters: {
                        viewModel.resetFilters()
                    },
                    filterRestoreFocusNonce: filterRestoreFocusNonce,
                    isFilterRestoreActive: isActiveTab || !isRootTab
                )
            }
            .padding(.top, isRootTab ? LunaTopBarView.contentTopPadding : LunaTokens.Layout.subpageTop)
            .padding(.bottom, 10)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: LunaTokens.Layout.blockGap) {
                    if viewModel.isLoading && items.isEmpty {
                        LunaLoadingRow(message: "Henter utvalg…")
                            .padding(.horizontal, LunaTheme.horizontalGutter)
                    } else if let errorMessage = viewModel.errorMessage, items.isEmpty {
                        LunaInlineError(
                            message: errorMessage,
                            focused: $fallbackFocus,
                            equals: .retry
                        ) {
                            viewModel.scheduleReloadFirstPage(forceNetwork: true, session: sessionStore)
                        }
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                    } else if items.isEmpty {
                        let hasFilters = viewModel.hasActiveFilters
                        LunaEmptyState(
                            headline: hasFilters ? "Ingen treff med disse filtrene" : "Fant ingen titler i katalogen",
                            actionTitle: hasFilters ? "Nullstill filtre" : "Oppdater",
                            actionSymbol: hasFilters ? "xmark" : "arrow.clockwise",
                            actionProminence: .subtleChip,
                            focused: $fallbackFocus,
                            equals: .emptyReset,
                            onAction: {
                                if hasFilters {
                                    fallbackFocus = nil
                                    filterRestoreFocusNonce &+= 1
                                    viewModel.resetFilters()
                                } else {
                                    viewModel.scheduleReloadFirstPage(forceNetwork: true, session: sessionStore)
                                }
                            }
                        )
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: LunaTokens.Layout.gridRowGap) {
                            let prefetchThreshold = max(0, items.count - 6)
                            let firstItemID = items.first?.id
                            ForEach(items) { card in
                                PosterCardView(
                                    card: card,
                                    client: client,
                                    width: LunaTokens.Layout.gridPosterW,
                                    showRestingTitle: true,
                                    focusRequestNonce: focusHandoff.nonce(for: card.id),
                                    zoomTransitionID: card.id,
                                    zoomTransitionNamespace: detailZoomNamespace,
                                    onFocusChanged: { focused in
                                        if focused, let target = focusHandoff.targetID, target != card.id {
                                            focusHandoff.clear()
                                        }
                                    },
                                    onSelect: {
                                        lastOpenedCardID = card.id
                                        lastOpenedSnapshotIDs = items.map(\.id)
                                        selectedCard = card
                                    },
                                    onPlayShortcut: {
                                        MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                                    }
                                )
                                .id(card.id)
                                .lunaTrackMountedCard(id: card.id, in: mountedTracker)
                                .prefersDefaultFocus(!isRootTab && card.id == firstItemID, in: catalogGridNamespace)
                                .contextMenu {
                                    StandardPosterContextMenuItems(
                                        card: card,
                                        onPlay: {
                                            MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                                        },
                                        onOpenDetails: {
                                            lastOpenedCardID = card.id
                                            lastOpenedSnapshotIDs = items.map(\.id)
                                            selectedCard = card
                                        },
                                        onToggleWatched: {
                                            Task { await viewModel.toggleWatched(card, session: sessionStore) }
                                        },
                                        onToggleWatchlist: {
                                            Task { await viewModel.toggleWatchlist(card, session: sessionStore) }
                                        }
                                    )
                                }
                                .onAppear {
                                    if let idx = items.firstIndex(where: { $0.id == card.id }) {
                                        ArtworkPipeline.shared.prefetchUpcomingCards(
                                            in: items,
                                            afterIndex: idx,
                                            scope: "catalog:\(viewModel.mediaType)",
                                            client: client
                                        )
                                        if idx >= prefetchThreshold && viewModel.hasMore && !viewModel.isLoadingMore {
                                            viewModel.scheduleLoadNextPage(session: sessionStore)
                                        }
                                    }
                                }
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.top, 8)
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                        .padding(.bottom, 32)
                        .focusScope(catalogGridNamespace)
                        .focusSection()

                        if viewModel.isLoadingMore {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .padding(.bottom, 48)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
            .onExitCommand(perform: (isRootTab && !isFilterBarFocused) ? {
                focusHandoff.clear()
                fallbackFocus = nil
                filterRestoreFocusNonce &+= 1
            } : nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .task(id: viewModel.items.count) {
            guard isActiveTab,
                  PreviewLaunchConfiguration.current?.screen == .catalog,
                  PreviewLaunchConfiguration.current?.focusDirection == .down,
                  !viewModel.items.isEmpty else { return }
            // One row at a time: the grid is lazy, so a card further down is not mounted yet.
            for index in [6, 12] where index < viewModel.items.count {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                focusHandoff.handoff(to: viewModel.items[index].id)
            }
        }
        .onChange(of: scrollToTopNonce) { _, _ in
            guard isRootTab, isActiveTab else { return }
            withAnimation(LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .lunaBottomToast(message: $viewModel.mutationErrorBanner, tone: .danger)
        .focusSection()
        .lunaNavigationContainerBackdrop(
            isEnabled: !isRootTab,
            mode: .ambient(isPaused: !isRootTab && sessionStore.activePlaybackTarget != nil)
        )
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(item: $selectedCard) { card in
            MediaDetailView(mediaType: card.mediaType, itemId: card.itemId, initialTitle: card.title)
                .lunaZoomNavigationTransition(sourceID: card.id, in: detailZoomNamespace)
        }
        .onAppear {
            if !isRootTab {
                subpageVisibility.enterSubpage(subpageToken)
                if !didInitialSubpageFocus, !filterBarFocusBox.isFocused, let firstID = items.first?.id {
                    didInitialSubpageFocus = true
                    focusHandoff.handoff(to: firstID)
                }
            }
        }
        .onChange(of: viewModel.items.first?.id) { oldFirst, newFirst in
            if !isRootTab, !didInitialSubpageFocus, !filterBarFocusBox.isFocused, oldFirst == nil, let newFirst {
                didInitialSubpageFocus = true
                focusHandoff.handoff(to: newFirst)
            }
        }
        .onChange(of: viewModel.selectedSort) { _, _ in
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.localOnly) { _, _ in
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.unwatchedOnly) { _, _ in
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.norskOnly) { _, _ in
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
        }
        .onChange(of: viewModel.selectedGenreSlug) { _, _ in
            focusHandoff.clear()
            scrollPosition.scrollTo(edge: .top)
        }
        .task(id: "\(viewModel.reloadTriggerKey(for: sessionStore))#active:\(isActiveTab || !isRootTab)") {
            await viewModel.handleActivation(session: sessionStore, isActive: isActiveTab || !isRootTab)
        }
        .onChange(of: sessionStore.catalogRefreshNonce) { _, newNonce in
            viewModel.handleHomeRefreshNonceChange(
                newNonce,
                isActiveTab: isActiveTab && selectedCard == nil,
                session: sessionStore
            )
        }
        .onChange(of: selectedCard == nil) { wasVisibleOnTop, isVisibleOnTop in
            if !wasVisibleOnTop && isVisibleOnTop {
                viewModel.handleHomeRefreshNonceChange(
                    sessionStore.catalogRefreshNonce,
                    isActiveTab: isActiveTab,
                    session: sessionStore
                )
                if let returnID = lastOpenedCardID {
                    let availableIDs = viewModel.items.map(\.id)
                    let snapshot = lastOpenedSnapshotIDs
                    lastOpenedCardID = nil
                    lastOpenedSnapshotIDs = []
                    if let resolvedID = DetailReturnFocusPolicy.resolveReturnCardID(
                        lastOpenedID: returnID,
                        availableIDs: availableIDs,
                        beforeIDs: snapshot,
                        fallbackMountedID: mountedTracker.resolveEntryID(orderedIDs: availableIDs)
                    ) {
                        focusHandoff.handoff(to: resolvedID, clearAfterNs: 520_000_000)
                    }
                }
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            selectedCard = nil
        }
        .onDisappear {
            ArtworkPipeline.shared.cancelPrefetch(scope: "catalog:\(viewModel.mediaType)")
            focusHandoff.clear()
            viewModel.cancelAllTasks()
            if SubpageVisibilityPolicy.shouldLeaveSubpageOnDisappear(
                isRootTab: isRootTab,
                hasPushedChildDestination: selectedCard != nil,
                hasActivePlayback: sessionStore.activePlaybackTarget != nil
            ) {
                subpageVisibility.leaveSubpage(subpageToken)
            }
        }
    }
}
