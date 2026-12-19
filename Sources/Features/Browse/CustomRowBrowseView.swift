import SwiftUI

/// Full-grid explorer for custom MediaLogg shelves or "Se alle" row links.
struct CustomRowBrowseView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    nonisolated static let headerToGridSpacing: CGFloat = 26

    let title: String
    let pathOrRowId: String
    var isOngoingList: Bool = false
    var personRoleLabel: String? = nil

    @State private var subpageToken = UUID()
    @State private var sortModalToken = UUID()

    @State private var items: [TvMediaCard] = []
    @State private var rowSourceKind: String?
    @State private var hasMore: Bool = false
    @State private var offset: Int = 0
    @State private var isLoading: Bool = true
    @State private var isLoadingMore: Bool = false
    @State private var errorMessage: String?
    @State private var mutationErrorBanner: String?
    @State private var selectedCard: TvMediaCard?
    @State private var retryNonce: Int = 0
    @State private var suppressNextRefreshReload: Bool = false
    @State private var reloadGeneration: UInt64 = 0
    @State private var loadMoreTask: Task<Void, Never>?
    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var isScrolledDown: Bool = false
    @State private var mountedTracker = MountedEntryCardTracker()
    @State private var focusHandoff = CardFocusHandoffState()
    @State private var cachedDisplayedItems: [TvMediaCard] = []
    @State private var selectedPersonKind: TvSearchKindFilter = .all
    @State private var loadedPersonKind: TvSearchKindFilter = .all
    @State private var selectedPersonSort: PersonFilmographySortOption = .popular
    @State private var showPersonSortSheet: Bool = false
    @State private var sortRestoreFocusNonce: Int = 0
    @State private var lastOpenedCardID: String?
    @State private var lastOpenedSnapshotIDs: [String] = []
    @FocusState private var isRetryButtonFocused: Bool
    @FocusState private var focusedPersonControl: PersonHeaderFocus?
    @Namespace private var customRowGridNamespace
    @Namespace private var personFilterNamespace
    @Namespace private var detailZoomNamespace

    private let columns = LunaTheme.posterGridColumns

    private var isPersonRow: Bool {
        CustomRowContextPolicy.isPersonRow(pathOrRowId)
    }

    private var displayedItems: [TvMediaCard] {
        cachedDisplayedItems
    }

    private func refreshDisplayedItems() {
        let next = isPersonRow ? PersonFilmographySortOption.sort(items, by: selectedPersonSort) : items
        if cachedDisplayedItems != next {
            cachedDisplayedItems = next
        }
    }

    private var pageSize: Int {
        CustomRowContextPolicy.pageSize(for: pathOrRowId)
    }

    private var activeKindQuery: String? {
        isPersonRow ? selectedPersonKind.rawValue : nil
    }

    nonisolated static func resolveInitialFocusTarget(
        currentEntryCardID: String?,
        oldFirstID: String?,
        newFirstID: String?
    ) -> String? {
        guard let newFirstID else { return nil }
        if oldFirstID == nil || currentEntryCardID == nil {
            return newFirstID
        }
        return nil
    }

    var body: some View {
        let client = sessionStore.makeClient()
        let removeTitle = CustomRowContextPolicy.removeActionTitle(
            explicitFlag: isOngoingList,
            rowId: effectiveRowId,
            sourceKind: rowSourceKind
        )

        ZStack(alignment: .topLeading) {
            if isPersonRow {
                VStack(alignment: .leading, spacing: 0) {
                    PersonFilmographyHeaderView(
                        title: title,
                        roleLabel: personRoleLabel ?? "Skuespiller",
                        itemCount: items.count,
                        isLoading: isLoading,
                        hasItems: !items.isEmpty,
                        selectedKind: $selectedPersonKind,
                        selectedSort: selectedPersonSort,
                        focusedControl: $focusedPersonControl,
                        focusNamespace: personFilterNamespace,
                        sortRestoreFocusNonce: sortRestoreFocusNonce,
                        onKindChanged: { _ in
                            focusHandoff.clear()
                            scrollPosition.scrollTo(edge: .top)
                        },
                        onOpenSortSheet: {
                            showPersonSortSheet = true
                        },
                        onMoveDown: {
                            let ordered = displayedItems
                            if let targetID = mountedTracker.resolveEntryID(orderedIDs: ordered.map(\.id)) ?? ordered.first?.id {
                                focusHandoff.handoff(to: targetID)
                            } else if errorMessage != nil && items.isEmpty {
                                isRetryButtonFocused = true
                            }
                        }
                    )

                    ScrollView(.vertical, showsIndicators: false) {
                        gridOrStateContent(client: client, removeTitle: removeTitle)
                            .padding(.top, 8)
                            .padding(.bottom, 108)
                    }
                    .scrollPosition($scrollPosition)
                    .contentMargins(.zero, for: .scrollContent)
                    .scrollClipDisabled()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .overlay(alignment: .bottom) {
                        LunaScrollEdgeVignette(edge: .bottom, height: LunaScrollEdgeVignette.scrollableBottomHeight)
                    }
                }
                .ignoresSafeArea()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: Self.headerToGridSpacing) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(title)
                                .font(LunaTheme.Font.titleSerif)
                                .foregroundStyle(LunaTheme.linenPrimary)

                            if !items.isEmpty {
                                Text(LunaCopy.titlesCount(items.count))
                                    .font(LunaTheme.Font.subtitle.monospacedDigit())
                                    .foregroundStyle(LunaTheme.sandMuted)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, LunaTheme.horizontalGutter)

                        gridOrStateContent(client: client, removeTitle: removeTitle)
                    }
                    .padding(.top, 56)
                    .padding(.bottom, 120)
                }
                .scrollPosition($scrollPosition)
                .contentMargins(.zero, for: .scrollContent)
                .scrollClipDisabled()
                .onScrollGeometryChange(for: Bool.self) { geo in
                    (geo.contentOffset.y + geo.contentInsets.top) > 36
                } action: { _, scrolled in
                    if isScrolledDown != scrolled {
                        isScrolledDown = scrolled
                    }
                }
                .overlay(alignment: .top) {
                    LunaScrollEdgeVignette(edge: .top, height: LunaScrollEdgeVignette.scrolledTopHeight)
                        .opacity(isScrolledDown ? 1 : 0)
                }
                .overlay(alignment: .bottom) {
                    LunaScrollEdgeVignette(edge: .bottom, height: LunaScrollEdgeVignette.scrollableBottomHeight)
                }
                .ignoresSafeArea()
            }
        }
        .focusScope(customRowGridNamespace)
        .lunaBottomToast(message: $mutationErrorBanner, tone: .danger)
        .focusSection()
        .lunaNavigationContainerBackdrop(mode: .ambient(isPaused: sessionStore.activePlaybackTarget != nil))
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(item: $selectedCard) { card in
            MediaDetailView(mediaType: card.mediaType, itemId: card.itemId, initialTitle: card.title)
                .lunaZoomNavigationTransition(sourceID: card.id, in: detailZoomNamespace)
        }
        .fullScreenCover(isPresented: $showPersonSortSheet, onDismiss: {
            sortRestoreFocusNonce &+= 1
        }) {
            LunaSortPickerSheetView(
                subtitle: title,
                options: PersonFilmographySortOption.allCases.map {
                    LunaSortOptionItem(id: $0.id, label: $0.label, subtitle: $0.subtitle)
                },
                selectedID: selectedPersonSort.id,
                maxHeight: 620,
                onSelect: { nextID in
                    showPersonSortSheet = false
                    if let nextSort = PersonFilmographySortOption(rawValue: nextID),
                       selectedPersonSort != nextSort {
                        selectedPersonSort = nextSort
                        scrollPosition.scrollTo(edge: .top)
                    }
                },
                onClose: {
                    showPersonSortSheet = false
                }
            )
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .onChange(of: showPersonSortSheet) { _, isPresented in
            if isPresented {
                subpageVisibility.enterModal(sortModalToken)
            } else {
                subpageVisibility.leaveModal(sortModalToken)
            }
        }
        .onChange(of: selectedCard == nil) { wasVisibleOnTop, isVisibleOnTop in
            if !wasVisibleOnTop && isVisibleOnTop, let returnID = lastOpenedCardID {
                let availableIDs = displayedItems.map(\.id)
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
        .onChange(of: items) { _, _ in
            refreshDisplayedItems()
        }
        .onChange(of: selectedPersonSort) { _, _ in
            refreshDisplayedItems()
        }
        .onAppear {
            subpageVisibility.enterSubpage(subpageToken)
            refreshDisplayedItems()
            if focusHandoff.targetID == nil,
               focusedPersonControl == nil,
               let target = Self.resolveInitialFocusTarget(
                   currentEntryCardID: focusHandoff.targetID,
                   oldFirstID: nil,
                   newFirstID: displayedItems.first?.id
               ) {
                focusHandoff.handoff(to: target)
            } else if errorMessage != nil && items.isEmpty && focusedPersonControl == nil {
                isRetryButtonFocused = true
            }
        }
        .onChange(of: items.first?.id) { oldFirst, newFirst in
            refreshDisplayedItems()
            if focusedPersonControl == nil,
               let target = Self.resolveInitialFocusTarget(
                   currentEntryCardID: focusHandoff.targetID,
                   oldFirstID: oldFirst,
                   newFirstID: newFirst
               ) {
                focusHandoff.handoff(to: target)
            }
        }
        .onChange(of: errorMessage != nil && items.isEmpty) { _, hasError in
            if hasError && focusedPersonControl == nil {
                isRetryButtonFocused = true
            }
        }
        .task(id: "\(pathOrRowId)#\(selectedPersonKind.rawValue)#\(sessionStore.homeRefreshNonce)#\(retryNonce)") {
            if suppressNextRefreshReload {
                suppressNextRefreshReload = false
                return
            }
            loadMoreTask?.cancel()
            loadMoreTask = nil
            isLoadingMore = false
            reloadGeneration &+= 1
            let gen = reloadGeneration
            await loadInitial(generation: gen)
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            showPersonSortSheet = false
            selectedCard = nil
        }
        .onDisappear {
            focusHandoff.clear()
            loadMoreTask?.cancel()
            loadMoreTask = nil
            if !showPersonSortSheet {
                subpageVisibility.leaveModal(sortModalToken)
            }
            if SubpageVisibilityPolicy.shouldLeaveSubpageOnDisappear(
                hasPushedChildDestination: selectedCard != nil,
                hasActivePlayback: sessionStore.activePlaybackTarget != nil,
                isShowingModalSheet: showPersonSortSheet
            ) {
                subpageVisibility.leaveSubpage(subpageToken)
            }
        }
    }

    @ViewBuilder
    private func gridOrStateContent(client: LunaCoreClient?, removeTitle: String?) -> some View {
        let visibleItems = displayedItems
        if isLoading && items.isEmpty {
            LunaLoadingRow(message: "Henter innhold…")
                .padding(.horizontal, LunaTheme.horizontalGutter)
        } else if let errorMessage, items.isEmpty {
            LunaInlineError(message: errorMessage, focused: $isRetryButtonFocused) {
                retryNonce &+= 1
            }
            .padding(.horizontal, LunaTheme.horizontalGutter)
        } else if items.isEmpty {
            if isPersonRow {
                LunaEmptyState(
                    headline: LunaCopy.personFilmographyEmptyHeadline,
                    actionTitle: selectedPersonKind != .all ? LunaCopy.personFilterAllTitle : nil,
                    actionProminence: .subtleChip,
                    onAction: selectedPersonKind != .all ? {
                        selectedPersonKind = .all
                    } : nil
                )
                .padding(.horizontal, LunaTheme.horizontalGutter)
            } else {
                LunaEmptyState(headline: "Ingen titler i denne listen")
                    .padding(.horizontal, LunaTheme.horizontalGutter)
            }
        } else {
            if let errorMessage {
                LunaInlineError(message: errorMessage, focused: $isRetryButtonFocused) {
                    retryNonce &+= 1
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: LunaTokens.Layout.gridRowGap) {
                let prefetchThreshold = max(0, visibleItems.count - 6)
                let defaultFocusID = focusHandoff.targetID ?? visibleItems.first?.id
                ForEach(visibleItems) { card in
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
                            lastOpenedSnapshotIDs = visibleItems.map(\.id)
                            selectedCard = card
                        },
                        onPlayShortcut: {
                            MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                        }
                    )
                    .id(card.id)
                    .lunaTrackMountedCard(id: card.id, in: mountedTracker)
                    .prefersDefaultFocus(defaultFocusID == card.id, in: customRowGridNamespace)
                    .contextMenu {
                        StandardPosterContextMenuItems(
                            card: card,
                            onPlay: {
                                MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                            },
                            onOpenDetails: {
                                lastOpenedCardID = card.id
                                lastOpenedSnapshotIDs = visibleItems.map(\.id)
                                selectedCard = card
                            },
                            onToggleWatched: {
                                Task { await toggleCustomWatched(card) }
                            },
                            onToggleWatchlist: {
                                Task { await toggleCustomWatchlist(card) }
                            },
                            removeActionTitle: removeTitle,
                            onRemoveFromContainer: removeTitle == nil ? nil : {
                                Task { await removeCardFromCurrentList(card) }
                            }
                        )
                    }
                    .onAppear {
                        if let idx = visibleItems.firstIndex(where: { $0.id == card.id }) {
                            ArtworkPipeline.shared.prefetchUpcomingCards(
                                in: visibleItems,
                                afterIndex: idx,
                                scope: "row:\(pathOrRowId)",
                                client: client
                            )
                            if idx >= prefetchThreshold && hasMore && !isLoadingMore {
                                loadMoreTask?.cancel()
                                loadMoreTask = Task { @MainActor in
                                    await loadMore()
                                }
                            }
                        }
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.top, 8)
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .focusSection()

            if isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 24)
            }
        }
    }

    private func loadInitial(generation: UInt64) async {
        guard let client = sessionStore.makeClient() else {
            if generation == reloadGeneration {
                isLoading = false
            }
            return
        }
        if isPersonRow && selectedPersonKind != loadedPersonKind {
            items = []
            loadedPersonKind = selectedPersonKind
        }
        isLoading = true
        errorMessage = nil
        offset = 0
        do {
            let res = try await client.fetchRow(
                pathOrRowId: pathOrRowId,
                offset: 0,
                limit: pageSize,
                kind: activeKindQuery
            )
            guard !Task.isCancelled, generation == reloadGeneration else { return }
            items = res.items
            if let sk = res.sourceKind {
                rowSourceKind = sk
            }
            hasMore = res.hasMore
            offset = res.items.count
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            sessionStore.unpairDevice()
        } catch {
            guard !Task.isCancelled, generation == reloadGeneration else { return }
            errorMessage = LunaCopy.friendlyErrorMessage(error)
        }
        if generation == reloadGeneration {
            isLoading = false
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, hasMore, let client = sessionStore.makeClient() else { return }
        let gen = reloadGeneration
        isLoadingMore = true
        defer {
            if gen == reloadGeneration {
                isLoadingMore = false
            }
        }

        do {
            let res = try await client.fetchRow(
                pathOrRowId: pathOrRowId,
                offset: offset,
                limit: pageSize,
                kind: activeKindQuery
            )
            guard !Task.isCancelled, gen == reloadGeneration else { return }
            let existing = Set(items.map(\.id))
            items.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            hasMore = res.hasMore
            offset += res.items.count
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            sessionStore.unpairDevice()
        } catch {
            guard !Task.isCancelled, gen == reloadGeneration else { return }
            showMutationError(error)
        }
    }

    private func showMutationError(_ error: Error) {
        mutationErrorBanner = "Kunne ikke lagre endringen: \(LunaCopy.friendlyErrorMessage(error))"
    }

    private func toggleCustomWatchlist(_ card: TvMediaCard) async {
        loadMoreTask?.cancel()
        loadMoreTask = nil
        reloadGeneration &+= 1
        let nextVal = !(card.inWatchlist ?? false)
        if let idx = items.firstIndex(where: { $0.id == card.id }) {
            items[idx].inWatchlist = nextVal
        }
        do {
            if try await MediaCardMutator.setWatchlist(for: card, listed: nextVal, sessionStore: sessionStore) {
                suppressNextRefreshReload = true
                sessionStore.notifyContentMutated()
            }
        } catch {
            if let idx = items.firstIndex(where: { $0.id == card.id }) {
                items[idx].inWatchlist = card.inWatchlist
            }
            showMutationError(error)
        }
    }

    private var effectiveRowId: String {
        CustomRowContextPolicy.extractRowId(from: pathOrRowId)
    }

    private var effectiveIsOngoing: Bool {
        CustomRowContextPolicy.isOngoingList(
            explicitFlag: isOngoingList,
            rowId: effectiveRowId,
            sourceKind: rowSourceKind
        )
    }

    private func removeCardFromCurrentList(_ card: TvMediaCard) async {
        loadMoreTask?.cancel()
        loadMoreTask = nil
        reloadGeneration &+= 1
        do {
            let ok: Bool
            if effectiveIsOngoing {
                ok = try await MediaCardMutator.removeFromOngoing(for: card, sessionStore: sessionStore)
            } else {
                ok = try await MediaCardMutator.removeFromList(for: card, rowId: effectiveRowId, sessionStore: sessionStore)
            }
            if ok {
                items.removeAll { $0.id == card.id }
                suppressNextRefreshReload = true
                sessionStore.notifyContentMutated()
            }
        } catch {
            showMutationError(error)
        }
    }

    private func toggleCustomWatched(_ card: TvMediaCard) async {
        loadMoreTask?.cancel()
        loadMoreTask = nil
        reloadGeneration &+= 1
        let nextVal = !card.isCardWatched
        let targetedEpisode = card.targetsSeriesEpisodeForWatchedMutation(watched: nextVal)
        let originalCard = card
        if !targetedEpisode, let idx = items.firstIndex(where: { $0.id == card.id }) {
            items[idx] = card.applyingWatchedMutation(
                TvWatchedMutationResponse(ok: true, watched: nextVal, seriesWatched: card.mediaType == "series" ? nextVal : nil),
                requestedWatched: nextVal,
                targetedEpisode: false
            )
        }
        do {
            if let response = try await MediaCardMutator.toggleWatched(
                for: card,
                watched: nextVal,
                preferSeriesEpisodeTarget: true,
                sessionStore: sessionStore
            ) {
                if let idx = items.firstIndex(where: { $0.id == card.id }) {
                    items[idx] = originalCard.applyingWatchedMutation(
                        response,
                        requestedWatched: nextVal,
                        targetedEpisode: targetedEpisode
                    )
                }
                suppressNextRefreshReload = true
                sessionStore.notifyContentMutated()
            }
        } catch {
            if let idx = items.firstIndex(where: { $0.id == card.id }) {
                items[idx] = originalCard
            }
            showMutationError(error)
        }
    }
}
