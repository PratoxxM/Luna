import AetherBridge
import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import Foundation
import MediaPlayer
import XCTest
@testable import Luna

final class PlayerLifecycleAndRestoreTests: XCTestCase {
    // MARK: - Shared Engine Invariants, NowPlaying, LoadOptions & Memory Mode

    @MainActor
    func testSharedEngineLoadOptionsUpscaleAttachmentsAndPlaybackMemoryMode() async throws {
        let host = "warm-memory-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.opts")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            ArtworkPipeline.shared.exitPlaybackMemoryMode()
            engineScope.stop()
            scope.cleanup()
        }

        let engine = engineScope.engine
        XCTAssertFalse(engine.deactivatesAudioSessionOnStop)
        XCTAssertEqual(engine.maximumSubtitleAdvanceSeconds, 0)
        XCTAssertEqual(engine.maximumSubtitleDelaySeconds, 10)
        XCTAssertTrue(engine.ownsSoftwareNowPlaying && engine.ownsVideoNowPlayingSession && engine.ownsVideoNowPlayingCommands)

        // NowPlaying metadata for generic episode code vs named episode
        let genericEp = PlayerTestFixtures.makeEpisodeSession(title: "S02E03")
        let genericNP = PlayerNowPlayingCoordinator.makeBaseInfo(for: genericEp)
        XCTAssertEqual(genericNP[MPMediaItemPropertyTitle] as? String, "S02E03")
        XCTAssertEqual(genericNP[MPMediaItemPropertyAlbumTitle] as? String, "Severance")
        XCTAssertEqual(genericNP[MPMediaItemPropertyMediaType] as? UInt, MPMediaType.tvShow.rawValue)

        let namedEp = PlayerTestFixtures.makeEpisodeSession(title: "401 Unauthorized")
        XCTAssertEqual(PlayerNowPlayingCoordinator.makeBaseInfo(for: namedEp)[MPMediaItemPropertyAlbumTitle] as? String, "Severance · S02E03")

        // A19 8 GB LoadOptions, active reserve clamp, HDR10/DV panel gating, 1080p Lanczos & Vision OCR
        let a19Profile = DeviceMemoryProfile(physicalMemoryBytes: 8 * 1_073_741_824, activeProcessorCount: 6)
        let comfort = ComfortPreferences(defaults: scope.defaults)
        comfort.audioDelayMs = -45
        let binauralShaping = comfort.buildAudioShaping(enhancement: .dialogueLift, binaural: true)
        XCTAssertTrue(binauralShaping.binaural)
        XCTAssertEqual(binauralShaping.dialogueGainDB, 4.0)

        let client = try MockURLProtocol.makeClient(host: host)
        let hdr10Session = PlayerTestFixtures.makeMovieSession(
            sizeBytes: 64_424_509_440, declaredDurationSeconds: 9960,
            preferDualLayerDolbyVision: true, foldsDolbyVisionFEL: true,
            objectAudioLayout: "5.1.2", skipsContainerAttachments: true
        )
        let hdr10OnlyCaps = DisplayCapabilities(supportsHDR: true, supportsDolbyVision: false, supportsHDR10: true, supportsHLG: true)
        let optsHigh = PlayerViewModel.buildLoadOptions(
            session: hdr10Session, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: comfort.audioDelaySeconds,
            displayCapabilities: hdr10OnlyCaps, memoryProfile: a19Profile, availableMemoryBytes: 2_048 * 1_048_576
        )
        XCTAssertEqual(optsHigh.audioDelaySeconds, -0.045, accuracy: 0.0001)
        XCTAssertFalse(optsHigh.preferDualLayerDolbyVision || optsHigh.foldsDolbyVisionFEL)
        XCTAssertEqual(optsHigh.untaggedVideoColor, .hdr10)
        XCTAssertEqual(optsHigh.objectAudioRendering, .render(.l512))
        XCTAssertTrue(optsHigh.confirmAtmos)
        XCTAssertFalse(optsHigh.retainsSessionCacheAfterStop)
        XCTAssertEqual(optsHigh.sessionCacheByteBudget, 0)
        XCTAssertEqual(optsHigh.sessionCacheFreeReserveBytes, 2_560 * 1_048_576)
        XCTAssertEqual(optsHigh.maxConcurrentSourceRequests, 8)
        XCTAssertEqual(optsHigh.forwardBufferSegments, 64)
        XCTAssertFalse(optsHigh.skipsContainerAttachments || optsHigh.readsContainerAttachmentsAtOpen || optsHigh.recognizesBitmapSubtitleText)

        let opts7GB = PlayerViewModel.buildLoadOptions(
            session: hdr10Session, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0,
            displayCapabilities: hdr10OnlyCaps, memoryProfile: a19Profile, availableMemoryBytes: 7 * 1_073_741_824
        )
        XCTAssertEqual(opts7GB.sessionCacheByteBudget, 4 * 1_073_741_824)
        let opts4GBHeadroom = PlayerViewModel.buildLoadOptions(
            session: hdr10Session, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0,
            displayCapabilities: hdr10OnlyCaps, memoryProfile: a19Profile, availableMemoryBytes: 4 * 1_073_741_824
        )
        XCTAssertEqual(opts4GBHeadroom.sessionCacheByteBudget, (4_096 - 2_560) * 1_048_576)

        // RoomProfileLockMode overrides EDID & session profile across initial mount and reload snapshots
        let dvFelSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-dv-fel-1",
            roomName: "Kjellerstua",
            hardwareProfile: "dv-fel-714",
            videoRangeType: "DOVI",
            dvProfile: 7,
            dvEnhancementLayer: "FEL",
            preferDualLayerDolbyVision: true,
            foldsDolbyVisionFEL: true,
            dolbyVisionHandling: "automatic",
            objectAudioLayout: "7.1.4"
        )
        let dvPanelCaps = DisplayCapabilities(supportsHDR: true, supportsDolbyVision: true, supportsHDR10: true, supportsHLG: true)
        comfort.roomProfileLock = .stua
        comfort.dualLayerOverride = .forceOn
        let lockedStuaOpts = PlayerEngineConfigurator.buildLoadOptions(
            session: dvFelSession, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0,
            displayCapabilities: dvPanelCaps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824
        )
        XCTAssertFalse(lockedStuaOpts.preferDualLayerDolbyVision)
        XCTAssertFalse(lockedStuaOpts.foldsDolbyVisionFEL)
        XCTAssertEqual(lockedStuaOpts.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertTrue(lockedStuaOpts.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(lockedStuaOpts.objectAudioRendering, .render(.l512))
        XCTAssertEqual(lockedStuaOpts.audioShaping.dialogueGainDB, 0)

        var reloadedStuaOpts = lockedStuaOpts
        reloadedStuaOpts.preferDualLayerDolbyVision = true
        reloadedStuaOpts.dolbyVisionHandling = .automatic
        reloadedStuaOpts.objectAudioRendering = .render(.l714)
        let stuaSnapshot = PlayerEngineConfigurator.captureReloadComfortSnapshot(
            comfort: comfort,
            audioEnhancement: .reference,
            audioDelaySeconds: 0,
            session: dvFelSession,
            displayCapabilities: dvPanelCaps
        )
        PlayerEngineConfigurator.applyRestoreDisplayAndUpscaleOptions(stuaSnapshot, session: dvFelSession, to: &reloadedStuaOpts)
        XCTAssertFalse(reloadedStuaOpts.preferDualLayerDolbyVision)
        XCTAssertEqual(reloadedStuaOpts.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertTrue(reloadedStuaOpts.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(reloadedStuaOpts.objectAudioRendering, .render(.l512))

        let stuaSessionForKjeller = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-stua-kjeller",
            roomName: "Stua",
            hardwareProfile: "hdr10-512",
            videoRangeType: "DOVI",
            dvProfile: 7,
            dvEnhancementLayer: "FEL",
            preferDualLayerDolbyVision: false,
            foldsDolbyVisionFEL: false,
            dolbyVisionHandling: "baseLayerOnly",
            objectAudioLayout: "5.1.2"
        )
        comfort.roomProfileLock = .kjellerstua
        comfort.dualLayerOverride = .auto
        let lockedKjellerOpts = PlayerEngineConfigurator.buildLoadOptions(
            session: stuaSessionForKjeller, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0,
            displayCapabilities: hdr10OnlyCaps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824
        )
        XCTAssertTrue(lockedKjellerOpts.preferDualLayerDolbyVision)
        XCTAssertTrue(lockedKjellerOpts.foldsDolbyVisionFEL)
        XCTAssertEqual(lockedKjellerOpts.dolbyVisionHandling, .automatic)
        XCTAssertFalse(lockedKjellerOpts.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(lockedKjellerOpts.objectAudioRendering, .render(.l714))
        XCTAssertTrue(lockedKjellerOpts.confirmAtmos)

        // Transitioning .stua -> .kjellerstua via live reload restores DV dual-layer + FEL + 7.1.4
        var transitionOpts = reloadedStuaOpts
        let kjellerSnapshot = PlayerEngineConfigurator.captureReloadComfortSnapshot(
            comfort: comfort,
            audioEnhancement: .reference,
            audioDelaySeconds: 0,
            session: stuaSessionForKjeller,
            displayCapabilities: hdr10OnlyCaps
        )
        PlayerEngineConfigurator.applyRestoreDisplayAndUpscaleOptions(kjellerSnapshot, session: stuaSessionForKjeller, to: &transitionOpts)
        XCTAssertTrue(transitionOpts.preferDualLayerDolbyVision)
        XCTAssertTrue(transitionOpts.foldsDolbyVisionFEL)
        XCTAssertEqual(transitionOpts.dolbyVisionHandling, .automatic)
        XCTAssertFalse(transitionOpts.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(transitionOpts.objectAudioRendering, .render(.l714))
        XCTAssertTrue(transitionOpts.confirmAtmos)

        // .auto on DV OLED with stale hdr10-512 session keeps initial + reload parity
        comfort.roomProfileLock = .auto
        let autoDvInitialOpts = PlayerEngineConfigurator.buildLoadOptions(
            session: stuaSessionForKjeller, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0,
            displayCapabilities: dvPanelCaps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824
        )
        var autoDvReloadOpts = reloadedStuaOpts
        let autoDvSnapshot = PlayerEngineConfigurator.captureReloadComfortSnapshot(
            comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0,
            session: stuaSessionForKjeller, displayCapabilities: dvPanelCaps
        )
        PlayerEngineConfigurator.applyRestoreDisplayAndUpscaleOptions(autoDvSnapshot, session: stuaSessionForKjeller, to: &autoDvReloadOpts)
        XCTAssertTrue(autoDvInitialOpts.preferDualLayerDolbyVision && autoDvInitialOpts.foldsDolbyVisionFEL)
        XCTAssertEqual(autoDvInitialOpts.dolbyVisionHandling, .automatic)
        XCTAssertFalse(autoDvInitialOpts.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(autoDvInitialOpts.objectAudioRendering, .render(.l714))
        XCTAssertTrue(autoDvReloadOpts.preferDualLayerDolbyVision && autoDvReloadOpts.foldsDolbyVisionFEL)
        XCTAssertEqual(autoDvReloadOpts.dolbyVisionHandling, .automatic)
        XCTAssertFalse(autoDvReloadOpts.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(autoDvReloadOpts.objectAudioRendering, .render(.l714))

        // .auto on dv-fel-714 session preserves DV P7 FEL & 7.1.4 under transient tvOS background revocation
        let revokedCaps = DisplayCapabilities(supportsHDR: false, supportsDolbyVision: false, supportsHDR10: false, supportsHLG: false)
        var revokedRestoreOpts = reloadedStuaOpts
        let revokedSnapshot = PlayerEngineConfigurator.captureReloadComfortSnapshot(
            comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0,
            session: dvFelSession, displayCapabilities: revokedCaps
        )
        PlayerEngineConfigurator.applyRestoreDisplayAndUpscaleOptions(revokedSnapshot, session: dvFelSession, to: &revokedRestoreOpts)
        XCTAssertTrue(revokedRestoreOpts.preferDualLayerDolbyVision && revokedRestoreOpts.foldsDolbyVisionFEL)
        XCTAssertEqual(revokedRestoreOpts.dolbyVisionHandling, .automatic)
        XCTAssertFalse(revokedRestoreOpts.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(revokedRestoreOpts.objectAudioRendering, .render(.l714))
        XCTAssertTrue(revokedRestoreOpts.confirmAtmos)

        // .auto on dv-fel-714 session downgrades both video and speaker layout (5.1.2) on HDR10-only TV
        let autoHdr10InitialOpts = PlayerEngineConfigurator.buildLoadOptions(
            session: dvFelSession, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0,
            displayCapabilities: hdr10OnlyCaps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824
        )
        var autoHdr10ReloadOpts = autoDvReloadOpts
        let autoHdr10Snapshot = PlayerEngineConfigurator.captureReloadComfortSnapshot(
            comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0,
            session: dvFelSession, displayCapabilities: hdr10OnlyCaps
        )
        PlayerEngineConfigurator.applyRestoreDisplayAndUpscaleOptions(autoHdr10Snapshot, session: dvFelSession, to: &autoHdr10ReloadOpts)
        XCTAssertFalse(autoHdr10InitialOpts.preferDualLayerDolbyVision || autoHdr10ReloadOpts.preferDualLayerDolbyVision)
        XCTAssertEqual(autoHdr10InitialOpts.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertEqual(autoHdr10ReloadOpts.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertEqual(autoHdr10InitialOpts.objectAudioRendering, .render(.l512))
        XCTAssertEqual(autoHdr10ReloadOpts.objectAudioRendering, .render(.l512))

        let stuaNoObjSession = PlayerTestFixtures.makeMovieSession(roomName: "Stua", hardwareProfile: "hdr10-512", objectAudioLayout: nil)
        XCTAssertEqual(
            PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(
                comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "7.1.4",
                roomProfileLock: .auto, session: stuaNoObjSession
            ),
            "5.1.2"
        )
        // Auto speaker layout respects maxAudioChannels <= 6 (5.1.2) and supportsAtmos == false (2.0 / .off) even on DV OLED
        let atmos512Caps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsAtmos: true, maxAudioChannels: 6)
        let stereoOnlyCaps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsAtmos: false, maxAudioChannels: 2)
        let atmos714Caps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsAtmos: true, maxAudioChannels: 8)
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "7.1.4", roomProfileLock: .auto, session: dvFelSession, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos512Caps), "5.1.2")
        XCTAssertEqual(PlayerEngineConfigurator.buildLoadOptions(session: dvFelSession, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos512Caps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824).objectAudioRendering, .render(.l512))
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "7.1.4", roomProfileLock: .auto, session: dvFelSession, displayCapabilities: dvPanelCaps, deviceCapabilities: stereoOnlyCaps), "2.0")
        let stereoAutoOpts = PlayerEngineConfigurator.buildLoadOptions(session: dvFelSession, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0, displayCapabilities: dvPanelCaps, deviceCapabilities: stereoOnlyCaps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824)
        XCTAssertEqual(stereoAutoOpts.objectAudioRendering, .off)
        XCTAssertEqual(stereoAutoOpts.audioShaping.maxChannels, 2)
        XCTAssertEqual(PlayerEngineConfigurator.buildLoadOptions(session: dvFelSession, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos714Caps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824).objectAudioRendering, .render(.l714))

        // Live HDMI capabilities take precedence over stale session ("off", "2.0", or "5.1.2" on dv-fel-714) when .auto is active
        let staleStereoSession = PlayerTestFixtures.makeMovieSession(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", objectAudioMode: "off", objectAudioLayout: "2.0")
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "2.0", roomProfileLock: .auto, session: staleStereoSession, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos512Caps), "5.1.2")
        XCTAssertEqual(PlayerEngineConfigurator.buildLoadOptions(session: staleStereoSession, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos512Caps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824).objectAudioRendering, .render(.l512))
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "2.0", roomProfileLock: .auto, session: staleStereoSession, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos714Caps), "7.1.4")
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "7.1.4", roomProfileLock: .auto, session: staleStereoSession, displayCapabilities: dvPanelCaps, deviceCapabilities: nil), "2.0")
        let stale512Session = PlayerTestFixtures.makeMovieSession(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", objectAudioMode: "render", objectAudioLayout: "5.1.2")
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "5.1.2", roomProfileLock: .auto, session: stale512Session, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos714Caps), "7.1.4")
        XCTAssertEqual(PlayerEngineConfigurator.buildLoadOptions(session: stale512Session, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos714Caps, memoryProfile: a19Profile, availableMemoryBytes: 6 * 1_073_741_824).objectAudioRendering, .render(.l714))

        comfort.recognizesBitmapSubtitleText = true
        let ocrHighOpts = PlayerEngineConfigurator.buildLoadOptions(
            session: hdr10Session, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0, memoryProfile: a19Profile, availableMemoryBytes: 2_200 * 1_048_576
        )
        let ocrLowRAMOpts = PlayerEngineConfigurator.buildLoadOptions(
            session: hdr10Session, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0, memoryProfile: a19Profile, availableMemoryBytes: 900 * 1_048_576
        )
        XCTAssertTrue(ocrHighOpts.recognizesBitmapSubtitleText)
        XCTAssertTrue(ocrLowRAMOpts.recognizesBitmapSubtitleText && ocrLowRAMOpts.confirmAtmos)
        XCTAssertFalse(ocrLowRAMOpts.retainsSessionCacheAfterStop)
        XCTAssertEqual(ocrLowRAMOpts.forwardBufferSegments, 32)
        XCTAssertEqual(ocrLowRAMOpts.sessionCacheByteBudget, 0)

        // 1080p SDR Lanczos vs anime lineArt & single warm playback memory mode entry
        let sdr1080 = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-1080p-1", itemId: "movie:tmdb:603", tmdbId: 603, title: "The Matrix",
            resolution: "1080p", videoRangeType: "SDR", videoCodec: "h264", dolbyVisionHandling: "baseLayerOnly"
        )
        comfort.lowResUpscaleMode = .off
        comfort.upscalesFullHDVideo = true
        let optsLanczos = PlayerViewModel.buildLoadOptions(
            session: sdr1080, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0, memoryProfile: a19Profile
        )
        XCTAssertFalse(optsLanczos.upscalesLowResolutionVideo)
        XCTAssertEqual(optsLanczos.upscaleScaler, .lanczos)
        XCTAssertTrue(optsLanczos.upscalesFullHDVideo)
        XCTAssertTrue(PlayerViewModel.isLikelyHeavySoftwareSession(sdr1080, dualLayerOverride: .auto, lowResUpscaleMode: .auto, upscalesFullHDVideo: true, supportsHardwareAV1: true))

        let resolveRespData = try JSONEncoder().encode(
            TvResolveStartResponse(ok: true, resolveId: "res-warm", playbackSession: sdr1080)
        )
        MockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (resp, url.path == "/api/tv/v2/playback/resolve" ? resolveRespData : Data(#"{"ok":true}"#.utf8))
        }

        let purgeCount = TestLockedBox(0)
        let observer = NotificationCenter.default.addObserver(
            forName: ArtworkPipeline.didPurgeMemoryNotification, object: nil, queue: .main
        ) { _ in purgeCount.withLock { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }

        comfort.audioDelayMs = 0
        let transport = MockPlayerTransport()
        let vm = PlayerViewModel(engine: engine, comfort: comfort, transport: transport, audioActivator: MockNativeAudioActivator { _ in }, bindOnInit: false)
        vm.start(
            request: PlaybackLaunchRequest(itemId: "movie:tmdb:603", title: "The Matrix", startPositionSeconds: 0, prepareToken: "sess-1080p-1", preparedSession: sdr1080),
            client: client
        )
        await vm.sessionController.resolveTask?.value
        XCTAssertTrue(ArtworkPipeline.shared.isPlaybackActive)

        vm.adjustAudioDelay(byMs: 25)
        vm.flushPendingAudioDelayCommitIfNeeded()
        XCTAssertTrue(transport.events.contains("audioDelay(25ms)"))
        vm.adjustAudioDelay(byMs: 20)
        vm.teardownAndStop()
        try? await Task.sleep(nanoseconds: 260_000_000)
        XCTAssertFalse(transport.events.contains("audioDelay(45ms)"))
        XCTAssertLessThanOrEqual(purgeCount.withLock { $0 }, 1)
    }

    // MARK: - Exit Blink Guard, Superseded Owner, Deallocation & Early Curtain Abort

    @MainActor
    func testDismissalOwnerGuardMenuDisplayModeDeallocationAndStopReceipt() async throws {
        let host = "player-abort-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.dismiss")
        let engineScope = try SharedTestEngineScope(configured: false)
        defer {
            MockURLProtocol.unregister(host: host)
            engineScope.stop()
            scope.cleanup()
        }
        let engine = engineScope.engine
        let comfort = ComfortPreferences(defaults: scope.defaults)

        XCTAssertTrue(PlayerViewModel.shouldPauseEngineOnDismiss(engineState: .playing, playbackPhase: .playing))
        XCTAssertTrue(PlayerViewModel.shouldPauseEngineOnDismiss(engineState: .paused, playbackPhase: .rebuffering))
        XCTAssertFalse(PlayerViewModel.shouldPauseEngineOnDismiss(engineState: .paused, playbackPhase: .paused))
        XCTAssertFalse(PlayerViewModel.shouldPauseEngineOnDismiss(engineState: .idle, playbackPhase: .idle))

        // Superseded owner skips stop() so back-to-back player transition never stops new stream
        let t1 = MockPlayerTransport(state: .playing, playbackPhase: .playing)
        let t2 = MockPlayerTransport(state: .playing, playbackPhase: .playing)
        let vm1 = PlayerViewModel(engine: engine, comfort: comfort, transport: t1)
        let vm2 = PlayerViewModel(engine: engine, comfort: comfort, transport: t2)
        vm1.start(request: PlaybackLaunchRequest(itemId: "episode:tmdb:100:s1:e1", title: "E1", seriesTitle: "Test", season: 1, episode: 1), client: nil)
        vm1.fatalError = nil
        vm1.playbackPhase = .playing
        vm1.prepareForDismissal()
        vm2.start(request: PlaybackLaunchRequest(itemId: "episode:tmdb:100:s1:e2", title: "E2", seriesTitle: "Test", season: 1, episode: 2), client: nil)
        XCTAssertFalse(PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(vm1.engineOwnerToken))
        vm1.teardownAndStop()
        XCTAssertEqual(t1.events, ["pause"])
        XCTAssertEqual(t1.discardSessionCachesCallCount, 0)
        vm2.teardownAndStop()
        XCTAssertEqual(t2.events, ["stop(true,true)", "discardSessionCaches(false)"])

        // menuDisplayMode .preserveExactMatch skips resetDisplayCriteria on foreground exit
        comfort.menuDisplayMode = .preserveExactMatch
        let optOutTransport = MockPlayerTransport()
        let optOutVM = PlayerViewModel(engine: engine, comfort: comfort, transport: optOutTransport)
        optOutVM.teardownAndStop()
        XCTAssertEqual(optOutTransport.events, ["stop(false,true)", "discardSessionCaches(false)"])
        comfort.menuDisplayMode = .sdr60Hz

        // 12-cycle weak deallocation check across PlayerViewModel and all 5 @MainActor controllers
        for cycle in 0..<12 {
            weak var weakVM: PlayerViewModel?
            weak var weakSession: PlayerSessionController?
            weak var weakTrack: PlayerTrackController?
            weak var weakScrub: PlayerScrubController?
            weak var weakRestore: PlayerRestoreController?
            weak var weakQoS: PlayerQoSReporter?
            do {
                let vm = PlayerViewModel(engine: engine, comfort: comfort, transport: MockPlayerTransport(state: .playing, playbackPhase: .playing), bindOnInit: true)
                weakVM = vm; weakSession = vm.sessionController; weakTrack = vm.trackController
                weakScrub = vm.scrubController; weakRestore = vm.restoreController; weakQoS = vm.qosReporter
                vm.start(request: PlaybackLaunchRequest(itemId: "episode:tmdb:95396:s1:e\(cycle + 1)", title: "E\(cycle + 1)"), client: nil)
                vm.prepareForDismissal()
                vm.teardownAndStop()
            }
            XCTAssertNil(weakVM)
            XCTAssertNil(weakSession)
            XCTAssertNil(weakTrack)
            XCTAssertNil(weakScrub)
            XCTAssertNil(weakRestore)
            XCTAssertNil(weakQoS)
        }

        // Early Back abort during resolving curtain sends stopped heartbeat + StopReceipt delivery
        let resolveGate = TestStepGate()
        let gateLog = TestLockedBox<[String]>([])
        let stoppedHeartbeats = TestLockedBox(0)
        MockURLProtocol.registerAsync(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/resolve" {
                await resolveGate.wait(label: "resolve", log: gateLog)
                return (resp, Data(#"{"ok":false,"status":"failed","resolveId":"r1"}"#.utf8))
            }
            if url.path == "/api/tv/v2/playback/heartbeat" {
                stoppedHeartbeats.withLock { $0 += 1 }
                return (resp, Data(#"{"ok":true,"sessionId":"sess-ep-1","state":"stopped","watchCompleted":true}"#.utf8))
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let client = try MockURLProtocol.makeClient(host: host)
        let vmAbort = PlayerViewModel(engine: engine, comfort: comfort, transport: MockPlayerTransport())
        vmAbort.start(request: PlaybackLaunchRequest(itemId: "movie:tmdb:550", title: "Fight Club", prepareToken: "tvs_handed_1"), client: client)
        await resolveGate.waitUntilStarted()
        let abortDone = expectation(description: "Stopped heartbeat sent on early curtain abort")
        vmAbort.prepareForDismissal()
        vmAbort.teardownAndStop { abortDone.fulfill() }
        await resolveGate.finish()
        await fulfillment(of: [abortDone], timeout: 3.0)
        XCTAssertEqual(stoppedHeartbeats.withLock { $0 }, 1)

        let vmReceipt = PlayerViewModel(engine: engine, comfort: comfort, transport: MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 1850), bindOnInit: false)
        vmReceipt.activeSession = PlayerTestFixtures.makeEpisodeSession(season: 2, episode: 5, runtimeSeconds: 2800)
        vmReceipt.activeClient = client
        vmReceipt.durationSeconds = 2800
        let receiptExp = expectation(description: "Stop receipt delivered")
        var capturedReceipt: PlaybackStopReceipt?
        vmReceipt.prepareForDismissal()
        vmReceipt.teardownAndStop(onComplete: { receiptExp.fulfill() }, onStopReceipt: { capturedReceipt = $0 })
        await fulfillment(of: [receiptExp], timeout: 3.0)
        XCTAssertEqual(capturedReceipt?.seasonNumber, 2)
        XCTAssertEqual(capturedReceipt?.episodeNumber, 5)
        XCTAssertEqual(capturedReceipt?.completed, true)
    }

    @MainActor
    func testOutgoingPictureHoldWarmPromotionAndStaleWatchdogGuards() async throws {
        let host = "warm-promo-\(UUID().uuidString.lowercased()).invalid"
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.hold")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            engineScope.stop()
            scope.cleanup()
        }
        let engine = engineScope.engine
        let comfort = ComfortPreferences(defaults: scope.defaults)

        let prepSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-prep-1", candidateId: "cand-1")
        let promoSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-promo-2", candidateId: "cand-2")
        let switchedSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-switch-3", candidateId: "cand-3")
        let promoData = try JSONSerialization.data(withJSONObject: ["ok": true, "status": "ready", "resolveId": "res-promo-2", "playbackSession": try PlayerTestFixtures.sessionJSONObject(promoSession)])
        let switchData = try JSONSerialization.data(withJSONObject: ["ok": true, "playbackSession": try PlayerTestFixtures.sessionJSONObject(switchedSession)])

        MockURLProtocol.register(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/resolve" {
                return (resp, promoData)
            }
            if url.path.hasSuffix("/switch") {
                return (resp, switchData)
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let promoTransport = MockPlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .loopback, currentTime: 100)
        let promoVM = PlayerViewModel(engine: engine, comfort: comfort, transport: promoTransport, audioActivator: MockNativeAudioActivator { _ in }, bindOnInit: false)
        let promoClient = try MockURLProtocol.makeClient(host: host)
        promoVM.activeClient = promoClient

        await promoVM.sessionController.runResolveAndLoad(
            request: PlaybackLaunchRequest(itemId: prepSession.item.itemId, title: prepSession.item.title, prepareToken: "sess-prep-1", preparedSession: prepSession),
            client: promoClient
        )
        XCTAssertEqual(promoVM.activeSession?.sessionId, "sess-promo-2")
        XCTAssertTrue(promoVM.sessionController.isHoldingOutgoingPicture)
        promoVM.hasFirstFrameReadyForDisplay = true
        XCTAssertFalse(promoVM.sessionController.isHoldingOutgoingPicture)

        // Stale first-frame watchdog does not drop outgoing hold mid-switch
        promoVM.sessionController.armFirstFrameFallbackWatchdog(timeoutNanoseconds: 25_000_000)
        var midLoadHolding = false
        promoTransport.onLoadStream = { _, _, _ in
            try await Task.sleep(nanoseconds: 55_000_000)
            midLoadHolding = promoVM.sessionController.isHoldingOutgoingPicture
        }
        await promoVM.switchSource(to: "cand-3")
        XCTAssertTrue(midLoadHolding)
        promoVM.fatalError = "Avspillingsfeil"
        XCTAssertFalse(promoVM.sessionController.isHoldingOutgoingPicture)
        promoVM.teardownAndStop()
    }

    // MARK: - AudioSession Coordinator, QMS / HDR Menu Criteria & Foreground Restore

    @MainActor
    func testAudioSessionQMSMenuCriteriaPausedRestoreOrderingAndForegroundRestore() async throws {
        let host = "restore-subs-\(UUID().uuidString.lowercased()).invalid"
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.restore")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            engineScope.stop()
            scope.cleanup()
        }
        let engine = engineScope.engine

        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldActivateNativeAudioSession(for: .loopback))
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldActivateNativeAudioSession(for: .remoteBypass))
        XCTAssertFalse(PlayerAudioSessionCoordinator.shouldActivateNativeAudioSession(for: .software))
        XCTAssertTrue(PlayerAudioSessionCoordinator.isBinauralAudioRoute(portTypes: [.bluetoothA2DP]))
        XCTAssertFalse(PlayerAudioSessionCoordinator.isBinauralAudioRoute(portTypes: [.HDMI]))

        let coordinator = PlayerAudioSessionCoordinator()
        XCTAssertNil(PlayerAudioSessionCoordinator.snappedMenuRefreshRate(fromHz: 23.976))
        XCTAssertEqual(try XCTUnwrap(PlayerAudioSessionCoordinator.snappedMenuRefreshRate(fromHz: 50.01)), 50.0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(PlayerAudioSessionCoordinator.snappedMenuRefreshRate(fromHz: 59.94)), Float(60_000.0 / 1_001.0), accuracy: 0.001)
        XCTAssertTrue(coordinator.recordSampledMenuRefreshRate(rawHz: 50.0, hasPreferredDisplayCriteria: false, isDisplayModeSwitchInProgress: false, hasActivePlayback: false))
        XCTAssertEqual(coordinator.effectiveMenuRefreshRateHz, 50.0, accuracy: 0.001)

        XCTAssertNil(PlayerAudioSessionCoordinator.hdrMenuFormatDescription(for: .sdr))
        let dvDesc = try XCTUnwrap(PlayerAudioSessionCoordinator.hdrMenuFormatDescription(for: .dolbyVision))
        let dvExts = try XCTUnwrap(CMFormatDescriptionGetExtensions(dvDesc) as? [CFString: Any])
        let dvAtoms = try XCTUnwrap(dvExts[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] as? [String: Data])
        XCTAssertEqual(Array(try XCTUnwrap(dvAtoms["dvcC"]).prefix(5)), [0x01, 0x00, 0x10, 0x35, 0x10])
        XCTAssertNotNil(PlayerAudioSessionCoordinator.hdrMenuFormatDescription(for: .hlg))
        XCTAssertNil(MenuHDRDynamicRange(videoFormat: .sdr))
        XCTAssertEqual(MenuHDRDynamicRange(videoFormat: .hdr10), .pqHDR)
        XCTAssertEqual(MenuHDRDynamicRange(videoFormat: .hdr10Plus), .pqHDR)
        XCTAssertEqual(MenuHDRDynamicRange(videoFormat: .hlg), .hlg)
        XCTAssertEqual(MenuHDRDynamicRange(videoFormat: .dolbyVision), .dolbyVision)
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: false, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: true,
            lastAppliedRefreshRate: 60.0, lastAppliedDynamicRange: .pqHDR,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: true, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: true,
            lastAppliedRefreshRate: 50.0, lastAppliedDynamicRange: .pqHDR,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))
        // Matching lastAppliedCriteria + value state deduplicates even if AVDisplayCriteria.isEqual only checks pointer identity
        XCTAssertFalse(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: true, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: true,
            lastAppliedRefreshRate: 60.0, lastAppliedDynamicRange: .pqHDR,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))
        // External preferredDisplayCriteria change at same 60 Hz rate must re-apply target criteria
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: true, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: false,
            lastAppliedRefreshRate: 60.0, lastAppliedDynamicRange: .pqHDR,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: true, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: true,
            lastAppliedRefreshRate: 60.0, lastAppliedDynamicRange: .dolbyVision,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))

        let qmsCoordinator = PlayerAudioSessionCoordinator()
        var activeCriteria: AVDisplayCriteria?
        var criteriaSetCount = 0
        qmsCoordinator.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: .hdr10,
            isDisplayCriteriaMatchingEnabled: true,
            currentDisplayCriteria: { activeCriteria },
            setDisplayCriteria: { activeCriteria = $0; criteriaSetCount += 1 }
        )
        XCTAssertEqual(criteriaSetCount, 1)
        XCTAssertEqual(qmsCoordinator.appliedMenuDisplayCriteriaState?.dynamicRange, .pqHDR)
        XCTAssertNotNil(qmsCoordinator.lastAppliedMenuDisplayCriteria)

        var resetCount = 0
        qmsCoordinator.holdDisplayCriteriaUntilBackground(
            shouldExecute: { true },
            performReset: { activeCriteria = nil; resetCount += 1 }
        )
        XCTAssertEqual(qmsCoordinator.appliedMenuDisplayCriteriaState?.dynamicRange, .pqHDR)
        XCTAssertNotNil(qmsCoordinator.lastAppliedMenuDisplayCriteria)

        // Untouched activeCriteria with same PQ dynamic range (.hdr10Plus) is deduplicated
        qmsCoordinator.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: .hdr10Plus,
            isDisplayCriteriaMatchingEnabled: true,
            currentDisplayCriteria: { activeCriteria },
            setDisplayCriteria: { activeCriteria = $0; criteriaSetCount += 1 }
        )
        XCTAssertEqual(criteriaSetCount, 1)

        // External 60 Hz dynamic-range override (e.g. Dolby Vision) forces restoration
        activeCriteria = AVDisplayCriteria(refreshRate: 60.0, formatDescription: dvDesc)
        qmsCoordinator.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: .hdr10,
            isDisplayCriteriaMatchingEnabled: true,
            currentDisplayCriteria: { activeCriteria },
            setDisplayCriteria: { activeCriteria = $0; criteriaSetCount += 1 }
        )
        XCTAssertEqual(criteriaSetCount, 2)

        qmsCoordinator.handleDetailDisappear(isLaunchingPlayback: true, isShowingSourcePicker: false)
        qmsCoordinator.handleDetailDisappear(isLaunchingPlayback: false, isShowingSourcePicker: false, keepDisplayModeInMenu: true)
        XCTAssertEqual(resetCount, 0)
        qmsCoordinator.handleDetailDisappear(isLaunchingPlayback: false, isShowingSourcePicker: false)
        XCTAssertEqual(resetCount, 1)
        XCTAssertNil(qmsCoordinator.appliedMenuDisplayCriteriaState)
        XCTAssertNil(qmsCoordinator.lastAppliedMenuDisplayCriteria)

        qmsCoordinator.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: .hlg,
            isDisplayCriteriaMatchingEnabled: true,
            currentDisplayCriteria: { activeCriteria },
            setDisplayCriteria: { activeCriteria = $0; criteriaSetCount += 1 }
        )
        XCTAssertEqual(qmsCoordinator.appliedMenuDisplayCriteriaState?.dynamicRange, .hlg)
        qmsCoordinator.cancelDeferredDisplayCriteriaReset()
        XCTAssertNil(qmsCoordinator.appliedMenuDisplayCriteriaState)
        XCTAssertNil(qmsCoordinator.lastAppliedMenuDisplayCriteria)

        // Paused restore: off-main native audio activation strictly precedes play() and respects cancellation
        let log = TestLockedBox<[String]>([])
        let gate = TestStepGate()
        let pausedTransport = MockPlayerTransport(state: .paused, playbackPhase: .paused)
        pausedTransport.onPlay = { log.withLock { $0.append("play") } }
        let comfort = ComfortPreferences(defaults: scope.defaults)
        let pausedVM = PlayerViewModel(
            engine: engine, comfort: comfort, transport: pausedTransport,
            audioActivator: MockNativeAudioActivator { _ in await gate.wait(label: "activate", log: log) }
        )
        pausedVM.isResolving = false
        pausedVM.needsNativeAudioActivationAfterPausedRestore = true
        pausedVM.togglePlayPause()
        await gate.waitUntilStarted()
        let task1 = pausedVM.pausedRestoreResumeTask
        await gate.finish()
        await task1?.value
        XCTAssertEqual(log.withLock { $0 }, ["activate_start", "activate_end", "play"])
        XCTAssertFalse(pausedVM.needsNativeAudioActivationAfterPausedRestore)

        log.withLock { $0.removeAll() }
        await gate.reset()
        pausedTransport.state = .paused; pausedTransport.playbackPhase = .paused
        pausedVM.needsNativeAudioActivationAfterPausedRestore = true
        pausedVM.togglePlayPause()
        await gate.waitUntilStarted()
        let task2 = pausedVM.pausedRestoreResumeTask
        pausedVM.handleScenePhaseChange(.background)
        await gate.finish()
        await task2?.value
        XCTAssertEqual(log.withLock { $0 }, ["activate_start", "activate_end"])
        pausedVM.teardownAndStop()

        // Foreground restore reloads options with external subtitles + wireless lip-sync zeroing + stereo 2.0 binaural suppression
        comfort.audioDelayMs = -50
        comfort.lowResUpscaleMode = .animeLineArt
        let extSub = TvExternalSubtitle(id: "ext-nob-1", url: "/api/tv/v2/subtitles/sess-r1/0/nob.srt", format: "srt", language: "nob", name: "Norsk", isDefault: true)
        let restoreSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-r1", startPositionSeconds: 120,
            tracks: TvSessionTracks(externalSubtitles: [extSub]),
            objectAudioLayout: "2.0"
        )
        let client = try MockURLProtocol.makeClient(host: host)
        let restoreTransport = MockPlayerTransport(state: .paused, playbackPhase: .paused, videoRoute: .loopback, currentTime: 420, needsForegroundVideoRestore: true)
        let restoreVM = PlayerViewModel(engine: engine, comfort: comfort, transport: restoreTransport, bindOnInit: false)
        restoreVM.activeSession = restoreSession
        restoreVM.activeClient = client
        restoreVM.isResolving = false
        restoreVM.lastForegroundPlaybackWasPlaying = true
        restoreVM.sessionController.isHoldingOutgoingPicture = true
        restoreTransport.isHoldingOutgoingPicture = true

        restoreVM.handleAudioRouteChange(isWirelessOverride: true, isBinauralOverride: true)
        XCTAssertEqual(restoreTransport.lastAudioDelaySeconds, 0)
        restoreVM.handleAudioRouteChange(isWirelessOverride: false, isBinauralOverride: false)
        XCTAssertEqual(restoreTransport.lastAudioDelaySeconds ?? 0, -0.05, accuracy: 0.0001)
        XCTAssertTrue(restoreTransport.events.contains("audioDelay(-50ms)"))
        XCTAssertEqual(restoreTransport.events.last, "audioShaping(0.0)")

        restoreVM.handleScenePhaseChange(.active)
        await restoreVM.restoreController.foregroundRestoreTask?.value
        XCTAssertEqual(restoreTransport.reloadCallCount, 1)
        XCTAssertEqual(restoreTransport.lastReloadedOptions?.externalSubtitles.count, 1)
        XCTAssertEqual(restoreTransport.lastReloadedOptions?.upscaleScaler, .lineArt)
        XCTAssertEqual(restoreTransport.releaseOutgoingPictureCallCount, 1)
        XCTAssertEqual(restoreTransport.state, .playing)

        let stereoOpts = PlayerEngineConfigurator.buildLoadOptions(
            session: restoreSession, client: client, comfort: comfort,
            audioEnhancement: .reference, audioDelaySeconds: 0, binauralAudioActive: true
        )
        XCTAssertEqual(stereoOpts.objectAudioRendering, .off)
        XCTAssertFalse(stereoOpts.audioShaping.binaural)
        XCTAssertEqual(stereoOpts.audioShaping.maxChannels, 2)
    }
}
