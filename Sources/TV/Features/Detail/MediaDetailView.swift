import SwiftUI
import LunaEngine

private struct LunaDetailStreamPrewarmer: DetailStreamPrewarming {
    func registerStreamSecret(_ secret: String) {
        _ = LunaEngineSecurity.registerSecret(secret)
    }

    func unregisterStreamSecret(_ secret: String) {
        LunaEngineSecurity.unregisterSecret(secret)
    }

    func prewarmIfNeeded(url: URL, httpHeaders: [String: String], byteBudget: Int) async {
        if !LunaPrewarmService.isPrewarmed(url: url) {
            _ = await LunaPrewarmService.prewarm(
                url: url,
                httpHeaders: httpHeaders,
                byteBudget: byteBudget
            )
        }
    }

    func discardPrewarmedSources() {
        LunaPrewarmService.discardPrewarmedSources()
    }
}

extension AppSessionStore: MediaDetailSessionContext {
    var keepDisplayModeInMenuAfterPlayback: Bool {
        comfort.keepDisplayModeInMenuAfterPlayback
    }

    var detailStreamPrewarmer: any DetailStreamPrewarming {
        LunaDetailStreamPrewarmer()
    }

    func handleDetailDisappear(isLaunchingPlayback: Bool, isShowingSourcePicker: Bool) {
        PlayerAudioSessionCoordinator.shared.handleDetailDisappear(
            isLaunchingPlayback: isLaunchingPlayback,
            isShowingSourcePicker: isShowingSourcePicker,
            keepDisplayModeInMenu: keepDisplayModeInMenuAfterPlayback
        )
    }
}

enum PreviewDetailAutoOpenSheet: Equatable, Sendable {
    case sourcePicker
    case seasons
    case more
    case overview
    case delete
}

@MainActor
private final class DetailEpisodeFocusBox {
    var lastFocusedEpisodeID: String?
}

struct MediaDetailView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce
    @Environment(\.dismiss) private var dismiss

    let mediaType: String
    let itemId: String
    let initialTitle: String
    var previewAutoOpenSheet: PreviewDetailAutoOpenSheet? = nil

    @State private var viewModel: MediaDetailViewModel
    @State private var subpageToken = UUID()
    @State private var modalToken = UUID()
    @State private var pendingMoreAction: PendingMoreSheetAction?
    @State private var episodeFocusBox = DetailEpisodeFocusBox()
    @State private var preserveEpisodeFocusAfterAction: Bool = false
    @State private var restoreFocusEpisodeID: String?
    @State private var restoreFocusNonce: Int = 0
    @State private var didAutoOpenPreviewSheet: Bool = false
    @State private var selectedCastMember: TvCastMember?
    @State private var detailScrollPosition = ScrollPosition(idType: String.self)
    @State private var castFocusNonce: Int = 0
    @State private var heroPlayFocusNonce: Int = 0
    @State private var referenceDate: Date = PreviewLaunchConfiguration.current != nil
        ? PreviewMockFixtures.deterministicReferenceClockDate
        : Date()

    private enum PendingMoreSheetAction {
        case restartFromBeginning
        case readOverview
        case jumpToCast
        case toggleWatched
        case toggleSeasonWatched(Int)
        case stageOnNvme
        case deleteSeason(Int)
        case deleteTitle
    }

    @Namespace private var detailFocusNamespace

    private let detailGutter: CGFloat = LunaTheme.horizontalGutter

    init(
        mediaType: String,
        itemId: String,
        initialTitle: String,
        previewAutoOpenSheet: PreviewDetailAutoOpenSheet? = nil
    ) {
        self.mediaType = mediaType
        self.itemId = itemId
        self.initialTitle = initialTitle
        self.previewAutoOpenSheet = previewAutoOpenSheet
        _viewModel = State(
            initialValue: MediaDetailViewModel(
                mediaType: mediaType,
                itemId: itemId,
                initialTitle: initialTitle
            )
        )
    }

    private var scopeKey: String {
        "\(mediaType)#\(itemId)#\(sessionStore.roomName)#\(sessionStore.hardwareProfile)"
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        ZStack(alignment: .topLeading) {
            LunaTheme.espressoBase.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if let detail = viewModel.detail {
                        let isPreview = PreviewLaunchConfiguration.current != nil
                        let progressFraction = viewModel.primaryPlayProgressFraction(detail)
                        DetailHeroHeaderView(
                            item: detail,
                            client: viewModel.client,
                            primaryPlayTitle: viewModel.primaryPlayLabel(detail),
                            episodes: viewModel.episodes,
                            primaryPlayProgressFraction: progressFraction,
                            availableSourceCount: viewModel.availableSourceCount,
                            referenceDate: referenceDate,
                            referenceTimeZone: isPreview ? TimeZone(secondsFromGMT: 0) : .current,
                            horizontalGutter: detailGutter,
                            focusNamespace: detailFocusNamespace,
                            prefersDefaultPlayFocus: !preserveEpisodeFocusAfterAction && !viewModel.isShowingModal && previewAutoOpenSheet == nil,
                            focusPlayNonce: heroPlayFocusNonce,
                            onHeroInteracted: {
                                if preserveEpisodeFocusAfterAction {
                                    preserveEpisodeFocusAfterAction = false
                                }
                            },
                            onPlay: {
                                viewModel.launchPrimaryPlayback()
                            },
                            onRestartFromBeginning: progressFraction != nil ? {
                                viewModel.launchPrimaryPlaybackFromBeginning()
                            } : nil,
                            onToggleWatchlist: {
                                Task { await viewModel.toggleWatchlist() }
                            },
                            onToggleWatched: {
                                Task { await viewModel.handleHeroWatchedTap() }
                            },
                            onPickSource: {
                                viewModel.openPrimarySourcePicker()
                            },
                            onOpenMore: {
                                viewModel.showMoreSheet = true
                            },
                            onOpenOverview: {
                                viewModel.showFullOverviewSheet = true
                            }
                        )
                        .id("detail-hero-section")
                        .zIndex(0)

                        if detail.mediaType == "series", let seasons = detail.seasons, !seasons.isEmpty {
                            DetailSeasonsSectionView(
                                detail: detail,
                                seasons: seasons,
                                selectedSeasonNumber: $viewModel.selectedSeasonNumber,
                                episodes: viewModel.episodes,
                                isLoadingEpisodes: viewModel.isLoadingEpisodes,
                                client: viewModel.client,
                                detailGutter: detailGutter,
                                hideEpisodeSpoilers: sessionStore.comfort.hideEpisodeSpoilers,
                                restoreFocusEpisodeID: preserveEpisodeFocusAfterAction ? restoreFocusEpisodeID : nil,
                                restoreFocusNonce: restoreFocusNonce,
                                previewAutoOpenSeasonPicker: previewAutoOpenSheet == .seasons,
                                showSeasonPickerSheet: $viewModel.showSeasonPickerSheet,
                                onSelectSeason: { seasonNumber in
                                    preserveEpisodeFocusAfterAction = false
                                    episodeFocusBox.lastFocusedEpisodeID = nil
                                    restoreFocusEpisodeID = nil
                                    viewModel.scheduleSelectSeason(seasonNumber)
                                },
                                onMoveUpToHeroPlay: {
                                    preserveEpisodeFocusAfterAction = false
                                    detailScrollPosition.scrollTo(edge: .top)
                                    heroPlayFocusNonce &+= 1
                                },
                                onEpisodeFocused: { ep in
                                    episodeFocusBox.lastFocusedEpisodeID = ep.id
                                    if !preserveEpisodeFocusAfterAction {
                                        preserveEpisodeFocusAfterAction = true
                                    }
                                    viewModel.handleEpisodeFocusChanged(ep)
                                },
                                onPlayEpisode: { ep in
                                    episodeFocusBox.lastFocusedEpisodeID = ep.id
                                    if !preserveEpisodeFocusAfterAction {
                                        preserveEpisodeFocusAfterAction = true
                                    }
                                    viewModel.playEpisode(ep)
                                },
                                onPickEpisodeSource: { ep in
                                    episodeFocusBox.lastFocusedEpisodeID = ep.id
                                    if !preserveEpisodeFocusAfterAction {
                                        preserveEpisodeFocusAfterAction = true
                                    }
                                    viewModel.openEpisodeSourcePicker(ep)
                                },
                                onToggleEpisodeWatched: { ep in
                                    episodeFocusBox.lastFocusedEpisodeID = ep.id
                                    if !preserveEpisodeFocusAfterAction {
                                        preserveEpisodeFocusAfterAction = true
                                    }
                                    Task { await viewModel.toggleEpisodeWatched(ep) }
                                },
                                onDeleteEpisode: { ep in
                                    episodeFocusBox.lastFocusedEpisodeID = ep.id
                                    if !preserveEpisodeFocusAfterAction {
                                        preserveEpisodeFocusAfterAction = true
                                    }
                                    viewModel.requestDeleteEpisode(ep)
                                }
                            )
                            .padding(.top, 24)
                            .zIndex(1)
                        }

                        if let castMembers = detail.castMembers, !castMembers.isEmpty {
                            DetailCastSectionView(
                                castMembers: castMembers,
                                client: viewModel.client,
                                detailGutter: detailGutter,
                                focusRequestNonce: castFocusNonce,
                                onMoveUp: (detail.mediaType == "movie" || (detail.seasons?.isEmpty ?? true)) ? {
                                    preserveEpisodeFocusAfterAction = false
                                    detailScrollPosition.scrollTo(edge: .top)
                                    heroPlayFocusNonce &+= 1
                                } : nil
                            ) { member in
                                selectedCastMember = member
                            }
                            .id("detail-cast-section")
                            .padding(.top, detail.mediaType == "movie" ? 48 : 32)
                        }
                    } else if viewModel.isLoading {
                        LunaLoadingRow(message: "Henter detaljer for \(initialTitle)…")
                            .padding(.horizontal, detailGutter)
                            .padding(.top, 140)
                    } else if let errorMessage = viewModel.errorMessage {
                        LunaInlineError(message: errorMessage) {
                            Task { await viewModel.reloadFromError() }
                        }
                        .padding(.horizontal, detailGutter)
                        .padding(.top, 140)
                    }
                }
                .padding(.bottom, (viewModel.detail?.mediaType == "series" || !(viewModel.detail?.castMembers?.isEmpty ?? true)) ? 84 : 0)
            }
            .scrollPosition($detailScrollPosition)
            .scrollBounceBehavior(.basedOnSize)
            .contentMargins(.zero, for: .scrollContent)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        }
        .lunaBottomToast(message: $viewModel.statusInfoBanner, tone: .ok)
        .lunaBottomToast(message: $viewModel.mutationErrorBanner, tone: .danger)
        .lunaNavigationContainerBackdrop(mode: .probeOnly)
        .focusScope(detailFocusNamespace)
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(item: $selectedCastMember) { member in
            CustomRowBrowseView(title: member.name, pathOrRowId: member.filmographyRowPath)
        }
        .fullScreenCover(item: $viewModel.pendingDeleteTarget) { target in
            DetailDeleteSheetView(
                target: target,
                onPrepareBeforePreflight: {
                    viewModel.prepareForDeletePreflight()
                },
                onDeleted: { _ in
                    Task {
                        if await viewModel.handleDeleted(target: target) {
                            dismiss()
                        }
                    }
                },
                onCancel: {
                    viewModel.pendingDeleteTarget = nil
                }
            )
            .environment(sessionStore)
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .fullScreenCover(item: $viewModel.sourcePickerContext) { ctx in
            SourcePickerSheetView(
                context: ctx,
                onSelectCandidate: { picked, reusedToken in
                    viewModel.launchSelectedSource(
                        picked,
                        reusedToken: reusedToken,
                        context: ctx
                    )
                },
                onCancel: {
                    viewModel.sourcePickerContext = nil
                }
            )
            .environment(sessionStore)
            .environment(sessionStore.comfort)
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .fullScreenCover(isPresented: $viewModel.showMoreSheet, onDismiss: {
            let action = pendingMoreAction
            pendingMoreAction = nil
            guard let action else { return }
            Task { @MainActor in
                await Task.yield()
                switch action {
                case .restartFromBeginning:
                    viewModel.launchPrimaryPlaybackFromBeginning()
                case .readOverview:
                    viewModel.showFullOverviewSheet = true
                case .jumpToCast:
                    detailScrollPosition.scrollTo(id: "detail-cast-section", anchor: .center)
                    castFocusNonce &+= 1
                case .toggleWatched:
                    await viewModel.handleHeroWatchedTap()
                case .toggleSeasonWatched(let seasonNumber):
                    await viewModel.toggleSeasonWatched(season: seasonNumber)
                case .stageOnNvme:
                    await viewModel.stageOnNvme()
                case .deleteSeason(let seasonNumber):
                    viewModel.requestDeleteSeason(seasonNumber)
                case .deleteTitle:
                    viewModel.requestDeleteTitle()
                }
            }
        }) {
            if let detail = viewModel.detail {
                let hasLocalEpisodes = viewModel.hasLocalEpisodes
                let seasonNum = detail.mediaType == "series" ? viewModel.selectedSeasonNumber : nil
                let isSeasonWatched = viewModel.hasSelectedSeasonWatchedEpisodes
                let seasonWatchedTitle: String? = seasonNum.map {
                    isSeasonWatched ? LunaCopy.markSeasonUnwatched($0) : LunaCopy.markSeasonWatched($0)
                }
                DetailMoreSheetView(
                    item: detail,
                    hasLocalEpisodes: hasLocalEpisodes,
                    selectedSeasonNumber: seasonNum,
                    canStageOnNvme: viewModel.canStageOnNvme,
                    canDeleteSelectedSeason: detail.mediaType == "series" && hasLocalEpisodes,
                    canReadOverview: detail.preferredOverview != nil,
                    canRestartFromBeginning: viewModel.primaryPlayProgressFraction(detail) != nil,
                    canJumpToCast: !(detail.castMembers?.isEmpty ?? true),
                    watchedActionTitle: moreWatchedActionTitle(detail),
                    seasonWatchedActionTitle: seasonWatchedTitle,
                    isSelectedSeasonWatched: isSeasonWatched,
                    onRestartFromBeginning: {
                        pendingMoreAction = .restartFromBeginning
                        viewModel.showMoreSheet = false
                    },
                    onReadOverview: {
                        pendingMoreAction = .readOverview
                        viewModel.showMoreSheet = false
                    },
                    onJumpToCast: {
                        pendingMoreAction = .jumpToCast
                        viewModel.showMoreSheet = false
                    },
                    onToggleWatched: {
                        pendingMoreAction = .toggleWatched
                        viewModel.showMoreSheet = false
                    },
                    onToggleSeasonWatched: { num in
                        pendingMoreAction = .toggleSeasonWatched(num)
                        viewModel.showMoreSheet = false
                    },
                    onStageOnNvme: {
                        pendingMoreAction = .stageOnNvme
                        viewModel.showMoreSheet = false
                    },
                    onToggleMonitor: {
                        viewModel.showMoreSheet = false
                        Task { await viewModel.toggleMonitor() }
                    },
                    onDeleteSeason: { seasonNum in
                        pendingMoreAction = .deleteSeason(seasonNum)
                        viewModel.showMoreSheet = false
                    },
                    onDeleteTitle: {
                        pendingMoreAction = .deleteTitle
                        viewModel.showMoreSheet = false
                    },
                    onClose: {
                        viewModel.showMoreSheet = false
                    }
                )
                .preferredColorScheme(.dark)
                .presentationBackground(.clear)
            }
        }
        .fullScreenCover(isPresented: $viewModel.showFullOverviewSheet) {
            if let detail = viewModel.detail, let overview = detail.preferredOverview {
                DetailOverviewSheetView(
                    item: detail,
                    overview: overview,
                    onClose: {
                        viewModel.showFullOverviewSheet = false
                    }
                )
                .preferredColorScheme(.dark)
                .presentationBackground(.clear)
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { viewModel.pendingSeriesWatchedItem != nil },
                set: { if !$0 { viewModel.pendingSeriesWatchedItem = nil } }
            )
        ) {
            if let item = viewModel.pendingSeriesWatchedItem {
                SeriesWatchedConfirmationSheetView(
                    item: item,
                    onConfirm: {
                        Task { await viewModel.confirmSeriesWatched(item) }
                    },
                    onCancel: {
                        viewModel.pendingSeriesWatchedItem = nil
                    }
                )
                .preferredColorScheme(.dark)
                .presentationBackground(.clear)
            }
        }
        .onAppear {
            viewModel.bind(sessionContext: sessionStore)
            subpageVisibility.enterSubpage(subpageToken)
        }
        .onChange(of: viewModel.isShowingModal) { _, isShowingModal in
            if isShowingModal {
                subpageVisibility.enterModal(modalToken)
            } else {
                subpageVisibility.leaveModal(modalToken)
                subpageVisibility.enterSubpage(subpageToken)
            }
        }
        .task(id: scopeKey) {
            if PreviewLaunchConfiguration.current == nil {
                referenceDate = Date()
            }
            await viewModel.handleTaskAppearance(scopeKey: scopeKey, sessionContext: sessionStore)
            if let sheet = previewAutoOpenSheet, !didAutoOpenPreviewSheet, viewModel.detail != nil {
                didAutoOpenPreviewSheet = true
                switch sheet {
                case .sourcePicker:
                    viewModel.openPrimarySourcePicker()
                case .seasons:
                    break
                case .more:
                    viewModel.showMoreSheet = true
                case .overview:
                    viewModel.showFullOverviewSheet = true
                case .delete:
                    viewModel.requestDeleteTitle()
                }
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            viewModel.pendingSeriesWatchedItem = nil
            viewModel.pendingDeleteTarget = nil
            viewModel.sourcePickerContext = nil
            viewModel.showMoreSheet = false
            viewModel.showFullOverviewSheet = false
            viewModel.showSeasonPickerSheet = false
            selectedCastMember = nil
            viewModel.handleDisappear(sessionContext: sessionStore)
            dismiss()
        }
        .onChange(of: sessionStore.detailRefreshNonce) { _, newNonce in
            viewModel.handleDetailRefreshNonceChange(newNonce)
        }
        .onChange(of: sessionStore.activePlaybackTarget) { oldTarget, newTarget in
            viewModel.handlePlaybackTargetChange(oldTarget: oldTarget, newTarget: newTarget)
            if oldTarget != nil, newTarget == nil, preserveEpisodeFocusAfterAction {
                requestEpisodeFocusRestoreIfNeeded()
            }
        }
        .onChange(of: viewModel.episodes) { _, _ in
            if preserveEpisodeFocusAfterAction, sessionStore.activePlaybackTarget == nil {
                requestEpisodeFocusRestoreIfNeeded()
            }
        }
        .onDisappear {
            viewModel.handleDisappear(sessionContext: sessionStore)
            let isLaunchingPlayback = sessionStore.activePlaybackTarget != nil
            let isShowingModal = viewModel.isShowingModal
            if !isShowingModal {
                subpageVisibility.leaveModal(modalToken)
            }
            if SubpageVisibilityPolicy.shouldLeaveSubpageOnDisappear(
                hasPushedChildDestination: selectedCastMember != nil,
                hasActivePlayback: isLaunchingPlayback,
                isShowingModalSheet: isShowingModal
            ) {
                subpageVisibility.leaveSubpage(subpageToken)
            }
        }
    }

    private func requestEpisodeFocusRestoreIfNeeded() {
        guard let detail = viewModel.detail, detail.mediaType == "series" else { return }
        if let targetID = MediaDetailViewModel.resolveRestoredEpisodeFocusID(
            lastFocusedEpisodeID: episodeFocusBox.lastFocusedEpisodeID,
            episodes: viewModel.episodes,
            nextUp: detail.nextUp
        ) {
            episodeFocusBox.lastFocusedEpisodeID = targetID
            restoreFocusEpisodeID = targetID
            restoreFocusNonce &+= 1
        }
    }

    private func moreWatchedActionTitle(_ detail: TvItemDetail) -> String {
        if detail.watched {
            return "Marker som usett"
        }
        if detail.mediaType == "series", let next = detail.nextUp {
            let code = LunaCopy.formatCompactEpisodeCode(
                season: next.season,
                episode: next.episode
            ) ?? "S\(next.season)E\(next.episode)"
            return "Marker \(code) som sett"
        }
        return "Marker som sett"
    }
}

private struct SeriesWatchedConfirmationSheetView: View {
    private enum ConfirmationFocus: Hashable {
        case cancel
        case confirm
    }

    let item: TvItemDetail
    let onConfirm: () -> Void
    let onCancel: () -> Void

    @FocusState private var focusedControl: ConfirmationFocus?
    @Namespace private var confirmationNamespace

    var body: some View {
        let heading = item.watched
            ? "Marker hele serien som usett?"
            : "Marker hele serien som sett?"
        let actionLabel = item.watched
            ? "Marker hele serien som usett"
            : "Marker hele serien som sett"

        LunaSheetContainer(
            title: heading,
            titleUsesSerif: true,
            subtitle: item.title,
            width: .narrow,
            onClose: onCancel
        ) {
            VStack(alignment: .leading, spacing: 20) {
                Text(
                    item.watched
                        ? "Alle episoder i «\(item.title)» blir tilbakestilt som usette."
                        : "Alle tilgjengelige episoder i «\(item.title)» blir markert som sett."
                )
                .lunaEditorialBodyStyle()
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 16) {
                    LunaPillButton("Avbryt", prominence: .glassPill) {
                        onCancel()
                    }
                    .focused($focusedControl, equals: .cancel)
                    .prefersDefaultFocus(true, in: confirmationNamespace)

                    LunaPillButton(
                        actionLabel,
                        systemImage: item.watched ? "eye.slash" : "checkmark.circle",
                        prominence: .primary
                    ) {
                        onConfirm()
                    }
                    .focused($focusedControl, equals: .confirm)
                }
                .padding(.top, 4)
            }
            .defaultFocus($focusedControl, .cancel, priority: .userInitiated)
            .focusScope(confirmationNamespace)
            .onAppear {
                focusedControl = .cancel
            }
        }
    }
}
