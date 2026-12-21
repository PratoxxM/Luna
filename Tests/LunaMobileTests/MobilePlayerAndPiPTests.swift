import AVFoundation
import Foundation
import XCTest
import LunaEngine
@testable import LunaMobile

@MainActor
private final class MobileMockTransport: PlayerTransportControlling {
    var state: LunaPlaybackState = .idle
    var playbackPhase: LunaPlaybackPhase = .idle
    var currentTime: Double = 120
    var needsForegroundVideoRestore: Bool = false

    var playCallCount = 0
    var pauseCallCount = 0
    var stopCallCount = 0

    func play() {
        playCallCount += 1
        state = .playing
        playbackPhase = .playing
    }

    func pause() {
        pauseCallCount += 1
        state = .paused
        playbackPhase = .paused
    }

    func togglePlayPause() {
        if state == .playing { pause() } else { play() }
    }

    func seek(to seconds: Double, exact: Bool) async {
        currentTime = seconds
    }

    func setAudioDelay(_ seconds: Double) {}

    func stop(resetDisplayCriteria: Bool, finalTeardown: Bool) {
        stopCallCount += 1
        state = .idle
        playbackPhase = .idle
    }
}

@MainActor
final class MobilePlayerAndPiPTests: XCTestCase {
    private func makeIsolatedComfort() throws -> (ComfortPreferences, String, UserDefaults) {
        let suite = "luna.test.mobile.player.\(UUID().uuidString.lowercased())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (ComfortPreferences(defaults: defaults), suite, defaults)
    }

    private func makeOfflineManifest() -> OfflineDownloadManifest {
        OfflineDownloadManifest(
            downloadId: "dl-pip-test",
            status: .completed,
            downloadUrl: "/api/offline/stream/tok",
            tokenExpiresAt: "2026-12-22T00:00:00.000Z",
            sourceId: "src-pip",
            etag: "\"pip\"",
            filename: "Movie.mkv",
            sizeBytes: 2_000_000,
            bytesDownloaded: 2_000_000,
            qualityProfile: .travel,
            qualitySummary: "1080p · HEVC",
            sourceTier: "nvme",
            mediaMetadata: OfflineMediaMetadata(
                itemId: "movie:tmdb:603",
                mediaType: "movie",
                tmdbId: 603,
                title: "The Matrix",
                runtimeSeconds: 7200
            )
        )
    }

    func testPiPBridgeDefaultsLifecycleGuardRestoreAndCloseTeardown() throws {
        let (comfort, suite, defaults) = try makeIsolatedComfort()
        defer { defaults.removePersistentDomain(forName: suite) }

        let engine = try LunaPlaybackEngine()
        XCTAssertTrue(engine.backgroundPlaybackEnabled)
        XCTAssertEqual(engine.backgroundTeardownGraceSeconds, 20, accuracy: 0.001)

        let coordinator = MobilePiPCoordinator(engine: engine)
        let onlineTarget = MobilePlayerLaunchTarget.online(
            PlaybackLaunchRequest(itemId: "movie:tmdb:603", title: "The Matrix")
        )
        let mockTransport = MobileMockTransport()
        let vm = PlayerViewModel(engine: engine, comfort: comfort, transport: mockTransport, bindOnInit: false)
        let sleep = MobileSleepTimerController()

        var dismissCount = 0
        var restoreCount = 0
        var bgFlushCount = 0
        var teardownCount = 0

        coordinator.attachActivePlayback(
            target: onlineTarget,
            viewModel: vm,
            offlineController: nil,
            sleepTimerController: sleep,
            onDismissFullscreen: { dismissCount += 1 },
            onRestoreFullscreen: { _ in restoreCount += 1 },
            onBackgroundCloseFlush: { bgFlushCount += 1 },
            onFinalTeardown: { teardownCount += 1 }
        )

        // Starting PiP protects the engine and hides inline subtitles.
        coordinator.bridge.handleWillStartPictureInPicture()
        XCTAssertTrue(engine.pictureInPictureActive)
        XCTAssertTrue(coordinator.shouldHideInlineSubtitles)
        XCTAssertTrue(coordinator.shouldDeferTeardown(forTargetID: onlineTarget.id))

        // Transitioning into PiP in foreground dismisses fullscreen without tearing down engine.
        coordinator.isAppInBackground = false
        coordinator.bridge.handleDidStartPictureInPicture()
        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(teardownCount, 0)
        XCTAssertTrue(coordinator.didDismissFullscreenForPiP)
        XCTAssertTrue(coordinator.shouldDeferTeardown(forTargetID: onlineTarget.id))
        XCTAssertNotNil(coordinator.retainedSession(forTargetID: onlineTarget.id))

        // Restoring UI returns to fullscreen without teardown and restores inline subtitles on stop.
        var restoreResult: Bool?
        coordinator.bridge.handleRestoreUserInterface { restored in
            restoreResult = restored
        }
        XCTAssertEqual(restoreCount, 1)
        coordinator.notifyFullscreenPresented(forTargetID: onlineTarget.id)
        XCTAssertEqual(restoreResult, true)

        coordinator.bridge.handleDidStopPictureInPicture()
        XCTAssertFalse(engine.pictureInPictureActive)
        XCTAssertFalse(coordinator.shouldHideInlineSubtitles)
        XCTAssertFalse(coordinator.didDismissFullscreenForPiP)
        XCTAssertEqual(teardownCount, 0)

        // Closing PiP window without restoring UI flushes progress and tears down engine (offline target too).
        let offlineTarget = MobilePlayerLaunchTarget.offline(makeOfflineManifest())
        var offlineDismiss = 0
        var offlineFlush = 0
        var offlineTeardown = 0
        coordinator.attachActivePlayback(
            target: offlineTarget,
            viewModel: vm,
            offlineController: nil,
            sleepTimerController: sleep,
            onDismissFullscreen: { offlineDismiss += 1 },
            onRestoreFullscreen: { _ in },
            onBackgroundCloseFlush: { offlineFlush += 1 },
            onFinalTeardown: { offlineTeardown += 1 }
        )

        coordinator.bridge.handleWillStartPictureInPicture()
        coordinator.bridge.handleDidStartPictureInPicture()
        XCTAssertEqual(offlineDismiss, 1)
        coordinator.bridge.handleWillStopPictureInPicture()
        XCTAssertEqual(offlineFlush, 1)
        coordinator.bridge.handleDidStopPictureInPicture()
        XCTAssertEqual(offlineTeardown, 1)
        XCTAssertFalse(engine.pictureInPictureActive)
        XCTAssertNil(coordinator.retainedTarget)
    }

    func testSleepTimerExpirationAndAfterEpisodeReleaseIdleTimer() {
        let controller = MobileSleepTimerController()
        var idleStates: [Bool] = []
        controller.setIdleTimerDisabled = { idleStates.append($0) }

        var timedExpiredCount = 0
        var afterEpisodeCount = 0
        controller.onTimedExpiration = { timedExpiredCount += 1 }
        controller.onAfterEpisodeCompleted = { afterEpisodeCount += 1 }

        controller.syncIdleTimer(
            for: .playing,
            isForegroundActive: true,
            isResolving: false,
            isScrubbing: false,
            isPiPActive: false
        )
        XCTAssertEqual(idleStates.last, true)

        controller.syncIdleTimer(
            for: .paused,
            isForegroundActive: true,
            isResolving: false,
            isScrubbing: false,
            isPiPActive: false
        )
        XCTAssertEqual(idleStates.last, false)

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        controller.select(.minutes15, now: t0)
        XCTAssertEqual(controller.evaluateTick(now: t0.addingTimeInterval(300)), .none)
        XCTAssertEqual(timedExpiredCount, 0)
        XCTAssertEqual(controller.evaluateTick(now: t0.addingTimeInterval(900)), .pauseAndFlushProgress)
        XCTAssertEqual(timedExpiredCount, 1)
        XCTAssertEqual(idleStates.last, false)

        controller.select(.afterEpisode, now: t0)
        XCTAssertTrue(controller.suppressesAutoPlayNextEpisode)
        XCTAssertEqual(controller.remainingBadgeText, "Etter episoden")
        XCTAssertEqual(controller.handlePlaybackEnded(), .completeEpisodeAndDismiss)
        XCTAssertEqual(afterEpisodeCount, 1)
        XCTAssertEqual(idleStates.last, false)
        XCTAssertNil(controller.remainingBadgeText)
    }

    func testSonosAceDisconnectAutoPausesPlaybackAndShowsBanner() async throws {
        let (comfort, suite, defaults) = try makeIsolatedComfort()
        defer { defaults.removePersistentDomain(forName: suite) }

        let engine = try LunaPlaybackEngine()
        let mockTransport = MobileMockTransport()
        mockTransport.state = .playing
        mockTransport.playbackPhase = .playing

        let vm = PlayerViewModel(engine: engine, comfort: comfort, transport: mockTransport)
        vm.trackController.audioRouteClassification = AudioRouteClassifier.classify(outputs: [
            AudioOutputRouteDescriptor(portUID: "ace-bt", portName: "Sonos Ace", portKind: .bluetoothA2DP),
        ])

        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue]
        )

        for _ in 0..<20 {
            if mockTransport.pauseCallCount > 0 { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(mockTransport.pauseCallCount, 1)
        let banner = try XCTUnwrap(vm.qosReporter.transientBannerMessage)
        XCTAssertTrue(banner.contains("Sonos Ace"), "Expected Sonos Ace banner, got: \(banner)")
        XCTAssertTrue(banner.contains("Pauset"), "Expected paused banner, got: \(banner)")
        vm.cancelAllSessionTasks()
    }
}
