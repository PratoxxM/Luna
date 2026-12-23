import Foundation
import LunaEngineCore
import XCTest
@testable import LunaCore

final class SeriesFlowAndCurtainPolicyTests: XCTestCase {
    // MARK: - SeriesFlowPolicy Directional Matrix, Auto-Focus & 10s Countdown

    func testSeriesFlowDirectionalMatrixAutoFocusAndCountdown() {
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .playNext, direction: .right), .focusControl(.dismissNext))
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .playNext, direction: .left), .seekRelativeAndReturnToCanvas(seconds: -10, dismissResumeBanner: false))
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .playNext, direction: .down), .focusQuickActions(dismissResumeBanner: false))
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .dismissNext, direction: .left), .focusControl(.playNext))
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .dismissNext, direction: .right), .noOp)
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .skipToPostCredits, direction: .right, hasActiveResumeBanner: true), .seekRelativeAndReturnToCanvas(seconds: 10, dismissResumeBanner: true))
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .playNext, direction: .left, skipStepSeconds: 15), .seekRelativeAndReturnToCanvas(seconds: -15, dismissResumeBanner: false))
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .skipToPostCredits, direction: .right, hasActiveResumeBanner: false, skipStepSeconds: 30), .seekRelativeAndReturnToCanvas(seconds: 30, dismissResumeBanner: false))
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .restartFromBeginning, direction: .left, skipStepSeconds: 30), .seekRelativeAndReturnToCanvas(seconds: -30, dismissResumeBanner: true))
        XCTAssertEqual(SeriesFlowPolicy.resolveMove(from: .restartFromBeginning, direction: .down), .silentReturnToCanvas(dismissResumeBanner: false))

        XCTAssertEqual(ActiveSeriesOverlayKind.resolve(showNextEpisodeCard: true, hasActivePostCreditsSkip: true, isResting: false), .nextEpisodeCard)
        XCTAssertEqual(ActiveSeriesOverlayKind.resolve(showNextEpisodeCard: true, hasActivePostCreditsSkip: true, isResting: true), .none)
        XCTAssertEqual(ActiveSeriesOverlayKind.resolve(showNextEpisodeCard: false, hasActivePostCreditsSkip: true, isResting: false), .skipPrompt)

        XCTAssertEqual(
            SeriesFlowPolicy.autoFocusTargetOnOverlayTransition(
                previousKind: .none, newKind: .skipPrompt, isPlaying: true, isBottomBarVisible: false,
                isResting: false, isQuickPanelOpen: false, isQuickActionsModeActive: false, isScrubbing: false
            ),
            .skipToPostCredits
        )
        XCTAssertNil(
            SeriesFlowPolicy.autoFocusTargetOnOverlayTransition(
                previousKind: .none, newKind: .nextEpisodeCard, isPlaying: false, isBottomBarVisible: false,
                isResting: false, isQuickPanelOpen: false, isQuickActionsModeActive: false, isScrubbing: false
            )
        )

        var state = NextEpisodeCountdownState()
        state.beginIfNeeded(autoPlayEnabled: true)
        XCTAssertEqual(SeriesFlowPolicy.primaryNextButtonTitle(autoPlayEnabled: true, remainingSeconds: state.remainingSeconds), "Spill nå · 10 s")
        XCTAssertEqual(SeriesFlowPolicy.nextEpisodeCountdownFillProgress(autoPlayEnabled: true, remainingSeconds: 10), 0.0, accuracy: 0.001)
        XCTAssertEqual(SeriesFlowPolicy.nextEpisodeCountdownFillProgress(autoPlayEnabled: true, remainingSeconds: 7), 0.3, accuracy: 0.001)
        XCTAssertEqual(SeriesFlowPolicy.nextEpisodeCountdownFillProgress(autoPlayEnabled: true, remainingSeconds: 0), 1.0, accuracy: 0.001)
        XCTAssertEqual(SeriesFlowPolicy.nextEpisodeCountdownFillProgress(autoPlayEnabled: false, remainingSeconds: 5), 0.0, accuracy: 0.001)
        XCTAssertEqual(SeriesFlowPolicy.nextEpisodeCountdownFillProgress(autoPlayEnabled: true, remainingSeconds: nil), 0.0, accuracy: 0.001)
        XCTAssertFalse(state.tickOneSecond(autoPlayEnabled: true, isPlaying: false, isQuickPanelOpen: false, isScrubbing: false, isQuickActionsModeActive: false, isSwitchingSource: false))
        for expected in stride(from: 9, through: 1, by: -1) {
            XCTAssertFalse(state.tickOneSecond(autoPlayEnabled: true, isPlaying: true, isQuickPanelOpen: false, isScrubbing: false, isQuickActionsModeActive: false, isSwitchingSource: false))
            XCTAssertEqual(state.remainingSeconds, expected)
        }
        XCTAssertTrue(state.tickOneSecond(autoPlayEnabled: true, isPlaying: true, isQuickPanelOpen: false, isScrubbing: false, isQuickActionsModeActive: false, isSwitchingSource: false))
        XCTAssertFalse(state.tickOneSecond(autoPlayEnabled: true, isPlaying: true, isQuickPanelOpen: false, isScrubbing: false, isQuickActionsModeActive: false, isSwitchingSource: false))

        state.cancelForSession()
        XCTAssertFalse(SeriesFlowPolicy.shouldAutoPlayNextEpisodeOnEnded(autoPlayEnabled: true, hasNextEpisode: true, activeSessionID: "s1", dismissedNextForSessionID: "s1"))
    }

    // MARK: - SeriesFlowEligibility: Duration, Resume Banner, Credits Prompt & Post-Credits Stingers

    func testAutomaticEpisodeChangeOnlyNearTheRealEndOfTheFile() {
        // Credits → «Next on» → credits: the card may show early, the countdown must not run.
        let chapters = [
            PlaybackChapter(id: "c1", index: 0, title: "End Credits", startSeconds: 3969, endSeconds: 4057, kind: .credits),
            PlaybackChapter(id: "n", index: 1, title: "Next on", startSeconds: 4057, endSeconds: 4197, kind: .chapter),
            PlaybackChapter(id: "c2", index: 2, title: "End Credits", startSeconds: 4197, endSeconds: 4497.5, kind: .credits),
        ]
        func allowed(_ time: Double, _ list: [PlaybackChapter] = chapters, duration: Double = 4497.5) -> Bool {
            NextEpisodeAutoAdvancePolicy.isCountdownAllowed(currentTime: time, engineDurationSeconds: duration, chapters: list)
        }
        XCTAssertFalse(allowed(4030))
        XCTAssertFalse(allowed(4200), "Five minutes of credits left")
        XCTAssertTrue(allowed(4460))
        XCTAssertFalse(allowed(4020, duration: 4060), "Non-credits material follows these credits")
        XCTAssertFalse(allowed(4470, []), "Unmarked endings wait until the countdown ends with the file")
        XCTAssertTrue(allowed(4486, []))
        XCTAssertFalse(allowed(4460, duration: 0), "Declared runtime never drives an automatic change")

        XCTAssertTrue(NextEpisodeAutoAdvancePolicy.isPrematureEnd(lastPositionSeconds: 2300, engineDurationSeconds: 2700))
        XCTAssertFalse(NextEpisodeAutoAdvancePolicy.isPrematureEnd(lastPositionSeconds: 2695, engineDurationSeconds: 2700))
        XCTAssertFalse(NextEpisodeAutoAdvancePolicy.isPrematureEnd(lastPositionSeconds: 2695, engineDurationSeconds: 2700, declaredDurationSeconds: 3600))
        XCTAssertFalse(NextEpisodeAutoAdvancePolicy.isPrematureEnd(lastPositionSeconds: 10, engineDurationSeconds: 0))
    }

    func testSleepTimerRowStepsThroughItsChoices() {
        XCTAssertEqual(SleepTimerOption.off.next(includesAfterEpisode: true), .minutes15)
        XCTAssertEqual(SleepTimerOption.minutes60.next(includesAfterEpisode: true), .afterEpisode)
        XCTAssertEqual(SleepTimerOption.minutes60.next(includesAfterEpisode: false), .off)
        XCTAssertEqual(SleepTimerOption.afterEpisode.next(includesAfterEpisode: false), .off)
    }

    func testSeriesFlowEligibilityDurationResumeCreditsAndStingers() throws {
        XCTAssertEqual(SeriesFlowEligibility.authoritativeStreamDurationSeconds(engineDurationSeconds: 2642.5, declaredStreamDurationSeconds: 2640.0), 2642.5)
        XCTAssertEqual(SeriesFlowEligibility.authoritativeStreamDurationSeconds(engineDurationSeconds: 0, declaredStreamDurationSeconds: 2640.0), 2640.0)
        XCTAssertEqual(SeriesFlowEligibility.authoritativeStreamDurationSeconds(engineDurationSeconds: -1, declaredStreamDurationSeconds: 0), 0)

        XCTAssertNil(SeriesFlowEligibility.initialResumeBannerSeconds(sessionId: nil, streamStartPositionSeconds: 1200, requestStartPositionSeconds: 1200, shownForSessionID: nil))
        XCTAssertNil(SeriesFlowEligibility.initialResumeBannerSeconds(sessionId: "s1", streamStartPositionSeconds: 10, requestStartPositionSeconds: nil, shownForSessionID: nil))
        XCTAssertEqual(SeriesFlowEligibility.initialResumeBannerSeconds(sessionId: "s1", streamStartPositionSeconds: 1390, requestStartPositionSeconds: 600, shownForSessionID: nil), 1390)
        XCTAssertNil(SeriesFlowEligibility.initialResumeBannerSeconds(sessionId: "s1", streamStartPositionSeconds: 1390, requestStartPositionSeconds: 1390, shownForSessionID: "s1"))

        // Multi-minute credits window & bogus early/mid credits rejection
        let longCredits: [PlaybackChapter] = [
            PlaybackChapter(id: "early", index: 0, title: "Outro", startSeconds: 45, endSeconds: 90, kind: .credits),
            PlaybackChapter(id: "mid", index: 1, title: "Outro", startSeconds: 1400, endSeconds: 1500, kind: .credits),
            PlaybackChapter(id: "main", index: 2, title: "End Credits", startSeconds: 2280, endSeconds: 2640, kind: .credits),
            PlaybackChapter(id: "stinger", index: 3, title: "Preview", startSeconds: 2640, endSeconds: 2700, kind: .chapter),
        ]
        XCTAssertFalse(SeriesFlowEligibility.shouldShowNextEpisodePrompt(hasNextEpisode: true, isDismissedForCurrentSession: false, currentTime: 1450, authoritativeDurationSeconds: 2700, chapters: longCredits))
        XCTAssertTrue(SeriesFlowEligibility.shouldShowNextEpisodePrompt(hasNextEpisode: true, isDismissedForCurrentSession: false, currentTime: 2280, authoritativeDurationSeconds: 2700, chapters: longCredits))
        XCTAssertFalse(SeriesFlowEligibility.shouldShowNextEpisodePrompt(hasNextEpisode: true, isDismissedForCurrentSession: false, currentTime: 2650, authoritativeDurationSeconds: 2700, chapters: longCredits))
        XCTAssertTrue(SeriesFlowEligibility.shouldShowNextEpisodePrompt(hasNextEpisode: true, isDismissedForCurrentSession: false, currentTime: 2685, authoritativeDurationSeconds: 2700, chapters: []))

        // Post-credits stinger skip: explicit trailing, overlapping mid-credits, implicit >= 25s tail & terminal credits
        let trailing = [
            PlaybackChapter(id: "cr", index: 0, title: "Rulletekst", startSeconds: 6000, endSeconds: 6240, kind: .credits),
            PlaybackChapter(id: "st", index: 1, title: "Etter rulletekst", startSeconds: 6240, endSeconds: 6310, kind: .postCredits),
        ]
        XCTAssertEqual(SeriesFlowEligibility.postCreditsSkipTargetSeconds(currentTime: 6050, authoritativeDurationSeconds: 6320, chapters: trailing), 6240)
        XCTAssertNil(SeriesFlowEligibility.postCreditsSkipTargetSeconds(currentTime: 6245, authoritativeDurationSeconds: 6320, chapters: trailing))
        // Suppress Next Episode prompt inside .postCredits stinger until <= 8 s remaining
        XCTAssertFalse(SeriesFlowEligibility.shouldShowNextEpisodePrompt(hasNextEpisode: true, isDismissedForCurrentSession: false, currentTime: 6300, authoritativeDurationSeconds: 6320, chapters: trailing))
        XCTAssertTrue(SeriesFlowEligibility.shouldShowNextEpisodePrompt(hasNextEpisode: true, isDismissedForCurrentSession: false, currentTime: 6305, authoritativeDurationSeconds: 6312, chapters: trailing))

        let midStingerProbes = try JSONDecoder().decode([TvProbeChapter].self, from: Data(#"""
        [{"id":"m","title":"Ch 1","startSeconds":0,"endSeconds":6000,"kind":"chapter"},{"id":"cr","title":"End Credits","startSeconds":6000,"endSeconds":6320,"kind":"credits"},{"id":"ps","title":"Mid-Credits Stinger","startSeconds":6200,"endSeconds":6260,"kind":"post_credits"}]
        """#.utf8))
        let midMerged = PlaybackChapter.mergeRaw(probeChapters: midStingerProbes, engineChapters: [], mediaDuration: 6320)
        XCTAssertEqual(SeriesFlowEligibility.postCreditsSkipTargetSeconds(currentTime: 6020, authoritativeDurationSeconds: 6320, chapters: midMerged), 6200)
        XCTAssertNil(SeriesFlowEligibility.postCreditsSkipTargetSeconds(currentTime: 6200, authoritativeDurationSeconds: 6320, chapters: midMerged))

        let implicitTail = [PlaybackChapter(id: "imp", index: 0, title: "End Credits", startSeconds: 5900, endSeconds: 6150, kind: .credits)]
        XCTAssertEqual(SeriesFlowEligibility.postCreditsSkipTargetSeconds(currentTime: 5950, authoritativeDurationSeconds: 6175, chapters: implicitTail), 6150)
        XCTAssertNil(SeriesFlowEligibility.postCreditsSkipTargetSeconds(currentTime: 5950, authoritativeDurationSeconds: 6174.9, chapters: implicitTail))
        XCTAssertNil(SeriesFlowEligibility.postCreditsSkipTargetSeconds(currentTime: .nan, authoritativeDurationSeconds: 6175, chapters: implicitTail))
    }

    // MARK: - SubtitleOverlayLayout, PlayerOSDVisibilityPolicy, PlayerStartupState & Curtain Watchdog

    @MainActor
    func testSubtitleLayoutOSDVisibilityStartupStateAndCurtainWatchdog() {
        let clean = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: false, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .none)
        XCTAssertEqual(clean.bottomInset, 74)
        XCTAssertFalse(clean.relocateToTop)

        let cinemaLow = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: false, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .none, placementMode: .cinemaLow)
        XCTAssertEqual(cinemaLow.bottomInset, 28)
        XCTAssertFalse(cinemaLow.relocateToTop)

        let cinemaLowWithBar = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: true, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .none, placementMode: .cinemaLow)
        XCTAssertEqual(cinemaLowWithBar.bottomInset, 320)

        let cinemaLowWithHud = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: false, isQuickPanelOpen: false, isNerdHUDVisible: true, activeSeriesOverlay: .none, placementMode: .cinemaLow)
        XCTAssertEqual(cinemaLowWithHud.topInset, 440)
        XCTAssertEqual(cinemaLowWithHud.bottomInset, 28)
        XCTAssertFalse(cinemaLowWithHud.relocateToTop)

        let cinemaLowBarSkipHud = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: true, isQuickPanelOpen: false, isNerdHUDVisible: true, activeSeriesOverlay: .skipPrompt, placementMode: .cinemaLow)
        XCTAssertTrue(cinemaLowBarSkipHud.relocateToTop)
        XCTAssertEqual(cinemaLowBarSkipHud.topInset, 440)
        XCTAssertEqual(cinemaLowBarSkipHud.bottomInset, 0)

        let skip = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: false, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .skipPrompt, placementMode: .cinemaLow)
        XCTAssertEqual(skip.bottomInset, 168)
        let next = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: false, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .nextEpisodeCard)
        XCTAssertEqual(next.bottomInset, 300)

        let qpWithHud = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: true, isQuickPanelOpen: true, isNerdHUDVisible: true, activeSeriesOverlay: .none)
        XCTAssertTrue(qpWithHud.relocateToTop)
        XCTAssertEqual(qpWithHud.leadingInset, 856)

        let scrubbing = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: true, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .none, isScrubbing: true)
        XCTAssertFalse(scrubbing.relocateToTop)
        XCTAssertEqual(scrubbing.bottomInset, SubtitleOverlayLayout.scrubBottomInset)
        XCTAssertEqual(scrubbing.bottomInset, 432)

        let outline100 = SubtitleOverlayLayout.SubtitleOutlineStyle.resolve(preset: .white100, rangeMode: .hdr10)
        let outline75 = SubtitleOverlayLayout.SubtitleOutlineStyle.resolve(preset: .warm75, rangeMode: .hdr10)
        let outline60 = SubtitleOverlayLayout.SubtitleOutlineStyle.resolve(preset: .warm60, rangeMode: .hdr10)
        let outline50 = SubtitleOverlayLayout.SubtitleOutlineStyle.resolve(preset: .soft50, rangeMode: .hdr10)
        XCTAssertGreaterThan(outline100.strokeAlpha, outline75.strokeAlpha)
        XCTAssertGreaterThan(outline75.strokeAlpha, outline60.strokeAlpha)
        XCTAssertGreaterThan(outline60.strokeAlpha, outline50.strokeAlpha)
        XCTAssertGreaterThan(outline100.strokeWidthPercent, outline75.strokeWidthPercent)
        XCTAssertGreaterThan(outline75.strokeWidthPercent, outline60.strokeWidthPercent)
        XCTAssertGreaterThan(outline60.strokeWidthPercent, outline50.strokeWidthPercent)

        XCTAssertEqual(PlayerOSDVisibilityPolicy.pausedIdleRestSeconds, 12.0)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.subtitlePopoverFadeDurationSeconds, 0.18, accuracy: 0.001)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.subtitlePresentation(activeQuickPanel: nil, isAdjustingKveldslys: false), .liveVisible)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.subtitlePresentation(activeQuickPanel: .audio, isAdjustingKveldslys: false), .hiddenBehindPopover)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.subtitlePresentation(activeQuickPanel: .source, isAdjustingKveldslys: false), .hiddenBehindPopover)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.subtitlePresentation(activeQuickPanel: .picture, isAdjustingKveldslys: false), .hiddenBehindPopover)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.subtitlePresentation(activeQuickPanel: .subtitles, isAdjustingKveldslys: false), .hiddenBehindPopover)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.subtitlePresentation(activeQuickPanel: .subtitles, isAdjustingKveldslys: true), .kveldslysPreviewOnly)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.liveSubtitleOpacity(activeQuickPanel: nil), 1.0, accuracy: 0.001)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.liveSubtitleOpacity(activeQuickPanel: .audio), 0.0, accuracy: 0.001)
        XCTAssertEqual(PlayerOSDVisibilityPolicy.liveSubtitleOpacity(activeQuickPanel: .subtitles, isAdjustingKveldslys: true), 0.0, accuracy: 0.001)
        XCTAssertTrue(PlayerOSDVisibilityPolicy.shouldRestAmbientPlayerHUD(isPaused: true, isPausedOSDResting: true, isScrubbing: false, isQuickPanelOpen: false))
        XCTAssertFalse(PlayerOSDVisibilityPolicy.shouldRestAmbientPlayerHUD(isPaused: true, isPausedOSDResting: true, isScrubbing: false, isQuickPanelOpen: true))
        XCTAssertFalse(PlayerOSDVisibilityPolicy.shouldShowSubtitleOverlay(hasFatalError: true, hasSuspendedFatalError: false, isPictureReadyForReveal: true))

        let startup = PlayerStartupState()
        startup.updateEngineStartupFraction(0.642)
        XCTAssertEqual(startup.engineStartupPercentBucket, 64)
        startup.updateEngineStartupFraction(1.4)
        XCTAssertEqual(startup.engineStartupPercentBucket, 100)
        startup.updateEngineStartupFraction(-0.2)
        XCTAssertEqual(startup.engineStartupPercentBucket, 0)

        // Curtain warm-start 180 ms grace vs immediate cold/HDMI display switch + 280/450 ms fade timings
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.warmStartGraceNanoseconds, 180_000_000)
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.curtainEntranceFadeDurationSeconds, 0.28, accuracy: 0.001)
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.curtainExitFadeDurationSeconds, 0.45, accuracy: 0.001)
        XCTAssertTrue(PlaybackCurtainPresentationPolicy.shouldHoldSilentBlackGrace(hasWarmPreparedSession: true, isAwaitingDisplaySwitch: false, graceElapsed: false))
        XCTAssertTrue(PlaybackCurtainPresentationPolicy.shouldShowCurtainContent(hasWarmPreparedSession: false, isAwaitingDisplaySwitch: false, graceElapsed: false))
        XCTAssertTrue(PlaybackCurtainPresentationPolicy.shouldShowCurtainContent(hasWarmPreparedSession: true, isAwaitingDisplaySwitch: true, graceElapsed: false))
        XCTAssertFalse(PlaybackCurtainPresentationPolicy.showsTechnicalSourcePill)
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.statusLineText(resolveStageLabel: "Klargjør Dolby Vision…", isResolving: true, isSwitchingSource: false, hasFirstFrameReadyForDisplay: false, isAwaitingDisplaySwitch: false, isRestoringFromBackground: false), "Klargjør Dolby Vision…")
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.statusLineText(resolveStageLabel: "  ", isResolving: true, isSwitchingSource: false, hasFirstFrameReadyForDisplay: false, isAwaitingDisplaySwitch: false, isRestoringFromBackground: false), "Klargjør avspilling…")
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.statusLineText(resolveStageLabel: "", isResolving: false, isSwitchingSource: true, hasFirstFrameReadyForDisplay: false, isAwaitingDisplaySwitch: false, isRestoringFromBackground: false), "Bytter utgave…")
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.statusLineText(resolveStageLabel: "", isResolving: false, isSwitchingSource: false, hasFirstFrameReadyForDisplay: false, isAwaitingDisplaySwitch: false, isRestoringFromBackground: false), "Klargjør første bilde…")
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.statusLineText(resolveStageLabel: "", isResolving: false, isSwitchingSource: false, hasFirstFrameReadyForDisplay: true, isAwaitingDisplaySwitch: true, isRestoringFromBackground: false), "Tilpasser skjermen…")
        XCTAssertEqual(PlaybackCurtainPresentationPolicy.statusLineText(resolveStageLabel: "", isResolving: false, isSwitchingSource: false, hasFirstFrameReadyForDisplay: false, isAwaitingDisplaySwitch: false, isRestoringFromBackground: true), "Gjenoppretter avspilling…")

        // Curtain watchdog readiness & held-picture fallback bounds
        XCTAssertFalse(PlaybackCurtainWatchdog.isPictureReadyForReveal(hasFatalError: true, isSwitchingSource: true, isResolving: false, isRestoringFromBackground: false, needsForegroundVideoRestore: false, firstFrameFallbackUnlocked: true, hasFirstFrameReadyForDisplay: true, isAwaitingDisplaySwitch: false, isReplacingSourceItem: false, isHoldingOutgoingPicture: true))
        XCTAssertTrue(PlaybackCurtainWatchdog.isPictureReadyForReveal(hasFatalError: false, isSwitchingSource: true, isResolving: true, isRestoringFromBackground: false, needsForegroundVideoRestore: false, firstFrameFallbackUnlocked: false, hasFirstFrameReadyForDisplay: false, isAwaitingDisplaySwitch: true, isReplacingSourceItem: true, isHoldingOutgoingPicture: true))
        XCTAssertFalse(PlaybackCurtainWatchdog.isPictureReadyForReveal(hasFatalError: false, isSwitchingSource: true, isResolving: false, isRestoringFromBackground: false, needsForegroundVideoRestore: false, firstFrameFallbackUnlocked: false, hasFirstFrameReadyForDisplay: false, isAwaitingDisplaySwitch: false, isReplacingSourceItem: true, isHoldingOutgoingPicture: false))
        XCTAssertEqual(PlaybackCurtainWatchdog.effectiveFallbackTimeoutSeconds(isHoldingOutgoingPicture: true, heldPictureFrameWaitSeconds: 2.5), 2.5, accuracy: 0.001)
        XCTAssertEqual(PlaybackCurtainWatchdog.effectiveFallbackTimeoutSeconds(isHoldingOutgoingPicture: true, heldPictureFrameWaitSeconds: .nan), 5.0, accuracy: 0.001)
    }

    // MARK: - Next-Episode Prewarm Decoding & HDMI Display Continuity Policy

    func testNextEpisodePrewarmDecodingAndDisplayContinuityPolicy() throws {
        // 1. Backwards-compatible decoding without source/tier/playbackSession
        let legacyJSON = #"""
        {
          "itemId": "episode:tmdb:95396:s2:e4",
          "sessionId": "tvs_legacy_next",
          "streamToken": "tok_legacy_prewarm_1234",
          "streamUrl": "/api/tv/v2/stream/tvs_legacy_next/tok/video.mkv",
          "canClientPrewarmBytes": true,
          "nextEpisode": { "itemId": "episode:tmdb:95396:s2:e4", "season": 2, "episode": 4, "title": "Woe's Hollow" }
        }
        """#
        let legacy = try JSONDecoder().decode(TvNextEpisodePrewarmInfo.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(legacy.sessionId, "tvs_legacy_next")
        XCTAssertNil(legacy.source)
        XCTAssertNil(legacy.tier)
        XCTAssertNil(legacy.playbackSession)

        // 2. Full decoding with source, tier, and probed playbackSession
        let encodedFull = try JSONEncoder().encode(
            TvNextEpisodePrewarmInfo(
                itemId: "episode:tmdb:95396:s2:e4",
                sessionId: "tvs_next_90",
                streamToken: "tok_next_90_secret_1234",
                streamUrl: "/api/tv/v2/stream/tvs_next_90/tok/video.mkv",
                canClientPrewarmBytes: true,
                nextEpisode: TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow"),
                source: "infinidysk",
                tier: "vfs",
                playbackSession: CoreTestFixtures.makeSession()
            )
        )
        let decodedFull = try JSONDecoder().decode(TvNextEpisodePrewarmInfo.self, from: encodedFull)
        XCTAssertEqual(decodedFull.source, "infinidysk")
        XCTAssertEqual(decodedFull.tier, "vfs")
        XCTAssertEqual(decodedFull.playbackSession?.tracks?.video?.frameRate, 23.976)

        // 3. Matching dynamic range + fps within ±0.05 -> preserve HDMI mode
        let hdrNext = CoreTestFixtures.makeSession(trackRange: "HDR10Plus", hdr10Plus: true, frameRate: 24.0)
        XCTAssertTrue(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 24000.0 / 1001.0, incomingSession: hdrNext
        ))
        let dvNext = CoreTestFixtures.makeSession(candidateRange: "DolbyVision", candidateDVProfile: 7, trackRange: "DolbyVision", trackDVProfile: 7, frameRate: 23.976)
        XCTAssertTrue(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .dolbyVision, outgoingFrameRate: 23.976, incomingSession: dvNext
        ))

        // 4. Stua baseLayerOnly: outgoing HDR10 + incoming DV P7/P8 -> true; incoming DV P5 -> false
        let stuaP8Next = CoreTestFixtures.makeSession(
            hardwareProfile: "hdr10-512", dolbyVisionHandling: "baseLayerOnly",
            candidateRange: "DolbyVision", candidateDVProfile: 8, trackRange: "DolbyVision", trackDVProfile: 8, frameRate: 23.976
        )
        XCTAssertTrue(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: stuaP8Next
        ))
        let stuaP5Next = CoreTestFixtures.makeSession(
            hardwareProfile: "hdr10-512", dolbyVisionHandling: "baseLayerOnly",
            candidateRange: "DolbyVision", candidateDVProfile: 5, trackRange: "DolbyVision", trackDVProfile: 5, frameRate: 23.976
        )
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: stuaP5Next
        ))

        // 5. Mismatched range, fps delta > 0.05, or missing metadata -> fail-closed false
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: dvNext
        ))
        let palNext = CoreTestFixtures.makeSession(frameRate: 25.0)
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: palNext
        ))
        let ntsc60 = CoreTestFixtures.makeSession(frameRate: 60.0)
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 59.94, incomingSession: ntsc60
        ))
        let exactBoundary2405 = CoreTestFixtures.makeSession(trackRange: "HDR10Plus", hdr10Plus: true, frameRate: 24.05)
        XCTAssertTrue(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 24.0, incomingSession: exactBoundary2405
        ))
        let beyondBoundary24051 = CoreTestFixtures.makeSession(trackRange: "HDR10Plus", hdr10Plus: true, frameRate: 24.051)
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 24.0, incomingSession: beyondBoundary24051
        ))
        let missingFps = CoreTestFixtures.makeSession(frameRate: nil)
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: missingFps
        ))
        let missingRange = CoreTestFixtures.makeSession(candidateRange: nil, trackRange: nil)
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: missingRange
        ))

        // 6. Source-switch continuity allows missing incoming fps when dynamic range matches within same title
        XCTAssertTrue(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayModeForSourceSwitch(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: missingFps
        ))
        XCTAssertTrue(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayModeForSourceSwitch(
            outgoingDynamicRange: .dolbyVision, outgoingFrameRate: 23.976, incomingSession: dvNext
        ))
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayModeForSourceSwitch(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: dvNext
        ))
        XCTAssertFalse(NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayModeForSourceSwitch(
            outgoingDynamicRange: .hdr10, outgoingFrameRate: 23.976, incomingSession: palNext
        ))
    }

    func testColdStartLoadPolicyAndCurtainSwitchGuardrails() {
        let fastOpen = LunaRoomProfileResolver.resolve(LunaRoomProfileInput(isFastLocalTier: true)).bufferPolicy
        XCTAssertEqual(fastOpen.firstByteTimeoutSeconds, 15)
        XCTAssertEqual(fastOpen.sizeProbeTimeoutSeconds, 25)
        let archiveOpen = LunaRoomProfileResolver.resolve(LunaRoomProfileInput(isFastLocalTier: false)).bufferPolicy
        XCTAssertEqual(archiveOpen.firstByteTimeoutSeconds, 28)
        XCTAssertEqual(archiveOpen.sizeProbeTimeoutSeconds, 45)

        XCTAssertEqual(ColdStartLoadPolicy.loadTimeoutSeconds(attempt: 0, isFastLocalTier: true, isHeavyDualLayer: false), 22)
        XCTAssertEqual(ColdStartLoadPolicy.loadTimeoutSeconds(attempt: 1, isFastLocalTier: true, isHeavyDualLayer: false), 30)
        XCTAssertEqual(ColdStartLoadPolicy.loadTimeoutSeconds(attempt: 0, isFastLocalTier: false, isHeavyDualLayer: false), 35)
        XCTAssertEqual(ColdStartLoadPolicy.loadTimeoutSeconds(attempt: 0, isFastLocalTier: true, isHeavyDualLayer: true), 35)
        XCTAssertEqual(ColdStartLoadPolicy.loadTimeoutSeconds(attempt: 1, isFastLocalTier: false, isHeavyDualLayer: true), 45)

        // Retry classification
        XCTAssertTrue(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: true, category: .unknown, underlyingCode: nil, isCancellation: false))
        XCTAssertFalse(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: true, category: .unknown, underlyingCode: nil, isCancellation: true))
        XCTAssertTrue(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .sourceOpenFailed, underlyingCode: nil, isCancellation: false))
        XCTAssertTrue(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .vodSourceFailed, underlyingCode: nil, isCancellation: false))
        XCTAssertTrue(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .noPlayableTrackWithinBudget, underlyingCode: nil, isCancellation: false))
        XCTAssertTrue(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .unknown, underlyingCode: -1001, isCancellation: false))
        XCTAssertFalse(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .sourceOpenFailed, underlyingCode: 404, isCancellation: false))
        XCTAssertFalse(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .sourceOpenFailed, underlyingCode: 401, isCancellation: false))
        XCTAssertFalse(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .dolbyVisionRequiresHardware, underlyingCode: nil, isCancellation: false))
        XCTAssertFalse(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .sourceCertificateRejected, underlyingCode: nil, isCancellation: false))
        XCTAssertFalse(ColdStartLoadPolicy.isRetryableColdStartFailure(didTimeOut: false, category: .storageExhausted, underlyingCode: -28, isCancellation: false))

        // Immediate curtain presentation during source switch (0 ms grace) & tighter 2.5 s watchdog
        XCTAssertTrue(PlaybackCurtainPresentationPolicy.shouldShowCurtainContent(
            hasWarmPreparedSession: true, isAwaitingDisplaySwitch: false, isSwitchingSource: true, graceElapsed: false
        ))
        XCTAssertEqual(PlaybackCurtainWatchdog.effectiveFallbackTimeoutSeconds(
            isHoldingOutgoingPicture: false, heldPictureFrameWaitSeconds: 0, isSwitchingSource: true
        ), 2.5)
    }

    func testVideoDynamicRangeFormatterDistinguishesSourceProfileFromHDMIOutput() {
        // 1. DV P7 FEL folded to P8.1 on A19 native route (DolbyVisionFelCurves active)
        let foldedFEL = VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: 7, sourceDVEnhancementLayer: "FEL", sourceVideoHeight: 2160,
            conversion: .profile7ToProfile81, foldState: .active, route: .loopback,
            dynamicRangeState: .confirmed(.dolbyVision)
        )
        XCTAssertEqual(VideoDynamicRangeFormatter.sourceProfileBadge(for: foldedFEL), "DV P7 FEL")
        XCTAssertEqual(VideoDynamicRangeFormatter.outputRangeBadge(for: foldedFEL), "DV P8.1 (FEL-fold)")
        XCTAssertEqual(VideoDynamicRangeFormatter.hudDynamicRangeSummary(for: foldedFEL), "DV P7 FEL → DV P8.1 (FEL-fold)")

        // 2. DV P7 FEL converted to plain P8.1 without active fold
        let plainP81 = VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: 7, sourceDVEnhancementLayer: "FEL", sourceVideoHeight: 2160,
            conversion: .profile7ToProfile81, foldState: .off, route: .loopback,
            dynamicRangeState: .confirmed(.dolbyVision)
        )
        XCTAssertEqual(VideoDynamicRangeFormatter.hudDynamicRangeSummary(for: plainP81), "DV P7 FEL → DV P8.1")

        // 3. Unconfirmed tvOS HDR master waiting on Match Dynamic Range confirmation
        let unconfirmed = VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: 7, sourceDVEnhancementLayer: "FEL", sourceVideoHeight: 2160,
            conversion: .profile7ToProfile81, foldState: .active, route: .loopback,
            dynamicRangeState: .unconfirmedSent(.dolbyVision)
        )
        XCTAssertEqual(VideoDynamicRangeFormatter.hudDynamicRangeSummary(for: unconfirmed), "DV P7 FEL → DV P8.1 (FEL-fold) (venter på TV)")

        // 4. DV P7 FEL played as HDR10 base-layer (Stua)
        let stuaBaseLayer = VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: 7, sourceDVEnhancementLayer: "FEL", sourceVideoHeight: 2160,
            conversion: nil, foldState: nil, route: .loopback,
            dynamicRangeState: .confirmed(.hdr10)
        )
        XCTAssertEqual(VideoDynamicRangeFormatter.hudDynamicRangeSummary(for: stuaBaseLayer), "DV P7 FEL → HDR10")

        // 5. DV P7 FEL via software dual-layer composer
        let swComposer = VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: 7, sourceDVEnhancementLayer: "FEL", sourceVideoHeight: 2160,
            conversion: nil, foldState: nil, route: .software,
            dynamicRangeState: .confirmed(.dolbyVision)
        )
        XCTAssertEqual(VideoDynamicRangeFormatter.hudDynamicRangeSummary(for: swComposer), "DV P7 FEL → Dolby Vision")

        // 6. DV P8.2 served as SDR base & plain HDR10+ direct output
        let p82SDR = VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: 8, sourceVideoHeight: 2160,
            conversion: nil, foldState: nil, route: .loopback,
            dynamicRangeState: .confirmed(.sdr)
        )
        XCTAssertEqual(VideoDynamicRangeFormatter.hudDynamicRangeSummary(for: p82SDR), "DV P8.1 → SDR")

        let hdr10Plus = VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: nil, sourceVideoRangeType: "HDR10+", sourceVideoHeight: 2160,
            conversion: nil, foldState: nil, route: .loopback,
            dynamicRangeState: .confirmed(.hdr10Plus)
        )
        XCTAssertEqual(VideoDynamicRangeFormatter.hudDynamicRangeSummary(for: hdr10Plus), "HDR10+")

        let unprobedDV = VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: nil, sourceVideoRangeType: "DolbyVision", sourceVideoHeight: 2160,
            conversion: nil, foldState: nil, route: .loopback,
            dynamicRangeState: .confirmed(.hdr10Plus)
        )
    }

    func testHeldStillCurtainTransitionOSDAndPostCreditsPauseSafeTimers() {
        XCTAssertEqual(PlaybackCurtainWatchdog.heldStillFallbackTimeoutSeconds, 1.8, accuracy: 0.001)

        XCTAssertFalse(
            PlayerOSDVisibilityPolicy.shouldShowBottomBar(
                isPictureReadyForReveal: true,
                isQuickPanelOpen: false,
                hasFatalError: false,
                isScrubbing: false,
                showBottomBar: true,
                isPaused: true,
                isPausedOSDResting: false,
                isTransitioningItem: true
            )
        )
        XCTAssertFalse(
            PlayerOSDVisibilityPolicy.shouldShowSubtitleOverlay(
                hasFatalError: false,
                hasSuspendedFatalError: false,
                isPictureReadyForReveal: true,
                isPreviewMode: false,
                isTransitioningItem: true
            )
        )
        XCTAssertFalse(
            PlayerOSDVisibilityPolicy.shouldEnableTouchCanvas(
                isPictureReadyForReveal: true,
                isQuickPanelOpen: false,
                hasFatalError: false,
                isTransitioningItem: true
            )
        )
        XCTAssertTrue(
            PlayerOSDVisibilityPolicy.shouldEnableTouchCanvas(
                isPictureReadyForReveal: true,
                isQuickPanelOpen: false,
                hasFatalError: false,
                isTransitioningItem: false
            )
        )

        // Unmarked >= 25 s post-credits tail after .credits is protected down to remaining <= 8 s
        let unmarkedTailChapters = [
            PlaybackChapter(id: "c1", index: 1, title: "Credits", startSeconds: 2280, endSeconds: 2640, kind: .credits),
            PlaybackChapter(id: "c2", index: 2, title: "Preview", startSeconds: 2640, endSeconds: 2700, kind: .chapter),
        ]
        XCTAssertFalse(
            SeriesFlowEligibility.isInPostCreditsSection(
                currentTime: 2300,
                authoritativeDurationSeconds: 2700,
                chapters: unmarkedTailChapters
            )
        )
        XCTAssertTrue(
            SeriesFlowEligibility.isInPostCreditsSection(
                currentTime: 2675,
                authoritativeDurationSeconds: 2700,
                chapters: unmarkedTailChapters
            )
        )
        XCTAssertFalse(
            SeriesFlowEligibility.shouldShowNextEpisodePrompt(
                hasNextEpisode: true,
                isDismissedForCurrentSession: false,
                currentTime: 2675,
                authoritativeDurationSeconds: 2700,
                chapters: unmarkedTailChapters
            )
        )
        XCTAssertTrue(
            SeriesFlowEligibility.shouldShowNextEpisodePrompt(
                hasNextEpisode: true,
                isDismissedForCurrentSession: false,
                currentTime: 2694,
                authoritativeDurationSeconds: 2700,
                chapters: unmarkedTailChapters
            )
        )

        // SeriesFlowPassiveMediaTracker only advances on playing <= 5 s deltas and freezes while paused
        var tracker = SeriesFlowPassiveMediaTracker()
        XCTAssertEqual(tracker.update(isTrackingActive: true, currentTime: 2300, isPlaying: true), 0, accuracy: 0.001)
        XCTAssertEqual(tracker.update(isTrackingActive: true, currentTime: 2304, isPlaying: true), 4, accuracy: 0.001)
        XCTAssertEqual(tracker.update(isTrackingActive: true, currentTime: 2304, isPlaying: false), 4, accuracy: 0.001)
        XCTAssertEqual(tracker.update(isTrackingActive: true, currentTime: 2324, isPlaying: true), 4, accuracy: 0.001)
        XCTAssertEqual(tracker.update(isTrackingActive: true, currentTime: 2326, isPlaying: true), 6, accuracy: 0.001)
        XCTAssertEqual(tracker.update(isTrackingActive: false, currentTime: 2327, isPlaying: true), 0, accuracy: 0.001)
    }

    @MainActor
    func testPostCreditsSuppressionBitmapStackingNerdHUDCorridorAndStopReceiptSafety() async {
        // 1. Explicit .postCredits suppresses next-episode prompt throughout .credits (including last 30 s)
        let chapters = [
            PlaybackChapter(id: "c", index: 0, title: "Rulletekst", startSeconds: 2640, endSeconds: 2685, kind: .credits),
            PlaybackChapter(id: "pc", index: 1, title: "Etter rulletekst", startSeconds: 2685, endSeconds: 2700, kind: .postCredits),
        ]
        XCTAssertFalse(
            SeriesFlowEligibility.shouldShowNextEpisodePrompt(
                hasNextEpisode: true, isDismissedForCurrentSession: false,
                currentTime: 2660, authoritativeDurationSeconds: 2700, chapters: chapters
            )
        )
        XCTAssertFalse(
            SeriesFlowEligibility.shouldShowNextEpisodePrompt(
                hasNextEpisode: true, isDismissedForCurrentSession: false,
                currentTime: 2680, authoritativeDurationSeconds: 2700, chapters: chapters
            )
        )
        XCTAssertTrue(
            SeriesFlowEligibility.shouldShowNextEpisodePrompt(
                hasNextEpisode: true, isDismissedForCurrentSession: false,
                currentTime: 2693, authoritativeDurationSeconds: 2700, chapters: chapters
            )
        )

        // 2. Simultaneous bottom-lifted bitmap cues stack with >= 8 pt gap and dodge NerdHUD corridor
        let hudPlacement = SubtitleOverlayLayout.VerticalPlacement(
            relocateToTop: false, topInset: 440, bottomInset: 240, leadingInset: 492, trailingInset: 120
        )
        let stackedBottom = SubtitleOverlayLayout.layoutBitmapCues(
            baseRects: [
                SubtitleOverlayLayout.BitmapRect(x: 600, y: 810, width: 400, height: 60),
                SubtitleOverlayLayout.BitmapRect(x: 600, y: 920, width: 400, height: 60),
            ],
            containerWidth: 1920, containerHeight: 1080, placement: hudPlacement, isNerdHUDVisible: false
        )
        XCTAssertEqual(stackedBottom.count, 2)
        XCTAssertLessThanOrEqual(stackedBottom[1].maxY, 840.1)
        XCTAssertLessThanOrEqual(stackedBottom[0].maxY, stackedBottom[1].minY - 7.9)

        let dodgedHUD = SubtitleOverlayLayout.layoutBitmapCues(
            baseRects: [SubtitleOverlayLayout.BitmapRect(x: 160, y: 120, width: 320, height: 60)],
            containerWidth: 1920, containerHeight: 1080, placement: hudPlacement, isNerdHUDVisible: true
        )
        XCTAssertGreaterThanOrEqual(dodgedHUD[0].minX, 492)

        // 3. Episode/series stop receipt must not match movie item lookup on same TMDB ID, and store deinit resumes waiter
        let epReceipt = PlaybackStopReceipt(
            itemId: "episode:tmdb:550:s1e1", tmdbId: 550, mediaType: "episode",
            positionSeconds: 100, durationSeconds: 2000, completed: false
        )
        XCTAssertFalse(epReceipt.matches(itemId: "movie:tmdb:550", tmdbId: 550))
        XCTAssertTrue(epReceipt.matches(itemId: "series:tmdb:550", tmdbId: 550))

        var store: PlaybackStopReceiptStore? = PlaybackStopReceiptStore()
        let weakStore = store
        let waitTask = Task { await weakStore?.awaitReceipt(for: "movie:tmdb:999", timeout: .seconds(10)) }
        try? await Task.sleep(nanoseconds: 25_000_000)
        weakStore?.record(PlaybackStopReceipt(
            itemId: "movie:tmdb:999", tmdbId: 999, mediaType: "movie",
            positionSeconds: 10, durationSeconds: 1000, completed: false,
            recordedAt: Date(timeIntervalSince1970: 1)
        ))
        store = nil
        let deinitResult = await waitTask.value
        XCTAssertNil(deinitResult)

        // 4. LunaPlaybackPhase OSD visibility policy overloads compile and execute on Linux
        XCTAssertTrue(
            PlayerOSDVisibilityPolicy.shouldShowBottomBar(
                isPictureReadyForReveal: true,
                isQuickPanelOpen: false,
                hasFatalError: false,
                isScrubbing: false,
                showBottomBar: false,
                playbackPhase: LunaPlaybackPhase.paused,
                isPausedOSDResting: false
            )
        )
        XCTAssertFalse(
            PlayerOSDVisibilityPolicy.shouldShowBottomBar(
                isPictureReadyForReveal: true,
                isQuickPanelOpen: false,
                hasFatalError: false,
                isScrubbing: false,
                showBottomBar: false,
                playbackPhase: LunaPlaybackPhase.playing,
                isPausedOSDResting: false
            )
        )
        XCTAssertTrue(
            PlayerOSDVisibilityPolicy.shouldRestAmbientPlayerHUD(
                playbackPhase: LunaPlaybackPhase.paused,
                isPausedOSDResting: true,
                isScrubbing: false,
                isQuickPanelOpen: false
            )
        )
        XCTAssertFalse(
            PlayerOSDVisibilityPolicy.shouldRestAmbientPlayerHUD(
                playbackPhase: LunaPlaybackPhase.playing,
                isPausedOSDResting: true,
                isScrubbing: false,
                isQuickPanelOpen: false
            )
        )
    }

    func testEndOfStreamActionAndScreenAwakeRules() {
        func action(
            inFlight: Bool = false, restoring: Bool = false, premature: Bool = false,
            sleeps: Bool = false, autoPlay: Bool = true, next: Bool = true
        ) -> PlaybackEndAction {
            PlaybackEndPolicy.resolve(
                isTransitionInFlight: inFlight, isRestoringFromBackground: restoring,
                endedPrematurely: premature, sleepsAfterEpisode: sleeps,
                autoPlayEnabled: autoPlay, hasNextEpisode: next
            )
        }
        XCTAssertEqual(action(), .playNext)
        XCTAssertEqual(action(autoPlay: false), .close)
        XCTAssertEqual(action(next: false), .close)
        XCTAssertEqual(action(sleeps: true), .completeForSleepTimer)
        XCTAssertEqual(action(premature: true, sleeps: true), .stay)
        XCTAssertEqual(action(inFlight: true), .stay)
        XCTAssertEqual(action(restoring: true), .stay)

        func awake(_ phase: LunaPlaybackPhase, foreground: Bool = true, scrubbing: Bool = false, pip: Bool = false) -> Bool {
            ScreenAwakePolicy.shouldKeepAwake(
                phase: phase, isForegroundActive: foreground, isResolving: false,
                isScrubbing: scrubbing, isPictureInPictureActive: pip
            )
        }
        XCTAssertTrue(awake(.playing))
        XCTAssertFalse(awake(.paused))
        XCTAssertTrue(awake(.paused, scrubbing: true))
        XCTAssertFalse(awake(.playing, foreground: false))
        XCTAssertFalse(awake(.playing, pip: true))
        XCTAssertTrue(BackgroundPlaybackPolicy.needsServerLink(phase: .playing, isPictureInPictureActive: false))
        XCTAssertTrue(BackgroundPlaybackPolicy.needsServerLink(phase: .paused, isPictureInPictureActive: true))
        XCTAssertFalse(BackgroundPlaybackPolicy.needsServerLink(phase: .paused, isPictureInPictureActive: false))
    }
}
