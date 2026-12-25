import LunaEngine
import AVFoundation
import Foundation
import MediaPlayer
import UIKit
import XCTest
@testable import Luna

private func readyResolveJSON(_ session: TvPlaybackSession, resolveId: String) throws -> Data {
    try PlayerTestFixtures.sessionPayload(session, status: "ready", resolveId: resolveId)
}

final class PlayerLifecycleAndRestoreTests: XCTestCase {
    @MainActor
    private func buildOpts(
        session: TvPlaybackSession, client: LunaCoreClient, comfort: ComfortPreferences,
        delay: Double = 0, displayCaps: LunaDisplayCapabilities = LunaPlaybackEngine.displayCapabilities, deviceCaps: TvDeviceCapabilities? = nil,
        memoryProfile: DeviceMemoryProfile, availableMB: UInt64 = 6 * 1024
    ) -> LunaLoadConfiguration {
        PlayerEngineConfigurator.buildLoadOptions(
            session: session, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: delay,
            displayCapabilities: displayCaps, deviceCapabilities: deviceCaps,
            memoryProfile: memoryProfile, availableMemoryBytes: availableMB * 1_048_576
        ).configuration
    }

    @MainActor
    private func applyReloadSnapshot(
        session: TvPlaybackSession, comfort: ComfortPreferences, displayCaps: LunaDisplayCapabilities, to opts: inout LunaLoadConfiguration
    ) {
        let snapshot = PlayerEngineConfigurator.captureReloadComfortSnapshot(comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0, session: session, displayCapabilities: displayCaps)
        PlayerEngineConfigurator.applyRestoreDisplayAndUpscaleOptions(snapshot, session: session, to: &opts)
    }

    // MARK: - Shared Engine Invariants, NowPlaying, LoadOptions & Memory Mode

    @MainActor
    func testSharedEngineLoadOptionsUpscaleAttachmentsAndPlaybackMemoryMode() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "warm-memory", scopePrefix: "luna.test.opts")
        defer { h.cleanup() }
        let engine = h.engine, comfort = h.comfort

        XCTAssertFalse(engine.deactivatesAudioSessionOnStop)
        XCTAssertTrue(engine.nativeAudioSessionActivationEnabled)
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
        comfort.audioDelayMs = -45
        let binauralShaping = comfort.buildAudioShaping(enhancement: .dialogueLift, binaural: true)
        XCTAssertTrue(binauralShaping.binaural)
        XCTAssertEqual(binauralShaping.dialogueGainDB, 4.0)

        let client = try MockURLProtocol.makeClient(host: h.host)
        let hdr10Session = PlayerTestFixtures.makeMovieSession(sizeBytes: 64_424_509_440, declaredDurationSeconds: 9960, preferDualLayerDolbyVision: true, foldsDolbyVisionFEL: true, objectAudioLayout: "5.1.2")
        let hdr10OnlyCaps = LunaDisplayCapabilities(supportsHDR: true, supportsDolbyVision: false, supportsHDR10: true, supportsHLG: true)
        let optsHigh = buildOpts(session: hdr10Session, client: client, comfort: comfort, delay: Double(comfort.audioDelayMs) / 1000.0, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile, availableMB: 2_048)
        XCTAssertEqual(optsHigh.audioDelaySeconds, -0.045, accuracy: 0.0001)
        XCTAssertFalse(optsHigh.preferDualLayerDolbyVision || optsHigh.foldsDolbyVisionFEL)
        XCTAssertEqual(optsHigh.untaggedVideoColor, .hdr10)
        XCTAssertEqual(optsHigh.objectAudioRendering, .render(.l512))
        XCTAssertTrue(optsHigh.confirmAtmos)
        XCTAssertFalse(optsHigh.retainsSessionCacheAfterStop)
        XCTAssertEqual(optsHigh.sessionCacheByteBudget, 1_024 * 1_048_576)
        XCTAssertEqual(optsHigh.sessionCacheHardLimitBytes, (1_024 + 256) * 1_048_576)
        XCTAssertEqual(optsHigh.sessionCacheFreeReserveBytes, 2 * 1_073_741_824)
        XCTAssertEqual(optsHigh.sourceTailPrefetchBytes, 4_194_304)
        XCTAssertTrue(optsHigh.boundsResumedHeadFetch)
        XCTAssertEqual(optsHigh.maxConcurrentSourceRequests, 8)
        XCTAssertEqual(optsHigh.forwardBufferSegments, 96)
        XCTAssertEqual(optsHigh.sourceOpenPolicy, LunaSourceOpenPolicy(firstByteTimeout: 15, sizeProbeTimeout: 25))
        XCTAssertTrue(optsHigh.deinterlaceDecomb)
        XCTAssertNotNil(optsHigh.ewaLanczos)
        XCTAssertFalse(optsHigh.skipsContainerAttachments || optsHigh.readsContainerAttachmentsAtOpen || optsHigh.recognizesBitmapSubtitleText)

        let opts7GB = buildOpts(session: hdr10Session, client: client, comfort: comfort, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile, availableMB: 7 * 1024)
        XCTAssertEqual(opts7GB.sessionCacheByteBudget, 4 * 1_073_741_824)
        XCTAssertEqual(opts7GB.sessionCacheHardLimitBytes, 4 * 1_073_741_824)
        let opts4GBHeadroom = buildOpts(session: hdr10Session, client: client, comfort: comfort, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile, availableMB: 4 * 1024)
        XCTAssertEqual(opts4GBHeadroom.sessionCacheByteBudget, (4_096 - 1_024) * 1_048_576)
        let archiveSession = PlayerTestFixtures.makeMovieSession(source: "archive", tier: "archive", preferDualLayerDolbyVision: false, foldsDolbyVisionFEL: true)
        let optsArchive = buildOpts(session: archiveSession, client: client, comfort: comfort, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile, availableMB: 4 * 1024)
        XCTAssertEqual(optsArchive.sourceOpenPolicy, LunaSourceOpenPolicy(firstByteTimeout: 28, sizeProbeTimeout: 45))

        let vfsColdSession = PlayerTestFixtures.makeMovieSession(source: "infinidysk", tier: "vfs", preferDualLayerDolbyVision: false, foldsDolbyVisionFEL: true)
        let optsVfsCold = buildOpts(session: vfsColdSession, client: client, comfort: comfort, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile, availableMB: 4 * 1024)
        XCTAssertTrue(optsVfsCold.skipsContainerAttachments)
        XCTAssertEqual(optsVfsCold.maxConcurrentSourceRequests, 2)
        XCTAssertEqual(optsVfsCold.sourceTailPrefetchBytes, 4_194_304)
        let vfsAssSession = TvPlaybackSession(
            sessionId: vfsColdSession.sessionId,
            streamToken: vfsColdSession.streamToken,
            roomName: vfsColdSession.roomName,
            hardwareProfile: vfsColdSession.hardwareProfile,
            item: vfsColdSession.item,
            selectedCandidate: vfsColdSession.selectedCandidate,
            stream: vfsColdSession.stream,
            tracks: TvSessionTracks(embeddedSubtitles: [TvSessionEmbeddedSubtitleTrack(streamIndex: 3, codec: "ass", language: "eng")]),
            aetherConfig: vfsColdSession.aetherConfig
        )
        XCTAssertFalse(buildOpts(session: vfsAssSession, client: client, comfort: comfort, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile, availableMB: 4 * 1024).skipsContainerAttachments)
        let vfsJaItem = TvPlaybackItemContext(
            itemId: vfsColdSession.item.itemId, mediaType: vfsColdSession.item.mediaType, ids: vfsColdSession.item.ids,
            title: vfsColdSession.item.title, originalLanguage: "ja"
        )
        let vfsJaSession = TvPlaybackSession(
            sessionId: vfsColdSession.sessionId, streamToken: vfsColdSession.streamToken,
            roomName: vfsColdSession.roomName, hardwareProfile: vfsColdSession.hardwareProfile,
            item: vfsJaItem, selectedCandidate: vfsColdSession.selectedCandidate,
            stream: vfsColdSession.stream, aetherConfig: vfsColdSession.aetherConfig
        )
        XCTAssertFalse(buildOpts(session: vfsJaSession, client: client, comfort: comfort, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile, availableMB: 4 * 1024).skipsContainerAttachments)

        func assertDVOpts(
            _ opts: LunaLoadConfiguration, dualLayer: Bool, handling: LunaDolbyVisionHandling,
            preferHDR10Plus: Bool? = nil, layout: LunaSpatialSpeakerLayout, confirmAtmos: Bool? = nil,
            file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertEqual(opts.preferDualLayerDolbyVision, dualLayer, file: file, line: line)
            XCTAssertEqual(opts.foldsDolbyVisionFEL, dualLayer, file: file, line: line)
            XCTAssertEqual(opts.dolbyVisionHandling, handling, file: file, line: line)
            if let preferHDR10Plus { XCTAssertEqual(opts.preferHDR10PlusOverForcedDolbyVision, preferHDR10Plus, file: file, line: line) }
            XCTAssertEqual(opts.objectAudioRendering, .render(layout), file: file, line: line)
            if let confirmAtmos { XCTAssertEqual(opts.confirmAtmos, confirmAtmos, file: file, line: line) }
        }

        // RoomProfileLockMode overrides EDID & session profile across initial mount and reload snapshots
        let dvFelSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-dv-fel-1", roomName: "Kjellerstua", hardwareProfile: "dv-fel-714",
            videoRangeType: "DOVI", dvProfile: 7, dvEnhancementLayer: "FEL",
            preferDualLayerDolbyVision: true, foldsDolbyVisionFEL: true, dolbyVisionHandling: "automatic", objectAudioLayout: "7.1.4"
        )
        let dvPanelCaps = LunaDisplayCapabilities(supportsHDR: true, supportsDolbyVision: true, supportsHDR10: true, supportsHLG: true)
        comfort.roomProfileLock = .stua; comfort.dualLayerOverride = .forceOn
        let lockedStuaOpts = buildOpts(session: dvFelSession, client: client, comfort: comfort, displayCaps: dvPanelCaps, memoryProfile: a19Profile)
        assertDVOpts(lockedStuaOpts, dualLayer: false, handling: .baseLayerOnly, preferHDR10Plus: true, layout: .l512)
        XCTAssertEqual(lockedStuaOpts.audioShaping.dialogueGainDB, 0)

        var reloadedStuaOpts = lockedStuaOpts
        reloadedStuaOpts.preferDualLayerDolbyVision = true; reloadedStuaOpts.dolbyVisionHandling = .automatic; reloadedStuaOpts.objectAudioRendering = .render(.l714)
        applyReloadSnapshot(session: dvFelSession, comfort: comfort, displayCaps: dvPanelCaps, to: &reloadedStuaOpts)
        assertDVOpts(reloadedStuaOpts, dualLayer: false, handling: .baseLayerOnly, preferHDR10Plus: true, layout: .l512)

        let stuaSessionForKjeller = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-stua-kjeller", roomName: "Stua", hardwareProfile: "hdr10-512",
            videoRangeType: "DOVI", dvProfile: 7, dvEnhancementLayer: "FEL",
            preferDualLayerDolbyVision: false, foldsDolbyVisionFEL: false, dolbyVisionHandling: "baseLayerOnly", objectAudioLayout: "5.1.2"
        )
        comfort.roomProfileLock = .kjellerstua; comfort.dualLayerOverride = .auto
        let lockedKjellerOpts = buildOpts(session: stuaSessionForKjeller, client: client, comfort: comfort, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile)
        assertDVOpts(lockedKjellerOpts, dualLayer: true, handling: .automatic, preferHDR10Plus: false, layout: .l714, confirmAtmos: true)

        // Transitioning .stua -> .kjellerstua via live reload restores DV dual-layer + FEL + 7.1.4
        var transitionOpts = reloadedStuaOpts
        applyReloadSnapshot(session: stuaSessionForKjeller, comfort: comfort, displayCaps: hdr10OnlyCaps, to: &transitionOpts)
        assertDVOpts(transitionOpts, dualLayer: true, handling: .automatic, preferHDR10Plus: false, layout: .l714, confirmAtmos: true)

        // .auto on DV OLED with stale hdr10-512 session keeps initial + reload parity
        comfort.roomProfileLock = .auto
        let autoDvInitialOpts = buildOpts(session: stuaSessionForKjeller, client: client, comfort: comfort, displayCaps: dvPanelCaps, memoryProfile: a19Profile)
        var autoDvReloadOpts = reloadedStuaOpts
        applyReloadSnapshot(session: stuaSessionForKjeller, comfort: comfort, displayCaps: dvPanelCaps, to: &autoDvReloadOpts)
        assertDVOpts(autoDvInitialOpts, dualLayer: true, handling: .automatic, preferHDR10Plus: false, layout: .l714)
        assertDVOpts(autoDvReloadOpts, dualLayer: true, handling: .automatic, preferHDR10Plus: false, layout: .l714)

        // .auto on dv-fel-714 session preserves DV P7 FEL & 7.1.4 under transient tvOS background revocation
        let revokedCaps = LunaDisplayCapabilities(supportsHDR: false, supportsDolbyVision: false, supportsHDR10: false, supportsHLG: false)
        var revokedRestoreOpts = reloadedStuaOpts
        applyReloadSnapshot(session: dvFelSession, comfort: comfort, displayCaps: revokedCaps, to: &revokedRestoreOpts)
        assertDVOpts(revokedRestoreOpts, dualLayer: true, handling: .automatic, preferHDR10Plus: false, layout: .l714, confirmAtmos: true)

        // .auto on dv-fel-714 session downgrades both video and speaker layout (5.1.2) on HDR10-only TV
        let autoHdr10InitialOpts = buildOpts(session: dvFelSession, client: client, comfort: comfort, displayCaps: hdr10OnlyCaps, memoryProfile: a19Profile)
        var autoHdr10ReloadOpts = autoDvReloadOpts
        applyReloadSnapshot(session: dvFelSession, comfort: comfort, displayCaps: hdr10OnlyCaps, to: &autoHdr10ReloadOpts)
        XCTAssertFalse(autoHdr10InitialOpts.preferDualLayerDolbyVision || autoHdr10ReloadOpts.preferDualLayerDolbyVision)
        XCTAssertEqual(autoHdr10InitialOpts.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertEqual(autoHdr10ReloadOpts.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertEqual(autoHdr10InitialOpts.objectAudioRendering, .render(.l512))
        XCTAssertEqual(autoHdr10ReloadOpts.objectAudioRendering, .render(.l512))

        let stuaNoObjSession = PlayerTestFixtures.makeMovieSession(roomName: "Stua", hardwareProfile: "hdr10-512", objectAudioLayout: nil)
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "7.1.4", roomProfileLock: .auto, session: stuaNoObjSession), "5.1.2")
        // Auto speaker layout respects maxAudioChannels <= 6 (5.1.2) and supportsAtmos == false (2.0 / .off) even on DV OLED
        let atmos512Caps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsAtmos: true, maxAudioChannels: 6)
        let stereoOnlyCaps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsAtmos: false, maxAudioChannels: 2)
        let atmos714Caps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsAtmos: true, maxAudioChannels: 8)
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "7.1.4", roomProfileLock: .auto, session: dvFelSession, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos512Caps), "5.1.2")
        XCTAssertEqual(buildOpts(session: dvFelSession, client: client, comfort: comfort, displayCaps: dvPanelCaps, deviceCaps: atmos512Caps, memoryProfile: a19Profile).objectAudioRendering, .render(.l512))
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "7.1.4", roomProfileLock: .auto, session: dvFelSession, displayCapabilities: dvPanelCaps, deviceCapabilities: stereoOnlyCaps), "2.0")
        let stereoAutoOpts = buildOpts(session: dvFelSession, client: client, comfort: comfort, displayCaps: dvPanelCaps, deviceCaps: stereoOnlyCaps, memoryProfile: a19Profile)
        XCTAssertEqual(stereoAutoOpts.objectAudioRendering, .off)
        XCTAssertEqual(stereoAutoOpts.audioShaping.maxChannels, 2)
        XCTAssertEqual(buildOpts(session: dvFelSession, client: client, comfort: comfort, displayCaps: dvPanelCaps, deviceCaps: atmos714Caps, memoryProfile: a19Profile).objectAudioRendering, .render(.l714))

        // Live HDMI capabilities take precedence over stale session ("off", "2.0", or "5.1.2" on dv-fel-714) when .auto is active
        let staleStereoSession = PlayerTestFixtures.makeMovieSession(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", objectAudioMode: "off", objectAudioLayout: "2.0")
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "2.0", roomProfileLock: .auto, session: staleStereoSession, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos512Caps), "5.1.2")
        XCTAssertEqual(buildOpts(session: staleStereoSession, client: client, comfort: comfort, displayCaps: dvPanelCaps, deviceCaps: atmos512Caps, memoryProfile: a19Profile).objectAudioRendering, .render(.l512))
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "2.0", roomProfileLock: .auto, session: staleStereoSession, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos714Caps), "7.1.4")
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "7.1.4", roomProfileLock: .auto, session: staleStereoSession, displayCapabilities: dvPanelCaps, deviceCapabilities: nil), "2.0")
        let stale512Session = PlayerTestFixtures.makeMovieSession(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", objectAudioMode: "render", objectAudioLayout: "5.1.2")
        XCTAssertEqual(PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(comfortSpeakerLayoutOverride: .auto, comfortEffectiveSpeakerLayout: "5.1.2", roomProfileLock: .auto, session: stale512Session, displayCapabilities: dvPanelCaps, deviceCapabilities: atmos714Caps), "7.1.4")
        XCTAssertEqual(buildOpts(session: stale512Session, client: client, comfort: comfort, displayCaps: dvPanelCaps, deviceCaps: atmos714Caps, memoryProfile: a19Profile).objectAudioRendering, .render(.l714))

        comfort.recognizesBitmapSubtitleText = true
        let ocrHighOpts = buildOpts(session: hdr10Session, client: client, comfort: comfort, memoryProfile: a19Profile, availableMB: 2_200)
        let ocrLowRAMOpts = buildOpts(session: hdr10Session, client: client, comfort: comfort, memoryProfile: a19Profile, availableMB: 900)
        XCTAssertTrue(ocrHighOpts.recognizesBitmapSubtitleText)
        XCTAssertTrue(ocrLowRAMOpts.recognizesBitmapSubtitleText && ocrLowRAMOpts.confirmAtmos)
        XCTAssertFalse(ocrLowRAMOpts.retainsSessionCacheAfterStop)
        XCTAssertEqual(ocrLowRAMOpts.forwardBufferSegments, 48)
        XCTAssertEqual(ocrLowRAMOpts.sessionCacheByteBudget, 0)
        XCTAssertNil(ocrLowRAMOpts.sessionCacheHardLimitBytes)

        // 1080p SDR upscale .off disables all upscaling; .auto enables EWA Lanczos; HDR10+ handling follows room & forceOff
        let sdr1080 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-1080p-1", itemId: "movie:tmdb:603", tmdbId: 603, title: "The Matrix", resolution: "1080p", videoRangeType: "SDR", videoCodec: "h264", dolbyVisionHandling: "baseLayerOnly")
        comfort.lowResUpscaleMode = .off
        let optsOff = buildOpts(session: sdr1080, client: client, comfort: comfort, memoryProfile: a19Profile, availableMB: 6 * 1024)
        XCTAssertFalse(optsOff.upscalesLowResolutionVideo)
        XCTAssertFalse(optsOff.upscalesFullHDVideo)
        XCTAssertNil(optsOff.ewaLanczos)
        comfort.lowResUpscaleMode = .auto
        let optsAuto = buildOpts(session: sdr1080, client: client, comfort: comfort, memoryProfile: a19Profile, availableMB: 6 * 1024)
        XCTAssertTrue(optsAuto.upscalesLowResolutionVideo)
        XCTAssertTrue(optsAuto.upscalesFullHDVideo)
        XCTAssertNotNil(optsAuto.ewaLanczos)
        XCTAssertEqual(optsAuto.ewaLanczos?.sigmoid, true)
        comfort.roomProfileLock = .stua
        comfort.dualLayerOverride = .forceOff
        let stuaHdr10Plus = buildOpts(session: sdr1080, client: client, comfort: comfort, memoryProfile: a19Profile, availableMB: 6 * 1024)
        XCTAssertEqual(stuaHdr10Plus.hdr10PlusHandling, .keep)
        comfort.roomProfileLock = .kjellerstua
        let kjellerStrip = buildOpts(session: sdr1080, client: client, comfort: comfort, memoryProfile: a19Profile, availableMB: 6 * 1024)
        XCTAssertEqual(kjellerStrip.hdr10PlusHandling, .strip)
        XCTAssertEqual(kjellerStrip.dolbyVisionHandling, .baseLayerOnlyForProfile7)
        comfort.roomProfileLock = .auto
        comfort.dualLayerOverride = .auto
        #if os(tvOS)
        XCTAssertFalse(DeviceHardwareCapabilities.supportsHardwareAV1)
        #endif

        let resolveRespData = try readyResolveJSON(sdr1080, resolveId: "res-warm")
        MockURLProtocol.register(host: h.host) { req in
            let url = try XCTUnwrap(req.url)
            return try MockURLProtocol.okResponse(url, url.path == "/api/tv/v2/playback/resolve" ? resolveRespData : Data(#"{"ok":true}"#.utf8))
        }

        let purgeCount = TestLockedBox(0)
        let observer = NotificationCenter.default.addObserver(forName: ArtworkPipeline.didPurgeMemoryNotification, object: nil, queue: .main) { _ in
            purgeCount.withLock { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        comfort.audioDelayMs = 0
        let transport = MockPlayerTransport()
        let vm = PlayerViewModel(engine: engine, comfort: comfort, transport: transport, bindOnInit: false)
        vm.start(request: PlaybackLaunchRequest(itemId: "movie:tmdb:603", title: "The Matrix", startPositionSeconds: 0, prepareToken: "sess-1080p-1", preparedSession: sdr1080), client: client)
        await vm.sessionController.resolveTask?.value
        XCTAssertTrue(ArtworkPipeline.shared.isPlaybackActive)

        vm.trackController.adjustAudioDelay(byMs: 25)
        vm.flushPendingAudioDelayCommitIfNeeded()
        XCTAssertTrue(transport.events.contains("audioDelay(25ms)"))
        vm.trackController.adjustAudioDelay(byMs: 20)
        vm.teardownAndStop()
        try? await Task.sleep(nanoseconds: 260_000_000)
        XCTAssertFalse(transport.events.contains("audioDelay(45ms)"))
        XCTAssertLessThanOrEqual(purgeCount.withLock { $0 }, 1)
    }

    // MARK: - Exit Blink Guard, Superseded Owner, Deallocation & Early Curtain Abort

    @MainActor
    func testDismissalOwnerGuardMenuDisplayModeDeallocationAndStopReceipt() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "player-abort", scopePrefix: "luna.test.dismiss", configured: false)
        defer { h.cleanup() }
        let engine = h.engine, comfort = h.comfort

        XCTAssertTrue(PlayerResolvePipeline.shouldPauseEngineOnDismiss(engineState: .playing, playbackPhase: .playing))
        XCTAssertTrue(PlayerResolvePipeline.shouldPauseEngineOnDismiss(engineState: .paused, playbackPhase: .rebuffering))
        XCTAssertFalse(PlayerResolvePipeline.shouldPauseEngineOnDismiss(engineState: .paused, playbackPhase: .paused))
        XCTAssertFalse(PlayerResolvePipeline.shouldPauseEngineOnDismiss(engineState: .idle, playbackPhase: .idle))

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
        XCTAssertFalse(PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(vm1.sessionController.engineOwnerToken))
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
        // Early exit before video route mounts preserves non-SDR menu mode without flashing to SDR
        XCTAssertFalse(
            PlayerAudioSessionCoordinator.shouldResetDisplayCriteriaOnPlayerExit(
                menuDisplayMode: .preserveHDR60HzQMS,
                videoFormat: .sdr,
                isForegroundActive: true,
                hadMountedVideoRoute: false,
                supportsDolbyVision: true
            )
        )
        // Leaving before the first picture keeps the film's range for the menus, on screens that have it
        let dvPanel = LunaDisplayCapabilities(supportsHDR: true, supportsDolbyVision: true, supportsHDR10: true, supportsHLG: true)
        let hdrPanel = LunaDisplayCapabilities(supportsHDR: true, supportsDolbyVision: false, supportsHDR10: true, supportsHLG: true)
        func menuFormat(_ output: LunaVideoFormat, _ source: LunaVideoFormat, _ panel: LunaDisplayCapabilities) -> LunaVideoFormat {
            PlayerAudioSessionCoordinator.menuVideoFormatOnPlayerExit(outputFormat: output, sourceFormat: source, capabilities: panel)
        }
        XCTAssertEqual(menuFormat(.sdr, .dolbyVision, dvPanel), .dolbyVision)
        XCTAssertEqual(menuFormat(.sdr, .dolbyVision, hdrPanel), .hdr10)
        XCTAssertEqual(menuFormat(.sdr, .hdr10Plus, hdrPanel), .hdr10Plus)
        XCTAssertEqual(menuFormat(.sdr, .hdr10, .sdrOnly), .sdr)
        XCTAssertEqual(menuFormat(.sdr, .sdr, dvPanel), .sdr)
        XCTAssertEqual(menuFormat(.hdr10, .dolbyVision, dvPanel), .hdr10)
        // dv_60hz keeps display criteria active on DV panels and falls back safely on non-DV panels
        XCTAssertFalse(
            PlayerAudioSessionCoordinator.shouldResetDisplayCriteriaOnPlayerExit(
                menuDisplayMode: .dolbyVision60Hz,
                videoFormat: .hdr10,
                isForegroundActive: true,
                hadMountedVideoRoute: true,
                supportsDolbyVision: true
            )
        )
        XCTAssertEqual(MenuDisplayMode.dolbyVision60Hz.effectiveMode(supportsDolbyVision: false), .preserveHDR60HzQMS)
        XCTAssertFalse(MenuDisplayMode.availableModes(supportsDolbyVision: false).contains(.dolbyVision60Hz))
        comfort.menuDisplayMode = .sdr60Hz

        // 12-cycle weak deallocation check across PlayerViewModel and all 5 @MainActor controllers
        for cycle in 0..<12 {
            weak var weakVM: PlayerViewModel?, weakSession: PlayerSessionController?, weakTrack: PlayerTrackController?
            weak var weakScrub: PlayerScrubController?, weakRestore: PlayerRestoreController?, weakQoS: PlayerQoSReporter?
            do {
                let vm = PlayerViewModel(engine: engine, comfort: comfort, transport: MockPlayerTransport(state: .playing, playbackPhase: .playing), bindOnInit: true)
                weakVM = vm; weakSession = vm.sessionController; weakTrack = vm.trackController
                weakScrub = vm.scrubController; weakRestore = vm.restoreController; weakQoS = vm.qosReporter
                vm.start(request: PlaybackLaunchRequest(itemId: "episode:tmdb:95396:s1:e\(cycle + 1)", title: "E\(cycle + 1)"), client: nil)
                vm.prepareForDismissal(); vm.teardownAndStop()
            }
            XCTAssertNil(weakVM); XCTAssertNil(weakSession); XCTAssertNil(weakTrack)
            XCTAssertNil(weakScrub); XCTAssertNil(weakRestore); XCTAssertNil(weakQoS)
        }

        // Early Back abort during resolving curtain sends stopped heartbeat + StopReceipt delivery
        let resolveGate = TestStepGate(), gateLog = TestLockedBox<[String]>([]), stoppedHeartbeats = TestLockedBox(0)
        MockURLProtocol.registerAsync(host: h.host) { request in
            let url = try XCTUnwrap(request.url)
            if url.path == "/api/tv/v2/playback/resolve" {
                await resolveGate.wait(label: "resolve", log: gateLog)
                return try MockURLProtocol.okResponse(url, Data(#"{"ok":false,"status":"failed","resolveId":"r1"}"#.utf8))
            }
            if url.path == "/api/tv/v2/playback/heartbeat" {
                stoppedHeartbeats.withLock { $0 += 1 }
                return try MockURLProtocol.okResponse(url, Data(#"{"ok":true,"sessionId":"sess-ep-1","state":"stopped","watchCompleted":true}"#.utf8))
            }
            return try MockURLProtocol.okResponse(url)
        }

        let client = try MockURLProtocol.makeClient(host: h.host)
        let vmAbort = PlayerViewModel(engine: engine, comfort: comfort, transport: MockPlayerTransport())
        vmAbort.start(request: PlaybackLaunchRequest(itemId: "movie:tmdb:550", title: "Fight Club", prepareToken: "tvs_handed_1"), client: client)
        await resolveGate.waitUntilStarted()
        let abortDone = expectation(description: "Stopped heartbeat sent on early curtain abort")
        vmAbort.prepareForDismissal(); vmAbort.teardownAndStop { abortDone.fulfill() }
        await resolveGate.finish(); await fulfillment(of: [abortDone], timeout: 3.0)
        XCTAssertEqual(stoppedHeartbeats.withLock { $0 }, 1)

        let vmReceipt = PlayerViewModel(engine: engine, comfort: comfort, transport: MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 1850), bindOnInit: false)
        vmReceipt.activeSession = PlayerTestFixtures.makeEpisodeSession(season: 2, episode: 5, runtimeSeconds: 2800)
        vmReceipt.activeClient = client; vmReceipt.durationSeconds = 2800
        let receiptExp = expectation(description: "Stop receipt delivered"); var capturedReceipt: PlaybackStopReceipt?
        vmReceipt.prepareForDismissal(); vmReceipt.teardownAndStop(onComplete: { receiptExp.fulfill() }, onStopReceipt: { capturedReceipt = $0 })
        await fulfillment(of: [receiptExp], timeout: 3.0)
        XCTAssertEqual(capturedReceipt?.seasonNumber, 2); XCTAssertEqual(capturedReceipt?.episodeNumber, 5); XCTAssertEqual(capturedReceipt?.completed, true)
    }

    @MainActor
    func testOutgoingPictureHoldWarmPromotionAndStaleWatchdogGuards() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "warm-promo", scopePrefix: "luna.test.hold")
        defer { h.cleanup() }
        let engine = h.engine, comfort = h.comfort

        let prepSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-prep-1", candidateId: "cand-1")
        let promoData = try readyResolveJSON(PlayerTestFixtures.makeMovieSession(sessionId: "sess-promo-2", candidateId: "cand-2"), resolveId: "res-promo-2")
        let switchData = try JSONSerialization.data(withJSONObject: ["ok": true, "playbackSession": try PlayerTestFixtures.sessionJSONObject(PlayerTestFixtures.makeMovieSession(sessionId: "sess-switch-3", candidateId: "cand-3")),])

        MockURLProtocol.register(host: h.host) { request in
            let url = try XCTUnwrap(request.url)
            if url.path == "/api/tv/v2/playback/resolve" { return try MockURLProtocol.okResponse(url, promoData) }
            if url.path.hasSuffix("/switch") { return try MockURLProtocol.okResponse(url, switchData) }
            return try MockURLProtocol.okResponse(url)
        }

        let promoTransport = MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 100)
        let promoVM = PlayerViewModel(engine: engine, comfort: comfort, transport: promoTransport, bindOnInit: false)
        let promoClient = try MockURLProtocol.makeClient(host: h.host)
        promoVM.activeClient = promoClient

        await promoVM.sessionController.runResolveAndLoad(request: PlaybackLaunchRequest(itemId: prepSession.item.itemId, title: prepSession.item.title, prepareToken: "sess-prep-1", preparedSession: prepSession), client: promoClient)
        XCTAssertEqual(promoVM.activeSession?.sessionId, "sess-promo-2")
        XCTAssertTrue(promoTransport.events.contains("stop(false,false)"))
        XCTAssertFalse(promoVM.sessionController.isHoldingOutgoingPicture)
        promoVM.hasFirstFrameReadyForDisplay = true

        // Clean teardown switch shows loading state mid-load (no outgoing hold) and stops prior stream first
        promoVM.sessionController.armFirstFrameFallbackWatchdog(timeoutNanoseconds: 25_000_000)
        var midLoadReplacing = false
        promoTransport.onLoadStream = { _, _, _ in
            try await Task.sleep(nanoseconds: 55_000_000)
            midLoadReplacing = promoVM.sessionController.isReplacingSourceItem
        }
        await promoVM.sessionController.switchSource(to: "cand-3")
        XCTAssertTrue(midLoadReplacing)
        XCTAssertFalse(promoVM.sessionController.isReplacingSourceItem)
        promoVM.fatalError = "Avspillingsfeil"
        XCTAssertFalse(promoVM.sessionController.isHoldingOutgoingPicture)
        promoVM.teardownAndStop()
    }

    // MARK: - AudioSession Coordinator, QMS / HDR Menu Criteria & Foreground Restore

    @MainActor
    func testAudioSessionQMSMenuCriteriaPausedRestoreOrderingAndForegroundRestore() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "restore-subs", scopePrefix: "luna.test.restore")
        defer { h.cleanup() }
        let engine = h.engine, comfort = h.comfort

        XCTAssertTrue(PlayerAudioSessionCoordinator.isPureHDMIOutput(portTypes: [.HDMI]))
        XCTAssertFalse(PlayerAudioSessionCoordinator.isPureHDMIOutput(portTypes: [.HDMI, .airPlay]))
        XCTAssertFalse(PlayerAudioSessionCoordinator.isPureHDMIOutput(portTypes: []))

        // Foreground restore reloads options with external subtitles + wireless lip-sync zeroing + stereo 2.0 binaural suppression
        comfort.audioDelayMs = -50
        comfort.lowResUpscaleMode = .animeLineArt
        let extSub = TvExternalSubtitle(id: "ext-nob-1", url: "/api/tv/v2/subtitles/sess-r1/0/nob.srt", format: "srt", language: "nob", name: "Norsk", isDefault: true)
        let restoreSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-r1", startPositionSeconds: 120, tracks: TvSessionTracks(externalSubtitles: [extSub]), objectAudioLayout: "2.0")
        let client = try MockURLProtocol.makeClient(host: h.host)
        let restoreTransport = MockPlayerTransport(state: .paused, playbackPhase: .paused, currentTime: 420, needsForegroundVideoRestore: true)
        let restoreVM = PlayerViewModel(engine: engine, comfort: comfort, transport: restoreTransport, bindOnInit: false)
        restoreVM.activeSession = restoreSession; restoreVM.activeClient = client; restoreVM.isResolving = false
        restoreVM.restoreController.lastForegroundPlaybackWasPlaying = true; restoreVM.sessionController.isHoldingOutgoingPicture = true; restoreTransport.isHoldingOutgoingPicture = true

        restoreVM.trackController.handleAudioRouteChange(isWirelessOverride: true, isBinauralOverride: true)
        XCTAssertEqual(restoreTransport.lastAudioDelaySeconds, 0)
        restoreVM.trackController.handleAudioRouteChange(isWirelessOverride: false, isBinauralOverride: false)
        XCTAssertEqual(restoreTransport.lastAudioDelaySeconds ?? 0, -0.05, accuracy: 0.0001)
        XCTAssertTrue(restoreTransport.events.contains("audioDelay(-50ms)"))
        XCTAssertEqual(restoreTransport.events.last, "audioShaping(0.0)")

        let staleUpscaleTask = Task<Void, Never> { try? await Task.sleep(nanoseconds: 5_000_000_000) }
        restoreVM.trackController.upscaleReloadTask = staleUpscaleTask
        restoreVM.handleScenePhaseChange(.active)
        await restoreVM.restoreController.foregroundRestoreTask?.value
        XCTAssertTrue(staleUpscaleTask.isCancelled)
        XCTAssertNil(restoreVM.trackController.upscaleReloadTask)
        XCTAssertEqual(restoreTransport.reloadCallCount, 1)
        XCTAssertEqual(restoreTransport.lastReloadedOptions?.externalSubtitles.count, 1)
        XCTAssertEqual(restoreTransport.lastReloadedOptions?.upscaleScaler, .lineArt)
        XCTAssertEqual(restoreTransport.releaseOutgoingPictureCallCount, 1)
        XCTAssertEqual(restoreTransport.state, .playing)

        let stereoOpts = PlayerEngineConfigurator.buildLoadOptions(session: restoreSession, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0, binauralAudioActive: true).configuration
        XCTAssertEqual(stereoOpts.objectAudioRendering, .off)
        XCTAssertFalse(stereoOpts.audioShaping.binaural)
        XCTAssertEqual(stereoOpts.audioShaping.maxChannels, 2)
        restoreVM.teardownAndStop()
    }

    // MARK: - Rapid Close/Reopen Owner Guard & Background During Stall/Scrub/Restore (L-F1, L-F6)

    @MainActor
    func testRapidCloseReopenOwnerGuardAndBackgroundDuringStallScrubRestore() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "chaos-life", scopePrefix: "luna.v1.test.life")
        defer { h.cleanup() }
        let s1 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-own-1", itemId: "movie:tmdb:550", title: "Fight Club")
        let s2 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-own-2", itemId: "movie:tmdb:693134", title: "Dune")
        let d1 = try readyResolveJSON(s1, resolveId: "r1")
        let d2 = try readyResolveJSON(s2, resolveId: "r2")
        MockURLProtocol.register(host: h.host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path == "/api/tv/v2/playback/resolve" {
                return try MockURLProtocol.okResponse(url, (String(data: MockURLProtocol.bodyData(for: req), encoding: .utf8) ?? "").contains("693134") ? d2 : d1)
            }
            return try MockURLProtocol.okResponse(url)
        }
        let client = try MockURLProtocol.makeClient(host: h.host), comfort = h.comfort
        let vm1 = PlayerViewModel(engine: h.engine, comfort: comfort, transport: MockPlayerTransport(), bindOnInit: false)
        vm1.start(request: PlaybackLaunchRequest(itemId: "movie:tmdb:550", title: "Fight Club"), client: client)
        await vm1.sessionController.resolveTask?.value
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled && ArtworkPipeline.shared.isPlaybackActive)
        vm1.prepareForDismissal()
        let vm2 = PlayerViewModel(engine: h.engine, comfort: comfort, transport: MockPlayerTransport(), bindOnInit: false)
        vm2.start(request: PlaybackLaunchRequest(itemId: "movie:tmdb:693134", title: "Dune"), client: client)
        await vm2.sessionController.resolveTask?.value
        XCTAssertNotEqual(vm1.sessionController.engineOwnerToken, vm2.sessionController.engineOwnerToken)
        XCTAssertFalse(PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(vm1.sessionController.engineOwnerToken))
        vm1.teardownAndStop(); vm1.restoreController.updateIdleTimer(for: .paused)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled && ArtworkPipeline.shared.isPlaybackActive)
        vm2.teardownAndStop()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled || ArtworkPipeline.shared.isPlaybackActive)

        // L-F6: .background during stall watchdog + scrub + foreground restore cancels all & blocks resume
        let restoreGate = TestStepGate(), gateLog = TestLockedBox<[String]>([])
        let bgTransport = MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 120, needsForegroundVideoRestore: true)
        bgTransport.onReloadAtCurrentPosition = { _ in await restoreGate.wait(label: "restore", log: gateLog) }
        let bgVM = PlayerViewModel(engine: h.engine, comfort: comfort, transport: bgTransport, bindOnInit: false)
        bgVM.activeClient = client; bgVM.activeSession = s1; bgVM.isResolving = false
        bgVM.durationSeconds = 3600; bgVM.restoreController.lastForegroundPlaybackWasPlaying = true; bgVM.playbackPhase = .stalled(reconnecting: false)
        bgVM.sessionController.startStallWatchdogIfNeeded(); bgVM.qosReporter.startHeartbeatLoop()
        XCTAssertNotNil(bgVM.sessionController.stallWatchdogTask); XCTAssertNotNil(bgVM.qosReporter.heartbeatTask)
        bgVM.isScrubbing = true; bgVM.seekToPosition(300)
        bgVM.handleScenePhaseChange(.active)
        await restoreGate.waitUntilStarted()
        bgVM.handleScenePhaseChange(.background)
        XCTAssertFalse(bgVM.restoreController.isForegroundActive || bgVM.isRestoringFromBackground || bgVM.isScrubbing)
        XCTAssertNil(bgVM.restoreController.foregroundRestoreTask); XCTAssertNil(bgVM.sessionController.stallWatchdogTask)
        XCTAssertTrue(bgVM.sessionController.isStallWatchdogBlocked); XCTAssertNil(bgVM.qosReporter.heartbeatTask)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        XCTAssertNil(bgVM.sessionController.evaluateStallWatchdog(atNowSeconds: 200, clockSeconds: 100))
        XCTAssertNil(bgVM.sessionController.evaluateStallWatchdog(atNowSeconds: 220, clockSeconds: 100))
        await restoreGate.finish(); await Task.yield()
        XCTAssertFalse(bgTransport.events.contains("play"))
        bgVM.teardownAndStop()
    }
}
