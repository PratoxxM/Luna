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

    @State private var playback: MobilePlayerSession
    @State private var skipFeedback = MobileSkipFeedbackState()
    @State private var orientationLock = MobileOrientationLockController()
    @State private var isAspectFill: Bool = false
    @State private var isOSDVisible: Bool = true
    @State private var showTrackSheet: Bool = false
    @State private var showHandoffSheet: Bool = false
    @State private var isDraggingScrubber: Bool = false
    @State private var hideOSDTask: Task<Void, Never>?
    @State private var previousRouteClassification: AudioRouteClassification?
    @State private var sonosAceToastMessage: String?
    @State private var sonosAceToastTask: Task<Void, Never>?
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
        onRestoreFromPiP: @escaping @MainActor (MobilePlayerLaunchTarget) -> Void = { _ in },
        onPlayNextOffline: (@MainActor (OfflineDownloadManifest) -> Void)? = nil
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
            _playback = State(initialValue: retained)
        } else {
            self.didRestoreFromPiP = false
            _playback = State(initialValue: MobilePlayerSession(
                target: resolvedTarget,
                request: request,
                offlineManifest: offlineManifest,
                store: session,
                engine: engine,
                pipCoordinator: pipCoordinator,
                downloadManager: downloadManager,
                progressQueue: progressQueue,
                syncCoordinator: syncCoordinator,
                onDismiss: onDismiss,
                onPlayNextOffline: onPlayNextOffline
            ))
        }
    }

    private var viewModel: PlayerViewModel { playback.viewModel }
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
                            : (viewModel.isSwitchingSource ? "Bytter utgave…" : "Klargjør strøm…")
                    )
                    .background(LunaTheme.oledBlack.opacity(0.65))
                } else if let fatal = viewModel.fatalError {
                    MobilePlaybackFailureView(
                        message: fatal,
                        kind: viewModel.failureKind,
                        onRetry: canRetryPlayback ? retryPlayback : nil,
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
                        sleepTimerBadgeText: viewModel.sleepTimer.remainingBadgeText,
                        isPictureInPicturePossible: pipCoordinator.isPictureInPicturePossible,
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
                        onOpenHandoff: playback.handoff.isAvailable ? {
                            hideOSDTask?.cancel()
                            showHandoffSheet = true
                        } : nil,
                        onScrubbingChanged: { dragging in
                            isDraggingScrubber = dragging
                            if dragging { hideOSDTask?.cancel() } else { scheduleAutoHide() }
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
                isAspectFill: Binding(get: { isAspectFill }, set: { applyAspectFill($0) }),
                isLandscapeLocked: Binding(
                    get: { orientationLock.isLandscapeLocked },
                    set: { locked in
                        if locked != orientationLock.isLandscapeLocked { orientationLock.toggleLandscapeLock() }
                    }
                )
            )
            .presentationDetents([.medium, .large])
            .presentationBackground(LunaTheme.surfacePanel)
        }
        .sheet(isPresented: $showHandoffSheet, onDismiss: { scheduleAutoHide() }) {
            MobileTVHandoffSheet(controller: playback.handoff, onContinueHere: { viewModel.transport.play() })
                .presentationDetents([.medium])
                .presentationBackground(LunaTheme.surfacePanel)
        }
        .task(id: syncCoordinator.isServerReachable) {
            await playback.handoff.refreshTargets()
        }
        .onAppear {
            isAspectFill = engine.isAspectFillEnabled
            previousRouteClassification = viewModel.trackController.audioRouteClassification
            if didRestoreFromPiP {
                pipCoordinator.notifyFullscreenPresented(forTargetID: launchTarget.id)
                syncIdleTimer()
                scheduleAutoHide()
                return
            }

            pipCoordinator.stopAndFinalizeActivePiPIfNeeded(ifDifferentFrom: launchTarget.id)
            playback.start(scenePhase: scenePhase)
            pipCoordinator.attachActivePlayback(
                target: launchTarget,
                playback: playback,
                onDismissFullscreen: onDismiss,
                onRestoreFullscreen: onRestoreFromPiP,
                onBackgroundCloseFlush: { [weak playback] in playback?.flushForBackgroundClose() },
                onFinalTeardown: { [weak playback] in playback?.teardown() }
            )
            syncIdleTimer()
            scheduleAutoHide()
        }
        .onChange(of: viewModel.playbackPhase) { _, nextPhase in
            syncIdleTimer(phase: nextPhase)
            if nextPhase == .playing, isOSDVisible, !showTrackSheet, !showHandoffSheet {
                scheduleAutoHide()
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
            playback.handleScenePhaseChange(next)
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
            playback.teardown()
            pipCoordinator.clearRetainedAfterDirectTeardown(targetID: launchTarget.id)
        }
    }

    /// A damaged local file stays damaged, and a session stopped from elsewhere was meant to stop.
    private var canRetryPlayback: Bool {
        !isOfflineMode && !viewModel.sessionController.wasStoppedForHandoff
    }

    private func retryPlayback() {
        guard let retry = viewModel.sessionController.retryRequest(fallback: request) else { return }
        viewModel.start(request: retry, client: session.makeClient())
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
        UIApplication.shared.isIdleTimerDisabled = ScreenAwakePolicy.shouldKeepAwake(
            phase: phase ?? viewModel.playbackPhase,
            isForegroundActive: scenePhase == .active,
            isResolving: viewModel.isResolving,
            isScrubbing: viewModel.isScrubbing,
            isPictureInPictureActive: pipCoordinator.isPictureInPictureActive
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
            guard !Task.isCancelled, !showTrackSheet, !showHandoffSheet, !isDraggingScrubber,
                  viewModel.playbackPhase == .playing else { return }
            withAnimation(.easeOut(duration: 0.25)) { isOSDVisible = false }
        }
    }

    private func closePlayer() {
        hideOSDTask?.cancel()
        orientationLock.restoreDefaultOrientation()
        playback.close()
    }
}
