import SwiftUI
import LunaEngine

/// Isolated leaf view for series & movie continuity («Hopp til etter rulletekst»,
/// «Neste episode» & «Start på nytt»).
///
/// - Automatically focuses newly revealed bottom-right prompts (`Hopp til etter rulletekst` / `Neste episode`)
///   during normal playback for 1-click Center activation, while never auto-focusing `Start på nytt`.
/// - Keeps the `10 → 0 s` `Neste episode` countdown completely isolated inside `@State` (`0 Hz` on `PlayerContainerView`).
struct SeriesFlowOverlays: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewModel: PlayerViewModel
    var client: LunaCoreClient? = nil
    let isBottomBarVisible: Bool
    var isResting: Bool = false
    var isQuickPanelOpen: Bool = false
    var isQuickActionsModeActive: Bool = false
    var hasTopStatusToast: Bool = false
    var isNerdHUDVisible: Bool = false
    @Binding var activeOverlayKind: ActiveSeriesOverlayKind
    @Binding var hasActivePrompt: Bool
    @Binding var isPromptFocused: Bool
    @Binding var dismissedNextForSessionID: String?
    @Binding var dismissedStingerChapterIDs: Set<String>
    @Binding var handledResumeSessionID: String?
    let dismissNonce: Int
    var focusPromptNonce: Int = 0
    var clearFocusNonce: Int = 0
    var onLoadCountdownState: (String?) -> NextEpisodeCountdownState = { _ in NextEpisodeCountdownState() }
    var onSaveCountdownState: (NextEpisodeCountdownState, String?) -> Void = { _, _ in }
    var onReturnFocusToCanvas: () -> Void = {}
    var onSilentReturnFocusToCanvas: () -> Void = {}
    var onFocusQuickActions: () -> Void = {}
    var onSeekRelative: (Double) -> Void = { _ in }

    @FocusState var focusedPromptControl: SeriesPromptControl?
    @State var clockBox = SeriesFlowClockBox()
    @State var activeStingerChapter: PlaybackChapter?
    @State var activeStingerTargetSeconds: Double?
    @State var showNextButton: Bool = false
    @State var isCountdownAllowed: Bool = false
    @State var countdownState = NextEpisodeCountdownState()
    @State var lastOverlayKind: ActiveSeriesOverlayKind = .none
    @State var autoFocusTarget: SeriesPromptControl?
    @State var autoFocusNonce: Int = 0
    @State var activeResumeStartSeconds: Double?
    @State var isResumeAutoHideArmed: Bool = false
    @State var resumeAutoHideNonce: Int = 0
    @State var resumeAutoHideSeconds: TimeInterval = 4.5

    var body: some View {
        withLifecycleObservers(
            withPromptObservers(overlayCanvas)
        )
    }

    nonisolated static func resumeBannerAlignment(isNerdHUDVisible: Bool) -> Alignment {
        isNerdHUDVisible ? .topTrailing : .top
    }

    private var initialCountdownStartSeconds: Int {
        viewModel.previewPlayheadOverrideSeconds != nil
            ? 7
            : SeriesFlowPolicy.nextEpisodeCountdownStartSeconds
    }

    @ViewBuilder
    private var overlayCanvas: some View {
        let resumeSecs = showNextButton ? nil : activeResumeStartSeconds
        let resumeTopPad = hasTopStatusToast
            ? SeriesResumeBannerView.shiftedBelowStatusToastTopPadding
            : SeriesResumeBannerView.standardTopPadding
        let cardTransition: AnyTransition = reduceMotion
            ? .opacity
            : .scale(scale: 0.94).combined(with: .opacity)

        ZStack {
            if let resumeSecs {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        if isNerdHUDVisible {
                            Spacer(minLength: 0)
                        }
                        SeriesResumeBannerView(
                            seconds: resumeSecs,
                            focusBinding: $focusedPromptControl
                        ) {
                            hideResumeBanner(returningFocus: true)
                            viewModel.seekToPosition(0, exact: true)
                        }
                    }
                    .padding(.top, resumeTopPad)
                    .padding(.horizontal, LunaTheme.horizontalGutter)
                    .animation(LunaFocusStyle.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: hasTopStatusToast)
                    .animation(LunaFocusStyle.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: isNerdHUDVisible)
                    .transition(cardTransition)
                    Spacer(minLength: 0)
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: Self.resumeBannerAlignment(isNerdHUDVisible: isNerdHUDVisible)
                )
                .ignoresSafeArea()
            }

            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    if showNextButton, let next = viewModel.activeSession?.nextEpisode {
                        SeriesNextEpisodeCardView(
                            next: next,
                            seriesTitle: viewModel.activeSession?.item.seriesTitle,
                            client: client ?? viewModel.activeClient,
                            autoPlayEnabled: viewModel.comfort.autoPlayNextEpisode,
                            remainingCountdownSeconds: isCountdownAllowed ? countdownState.remainingSeconds : nil,
                            focusBinding: $focusedPromptControl,
                            onPlayNow: {
                                triggerPlayNextEpisode(next)
                            },
                            onDismiss: {
                                dismissCurrentPrompt()
                            }
                        )
                        .transition(cardTransition)
                    } else if let stingerChapter = activeStingerChapter,
                              let stingerTarget = activeStingerTargetSeconds {
                        SeriesSkipPromptPillView(
                            chapter: stingerChapter,
                            isPromptFocused: focusedPromptControl == .skipToPostCredits,
                            labelOverride: LunaCopy.skipToPostCreditsTitle,
                            focusBinding: $focusedPromptControl
                        ) {
                            dismissedStingerChapterIDs.insert(stingerChapter.id)
                            activeStingerChapter = nil
                            activeStingerTargetSeconds = nil
                            clearPromptFocus()
                            syncOverlayAndPromptFlags()
                            onReturnFocusToCanvas()
                            viewModel.seekToPosition(stingerTarget, exact: true)
                        }
                        .transition(cardTransition)
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.bottom, isBottomBarVisible ? 304 : 60)
            }
        }
        .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: showNextButton)
        .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: activeStingerChapter?.id)
        .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: resumeSecs != nil)
        .opacity(isResting ? 0 : 1)
        .allowsHitTesting(!isResting)
        .disabled(isResting)
    }

    private func withPromptObservers<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: focusedPromptControl) { _, newFocus in
                isPromptFocused = (newFocus != nil)
                if newFocus == .restartFromBeginning {
                    scheduleResumeAutoHide(seconds: 6.0)
                }
                evaluateContinuityState(at: clockBox.currentTime)
            }
            .onChange(of: focusPromptNonce) { _, _ in
                handleFocusPromptRequest()
            }
            .onChange(of: clearFocusNonce) { _, nonce in
                guard nonce > 0 else { return }
                clearPromptFocus()
            }
            .onChange(of: isResting) { _, resting in
                if resting {
                    clearPromptFocus()
                }
                syncOverlayAndPromptFlags()
            }
            .onChange(of: isCountdownAllowed) { _, allowed in
                if allowed {
                    countdownState.beginIfNeeded(
                        autoPlayEnabled: viewModel.comfort.autoPlayNextEpisode,
                        startSeconds: initialCountdownStartSeconds
                    )
                } else {
                    countdownState.hideWithoutCancellingSession()
                }
            }
            .onChange(of: showNextButton) { _, visible in
                if !visible {
                    countdownState.hideWithoutCancellingSession()
                    if focusedPromptControl == .playNext || focusedPromptControl == .dismissNext {
                        clearPromptFocus()
                        onReturnFocusToCanvas()
                    }
                }
                syncOverlayAndPromptFlags()
            }
            .onChange(of: viewModel.comfort.autoPlayNextEpisode) { _, enabled in
                if isCountdownAllowed {
                    countdownState.beginIfNeeded(
                        autoPlayEnabled: enabled,
                        startSeconds: initialCountdownStartSeconds
                    )
                }
            }
            .onChange(of: activeStingerChapter?.id) { _, newID in
                if newID == nil && focusedPromptControl == .skipToPostCredits {
                    clearPromptFocus()
                    onReturnFocusToCanvas()
                }
                syncOverlayAndPromptFlags()
            }
            .onMoveCommand(perform: handleMoveCommand)
            .onChange(of: dismissNonce) { _, _ in
                dismissCurrentPrompt()
            }
            .task(id: autoFocusNonce) {
                guard autoFocusNonce > 0, let target = autoFocusTarget, !isResting else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                if isTargetStillMounted(target), focusedPromptControl != target {
                    focusedPromptControl = target
                }
                for delayNs: UInt64 in [16_000_000, 48_000_000] {
                    try? await Task.sleep(nanoseconds: delayNs)
                    guard !Task.isCancelled, autoFocusTarget == target, isTargetStillMounted(target) else { return }
                    if focusedPromptControl != target {
                        focusedPromptControl = target
                    } else {
                        return
                    }
                }
            }
            .task(id: isCountdownAllowed ? "\(viewModel.activeSession?.sessionId ?? "")#\(viewModel.comfort.autoPlayNextEpisode)" : "off") {
                guard isCountdownAllowed, viewModel.comfort.autoPlayNextEpisode else { return }
                if viewModel.previewPlayheadOverrideSeconds != nil {
                    countdownState.beginIfNeeded(autoPlayEnabled: true, startSeconds: initialCountdownStartSeconds)
                    return
                }
                countdownState.beginIfNeeded(autoPlayEnabled: true, startSeconds: initialCountdownStartSeconds)
                while !Task.isCancelled && isCountdownAllowed {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, isCountdownAllowed, let next = viewModel.activeSession?.nextEpisode else {
                        return
                    }
                    let shouldAdvance = countdownState.tickOneSecond(
                        autoPlayEnabled: viewModel.comfort.autoPlayNextEpisode,
                        isPlaying: viewModel.playbackPhase == .playing,
                        isQuickPanelOpen: isQuickPanelOpen,
                        isScrubbing: viewModel.isScrubbing,
                        isQuickActionsModeActive: isQuickActionsModeActive,
                        isSwitchingSource: viewModel.isSwitchingSource
                    )
                    if shouldAdvance {
                        triggerPlayNextEpisode(next)
                        return
                    }
                }
            }
    }

    private func withLifecycleObservers<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: countdownState) { _, updatedCountdown in
                onSaveCountdownState(updatedCountdown, viewModel.activeSession?.sessionId)
            }
            .onAppear {
                clockBox.currentTime = viewModel.previewPlayheadOverrideSeconds ?? max(0, viewModel.engine.currentTime)
                countdownState = onLoadCountdownState(viewModel.activeSession?.sessionId)
                armResumeBannerIfEligible()
                evaluateContinuityState(at: clockBox.currentTime)
            }
            .onChange(of: isBottomBarVisible) { _, _ in
                evaluateContinuityState(at: clockBox.currentTime)
            }
            .onChange(of: viewModel.chapters) { _, _ in
                evaluateContinuityState(at: clockBox.currentTime)
            }
            .onChange(of: viewModel.durationSeconds) { _, _ in
                evaluateContinuityState(at: clockBox.currentTime)
            }
            .onChange(of: viewModel.sleepTimer.selection) { _, _ in
                evaluateContinuityState(at: clockBox.currentTime)
            }
            .onChange(of: viewModel.playbackPhase) { _, _ in
                evaluateContinuityState(at: clockBox.currentTime)
            }
            .onChange(of: viewModel.activeSession?.sessionId) { _, _ in
                resetForNewSession()
            }
            .task(id: isResumeAutoHideArmed ? resumeAutoHideNonce : 0) {
                guard isResumeAutoHideArmed, resumeAutoHideNonce > 0 else { return }
                let targetSeconds = resumeAutoHideSeconds
                var elapsedPlayingSeconds: Double = 0
                let sliceSeconds: Double = 0.25
                let sliceNs = UInt64(sliceSeconds * 1_000_000_000)
                while !Task.isCancelled && isResumeAutoHideArmed && elapsedPlayingSeconds < targetSeconds {
                    try? await Task.sleep(nanoseconds: sliceNs)
                    guard !Task.isCancelled, isResumeAutoHideArmed else { return }
                    if viewModel.playbackPhase == .playing &&
                        !viewModel.isItemTransitionInFlight &&
                        focusedPromptControl != .restartFromBeginning {
                        elapsedPlayingSeconds += sliceSeconds
                    }
                }
                guard !Task.isCancelled, isResumeAutoHideArmed else { return }
                let wasFocused = (focusedPromptControl == .restartFromBeginning)
                hideResumeBanner(returningFocus: wasFocused, silentFocusReturn: true)
            }
            .onReceive(viewModel.engine.clock.currentTimePublisher, perform: handleClockTick)
            .onDisappear {
                onSaveCountdownState(countdownState, viewModel.activeSession?.sessionId)
                isResumeAutoHideArmed = false
                activeResumeStartSeconds = nil
                autoFocusTarget = nil
                focusedPromptControl = nil
                isPromptFocused = false
                hasActivePrompt = false
                activeOverlayKind = .none
            }
    }
}

@MainActor
final class SeriesFlowClockBox {
    var currentTime: Double = 0
    var passiveMediaTracker = SeriesFlowPassiveMediaTracker()

    func reset(initialTime: Double) {
        currentTime = initialTime
        passiveMediaTracker.reset()
    }
}
