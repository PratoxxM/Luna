import SwiftUI

/// Full-grid explorer for custom MediaLogg shelves or "Se alle" row links.
struct CustomRowBrowseView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    let title: String
    let pathOrRowId: String
    var isOngoingList: Bool = false

    @State private var subpageToken = UUID()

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
    @State private var mountedTracker = MountedEntryCardTracker()
    @State private var entryCardID: String?
    @State private var cardFocusNonce: Int = 0
    @State private var selectedPersonKind: TvSearchKindFilter = .all
    @State private var loadedPersonKind: TvSearchKindFilter = .all
    @State private var suppressDownMoveUntil: Date = .distantPast
    @State private var lastOpenedCardID: String?
    @State private var lastOpenedSnapshotIDs: [String] = []
    @FocusState private var isRetryButtonFocused: Bool
    @FocusState private var focusedPersonFilter: TvSearchKindFilter?
    @Namespace private var customRowGridNamespace
    @Namespace private var personFilterNamespace
    @Namespace private var detailZoomNamespace

    private let columns = LunaTheme.posterGridColumns

    private var isPersonRow: Bool {
        CustomRowContextPolicy.isPersonRow(pathOrRowId)
    }

    private var pageSize: Int {
        CustomRowContextPolicy.pageSize(for: pathOrRowId)
    }

    private var activeKindQuery: String? {
        isPersonRow ? selectedPersonKind.rawValue : nil
    }

    private static func personFilterLabel(for kind: TvSearchKindFilter) -> String {
        switch kind {
        case .all: return LunaCopy.personFilterAllTitle
        case .movie: return LunaCopy.personFilterMoviesTitle
        case .series: return LunaCopy.personFilterSeriesTitle
        case .person: return LunaCopy.searchPeopleSectionTitle
        }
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
            walnutTopGlow

            if isPersonRow {
                VStack(alignment: .leading, spacing: 0) {
                    personFixedHeader

                    ScrollView(.vertical, showsIndicators: false) {
                        gridOrStateContent(client: client, removeTitle: removeTitle)
                            .padding(.top, 8)
                            .padding(.bottom, 108)
                    }
                    .scrollPosition($scrollPosition)
                    .contentMargins(.zero, for: .scrollContent)
                    .scrollClipDisabled()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .ignoresSafeArea()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(title)
                            .font(LunaTheme.Font.titleSerif)
                            .foregroundStyle(LunaTheme.linenPrimary)
                            .padding(.horizontal, LunaTheme.horizontalGutter)

                        gridOrStateContent(client: client, removeTitle: removeTitle)
                    }
                    .padding(.top, 52)
                    .padding(.bottom, 120)
                }
                .scrollPosition($scrollPosition)
                .contentMargins(.zero, for: .scrollContent)
                .scrollClipDisabled()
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
        .onChange(of: selectedCard == nil) { wasVisibleOnTop, isVisibleOnTop in
            if !wasVisibleOnTop && isVisibleOnTop, let returnID = lastOpenedCardID {
                let availableIDs = items.map(\.id)
                let snapshot = lastOpenedSnapshotIDs
                lastOpenedCardID = nil
                lastOpenedSnapshotIDs = []
                if let resolvedID = DetailReturnFocusPolicy.resolveReturnCardID(
                    lastOpenedID: returnID,
                    availableIDs: availableIDs,
                    beforeIDs: snapshot,
                    fallbackMountedID: mountedTracker.resolveEntryID(orderedIDs: availableIDs)
                ) {
                    entryCardID = resolvedID
                    cardFocusNonce &+= 1
                }
            }
        }
        .onAppear {
            subpageVisibility.enterSubpage(subpageToken)
            if entryCardID == nil,
               focusedPersonFilter == nil,
               let target = Self.resolveInitialFocusTarget(
                   currentEntryCardID: entryCardID,
                   oldFirstID: nil,
                   newFirstID: items.first?.id
               ) {
                entryCardID = target
                cardFocusNonce &+= 1
            } else if errorMessage != nil && items.isEmpty && focusedPersonFilter == nil {
                isRetryButtonFocused = true
            }
        }
        .onChange(of: items.first?.id) { oldFirst, newFirst in
            if focusedPersonFilter == nil,
               let target = Self.resolveInitialFocusTarget(
                   currentEntryCardID: entryCardID,
                   oldFirstID: oldFirst,
                   newFirstID: newFirst
               ) {
                entryCardID = target
                cardFocusNonce &+= 1
            }
        }
        .onChange(of: errorMessage != nil && items.isEmpty) { _, hasError in
            if hasError && focusedPersonFilter == nil {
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
            selectedCard = nil
        }
        .onDisappear {
            loadMoreTask?.cancel()
            loadMoreTask = nil
            if SubpageVisibilityPolicy.shouldLeaveSubpageOnDisappear(
                hasPushedChildDestination: selectedCard != nil,
                hasActivePlayback: sessionStore.activePlaybackTarget != nil
            ) {
                subpageVisibility.leaveSubpage(subpageToken)
            }
        }
    }

    private var walnutTopGlow: some View {
        LinearGradient(
            stops: [
                .init(color: LunaTheme.walnutGlow.opacity(0.68), location: 0.0),
                .init(color: LunaTheme.walnutGlow.opacity(0.22), location: 0.45),
                .init(color: .clear, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 380)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var personFixedHeader: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(title)
                    .font(LunaTheme.Font.titleSerif)
                    .foregroundStyle(LunaTheme.linenPrimary)
                    .lineLimit(1)

                if !items.isEmpty {
                    LunaCounterCapsule(text: LunaCopy.titlesCount(items.count))
                }

                if isLoading && !items.isEmpty {
                    ProgressView()
                        .scaleEffect(0.8)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 12) {
                ForEach(TvSearchKindFilter.mediaOnlyCases) { kind in
                    let isSelected = selectedPersonKind == kind
                    Button {
                        if selectedPersonKind != kind {
                            entryCardID = nil
                            selectedPersonKind = kind
                            scrollPosition.scrollTo(edge: .top)
                        }
                    } label: {
                        Text(Self.personFilterLabel(for: kind))
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                    }
                    .buttonStyle(LunaFilterPillButtonStyle(isSelected: isSelected))
                    .focusEffectDisabled(true)
                    .focused($focusedPersonFilter, equals: kind)
                    .prefersDefaultFocus(isSelected, in: personFilterNamespace)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .focusScope(personFilterNamespace)
            .focusSection()
            .onChange(of: focusedPersonFilter) { _, newValue in
                if newValue != nil {
                    suppressDownMoveUntil = Date().addingTimeInterval(0.14)
                }
            }
            .onMoveCommand { direction in
                guard direction == .down, Date() >= suppressDownMoveUntil else { return }
                if let targetID = mountedTracker.resolveEntryID(orderedIDs: items.map(\.id)) ?? items.first?.id {
                    entryCardID = targetID
                    cardFocusNonce &+= 1
                } else if errorMessage != nil && items.isEmpty {
                    isRetryButtonFocused = true
                }
            }
        }
        .padding(.top, 52)
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private func gridOrStateContent(client: LunaCoreClient?, removeTitle: String?) -> some View {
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
            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                let prefetchThreshold = max(0, items.count - 6)
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, card in
                    PosterCardView(
                        card: card,
                        client: client,
                        width: LunaTokens.Layout.gridPosterW,
                        showStorageBadge: true,
                        showRestingTitle: true,
                        focusRequestNonce: card.id == entryCardID ? cardFocusNonce : 0,
                        zoomTransitionID: card.id,
                        zoomTransitionNamespace: detailZoomNamespace,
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
                    .prefersDefaultFocus((entryCardID ?? items.first?.id) == card.id, in: customRowGridNamespace)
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
                        ArtworkPipeline.shared.prefetchUpcomingCards(
                            in: items,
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
