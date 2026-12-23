import SwiftUI

private struct HomeDetailSelection: Identifiable, Hashable {
    let card: TvMediaCard
    let transitionSourceID: String

    var id: String { transitionSourceID }
}

struct HomeView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaScrollToTopNonce) private var scrollToTopNonce
    @Environment(\.lunaContentEntryFocusNonce) private var contentEntryFocusNonce
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    nonisolated static let contentTopPadding: CGFloat = 140
    nonisolated static let rowStackSpacing: CGFloat = 20

    let isActiveTab: Bool
    var previewFocusPosterRow: Bool = false
    var allowInitialColdFocus: Bool = false

    @State private var viewModel: HomeViewModel
    @State private var scrollPosition = ScrollPosition(idType: String.self)

    @State private var selectedDetail: HomeDetailSelection?
    @State private var selectedSeeAllRow: TvShelfRow?
    @State private var sourcePickerContext: SourcePickerContext?
    @State private var modalToken = UUID()

    @State private var mountedTracker = MountedEntryCardTracker()
    @State private var focusHandoff = CardFocusHandoffState()
    @State private var ambientGlowBox = FocusedArtworkGlowBox()
    @State private var lastOpenedDetailKey: String?
    @State private var lastOpenedRowKeys: [String] = []
    @State private var didPerformInitialColdFocus: Bool = false
    @State private var lastSeeAllKey: String?
    @FocusState private var isRetryButtonFocused: Bool
    @Namespace private var homeFocusNamespace
    @Namespace private var detailZoomNamespace

    nonisolated static func effectiveDisplayRows(
        rows: [TvShelfRow],
        tonight: TvTonightPayload?
    ) -> [TvShelfRow] {
        let hasContinue = rows.contains {
            $0.rowId == "medialogg-continue"
                || $0.sourceKind == "system_continue"
                || $0.rowStyle == "continue_backdrop"
        }
        guard !hasContinue, let tonightItem = tonight?.item else {
            return rows
        }
        let spotlight = TvShelfRow(
            rowId: "tonight-spotlight",
            title: "I kveld",
            rowStyle: "continue_backdrop",
            sourceKind: "system_continue",
            listMode: "smart",
            hasMore: false,
            nextPath: nil,
            items: [tonightItem]
        )
        return [spotlight] + rows
    }

    init(
        viewModel: HomeViewModel? = nil,
        isActiveTab: Bool = true,
        previewFocusPosterRow: Bool = false,
        allowInitialColdFocus: Bool = false
    ) {
        self.isActiveTab = isActiveTab
        self.previewFocusPosterRow = previewFocusPosterRow
        self.allowInitialColdFocus = allowInitialColdFocus
        _viewModel = State(initialValue: viewModel ?? HomeViewModel())
    }

    private func resolveDefaultRow(in rows: [TvShelfRow]) -> TvShelfRow? {
        if previewFocusPosterRow,
           let posterRow = rows.first(where: { $0.rowStyle == "poster" && !$0.items.isEmpty }) {
            return posterRow
        }
        return rows.first(where: { !$0.items.isEmpty })
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        let client = sessionStore.makeClient()
        let rows = Self.effectiveDisplayRows(
            rows: viewModel.visibleRows,
            tonight: viewModel.homePayload?.tonight
        )
        let tonightReason = viewModel.tonightReasonLabel
        let defaultRow = resolveDefaultRow(in: rows)
        let focusRowId = defaultRow?.rowId
        let focusTargetKey = defaultRow.flatMap { row in
            row.items.first.map { "\(row.rowId)#\($0.itemId)" }
        }
        let isPreviewMode = PreviewLaunchConfiguration.current != nil

        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: Self.rowStackSpacing) {
                if rows.isEmpty && viewModel.isInitialColdFetch {
                    LunaLoadingRow(message: "Henter innhold…")
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                }

                if let errorMessage = viewModel.errorMessage, rows.isEmpty {
                    LunaInlineError(message: errorMessage, focused: $isRetryButtonFocused) {
                        viewModel.scheduleRevalidateHome(forceUnconditional: true, session: sessionStore)
                    }
                    .padding(.horizontal, LunaTheme.horizontalGutter)
                } else if viewModel.homePayload != nil && rows.isEmpty && !viewModel.isInitialColdFetch {
                    LunaEmptyState(
                        headline: "Ingen hyller å vise ennå",
                        actionTitle: "Oppdater",
                        actionSymbol: "arrow.clockwise",
                        focused: $isRetryButtonFocused
                    ) {
                        viewModel.scheduleRevalidateHome(forceUnconditional: true, session: sessionStore)
                    }
                    .padding(.horizontal, LunaTheme.horizontalGutter)
                }

                ForEach(rows) { row in
                    let isContinueRow = row.rowId == "medialogg-continue"
                        || row.rowStyle == "continue_backdrop"
                        || row.sourceKind == "system_continue"
                    ShelfRowView(
                        row: row,
                        tonightReasonLabel: isContinueRow ? tonightReason : nil,
                        isDefaultFocusRow: row.rowId == focusRowId,
                        mountedTracker: mountedTracker,
                        entryCardKey: focusHandoff.targetID,
                        entryFocusNonce: focusHandoff.focusNonce,
                        focusNamespace: homeFocusNamespace,
                        client: client,
                        onFocusArtworkURL: { url in
                            ambientGlowBox.artworkURL = url
                        },
                        zoomTransitionNamespace: detailZoomNamespace,
                        onCardFocusedKey: { key in
                            if let target = focusHandoff.targetID, target != key {
                                focusHandoff.clear()
                            }
                        },
                        onSelectCard: { card in
                            didPerformInitialColdFocus = true
                            let sourceID = DetailReturnFocusPolicy.homeCardTransitionID(
                                rowId: row.rowId,
                                itemId: card.itemId
                            )
                            lastOpenedDetailKey = sourceID
                            lastOpenedRowKeys = row.items.map {
                                DetailReturnFocusPolicy.homeCardTransitionID(rowId: row.rowId, itemId: $0.itemId)
                            }
                            selectedDetail = HomeDetailSelection(
                                card: card,
                                transitionSourceID: sourceID
                            )
                        },
                        onPlayContinueCard: { card in
                            MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                        },
                        onPickSourceForCard: { card in
                            openSourcePicker(for: card)
                        },
                        onToggleWatchlist: { card in
                            performKeepingFocus(card: card, row: row) {
                                await viewModel.toggleWatchlist(for: card, session: sessionStore)
                            }
                        },
                        onMarkWatched: { card in
                            performKeepingFocus(card: card, row: row) {
                                await viewModel.markWatched(for: card, session: sessionStore)
                            }
                        },
                        onRemoveFromOngoing: { card in
                            performKeepingFocus(card: card, row: row) {
                                await viewModel.removeFromOngoing(for: card, session: sessionStore)
                            }
                        },
                        onRemoveFromList: { card, sourceRow in
                            performKeepingFocus(card: card, row: sourceRow) {
                                await viewModel.removeFromList(card, row: sourceRow, session: sessionStore)
                            }
                        },
                        onSeeAllRow: { row in
                            lastSeeAllKey = "\(row.rowId)#see-all"
                            selectedSeeAllRow = row
                        }
                    )
                    .id(row.rowId)
                }
            }
            .scrollTargetLayout()
            .padding(.top, Self.contentTopPadding)
            .padding(.bottom, 96)
        }
        .scrollPosition($scrollPosition)
        .contentMargins(.zero, for: .scrollContent)
        .scrollClipDisabled()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            LunaFocusAmbientGlowView(
                glowBox: ambientGlowBox,
                isPaused: sessionStore.activePlaybackTarget != nil,
                client: client
            )
        }
        .ignoresSafeArea()
        .lunaRootScrollTopBarTracking(tab: .home)
        .onAppear {
            if !didPerformInitialColdFocus && lastOpenedDetailKey == nil && (allowInitialColdFocus || previewFocusPosterRow),
               let focusTargetKey {
                didPerformInitialColdFocus = true
                focusHandoff.handoff(to: focusTargetKey, clearAfterNs: 180_000_000)
            }
        }
        .task(id: previewFocusPosterRow ? focusRowId : nil) {
            guard previewFocusPosterRow, let focusRowId else { return }
            for delayNs: UInt64 in [220_000_000, 480_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                scrollPosition.scrollTo(id: focusRowId, anchor: .center)
                if let focusTargetKey {
                    focusHandoff.handoff(to: focusTargetKey, clearAfterNs: 180_000_000)
                }
            }
        }
        .onChange(of: focusTargetKey) { _, nextKey in
            if previewFocusPosterRow, let nextKey, let focusRowId {
                scrollPosition.scrollTo(id: focusRowId, anchor: .center)
                focusHandoff.handoff(to: nextKey, clearAfterNs: 180_000_000)
            }
        }
        .onChange(of: scrollToTopNonce) { _, _ in
            guard isActiveTab else { return }
            withAnimation(LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .onChange(of: contentEntryFocusNonce) { _, _ in
            guard isActiveTab else { return }
            focusLeftmostHomeTarget(rows: rows)
        }
        .lunaBottomToast(message: $viewModel.mutationErrorMessage, tone: .danger)
        .focusSection()
        .focusScope(homeFocusNamespace)
        .navigationDestination(item: $selectedDetail) { selection in
            MediaDetailView(
                mediaType: selection.card.mediaType,
                itemId: selection.card.itemId,
                initialTitle: selection.card.title
            )
            .lunaZoomNavigationTransition(
                sourceID: selection.transitionSourceID,
                in: detailZoomNamespace
            )
        }
        .navigationDestination(item: $selectedSeeAllRow) { row in
            let isOngoing = CustomRowContextPolicy.isOngoingList(
                explicitFlag: false,
                rowId: row.rowId,
                sourceKind: row.sourceKind
            )
            if row.nextPath?.contains("/rows/") == true {
                CustomRowBrowseView(title: row.title, pathOrRowId: row.nextPath ?? row.rowId, isOngoingList: isOngoing)
            } else if row.rowId == "popular-movies"
                || row.sourceKind == "system_popular_movies"
                || row.nextPath?.contains("/catalog/movies") == true {
                CatalogBrowseView(mediaType: "movie", initialGenre: nil, isRootTab: false)
            } else if row.rowId == "popular-series"
                || row.sourceKind == "system_popular_series"
                || row.nextPath?.contains("/catalog/series") == true {
                CatalogBrowseView(mediaType: "series", initialGenre: nil, isRootTab: false)
            } else {
                CustomRowBrowseView(title: row.title, pathOrRowId: row.nextPath ?? row.rowId, isOngoingList: isOngoing)
            }
        }
        .fullScreenCover(item: $sourcePickerContext) { ctx in
            SourcePickerSheetView(
                context: ctx,
                onSelectCandidate: { picked, reusedPrepareToken in
                    let launchRequest = SourcePickerTokenPolicy.makeLaunchRequest(
                        picked: picked,
                        reusedPrepareToken: reusedPrepareToken,
                        context: ctx
                    )
                    sourcePickerContext = nil
                    sessionStore.activePlaybackTarget = launchRequest
                },
                onCancel: {
                    sourcePickerContext = nil
                }
            )
            .environment(sessionStore)
            .environment(sessionStore.comfort)
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .task(id: "\(viewModel.scopeKey(for: sessionStore))#active:\(isActiveTab)") {
            await viewModel.handleActivation(session: sessionStore, isActiveTab: isActiveTab)
        }
        .task(id: "\(viewModel.validatedScopeKey ?? "")#warm:\(!rows.isEmpty && !viewModel.isInitialColdFetch)") {
            await viewModel.warmCatalogMetadataAfterHomePaintIfEligible(
                session: sessionStore,
                isPreviewMode: isPreviewMode
            )
        }
        .onChange(of: sourcePickerContext != nil) { _, isShowingModal in
            if isShowingModal {
                subpageVisibility.enterModal(modalToken)
            } else {
                subpageVisibility.leaveModal(modalToken)
            }
        }
        .onChange(of: sessionStore.homeRefreshNonce) { _, newNonce in
            let isVisibleOnTop = isActiveTab && selectedDetail == nil && selectedSeeAllRow == nil
            viewModel.handleHomeRefreshNonceChange(newNonce, isActiveTab: isVisibleOnTop, session: sessionStore)
        }
        .onChange(of: selectedDetail == nil) { wasReturned, isReturned in
            if !wasReturned && isReturned, let returnKey = lastOpenedDetailKey {
                let allKeys = rows.flatMap { shelfRow in
                    shelfRow.items.map {
                        DetailReturnFocusPolicy.homeCardTransitionID(rowId: shelfRow.rowId, itemId: $0.itemId)
                    }
                }
                let snapshot = lastOpenedRowKeys
                lastOpenedDetailKey = nil
                lastOpenedRowKeys = []
                if let resolvedKey = DetailReturnFocusPolicy.resolveReturnCardID(
                    lastOpenedID: returnKey,
                    availableIDs: allKeys,
                    beforeIDs: snapshot
                ) {
                    focusHandoff.handoff(to: resolvedKey, clearAfterNs: 520_000_000)
                }
            }
        }
        .onChange(of: selectedSeeAllRow == nil) { wasReturned, isReturned in
            if !wasReturned && isReturned, let key = lastSeeAllKey {
                lastSeeAllKey = nil
                focusHandoff.handoff(to: key, clearAfterNs: 520_000_000)
            }
        }
        .onChange(of: selectedDetail == nil && selectedSeeAllRow == nil) { wasVisibleOnTop, isVisibleOnTop in
            if !wasVisibleOnTop && isVisibleOnTop {
                viewModel.handleHomeRefreshNonceChange(
                    sessionStore.homeRefreshNonce,
                    isActiveTab: isActiveTab,
                    session: sessionStore
                )
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            sourcePickerContext = nil
            selectedDetail = nil
            selectedSeeAllRow = nil
        }
        .onChange(of: scenePhase) { _, phase in
            viewModel.handleForegroundTransition(
                isSceneActive: phase == .active,
                isActiveTab: isActiveTab,
                session: sessionStore
            )
        }
        .onDisappear {
            focusHandoff.clear()
            viewModel.cancelAllTasks()
            if sourcePickerContext == nil {
                subpageVisibility.leaveModal(modalToken)
            }
        }
    }

    /// When an action removes the focused card from its row, move to its neighbour instead of
    /// leaving the focus engine to guess.
    private func performKeepingFocus(
        card: TvMediaCard,
        row: TvShelfRow,
        action: @escaping @MainActor () async -> Void
    ) {
        let removedKey = DetailReturnFocusPolicy.homeCardTransitionID(rowId: row.rowId, itemId: card.itemId)
        let beforeKeys = row.items.map {
            DetailReturnFocusPolicy.homeCardTransitionID(rowId: row.rowId, itemId: $0.itemId)
        }
        Task { @MainActor in
            await action()
            let rows = Self.effectiveDisplayRows(
                rows: viewModel.visibleRows,
                tonight: viewModel.homePayload?.tonight
            )
            let sameRow = rows.first { $0.rowId == row.rowId }
            let afterKeys = (sameRow?.items ?? []).map {
                DetailReturnFocusPolicy.homeCardTransitionID(rowId: row.rowId, itemId: $0.itemId)
            }
            guard !afterKeys.contains(removedKey) else { return }
            let fallback = rows.first { !$0.items.isEmpty }.flatMap { first in
                first.items.first.map {
                    DetailReturnFocusPolicy.homeCardTransitionID(rowId: first.rowId, itemId: $0.itemId)
                }
            }
            if let next = DetailReturnFocusPolicy.resolveReturnCardID(
                lastOpenedID: removedKey,
                availableIDs: afterKeys,
                beforeIDs: beforeKeys
            ) ?? fallback {
                focusHandoff.handoff(to: next, clearAfterNs: 520_000_000)
            }
        }
    }

    private func focusLeftmostHomeTarget(rows: [TvShelfRow]) {
        if let firstRow = rows.first(where: { !$0.items.isEmpty }) {
            let orderedKeys = firstRow.items.map { "\(firstRow.rowId)#\($0.itemId)" }
            scrollPosition.scrollTo(edge: .top)
            if let resolvedKey = mountedTracker.resolveEntryID(orderedIDs: orderedKeys) {
                focusHandoff.handoff(to: resolvedKey, clearAfterNs: 180_000_000)
            }
        } else if rows.isEmpty && (viewModel.errorMessage != nil || (viewModel.homePayload != nil && !viewModel.isInitialColdFetch)) {
            isRetryButtonFocused = true
        }
    }

    private func openSourcePicker(for card: TvMediaCard) {
        let resolved = MediaCardMutator.resolvePlayTarget(for: card)
        sourcePickerContext = SourcePickerContext(
            itemId: resolved.itemId,
            title: resolved.title,
            seriesTitle: resolved.seriesTitle,
            season: resolved.season,
            episode: resolved.episode,
            startPositionSeconds: resolved.startPos,
            backdropUrl: card.preferredLandscapePath,
            logoUrl: card.logoUrl
        )
    }
}
