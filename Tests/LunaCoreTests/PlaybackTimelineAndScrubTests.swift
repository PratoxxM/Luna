import Foundation
import XCTest
@testable import LunaCore

final class PlaybackTimelineAndScrubTests: XCTestCase {
    // MARK: - PlayerTimelinePolicy Buckets, Overflow Bounds, Finish Time & Menu Exit Ladder

    func testTimelinePolicyBucketsOverflowFinishTimeAndMenuExitLadder() throws {
        for bad in [-0.001, -42.0, Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertEqual(PlayerTimelinePolicy.timeBucket(bad), -1)
            XCTAssertEqual(PlayerTimelinePolicy.bufferBucket(bad), -1)
            XCTAssertEqual(PlayerTimelinePolicy.finishTimeBucket(bad), -1)
        }
        for extreme in [1e30, Double.greatestFiniteMagnitude] {
            XCTAssertEqual(PlayerTimelinePolicy.timeBucket(extreme), Int.max)
            XCTAssertEqual(PlayerTimelinePolicy.bufferBucket(extreme), Int.max)
            XCTAssertEqual(PlayerTimelinePolicy.finishTimeBucket(extreme), Int.max)
        }

        XCTAssertEqual(PlayerTimelinePolicy.timeBucket(0.499), 0)
        XCTAssertEqual(PlayerTimelinePolicy.timeBucket(0.50), 1)
        XCTAssertEqual(PlayerTimelinePolicy.timeBucket(10.50), 21)
        XCTAssertEqual(PlayerTimelinePolicy.bufferBucket(19.9), 9)
        XCTAssertEqual(PlayerTimelinePolicy.finishTimeBucket(3649.0), 364)

        // Norwegian 24-hour colon formatting & midnight rollover
        let tz = try XCTUnwrap(TimeZone(secondsFromGMT: 3600))
        var usCal = Calendar(identifier: .gregorian)
        usCal.locale = Locale(identifier: "en_US")
        usCal.timeZone = tz
        let now = try XCTUnwrap(DateComponents(calendar: usCal, timeZone: tz, year: 2026, month: 11, day: 23, hour: 20, minute: 5, second: 0).date)

        XCTAssertNil(PlayerTimelinePolicy.formatFinishTimeText(currentSeconds: 0, durationSeconds: 30, now: now, calendar: usCal))
        XCTAssertNil(PlayerTimelinePolicy.formatFinishTimeText(currentSeconds: 0, durationSeconds: .nan, now: now, calendar: usCal))
        XCTAssertEqual(PlayerTimelinePolicy.formatFinishTimeText(currentSeconds: 1800, durationSeconds: 7200, now: now, calendar: usCal), "Slutter 21:35")
        XCTAssertEqual(PlayerTimelinePolicy.formatFinishTimeText(currentSeconds: 0, durationSeconds: 4 * 3600, now: now, calendar: usCal), "Slutter 00:05")
        XCTAssertEqual(PlayerTimelinePolicy.formatFinishTimeText(currentSeconds: -15, durationSeconds: 3600, now: now, calendar: usCal), "Slutter 21:05")
        XCTAssertEqual(PlayerTimelinePolicy.formatFinishTimeText(remainingSeconds: 72 * 60, now: now, timeZone: tz), "Slutter 21:17")
        XCTAssertEqual(PlayerTimelinePolicy.formatFinishTimeText(remainingSeconds: 60, now: now, timeZone: TimeZone(secondsFromGMT: 0)), "Slutter 19:06")
        XCTAssertEqual(PlayerTimelinePolicy.formatSeconds(0), "00:00")
        XCTAssertEqual(PlayerTimelinePolicy.formatSeconds(1122), "18:42")
        XCTAssertEqual(PlayerTimelinePolicy.formatSeconds(3723), "1:02:03")
        XCTAssertEqual(PlayerTimelinePolicy.formatSeconds(-5), "--:--")
        XCTAssertEqual(PlayerTimelinePolicy.formatSignedDelta(65), "+1:05")
        XCTAssertEqual(PlayerTimelinePolicy.formatSignedDelta(-30), "\u{2212}0:30")
        XCTAssertEqual(PlayerTimelinePolicy.formatSignedDelta(3723), "+1:02:03")

        // All 6 steps of Menu exit resolution ladder
        XCTAssertEqual(PlayerTimelinePolicy.resolveExitAction(hasActiveQuickPanel: true, isScrubbing: true, hasSeriesPrompt: true, isHUDResting: false, isQuickActionsModeActive: true, showBottomBar: true, isPlaying: true), .closeQuickPanel)
        XCTAssertEqual(PlayerTimelinePolicy.resolveExitAction(hasActiveQuickPanel: false, isScrubbing: true, hasSeriesPrompt: true, isHUDResting: false, isQuickActionsModeActive: false, showBottomBar: true, isPlaying: false), .cancelScrubbing)
        XCTAssertEqual(PlayerTimelinePolicy.resolveExitAction(hasActiveQuickPanel: false, isScrubbing: false, hasSeriesPrompt: true, isHUDResting: false, isQuickActionsModeActive: true, showBottomBar: true, isPlaying: true), .dismissSeriesPrompt)
        XCTAssertEqual(PlayerTimelinePolicy.resolveExitAction(hasActiveQuickPanel: false, isScrubbing: false, hasSeriesPrompt: true, isHUDResting: true, isQuickActionsModeActive: false, showBottomBar: false, isPlaying: false), .closePlayer)
        XCTAssertEqual(PlayerTimelinePolicy.resolveExitAction(hasActiveQuickPanel: false, isScrubbing: false, hasSeriesPrompt: false, isHUDResting: false, isQuickActionsModeActive: true, showBottomBar: true, isPlaying: true), .releaseQuickActionsFocus(hideBottomBar: true))
        XCTAssertEqual(PlayerTimelinePolicy.resolveExitAction(hasActiveQuickPanel: false, isScrubbing: false, hasSeriesPrompt: false, isHUDResting: false, isQuickActionsModeActive: true, showBottomBar: true, isPlaying: false), .releaseQuickActionsFocus(hideBottomBar: false))
        XCTAssertEqual(PlayerTimelinePolicy.resolveExitAction(hasActiveQuickPanel: false, isScrubbing: false, hasSeriesPrompt: false, isHUDResting: false, isQuickActionsModeActive: false, showBottomBar: true, isPlaying: true), .hideBottomBar)
        XCTAssertEqual(PlayerTimelinePolicy.resolveExitAction(hasActiveQuickPanel: false, isScrubbing: false, hasSeriesPrompt: false, isHUDResting: false, isQuickActionsModeActive: false, showBottomBar: true, isPlaying: false), .closePlayer)

        // Seek target clamping (negative/NaN/upper duration - 0.5/short/unknown duration)
        XCTAssertEqual(PlayerTimelinePolicy.clampedSeekTarget(-25, durationSeconds: 3600), 0)
        XCTAssertEqual(PlayerTimelinePolicy.clampedSeekTarget(.nan, durationSeconds: 3600), 0)
        XCTAssertEqual(PlayerTimelinePolicy.clampedSeekTarget(.infinity, durationSeconds: 3600), 0)
        XCTAssertEqual(PlayerTimelinePolicy.clampedSeekTarget(120, durationSeconds: 3600), 120)
        XCTAssertEqual(PlayerTimelinePolicy.clampedSeekTarget(3600, durationSeconds: 3600), 3599.5, accuracy: 0.0001)
        XCTAssertEqual(PlayerTimelinePolicy.clampedSeekTarget(9999, durationSeconds: 3600), 3599.5, accuracy: 0.0001)
        XCTAssertEqual(PlayerTimelinePolicy.clampedSeekTarget(5, durationSeconds: 0.3), 0)
        XCTAssertEqual(PlayerTimelinePolicy.clampedSeekTarget(180, durationSeconds: 0), 180)
    }

    // MARK: - RemoteScrubMath Activation, 3-Zone Curve, Reversal & Ring Hold

    func testRemoteScrubMathActivationCurvesSmoothingAndRingHold() {
        XCTAssertFalse(RemoteScrubMath.shouldActivateTouchScrub(dx: 220, dy: 0, isPlaying: true, isSelectPressed: false, secondsSinceDiscreteClick: nil))
        XCTAssertFalse(RemoteScrubMath.shouldActivateTouchScrub(dx: 19.5, dy: 0, isPlaying: false, isSelectPressed: false, secondsSinceDiscreteClick: nil))
        XCTAssertTrue(RemoteScrubMath.shouldActivateTouchScrub(dx: -20.0, dy: 10.0, isPlaying: false, isSelectPressed: false, secondsSinceDiscreteClick: nil))
        XCTAssertFalse(RemoteScrubMath.shouldActivateTouchScrub(dx: 30.0, dy: 25.0, isPlaying: false, isSelectPressed: false, secondsSinceDiscreteClick: nil))
        XCTAssertFalse(RemoteScrubMath.shouldActivateTouchScrub(dx: 80, dy: 0, isPlaying: false, isSelectPressed: true, secondsSinceDiscreteClick: nil))
        XCTAssertFalse(RemoteScrubMath.shouldActivateTouchScrub(dx: 80, dy: 0, isPlaying: false, isSelectPressed: false, secondsSinceDiscreteClick: 0.12))
        XCTAssertTrue(RemoteScrubMath.shouldActivateTouchScrub(dx: 80, dy: 0, isPlaying: false, isSelectPressed: false, secondsSinceDiscreteClick: 0.19))

        XCTAssertEqual(RemoteScrubMath.secondsPerFullSwipe(durationSeconds: 2700, speedNorm: 0.4), 40.5, accuracy: 0.01)
        XCTAssertEqual(RemoteScrubMath.secondsPerFullSwipe(durationSeconds: 10800, speedNorm: 0.4), 90.0, accuracy: 0.01)
        XCTAssertEqual(RemoteScrubMath.secondsPerFullSwipe(durationSeconds: 2700, speedNorm: 2.4), 432.0, accuracy: 0.01)
        XCTAssertEqual(RemoteScrubMath.secondsPerFullSwipe(durationSeconds: 10800, speedNorm: 2.4), 1620.0, accuracy: 0.01)
        XCTAssertEqual(RemoteScrubMath.secondsPerFullSwipe(durationSeconds: 10800, speedNorm: 4.0), 3300.0, accuracy: 0.01)

        let reverseStep = RemoteScrubMath.incrementalStepSeconds(stepDxPoints: -1.5, durationSeconds: 2700, speedNorm: 0.3)
        XCTAssertEqual(reverseStep, (-1.5 / 260.0) * 40.5, accuracy: 0.001)

        let s1 = RemoteScrubMath.smoothedSpeedNorm(previous: 0.0, velocityXPointsPerSecond: 1040.0)
        let s2 = RemoteScrubMath.smoothedSpeedNorm(previous: s1, velocityXPointsPerSecond: 1040.0)
        XCTAssertEqual(s1, 1.4, accuracy: 0.001)
        XCTAssertEqual(s2, 2.31, accuracy: 0.001)

        XCTAssertEqual(RemoteScrubMath.ringHoldSpeedSecondsPerSecond(holdDurationSeconds: 1.09), 30.0)
        XCTAssertEqual(RemoteScrubMath.ringHoldSpeedSecondsPerSecond(holdDurationSeconds: 1.5), 120.0)
        XCTAssertEqual(RemoteScrubMath.ringHoldSpeedSecondsPerSecond(holdDurationSeconds: 3.0), 300.0)
    }

    // MARK: - PlaybackTrickplayPolicy & BackgroundScrubPreviewPolicy

    func testPlaybackTrickplayAndBackgroundScrubPreviewPolicies() {
        XCTAssertEqual(PlaybackTrickplayPolicy.quantizedBucketSeconds(for: 14.9, durationSeconds: 3600), 10)
        XCTAssertEqual(PlaybackTrickplayPolicy.quantizedBucketSeconds(for: 3599.9, durationSeconds: 3600), 3595)
        XCTAssertNil(PlaybackTrickplayPolicy.quantizedBucketSeconds(for: -1, durationSeconds: 3600))
        XCTAssertNil(PlaybackTrickplayPolicy.quantizedBucketSeconds(for: .nan, durationSeconds: 3600))
        XCTAssertNil(PlaybackTrickplayPolicy.quantizedBucketSeconds(for: 1e30, durationSeconds: 0))

        XCTAssertFalse(PlaybackTrickplayPolicy.shouldAttemptServerTrickplay(session: CoreTestFixtures.makeSession(source: "archive", tier: "archive")))
        XCTAssertFalse(PlaybackTrickplayPolicy.shouldAttemptServerTrickplay(session: CoreTestFixtures.makeSession(source: "infinidysk", tier: "vfs")))
        XCTAssertFalse(PlaybackTrickplayPolicy.shouldAttemptServerTrickplay(session: CoreTestFixtures.makeSession(source: "easynews", tier: "remote")))
        XCTAssertTrue(PlaybackTrickplayPolicy.shouldAttemptServerTrickplay(session: CoreTestFixtures.makeSession(source: "nvme", tier: "nvme")))
        XCTAssertTrue(PlaybackTrickplayPolicy.shouldAttemptServerTrickplay(session: CoreTestFixtures.makeSession(source: "local", tier: "ssd")))

        XCTAssertTrue(PlaybackTrickplayPolicy.shouldDisableTrickplayForSession(statusCode: 404, errorCode: "archive_spindown_protected"))
        XCTAssertTrue(PlaybackTrickplayPolicy.shouldDisableTrickplayForSession(statusCode: 404, errorCode: "vfs_scrub_disabled"))
        XCTAssertTrue(PlaybackTrickplayPolicy.shouldDisableTrickplayForSession(statusCode: 410, errorCode: "session_ended"))
        XCTAssertFalse(PlaybackTrickplayPolicy.shouldDisableTrickplayForSession(statusCode: 404, errorCode: "scrub_frame_unavailable"))
        XCTAssertFalse(PlaybackTrickplayPolicy.shouldDisableTrickplayForSession(statusCode: 503, errorCode: "trickplay_busy"))

        let shedFloor = UInt64(900 * 1024 * 1024)
        let plentyRAM = UInt64(2_200 * 1024 * 1024)
        let lowRAM = UInt64(700 * 1024 * 1024)
        XCTAssertTrue(
            BackgroundScrubPreviewPolicy.shouldGenerate(
                availableMemoryBytes: plentyRAM, playbackMemoryShedFloorBytes: shedFloor,
                source: "nvme", tier: "nvme", supportsByteRanges: true, preferDualLayerDolbyVision: false,
                dvProfile: 8, dvEnhancementLayer: nil, requiresSoftwareVideoDecode: false, serverConfigured: true
            )
        )
        XCTAssertFalse(
            BackgroundScrubPreviewPolicy.shouldGenerate(
                availableMemoryBytes: lowRAM, playbackMemoryShedFloorBytes: shedFloor,
                source: "nvme", tier: "nvme", supportsByteRanges: true, preferDualLayerDolbyVision: false,
                dvProfile: nil, dvEnhancementLayer: nil, requiresSoftwareVideoDecode: false, serverConfigured: true
            )
        )
        let av1Candidate = TvCandidateInfo(
            candidateId: "cand-av1", displayHeadline: "4K AV1", releaseTitle: "Rel.AV1", source: "nvme", tier: "nvme",
            resolution: "2160p", videoRangeType: "HDR10", dvProfile: nil, dvEnhancementLayer: nil,
            audioCodec: "EAC3", sizeBytes: nil, tvScore: nil, isActive: false,
            explanationChips: nil, releaseGroup: nil, isNorwegian: false, videoCodec: "av1"
        )
        XCTAssertTrue(
            BackgroundScrubPreviewPolicy.shouldGenerate(
                availableMemoryBytes: plentyRAM, playbackMemoryShedFloorBytes: shedFloor,
                source: "nvme", tier: "nvme", supportsByteRanges: true, preferDualLayerDolbyVision: false,
                dvProfile: nil, dvEnhancementLayer: nil,
                requiresSoftwareVideoDecode: av1Candidate.requiresSoftwareVideoDecode(supportsHardwareAV1: true),
                serverConfigured: true
            )
        )
        XCTAssertFalse(
            BackgroundScrubPreviewPolicy.shouldGenerate(
                availableMemoryBytes: plentyRAM, playbackMemoryShedFloorBytes: shedFloor,
                source: "nvme", tier: "nvme", supportsByteRanges: true, preferDualLayerDolbyVision: false,
                dvProfile: nil, dvEnhancementLayer: nil, requiresSoftwareVideoDecode: true, serverConfigured: true
            )
        )
        for badTier in ["archive", "vfs", "infinidysk", "easynews", "usenet", "remote", ""] {
            XCTAssertFalse(
                BackgroundScrubPreviewPolicy.shouldGenerate(
                    availableMemoryBytes: plentyRAM, playbackMemoryShedFloorBytes: shedFloor,
                    source: badTier, tier: badTier, supportsByteRanges: true, preferDualLayerDolbyVision: false,
                    dvProfile: nil, dvEnhancementLayer: nil, requiresSoftwareVideoDecode: false, serverConfigured: true
                )
            )
        }
        XCTAssertFalse(
            BackgroundScrubPreviewPolicy.shouldGenerate(
                availableMemoryBytes: plentyRAM, playbackMemoryShedFloorBytes: shedFloor,
                source: "nvme", tier: "nvme", supportsByteRanges: true, preferDualLayerDolbyVision: true,
                dvProfile: 7, dvEnhancementLayer: "FEL", requiresSoftwareVideoDecode: false, serverConfigured: true
            )
        )
    }

    func testContinuationScrubDeadzoneAndBitmapSubtitles() {
        XCTAssertEqual(RemoteScrubMath.pausedContinuationBreakawayPoints, 7.0)
        XCTAssertFalse(RemoteScrubMath.shouldActivateTouchScrub(dx: 8, dy: 0, isPlaying: false, isSelectPressed: false, secondsSinceDiscreteClick: nil, isContinuationSwipe: false))
        XCTAssertTrue(RemoteScrubMath.shouldActivateTouchScrub(dx: 8, dy: 0, isPlaying: false, isSelectPressed: false, secondsSinceDiscreteClick: nil, isContinuationSwipe: true))

        // PAL 4:3 (720x576) and NTSC 4:3 (720x480) in 1920x1080 aspect-fit & clamped within container
        let pal = SubtitleOverlayLayout.computeBitmapFrame(
            normalizedPosition: SubtitleOverlayLayout.BitmapRect(x: 0.15, y: 0.85, width: 0.70, height: 0.14),
            canvasWidth: 720, canvasHeight: 576, containerWidth: 1920, containerHeight: 1080
        )
        XCTAssertGreaterThanOrEqual(pal.minX, 285.0)
        XCTAssertLessThanOrEqual(pal.maxY, 1080.0)
        XCTAssertEqual(pal.height, 0.14 * 1080.0, accuracy: 0.5)

        let ntsc = SubtitleOverlayLayout.computeBitmapFrame(
            normalizedPosition: SubtitleOverlayLayout.BitmapRect(x: 0.10, y: 0.92, width: 0.80, height: 0.12),
            canvasWidth: 720, canvasHeight: 480, containerWidth: 1920, containerHeight: 1080
        )
        XCTAssertGreaterThanOrEqual(ntsc.minX, 150.0)
        XCTAssertLessThanOrEqual(ntsc.maxY, 1080.0)

        // Two simultaneous bottom cues relocated to top stack with +8 pt spacing and 0 overlap
        let placement = SubtitleOverlayLayout.VerticalPlacement(relocateToTop: true, topInset: 84, bottomInset: 0)
        let stacked = SubtitleOverlayLayout.layoutBitmapCues(
            baseRects: [
                SubtitleOverlayLayout.BitmapRect(x: 660, y: 800, width: 600, height: 70),
                SubtitleOverlayLayout.BitmapRect(x: 700, y: 880, width: 520, height: 60),
            ],
            containerWidth: 1920, containerHeight: 1080, placement: placement, isNerdHUDVisible: false
        )
        XCTAssertEqual(stacked.count, 2)
        XCTAssertEqual(stacked[0].minY, 84, accuracy: 0.5)
        XCTAssertEqual(stacked[1].minY, stacked[0].maxY + 8.0, accuracy: 0.5)
    }

    // MARK: - SleepTimerStateMachine

    func testSleepTimerStateMachineTimedChoicesCountdownAndExpiry() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var timer = SleepTimerStateMachine()

        XCTAssertEqual(SleepTimerOption.allCases, [.off, .minutes15, .minutes30, .minutes45, .minutes60, .afterEpisode])
        XCTAssertFalse(timer.isActive)
        XCTAssertFalse(timer.suppressesAutoPlayNextEpisode)
        XCTAssertNil(timer.formattedRemainingBadge(at: start))

        timer.select(.minutes15, now: start)
        XCTAssertTrue(timer.isActive)
        XCTAssertEqual(timer.selection.durationSeconds, 900)
        XCTAssertEqual(timer.formattedRemainingBadge(at: start), "15:00")
        XCTAssertEqual(timer.formattedRemainingBadge(at: start.addingTimeInterval(65)), "13:55")
        XCTAssertEqual(timer.evaluateTick(now: start.addingTimeInterval(899)), .none)
        XCTAssertEqual(timer.evaluateTick(now: start.addingTimeInterval(900)), .pauseAndFlushProgress)
        XCTAssertFalse(timer.isActive)
        XCTAssertNil(timer.formattedRemainingBadge(at: start.addingTimeInterval(901)))
        // Idempotent after expiry
        XCTAssertEqual(timer.evaluateTick(now: start.addingTimeInterval(905)), .none)

        timer.select(.minutes45, now: start)
        XCTAssertEqual(timer.remainingSeconds(at: start), 2700)
        timer.cancel()
        XCTAssertEqual(timer.selection, .off)
        XCTAssertFalse(timer.isActive)
    }

    func testSleepTimerAfterEpisodeSuppressesAutoPlayAndCompletesOnce() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var timer = SleepTimerStateMachine()
        timer.select(.afterEpisode, now: now)

        XCTAssertTrue(timer.isActive)
        XCTAssertTrue(timer.suppressesAutoPlayNextEpisode)
        XCTAssertEqual(timer.formattedRemainingBadge(at: now), "Etter episoden")
        XCTAssertEqual(timer.evaluateTick(now: now.addingTimeInterval(7200)), .none)
        XCTAssertEqual(timer.evaluatePlaybackEnded(), .completeEpisodeAndDismiss)
        XCTAssertFalse(timer.isActive)
        XCTAssertFalse(timer.suppressesAutoPlayNextEpisode)
        XCTAssertEqual(timer.evaluatePlaybackEnded(), .none)
    }
}
