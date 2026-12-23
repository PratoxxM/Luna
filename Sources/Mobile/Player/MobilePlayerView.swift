import SwiftUI
import UIKit
import LunaEngine

struct MobilePlayerView: View {
    let request: PlaybackLaunchRequest?
    let offlineManifest: OfflineDownloadManifest?
    let session: AppSessionStore
    let engine: LunaPlaybackEngine
    let pipCoordinator: MobilePiPCoordinator
    let downloadManager: OfflineDownloadManager
    let progressQueue: OfflineProgressQueue
    let syncCoordinator: OfflineSyncCoordinator
    let onDismiss: @MainActor () -> Void
    let onRestoreFromPiP: @MainActor (MobilePlayerLaunchTarget) -> Void

    private let launchTarget: MobilePlayerLaunchTarget
    private let didRestoreFromPiP: Bool

    @State private var viewModel: PlayerViewModel
    @State private var offlineController: MobileOfflinePlaybackController?
    @State private var sleepTimerController: MobileSleepTimerController
    @State private var skipFeedback = MobileSkipFeedbackState()
    @State private var orientationLock = MobileOrientationLockController()
    @State private var isAspectFill: Bool = false
    @State private var isOSDVisible: Bool = true
    @State private var showTrackSheet: Bool = false
    @State private var hideOSDTask: Task<Void, Never>?
    @State private var previousRouteClassification: AudioRouteClassification?
    @State private var sonosAceToastMessage: String?
    @State private var sonosAceToastTask: Task<Void, Never>?
    @State private var playerEventToken = UUID()
    @Environment(\.scenePhase) private var scenePhase

    init(
        request: PlaybackLaunchRequest?,
        offlineManifest: OfflineDownloadManifest? = nil,
        session: AppSessionStore,
        engine: LunaPlaybackEngine,
        pipCoordinator: MobilePiPCoordinator,
        downloadManager: OfflineDownloadManager = .shared,
        progressQueue: OfflineProgressQueue,
        syncCoordinator: OfflineSyncCoordinator,
        onDismiss: @escaping @MainActor () -> Void,
        onRestoreFromPiP: @escaping @MainActor (MobilePlayerLaunchTarget) -> Void = { _ in }
    ) {
        self.request = request
        self.offlineManifest = offlineManifest
        self.session = session
        self.engine = engine
        self.pipCoordinator = pipCoordinator
        self.downloadManager = downloadManager
        self.progressQueue = progressQueue
        self.syncCoordinator = syncCoordinator
        self.onDismiss = onDismiss
        self.onRestoreFromPiP = onRestoreFromPiP

        let resolvedTarget: MobilePlayerLaunchTarget = if let offlineManifest {
            .offline(offlineManifest)
        } else if let request {
            .online(request)
        } else {
            .online(PlaybackLaunchRequest(itemId: "", title: ""))
        }
        self.launchTarget = resolvedTarget

        if let retained = pipCoordinator.retainedSession(forTargetID: resolvedTarget.id) {
            self.didRestoreFromPiP = true
            _viewModel = State(initialValue: retained.viewModel)
            _offlineController = State(initialValue: retained.offlineController)
            _sleepTimerController = State(initialValue: retained.sleepTimerController ?? MobileSleepTimerController())
        } else {
            self.didRestoreFromPiP = false
            _viewModel = State(initialValue: PlayerViewModel(engine: engine, comfort: session.comfort))
            _offlineController = State(initialValue: nil)
            _sleepTimerController = State(initialValue: MobileSleepTimerController())
        }
    }

    private var isOfflineMode: Bool { offlineManifest != nil }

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

                if !pipCoordinator.shouldHideInlineSubtitles {
                    SubtitleOverlayView(
                        engine: engine,
                        comfort: session.comfort,
                        roomProfile: activeRoomProfile,
                        fontRegistry: viewModel.sessionController.embeddedFontRegistry,
                        subtitleDelaySeconds: viewModel.subtitleDelaySeconds,
                        seekGeneration: viewModel.seekGeneration,
                        activeSeekTargetSeconds: viewModel.activeSeekTargetSeconds,
                        isBottomBarVisible: false,
                        isQuickPanelOpen: false,
                        horizontalMarginOverride: 24
                    )
                    .padding(.bottom, isOSDVisible ? 72 : (isAspectFill ? 24 : 8))
                    .allowsHitTesting(false)
                }

                MobilePlayerGestureLayer(
                    size: geo.size,
                    safeAreaInsets: geo.safeAreaInsets,
                    skipStep: session.comfort.skipStep,
                    onSingleTap: toggleOSD,
                    onDoubleTapSkip: handleDoubleTapSkip,
                    onPinchAspectChange: applyAspectFill
                )

                MobileSkipFeedbackOverlay(
                    state: skipFeedback,
                    skipStep: session.comfort.skipStep
                )

                if viewModel.isResolving || viewModel.isSwitchingSource {
                    MobileLoadingView(
                        message: isOfflineMode
                            ? "Åpner lokal fil…"
                            : (viewModel.isSwitchingSource ? "Bytter kilde…" : "Klargjør strøm…")
                    )
                    .background(LunaTheme.oledBlack.opacity(0.65))
                } else if let fatal = viewModel.fatalError {
                    MobilePlaybackFailureView(
                        message: fatal,
                        kind: viewModel.failureKind,
                        onRetry: {
                            if let retry = viewModel.sessionController.currentRequest ?? request {
                                viewModel.start(request: retry, client: session.makeClient())
                            }
                        },
                        onClose: closePlayer
                    )
                    .background(LunaTheme.oledBlack.opacity(0.9))
                }

                if isOSDVisible && viewModel.fatalError == nil {
                    MobilePlayerControlsOverlay(
                        engine: engine,
                        viewModel: viewModel,
                        title: activeTitle,
                        subtitle: activeSubtitle,
                        skipStep: session.comfort.skipStep,
                        sleepTimerBadgeText: sleepTimerController.remainingBadgeText,
                        isPictureInPicturePossible: pipCoordinator.isPictureInPicturePossible,
                        isAspectFill: isAspectFill,
                        isLandscapeLocked: orientationLock.isLandscapeLocked,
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
                        onStartPiP: {
                            hideOSDTask?.cancel()
                            pipCoordinator.startPictureInPicture()
                        },
                        onToggleAspectFill: {
                            applyAspectFill(!isAspectFill)
                            scheduleAutoHide()
                        },
                        onToggleLandscapeLock: {
                            orientationLock.toggleLandscapeLock()
                            skipFeedback.showStatusToast(
                                orientationLock.isLandscapeLocked ? "Landskap låst" : "Standard rotasjon"
                            )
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

                if session.comfort.showNerdHUD && viewModel.fatalError == nil {
                    VStack {
                        HStack {
                            MobileNerdHUDView(
                                engine: engine,
                                viewModel: viewModel,
                                isOfflineMode: isOfflineMode
                            )
                            .padding(.leading, 16)
                            .padding(.top, isOSDVisible ? 70 : 18)
                            Spacer()
                        }
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }

                if let banner = sonosAceToastMessage
                    ?? viewModel.qosReporter.transientBannerMessage
                    ?? viewModel.remoteCommandToastMessage {
                    VStack {
                        MobileSonosAceToastView(message: banner)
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
            MobilePlayerTrackSheet(
                viewModel: viewModel,
                comfort: session.comfort,
                sleepTimerController: sleepTimerController
            )
            .presentationDetents([.medium, .large])
            .presentationBackground(LunaTheme.surfacePanel)
        }
        .onAppear {
            isAspectFill = engine.isAspectFillEnabled
            previousRouteClassification = viewModel.trackController.audioRouteClassification
            configureSleepTimerCallbacks()
            if didRestoreFromPiP {
                pipCoordinator.notifyFullscreenPresented(forTargetID: launchTarget.id)
                syncIdleTimer()
                scheduleAutoHide()
                return
            }

            pipCoordinator.stopAndFinalizeActivePiPIfNeeded(ifDifferentFrom: launchTarget.id)
            var activeOffline = offlineController
            if let manifest = offlineManifest {
                let controller = MobileOfflinePlaybackController(
                    manifest: manifest,
                    storage: downloadManager.storage,
                    queue: progressQueue,
                    syncCoordinator: syncCoordinator,
                    clientProvider: { [weak session] in session?.makeClient() }
                )
                activeOffline = controller
                offlineController = controller
                controller.start(viewModel: viewModel, engine: engine, comfort: session.comfort)
            } else if let request {
                viewModel.bindEnginePublishersIfNeeded()
                viewModel.updateInitialScenePhase(scenePhase)
                viewModel.onUnauthorized = {
                    pipCoordinator.forceStopPiPForRemoteHandoff()
                    viewModel.prepareForDismissal()
                    session.unpairDevice()
                    onDismiss()
                }
                viewModel.onServerUnreachable = {
                    _ = await session.probeAndFailoverServerURLIfNeeded()
                    return session.makeClient()
                }
                viewModel.remoteCommandHandler.onRemoteDismissRequested = {
                    pipCoordinator.forceStopPiPForRemoteHandoff()
                    closePlayer()
                }
                session.core.registerActivePlayerEventHandler(token: playerEventToken) { event in
                    viewModel.handleDeviceSocketEvent(event)
                }
                viewModel.start(request: request, client: session.makeClient())
            }
            let vm = viewModel
            let capturedOffline = activeOffline
            pipCoordinator.attachActivePlayback(
                target: launchTarget,
                viewModel: vm,
                offlineController: capturedOffline,
                sleepTimerController: sleepTimerController,
                onDismissFullscreen: onDismiss,
                onRestoreFullscreen: onRestoreFromPiP,
                onBackgroundCloseFlush: { [weak vm, weak capturedOffline] in
                    guard let vm else { return }
                    if let capturedOffline {
                        capturedOffline.flushProgress(viewModel: vm, engine: engine, completed: vm.playbackPhase == .ended)
                    } else {
                        Task { @MainActor in
                            _ = await vm.qosReporter.sendHeartbeatOnce(overrideState: "paused")
                        }
                    }
                },
                onFinalTeardown: {
                    performFinalTeardown(offline: capturedOffline)
                }
            )
            syncIdleTimer()
            scheduleAutoHide()
        }
        .onChange(of: viewModel.playbackPhase) { _, nextPhase in
            offlineController?.recordPhaseChange(nextPhase, viewModel: viewModel, engine: engine)
            syncIdleTimer(phase: nextPhase)
            if nextPhase == .playing, isOSDVisible, !showTrackSheet {
                scheduleAutoHide()
            } else if nextPhase == .ended {
                if sleepTimerController.handlePlaybackEnded() == .completeEpisodeAndDismiss {
                    return
                }
                if !isOfflineMode, session.comfort.autoPlayNextEpisode,
                   let nextEp = viewModel.activeSession?.nextEpisode {
                    viewModel.playNextEpisode(nextEp)
                } else {
                    closePlayer()
                }
            }
        }
        .onChange(of: viewModel.trackController.audioRouteClassification) { _, next in
            if let previous = previousRouteClassification,
               let message = AudioRouteClassifier.sonosAceRouteTransitionToast(from: previous, to: next) {
                showSonosAceToast(message)
            }
            previousRouteClassification = next
        }
        .onChange(of: pipCoordinator.isPictureInPictureActive) { _, _ in
            syncIdleTimer()
        }
        .onChange(of: scenePhase) { _, next in
            pipCoordinator.isAppInBackground = (next == .background)
            if !isOfflineMode {
                viewModel.handleScenePhaseChange(next)
            }
            syncIdleTimer()
        }
        .onDisappear {
            hideOSDTask?.cancel()
            skipFeedback.cancelTasks()
            sonosAceToastTask?.cancel()
            orientationLock.restoreDefaultOrientation()
            if pipCoordinator.shouldDeferTeardown(forTargetID: launchTarget.id) {
                return
            }
            performFinalTeardown(offline: offlineController)
            pipCoordinator.clearRetainedAfterDirectTeardown(targetID: launchTarget.id)
        }
    }

    private func configureSleepTimerCallbacks() {
        sleepTimerController.onTimedExpiration = {
            if viewModel.transport.state == .playing || viewModel.playbackPhase == .playing {
                viewModel.transport.pause()
            }
            UIApplication.shared.isIdleTimerDisabled = false
            if let offlineController {
                offlineController.flushProgress(viewModel: viewModel, engine: engine, completed: false)
            } else {
                let snapshot = viewModel.sessionController.captureStopSnapshot()
                if let itemId = snapshot.itemId, !itemId.isEmpty {
                    let receipt = PlaybackStopReceipt(
                        itemId: itemId,
                        tmdbId: snapshot.tmdbId,
                        mediaType: snapshot.mediaType,
                        seasonNumber: snapshot.seasonNumber,
                        episodeNumber: snapshot.episodeNumber,
                        positionSeconds: snapshot.finalPos,
                        durationSeconds: snapshot.finalDur,
                        completed: false,
                        recordedAt: Date()
                    )
                    session.recordPlaybackStopReceipt(receipt)
                }
                Task { @MainActor in
                    _ = await viewModel.qosReporter.sendHeartbeatOnce(overrideState: "paused")
                }
            }
            viewModel.qosReporter.showTransientBanner("Sovetimer ferdig · Pauset")
        }
        sleepTimerController.onAfterEpisodeCompleted = {
            UIApplication.shared.isIdleTimerDisabled = false
            if let offlineController {
                offlineController.flushProgress(viewModel: viewModel, engine: engine, completed: true)
            } else {
                let snapshot = viewModel.sessionController.captureStopSnapshot()
                if let itemId = snapshot.itemId, !itemId.isEmpty {
                    let receipt = PlaybackStopReceipt(
                        itemId: itemId,
                        tmdbId: snapshot.tmdbId,
                        mediaType: snapshot.mediaType,
                        seasonNumber: snapshot.seasonNumber,
                        episodeNumber: snapshot.episodeNumber,
                        positionSeconds: max(snapshot.finalPos, snapshot.finalDur),
                        durationSeconds: snapshot.finalDur,
                        completed: true,
                        recordedAt: Date()
                    )
                    session.recordPlaybackStopReceipt(receipt)
                }
                Task { @MainActor in
                    _ = await viewModel.qosReporter.sendHeartbeatOnce(overrideState: "stopped", completed: true)
                }
            }
            closePlayer()
        }
    }

    private func performFinalTeardown(offline: MobileOfflinePlaybackController?) {
        sleepTimerController.cancel()
        orientationLock.restoreDefaultOrientation()
        UIApplication.shared.isIdleTimerDisabled = false
        if !isOfflineMode {
            session.core.unregisterActivePlayerEventHandler(token: playerEventToken)
        }
        if let offline {
            offline.finalizeAndStop(viewModel: viewModel, engine: engine)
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

    private func handleDoubleTapSkip(_ delta: Double) {
        let step = Int(abs(delta).rounded())
        viewModel.coalesceRelativeSeek(delta: delta)
        if delta < 0 {
            skipFeedback.registerBackwardSkip(seconds: step)
        } else {
            skipFeedback.registerForwardSkip(seconds: step)
        }
    }

    private func applyAspectFill(_ fill: Bool) {
        guard isAspectFill != fill else { return }
        isAspectFill = fill
        engine.isAspectFillEnabled = fill
        skipFeedback.showStatusToast(fill ? "Fyll skjerm" : "Tilpass skjerm")
    }

    private func syncIdleTimer(phase: LunaPlaybackPhase? = nil) {
        sleepTimerController.syncIdleTimer(
            for: phase ?? viewModel.playbackPhase,
            isForegroundActive: scenePhase == .active,
            isResolving: viewModel.isResolving,
            isScrubbing: viewModel.isScrubbing,
            isPiPActive: pipCoordinator.isPictureInPictureActive
        )
    }

    private func showSonosAceToast(_ message: String) {
        sonosAceToastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { sonosAceToastMessage = message }
        sonosAceToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { sonosAceToastMessage = nil }
        }
    }

    private var activeTitle: String {
        if let manifest = offlineManifest { return manifest.mediaMetadata.displayGroupTitle }
        return viewModel.activeSession?.item.seriesTitle
            ?? viewModel.activeSession?.item.title
            ?? request?.seriesTitle
            ?? request?.title
            ?? ""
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
            return epTitle.isEmpty
                ? String(format: "S%02dE%02d", s, e)
                : String(format: "S%02dE%02d · %@", s, e, epTitle)
        }
        return nil
    }

    private func toggleOSD() {
        withAnimation(.easeOut(duration: 0.2)) { isOSDVisible.toggle() }
        if isOSDVisible { scheduleAutoHide() } else { hideOSDTask?.cancel() }
    }

    private func scheduleAutoHide() {
        hideOSDTask?.cancel()
        hideOSDTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, !showTrackSheet, viewModel.playbackPhase == .playing else { return }
            withAnimation(.easeOut(duration: 0.25)) { isOSDVisible = false }
        }
    }

    private func closePlayer() {
        guard !pipCoordinator.isStartingPictureInPicture else { return }
        hideOSDTask?.cancel()
        orientationLock.restoreDefaultOrientation()
        pipCoordinator.prepareForExplicitClose(targetID: launchTarget.id)
        if !isOfflineMode {
            viewModel.prepareForDismissal()
        }
        onDismiss()
    }
}
