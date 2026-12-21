import SwiftUI
import LunaEngine

struct MobilePlayerView: View {
    let request: PlaybackLaunchRequest?
    let offlineManifest: OfflineDownloadManifest?
    let session: AppSessionStore
    let engine: LunaPlaybackEngine
    let downloadManager: OfflineDownloadManager
    let progressQueue: OfflineProgressQueue
    let syncCoordinator: OfflineSyncCoordinator
    let onDismiss: () -> Void

    @State private var viewModel: PlayerViewModel
    @State private var offlineController: MobileOfflinePlaybackController?
    @State private var isOSDVisible: Bool = true
    @State private var showTrackSheet: Bool = false
    @State private var hideOSDTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase

    init(
        request: PlaybackLaunchRequest?,
        offlineManifest: OfflineDownloadManifest? = nil,
        session: AppSessionStore,
        engine: LunaPlaybackEngine,
        downloadManager: OfflineDownloadManager = .shared,
        progressQueue: OfflineProgressQueue,
        syncCoordinator: OfflineSyncCoordinator,
        onDismiss: @escaping () -> Void
    ) {
        self.request = request
        self.offlineManifest = offlineManifest
        self.session = session
        self.engine = engine
        self.downloadManager = downloadManager
        self.progressQueue = progressQueue
        self.syncCoordinator = syncCoordinator
        self.onDismiss = onDismiss
        _viewModel = State(initialValue: PlayerViewModel(engine: engine, comfort: session.comfort))
    }

    private var isOfflineMode: Bool {
        offlineManifest != nil
    }

    var body: some View {
        let activeRoomProfile = LunaRoomProfileResolver.resolveDisplayProfile(
            roomLock: session.comfort.roomProfileLock.lunaRoomLock,
            displayCapabilities: LunaPlaybackEngine.displayCapabilities,
            sessionRoomName: viewModel.activeSession?.roomName ?? session.roomName,
            sessionHardwareProfile: viewModel.activeSession?.hardwareProfile ?? session.hardwareProfile
        )
        GeometryReader { geo in
            ZStack {
                LunaTheme.oledBlack.ignoresSafeArea()

                LunaPlayerSurface(engine: engine)
                    .ignoresSafeArea()

                SubtitleOverlayView(
                    engine: engine,
                    comfort: session.comfort,
                    roomProfile: activeRoomProfile,
                    fontRegistry: viewModel.sessionController.embeddedFontRegistry,
                    subtitleDelaySeconds: viewModel.subtitleDelaySeconds,
                    seekGeneration: viewModel.seekGeneration,
                    activeSeekTargetSeconds: viewModel.activeSeekTargetSeconds,
                    isBottomBarVisible: false,
                    isQuickPanelOpen: false
                )
                .allowsHitTesting(false)

                gestureLayer(width: geo.size.width)

                if viewModel.isResolving || viewModel.isSwitchingSource {
                    MobileLoadingView(message: isOfflineMode ? "Åpner lokal fil…" : (viewModel.isSwitchingSource ? "Bytter kilde…" : "Klargjør strøm…"))
                        .background(LunaTheme.oledBlack.opacity(0.65))
                } else if let fatal = viewModel.fatalError {
                    MobileStateView(
                        title: "Kunne ikke spille av",
                        message: fatal,
                        systemImage: "exclamationmark.triangle",
                        retryTitle: "Lukk"
                    ) {
                        closePlayer()
                    }
                    .background(LunaTheme.oledBlack.opacity(0.9))
                }

                if isOSDVisible && viewModel.fatalError == nil {
                    MobilePlayerControlsOverlay(
                        engine: engine,
                        viewModel: viewModel,
                        title: activeTitle,
                        subtitle: activeSubtitle,
                        onClose: closePlayer,
                        onTogglePlayPause: {
                            viewModel.togglePlayPause()
                            scheduleAutoHide()
                        },
                        onSkipBackward: {
                            viewModel.coalesceRelativeSeek(delta: -session.comfort.skipStep.stepSeconds)
                            scheduleAutoHide()
                        },
                        onSkipForward: {
                            viewModel.coalesceRelativeSeek(delta: session.comfort.skipStep.stepSeconds)
                            scheduleAutoHide()
                        },
                        onOpenTracks: {
                            hideOSDTask?.cancel()
                            showTrackSheet = true
                            if !isOfflineMode {
                                Task { await viewModel.loadAlternatives() }
                            }
                        }
                    )
                    .transition(.opacity)
                }

                if let banner = viewModel.qosReporter.transientBannerMessage ?? viewModel.remoteCommandToastMessage {
                    VStack {
                        Text(banner)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.linenPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(LunaTheme.surfacePanel.opacity(0.92)))
                            .overlay(Capsule().strokeBorder(LunaTheme.champagneLight.opacity(0.35), lineWidth: 0.8))
                            .padding(.top, 56)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showTrackSheet, onDismiss: { scheduleAutoHide() }) {
            MobilePlayerTrackSheet(viewModel: viewModel, comfort: session.comfort)
                .presentationDetents([.medium, .large])
                .presentationBackground(LunaTheme.surfacePanel)
        }
        .onAppear {
            if let manifest = offlineManifest {
                let controller = MobileOfflinePlaybackController(
                    manifest: manifest,
                    storage: downloadManager.storage,
                    queue: progressQueue,
                    syncCoordinator: syncCoordinator,
                    clientProvider: { [weak session] in session?.makeClient() }
                )
                offlineController = controller
                controller.start(viewModel: viewModel, engine: engine, comfort: session.comfort)
            } else if let request {
                viewModel.bindEnginePublishersIfNeeded()
                viewModel.updateInitialScenePhase(scenePhase)
                viewModel.onUnauthorized = {
                    viewModel.prepareForDismissal()
                    session.unpairDevice()
                    onDismiss()
                }
                viewModel.onServerUnreachable = {
                    _ = await session.probeAndFailoverServerURLIfNeeded()
                    return session.makeClient()
                }
                viewModel.start(request: request, client: session.makeClient())
            }
            scheduleAutoHide()
        }
        .onChange(of: viewModel.playbackPhase) { _, nextPhase in
            if let offlineController {
                offlineController.recordPhaseChange(nextPhase, viewModel: viewModel, engine: engine)
            }
            if nextPhase == .playing, isOSDVisible, !showTrackSheet {
                scheduleAutoHide()
            } else if nextPhase == .ended {
                if !isOfflineMode, session.comfort.autoPlayNextEpisode, let nextEp = viewModel.activeSession?.nextEpisode {
                    viewModel.playNextEpisode(nextEp)
                } else {
                    closePlayer()
                }
            }
        }
        .onChange(of: scenePhase) { _, next in
            if !isOfflineMode {
                viewModel.handleScenePhaseChange(next)
            }
        }
        .onDisappear {
            hideOSDTask?.cancel()
            if let offlineController {
                offlineController.finalizeAndStop(viewModel: viewModel, engine: engine)
                return
            }
            let store = session
            let epochAtDisappear = store.pairingEpoch
            let invalidatedItemId = viewModel.activeSession?.item.itemId ?? request?.itemId
            let invalidatedTmdbId = viewModel.activeSession?.item.ids.tmdb ?? request?.preparedSession?.item.ids.tmdb
            let hadActiveSession = viewModel.activeSession != nil
            if hadActiveSession {
                ItemDetailMemoryCache.invalidate(itemId: invalidatedItemId, tmdbId: invalidatedTmdbId)
            }
            viewModel.teardownAndStop(
                forceResetDisplayCriteria: true,
                onComplete: {
                    guard store.pairingEpoch == epochAtDisappear, hadActiveSession else { return }
                    ItemDetailMemoryCache.invalidate(itemId: invalidatedItemId, tmdbId: invalidatedTmdbId)
                    store.notifyContentMutated()
                },
                onStopReceipt: { receipt in
                    guard store.pairingEpoch == epochAtDisappear else { return }
                    store.recordPlaybackStopReceipt(receipt)
                }
            )
        }
    }

    private func gestureLayer(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    viewModel.coalesceRelativeSeek(delta: -session.comfort.skipStep.stepSeconds)
                    showOSDTemporarily()
                }
                .onTapGesture(count: 1) { toggleOSD() }
                .frame(width: width * 0.35)

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 1) { toggleOSD() }
                .frame(width: width * 0.30)

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    viewModel.coalesceRelativeSeek(delta: session.comfort.skipStep.stepSeconds)
                    showOSDTemporarily()
                }
                .onTapGesture(count: 1) { toggleOSD() }
                .frame(width: width * 0.35)
        }
        .ignoresSafeArea()
    }

    private var activeTitle: String {
        if let manifest = offlineManifest {
            return manifest.mediaMetadata.displayGroupTitle
        }
        return viewModel.activeSession?.item.seriesTitle ?? viewModel.activeSession?.item.title ?? request?.seriesTitle ?? request?.title ?? ""
    }

    private var activeSubtitle: String? {
        if let manifest = offlineManifest {
            if let code = manifest.mediaMetadata.episodeCodeLabel {
                return "\(code) · \(manifest.mediaMetadata.title)"
            }
            return "Offline · \(manifest.qualityProfile.compactLabel)"
        }
        if let s = viewModel.activeSession?.item.season ?? request?.season,
           let e = viewModel.activeSession?.item.episode ?? request?.episode {
            let epTitle = viewModel.activeSession?.item.title ?? request?.title ?? ""
            return epTitle.isEmpty ? String(format: "S%02dE%02d", s, e) : String(format: "S%02dE%02d · %@", s, e, epTitle)
        }
        return nil
    }

    private func toggleOSD() {
        withAnimation(.easeOut(duration: 0.2)) {
            isOSDVisible.toggle()
        }
        if isOSDVisible { scheduleAutoHide() } else { hideOSDTask?.cancel() }
    }

    private func showOSDTemporarily() {
        withAnimation(.easeOut(duration: 0.2)) { isOSDVisible = true }
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        hideOSDTask?.cancel()
        hideOSDTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, !showTrackSheet, viewModel.playbackPhase == .playing else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                isOSDVisible = false
            }
        }
    }

    private func closePlayer() {
        hideOSDTask?.cancel()
        if !isOfflineMode {
            viewModel.prepareForDismissal()
        }
        onDismiss()
    }
}
