import SwiftUI
import UIKit
import LunaEngine

struct PlayerContainerView: View {
    @Environment(AppSessionStore.self) var sessionStore
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    let engine: LunaPlaybackEngine
    let comfort: ComfortPreferences
    let initialRequest: PlaybackLaunchRequest
    let isPreviewMode: Bool
    let previewScreenTarget: PreviewScreenTarget?
    let previewFocusDirection: PreviewFocusDirection?
    let previewQuickPanel: PlayerQuickPanelTab?
    let previewFatalError: String?
    let onDismiss: () -> Void

    @State var viewModel: PlayerViewModel
    @State var osd = PlayerOSDCoordinator()
    @State var deviceEventHandlerToken = UUID()
    @State var presentationOpacity: Double

    @FocusState var isCanvasFocused: Bool
    @Namespace var playerFocusNamespace

    init(
        engine: LunaPlaybackEngine,
        comfort: ComfortPreferences,
        initialRequest: PlaybackLaunchRequest,
        isPreviewMode: Bool = false,
        previewScreenTarget: PreviewScreenTarget? = nil,
        previewFocusDirection: PreviewFocusDirection? = nil,
        previewQuickPanel: PlayerQuickPanelTab? = nil,
        previewFatalError: String? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.engine = engine
        self.comfort = comfort
        self.initialRequest = initialRequest
        self.isPreviewMode = isPreviewMode
        self.previewScreenTarget = previewScreenTarget
        self.previewFocusDirection = previewFocusDirection
        self.previewQuickPanel = previewQuickPanel
        self.previewFatalError = previewFatalError
        self.onDismiss = onDismiss
        _viewModel = State(
            initialValue: PlayerViewModel(
                engine: engine,
                comfort: comfort,
                bindOnInit: false
            )
        )
        _presentationOpacity = State(initialValue: isPreviewMode ? 1.0 : 0.0)
    }

    var shouldEnableCanvasAnchor: Bool {
        osd.shouldEnableCanvasAnchor(viewModel: viewModel)
    }

    var body: some View {
        @Bindable var osd = osd
        let client = sessionStore.makeClient()
        let effectiveRequest = viewModel.currentRequest ?? initialRequest
        let isQuickPanelOpen = (osd.activeQuickPanel != nil)
        let isBottomBarShown = osd.isBottomBarShown(viewModel: viewModel)
        let isHUDResting = osd.isHUDResting(viewModel: viewModel)
        let isNerdHUDVisible = comfort.showNerdHUD && !isHUDResting && !isQuickPanelOpen
        let statusToast = osd.activeTopStatusToast(viewModel: viewModel)
        let effectiveSeriesOverlay: ActiveSeriesOverlayKind =
            (viewModel.isPictureReadyForReveal && !isQuickPanelOpen && !viewModel.isScrubbing && viewModel.fatalError == nil)
            ? osd.activeSeriesOverlay
            : .none
        let activeRoomProfile = LunaRoomProfileResolver.resolveDisplayProfile(
            roomLock: comfort.roomProfileLock.lunaRoomLock,
            displayCapabilities: LunaPlaybackEngine.displayCapabilities,
            sessionRoomName: viewModel.activeSession?.roomName ?? sessionStore.roomName,
            sessionHardwareProfile: viewModel.activeSession?.hardwareProfile ?? sessionStore.hardwareProfile
        )
        let panelTransition: AnyTransition = reduceMotion
            ? .opacity
            : .move(edge: .bottom).combined(with: .opacity)

        ZStack {
            LunaTheme.pureBlack.ignoresSafeArea()

            // 0. Hardware / Dual-Layer FEL Video Surface (always mounted behind curtain)
            LunaPlayerSurface(engine: engine)
                .ignoresSafeArea()
                .zIndex(0)

            // 0.2 Held outgoing still frame for seamless source & episode replacement
            if !isPreviewMode {
                LunaStillViewRepresentable(
                    isHeld: viewModel.sessionController.isHoldingOutgoingPicture,
                    onMount: { viewModel.sessionController.attachStillView($0) },
                    onDismantle: { viewModel.sessionController.detachStillView() }
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .zIndex(0.2)
            }

            if isPreviewMode && viewModel.isPictureReadyForReveal && viewModel.fatalError == nil {
                PlayerPreviewBackdropView(client: client, backdropPath: initialRequest.backdropUrl)
                    .ignoresSafeArea()
                    .zIndex(0.5)

                PlayerPreviewSubtitleView(
                    comfort: comfort,
                    activeQuickPanel: osd.activeQuickPanel,
                    isBottomBarShown: isBottomBarShown,
                    isQuickPanelOpen: isQuickPanelOpen,
                    rangeMode: SubtitleDynamicRangeMode(videoFormat: viewModel.videoFormat),
                    roomProfile: activeRoomProfile,
                    isNerdHUDVisible: isNerdHUDVisible,
                    activeSeriesOverlay: effectiveSeriesOverlay,
                    isScrubbing: viewModel.isScrubbing
                )
                .ignoresSafeArea()
                .zIndex(1)
            }

            // 0.8 Bottom bar shade, below the subtitles so they keep full brightness while the bar is up
            if isBottomBarShown && viewModel.isPictureReadyForReveal && viewModel.fatalError == nil {
                PlayerBottomShadeView()
                    .transition(.opacity)
                    .zIndex(0.8)
            }

            // 1. Leaf-isolated Lampelys Subtitle Overlay
            if PlayerOSDVisibilityPolicy.shouldShowSubtitleOverlay(
                hasFatalError: viewModel.fatalError != nil,
                hasSuspendedFatalError: osd.suspendedFatalErrorForPanel != nil,
                isPictureReadyForReveal: viewModel.isPictureReadyForReveal,
                isPreviewMode: isPreviewMode,
                isTransitioningItem: viewModel.isItemTransitionInFlight
            ) {
                SubtitleOverlayView(
                    engine: engine,
                    comfort: comfort,
                    roomProfile: activeRoomProfile,
                    fontRegistry: viewModel.sessionController.embeddedFontRegistry,
                    subtitleDelaySeconds: viewModel.subtitleDelaySeconds,
                    seekGeneration: viewModel.seekGeneration,
                    activeSeekTargetSeconds: viewModel.activeSeekTargetSeconds,
                    isBottomBarVisible: isBottomBarShown,
                    isQuickPanelOpen: isQuickPanelOpen,
                    activeQuickPanel: osd.activeQuickPanel,
                    isNerdHUDVisible: isNerdHUDVisible,
                    activeSeriesOverlay: effectiveSeriesOverlay,
                    isScrubbing: viewModel.isScrubbing
                )
                .ignoresSafeArea()
                .zIndex(1)
            }

            // 1.5 Invisible UIKit Siri Remote Touch & Click Surface (`focusEffect = nil`)
            if shouldEnableCanvasAnchor {
                touchSurfaceLayer(isHUDResting: isHUDResting)
            }

            // 2. Opaque Resolving Curtain (locked until hasFirstFrameReadyForDisplay == true)
            if !viewModel.isPictureReadyForReveal && viewModel.fatalError == nil {
                if osd.suspendedFatalErrorForPanel != nil {
                    PlayerCurtainBackdropView()
                        .transition(.opacity)
                        .zIndex(2)
                } else {
                    ResolvingCurtainView(
                        viewModel: viewModel,
                        initialRequest: effectiveRequest,
                        client: client
                    )
                    .transition(.opacity)
                    .zIndex(2)
                }
            }

            // 3. Optional 1 Hz Isolated Nerd-HUD (top-left, also dims during 12s OLED pause rest)
            if comfort.showNerdHUD && viewModel.isPictureReadyForReveal && !viewModel.isItemTransitionInFlight && !isHUDResting && !isQuickPanelOpen {
                VStack {
                    HStack {
                        NerdHUDView(engine: engine, viewModel: viewModel)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.top, LunaTokens.Layout.safeTop)
                .ignoresSafeArea()
                .transition(.opacity)
                .zIndex(3)
            }

            // 4. Series Continuity Overlays
            if viewModel.isPictureReadyForReveal && !viewModel.isItemTransitionInFlight && !isQuickPanelOpen && !viewModel.isScrubbing && viewModel.fatalError == nil {
                seriesFlowLayer(
                    client: client,
                    isBottomBarShown: isBottomBarShown,
                    isHUDResting: isHUDResting,
                    isQuickPanelOpen: isQuickPanelOpen,
                    isNerdHUDVisible: isNerdHUDVisible,
                    statusToast: statusToast
                )
            }

            // 5. Classic Bottom OSD + Quick Actions + Floating Button-Anchored Popover + Status Pill
            if viewModel.isPictureReadyForReveal && viewModel.fatalError == nil {
                bottomOverlayLayer(
                    effectiveRequest: effectiveRequest,
                    isBottomBarShown: isBottomBarShown,
                    isQuickPanelOpen: isQuickPanelOpen,
                    isNerdHUDVisible: isNerdHUDVisible,
                    statusToast: statusToast,
                    panelTransition: panelTransition
                )
            } else if let activeQuickPanel = osd.activeQuickPanel, viewModel.fatalError == nil {
                PlayerQuickPanelView(
                    viewModel: viewModel,
                    comfort: comfort,
                    tab: activeQuickPanel,
                    triggerFrame: osd.quickActionFrames[activeQuickPanel],
                    canSwitchTabs: false,
                    onKveldslysChanged: {
                        osd.triggerKveldslysPreview()
                    },
                    onClose: { returnFocusToPill in
                        osd.closeQuickPanel(viewModel: viewModel, returnFocusToPill: returnFocusToPill)
                    }
                )
                .transition(panelTransition)
                .zIndex(6)
            }

            if PlayerOSDVisibilityPolicy.subtitlePresentation(
                activeQuickPanel: osd.activeQuickPanel,
                isAdjustingKveldslys: osd.isKveldslysPreviewVisible
            ) == .kveldslysPreviewOnly && viewModel.fatalError == nil {
                KveldslysSubtitlePreviewView(
                    comfort: comfort,
                    rangeMode: SubtitleDynamicRangeMode(videoFormat: viewModel.videoFormat),
                    roomProfile: activeRoomProfile,
                    triggerFrame: osd.quickActionFrames[.subtitles]
                )
                .transition(.opacity)
                .zIndex(6.1)
            }

            // 7. Fatal Error Recovery Overlay
            if let err = viewModel.fatalError {
                fatalErrorLayer(err: err, effectiveRequest: effectiveRequest, client: client)
            }
        }
        .opacity(presentationOpacity)
        .coordinateSpace(name: "playerOSD")
        .onPreferenceChange(QuickActionAnchorFramesKey.self) { frames in
            if !frames.isEmpty && frames != osd.quickActionFrames {
                osd.quickActionFrames = frames
            }
        }
        .focusScope(playerFocusNamespace)
        .animation(LunaFocusStyle.calmEaseOut(duration: 0.28, reduceMotion: reduceMotion), value: viewModel.isPictureReadyForReveal)
        .onChange(of: viewModel.isPictureReadyForReveal) { _, ready in
            if !isPreviewMode && ready && osd.activeQuickPanel == nil && !osd.isQuickActionsModeActive {
                osd.revealBottomBarTemporarily(viewModel: viewModel)
                osd.restoreCanvasFocusSoon()
            }
        }
        .onChange(of: shouldEnableCanvasAnchor) { _, enabled in
            if !isPreviewMode && enabled {
                osd.restoreCanvasFocusSoon()
            }
        }
        .onChange(of: viewModel.isItemTransitionInFlight) { _, inFlight in
            if !isPreviewMode && !inFlight && viewModel.isPictureReadyForReveal &&
                osd.activeQuickPanel == nil && !osd.isQuickActionsModeActive {
                osd.restoreCanvasFocusSoon()
            }
        }
        .onChange(of: viewModel.activeSession?.sessionId) { _, newSessionID in
            osd.syncSeriesSessionChangeIfNeeded(sessionID: newSessionID)
        }
        .onChange(of: viewModel.playbackPhase) { oldPhase, phase in
            osd.handlePlaybackPhaseChange(
                oldPhase: oldPhase,
                newPhase: phase,
                viewModel: viewModel,
                autoPlayNextEpisode: comfort.autoPlayNextEpisode,
                onClosePlayer: { closePlayer() }
            )
        }
        .onPlayPauseCommand { osd.handlePlayPauseCommand(viewModel: viewModel) }
        .onExitCommand { osd.handleExitCommand(viewModel: viewModel) { closePlayer() } }
        .task(id: osd.isAutoHideArmed ? osd.autoHideNonce : 0) {
            await runAutoHideTask()
        }
        .task(id: osd.isPauseRestArmed ? osd.pauseRestNonce : 0) {
            await runPauseRestTask()
        }
        .task(id: osd.isKveldslysPreviewVisible ? osd.kveldslysPreviewNonce : 0) {
            await runKveldslysPreviewAutoHideTask()
        }
        .task(id: osd.canvasRestoreNonce) {
            await runCanvasFocusRestoreTask()
        }
        .onAppear { configureOnAppear(client: client) }
        .onChange(of: scenePhase) { _, phase in viewModel.handleScenePhaseChange(phase) }
        .onChange(of: viewModel.isRestoringFromBackground) { _, restoring in
            if restoring, osd.activeQuickPanel != nil, osd.suspendedFatalErrorForPanel == nil {
                viewModel.flushPendingAudioDelayCommitIfNeeded()
                osd.activeQuickPanel = nil
            }
        }
        .onDisappear { handleDisappear() }
    }
}

@MainActor
private struct LunaStillViewRepresentable: UIViewRepresentable {
    let isHeld: Bool
    let onMount: @MainActor (LunaStillView) -> Void
    let onDismantle: @MainActor () -> Void

    @MainActor
    final class Coordinator {
        var onDismantle: @MainActor () -> Void

        init(onDismantle: @escaping @MainActor () -> Void) {
            self.onDismantle = onDismantle
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onDismantle: onDismantle)
    }

    func makeUIView(context: Context) -> LunaStillView {
        let view = LunaStillView()
        view.videoGravity = .resizeAspect
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        onMount(view)
        view.alpha = isHeld ? 1 : 0
        return view
    }

    func updateUIView(_ uiView: LunaStillView, context: Context) {
        context.coordinator.onDismantle = onDismantle
        uiView.alpha = isHeld ? 1 : 0
    }

    static func dismantleUIView(_ uiView: LunaStillView, coordinator: Coordinator) {
        uiView.alpha = 0
        coordinator.onDismantle()
    }
}
