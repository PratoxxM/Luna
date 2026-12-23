import SwiftUI

extension SeriesFlowOverlays {
    func isTargetStillMounted(_ target: SeriesPromptControl) -> Bool {
        switch target {
        case .skipToPostCredits:
            return activeStingerChapter != nil && !showNextButton && !isResting
        case .playNext, .dismissNext:
            return showNextButton && viewModel.activeSession?.nextEpisode != nil && !isResting
        case .restartFromBeginning:
            return activeResumeStartSeconds != nil && !showNextButton && !isResting
        }
    }

    func clearPromptFocus() {
        autoFocusTarget = nil
        focusedPromptControl = nil
        if isPromptFocused {
            isPromptFocused = false
        }
    }

    func triggerPlayNextEpisode(_ next: TvNextEpisodeSummary) {
        clearPromptFocus()
        showNextButton = false
        isCountdownAllowed = false
        hasActivePrompt = false
        activeOverlayKind = .none
        viewModel.playNextEpisode(next)
    }

    func handleFocusPromptRequest() {
        guard !isResting else { return }
        if activeResumeStartSeconds != nil && !showNextButton {
            requestPromptFocus(.restartFromBeginning)
        } else if showNextButton {
            requestPromptFocus(.playNext)
        } else if activeStingerChapter != nil {
            requestPromptFocus(.skipToPostCredits)
        }
    }

    func requestPromptFocus(_ target: SeriesPromptControl) {
        isPromptFocused = true
        autoFocusTarget = target
        focusedPromptControl = target
        autoFocusNonce &+= 1
    }

    func handleMoveCommand(_ direction: MoveCommandDirection) {
        guard let currentControl = focusedPromptControl else { return }
        let mappedDirection: SeriesPromptMoveDirection
        switch direction {
        case .up: mappedDirection = .up
        case .down: mappedDirection = .down
        case .left: mappedDirection = .left
        case .right: mappedDirection = .right
        @unknown default: return
        }

        let outcome = SeriesFlowPolicy.resolveMove(
            from: currentControl,
            direction: mappedDirection,
            hasActiveResumeBanner: activeResumeStartSeconds != nil && !showNextButton,
            skipStepSeconds: viewModel.comfort.skipStep.stepSeconds
        )

        switch outcome {
        case .focusControl(let nextControl):
            autoFocusTarget = nextControl
            focusedPromptControl = nextControl

        case .silentReturnToCanvas(let dismissResumeBanner):
            clearPromptFocus()
            if dismissResumeBanner { hideResumeBanner(returningFocus: false) }
            onSilentReturnFocusToCanvas()

        case .focusQuickActions(let dismissResumeBanner):
            clearPromptFocus()
            if dismissResumeBanner { hideResumeBanner(returningFocus: false) }
            onFocusQuickActions()

        case .seekRelativeAndReturnToCanvas(let seconds, let dismissResumeBanner):
            clearPromptFocus()
            if dismissResumeBanner { hideResumeBanner(returningFocus: false) }
            onSeekRelative(seconds)

        case .noOp:
            break
        }
    }

    func resetForNewSession() {
        clockBox.reset(initialTime: viewModel.previewPlayheadOverrideSeconds ?? max(0, viewModel.engine.currentTime))
        dismissedNextForSessionID = nil
        handledResumeSessionID = nil
        dismissedStingerChapterIDs.removeAll()
        countdownState.resetForNewSession()
        onSaveCountdownState(countdownState, viewModel.activeSession?.sessionId)
        lastOverlayKind = .none
        autoFocusTarget = nil
        isResumeAutoHideArmed = false
        activeResumeStartSeconds = nil
        activeStingerChapter = nil
        activeStingerTargetSeconds = nil
        showNextButton = false
        isCountdownAllowed = false
        focusedPromptControl = nil
        isPromptFocused = false
        hasActivePrompt = false
        activeOverlayKind = .none
        armResumeBannerIfEligible()
        evaluateContinuityState(at: clockBox.currentTime)
    }

    func handleClockTick(_ t: Double) {
        guard viewModel.previewPlayheadOverrideSeconds == nil else { return }
        guard abs(t - clockBox.currentTime) >= 0.5 || t < 1.0 else { return }
        clockBox.currentTime = t
        let hasContinuityTargets = viewModel.activeSession?.nextEpisode != nil ||
            viewModel.chapters.contains(where: {
                $0.kind == .credits || $0.kind == .postCredits
            })
        guard hasContinuityTargets else { return }
        evaluateContinuityState(at: t)
    }

    // MARK: - Continuity & Stinger Evaluation

    func evaluateContinuityState(at t: Double) {
        let stingerEval = computePostCreditsStinger(at: t)
        let eligible = computeNextEpisodeWindowEligible(at: t)
        clockBox.passiveMediaTracker.update(
            isTrackingActive: eligible && stingerEval == nil,
            currentTime: t,
            isPlaying: viewModel.playbackPhase == .playing
        )

        var nextVisible = computeShouldShowNextEpisodeButton(at: t, isWindowEligible: eligible)
        if let stinger = stingerEval {
            nextVisible = false
            if activeStingerChapter != stinger.chapter || activeStingerTargetSeconds != stinger.target {
                activeStingerChapter = stinger.chapter
                activeStingerTargetSeconds = stinger.target
            }
        } else if activeStingerChapter != nil || activeStingerTargetSeconds != nil {
            activeStingerChapter = nil
            activeStingerTargetSeconds = nil
        }

        if showNextButton != nextVisible {
            showNextButton = nextVisible
        }
        let allowed = nextVisible && computeCountdownAllowed(at: t)
        if isCountdownAllowed != allowed {
            isCountdownAllowed = allowed
        }
        syncOverlayAndPromptFlags()
    }

    private func computePostCreditsStinger(at timeSeconds: Double) -> (chapter: PlaybackChapter, target: Double)? {
        let authoritativeDuration = SeriesFlowEligibility.authoritativeStreamDurationSeconds(
            engineDurationSeconds: viewModel.durationSeconds,
            declaredStreamDurationSeconds: viewModel.activeSession?.stream.declaredDurationSeconds
        )
        guard let target = SeriesFlowEligibility.postCreditsSkipTargetSeconds(
            currentTime: timeSeconds,
            authoritativeDurationSeconds: authoritativeDuration,
            chapters: viewModel.chapters
        ),
        let creditsChapter = viewModel.chapters.first(where: {
            $0.kind == .credits && timeSeconds >= $0.startSeconds && timeSeconds < ($0.endSeconds - 1.5)
        }),
        !dismissedStingerChapterIDs.contains(creditsChapter.id) else {
            return nil
        }
        return (creditsChapter, target)
    }

    func computeNextEpisodeWindowEligible(at timeSeconds: Double) -> Bool {
        guard let session = viewModel.activeSession else { return false }
        let authoritativeDuration = SeriesFlowEligibility.authoritativeStreamDurationSeconds(
            engineDurationSeconds: viewModel.durationSeconds,
            declaredStreamDurationSeconds: session.stream.declaredDurationSeconds
        )
        return SeriesFlowEligibility.shouldShowNextEpisodePrompt(
            hasNextEpisode: session.nextEpisode != nil,
            isDismissedForCurrentSession: dismissedNextForSessionID == session.sessionId,
            currentTime: timeSeconds,
            authoritativeDurationSeconds: authoritativeDuration,
            chapters: viewModel.chapters
        )
    }

    func computeCountdownAllowed(at timeSeconds: Double) -> Bool {
        if viewModel.previewPlayheadOverrideSeconds != nil { return true }
        guard !viewModel.isItemTransitionInFlight,
              !viewModel.sleepTimer.suppressesAutoPlayNextEpisode else { return false }
        return NextEpisodeAutoAdvancePolicy.isCountdownAllowed(
            currentTime: timeSeconds,
            engineDurationSeconds: viewModel.durationSeconds,
            chapters: viewModel.chapters
        )
    }

    func computeShouldShowNextEpisodeButton(at timeSeconds: Double, isWindowEligible: Bool) -> Bool {
        guard isWindowEligible, let session = viewModel.activeSession else { return false }
        let authoritativeDuration = SeriesFlowEligibility.authoritativeStreamDurationSeconds(
            engineDurationSeconds: viewModel.durationSeconds,
            declaredStreamDurationSeconds: session.stream.declaredDurationSeconds
        )
        let remaining = authoritativeDuration - timeSeconds
        let isNextCardFocused = (focusedPromptControl == .playNext || focusedPromptControl == .dismissNext)
        let willCountDown = viewModel.comfort.autoPlayNextEpisode && computeCountdownAllowed(at: timeSeconds)
        if remaining > 30.0,
           !willCountDown,
           !isNextCardFocused,
           !isBottomBarVisible,
           clockBox.passiveMediaTracker.accumulatedMediaSeconds > SeriesFlowEligibility.passiveCreditsDisplayCapSeconds {
            return false
        }
        return true
    }

    // MARK: - Dismissal & Auto-Focus Sync

    func armResumeBannerIfEligible() {
        guard !viewModel.isSwitchingSource else { return }
        let sid = viewModel.activeSession?.sessionId
        guard let seconds = SeriesFlowEligibility.initialResumeBannerSeconds(
            sessionId: sid,
            streamStartPositionSeconds: viewModel.activeSession?.stream.startPositionSeconds,
            requestStartPositionSeconds: viewModel.currentRequest?.startPositionSeconds,
            shownForSessionID: handledResumeSessionID
        ) else {
            return
        }
        handledResumeSessionID = sid
        activeResumeStartSeconds = seconds
        syncOverlayAndPromptFlags()
        scheduleResumeAutoHide(seconds: 4.5)
    }

    func scheduleResumeAutoHide(seconds: TimeInterval) {
        resumeAutoHideSeconds = seconds
        isResumeAutoHideArmed = true
        resumeAutoHideNonce &+= 1
    }

    func hideResumeBanner(returningFocus: Bool, silentFocusReturn: Bool = false) {
        isResumeAutoHideArmed = false
        activeResumeStartSeconds = nil
        if focusedPromptControl == .restartFromBeginning || returningFocus {
            clearPromptFocus()
        }
        syncOverlayAndPromptFlags()
        if returningFocus {
            if silentFocusReturn {
                onSilentReturnFocusToCanvas()
            } else {
                onReturnFocusToCanvas()
            }
        }
    }

    func syncOverlayAndPromptFlags() {
        let hasSkip = (activeStingerChapter != nil)
        let nextKind = ActiveSeriesOverlayKind.resolve(
            showNextEpisodeCard: showNextButton && viewModel.activeSession?.nextEpisode != nil,
            hasActivePostCreditsSkip: hasSkip,
            isResting: isResting
        )
        let prevKind = lastOverlayKind
        if activeOverlayKind != nextKind { activeOverlayKind = nextKind }
        if prevKind != nextKind {
            lastOverlayKind = nextKind
            if let target = SeriesFlowPolicy.autoFocusTargetOnOverlayTransition(
                previousKind: prevKind,
                newKind: nextKind,
                isPlaying: viewModel.playbackPhase == .playing,
                isBottomBarVisible: isBottomBarVisible,
                isResting: isResting,
                isQuickPanelOpen: isQuickPanelOpen,
                isQuickActionsModeActive: isQuickActionsModeActive,
                isScrubbing: viewModel.isScrubbing
            ) {
                requestPromptFocus(target)
            }
        }

        let nextActive = showNextButton || activeResumeStartSeconds != nil || hasSkip
        if hasActivePrompt != nextActive { hasActivePrompt = nextActive }
    }

    func dismissCurrentPrompt() {
        clearPromptFocus()
        if activeResumeStartSeconds != nil && !showNextButton {
            hideResumeBanner(returningFocus: true)
            return
        }
        if showNextButton, let sid = viewModel.activeSession?.sessionId {
            countdownState.cancelForSession()
            dismissedNextForSessionID = sid
            showNextButton = false
            isCountdownAllowed = false
        } else if let stinger = activeStingerChapter {
            dismissedStingerChapterIDs.insert(stinger.id)
            activeStingerChapter = nil
            activeStingerTargetSeconds = nil
        }
        syncOverlayAndPromptFlags()
        onSilentReturnFocusToCanvas()
    }
}
