import LunaEngine
import CoreGraphics
import Foundation
import Observation
import SwiftUI
import XCTest
@testable import Luna

final class PlayerSeriesAndQoSTests: XCTestCase {
    // MARK: - PGS Bitmap Lifting, OCR Cue Placement & Quick-Panel / NerdHUD Geometry

    @MainActor
    func testChapterAdapterPGSBitmapLiftingOCRCuePlacementAndQuickPanelAnchoring() throws {
        let aetherMerged = PlaybackChapter.merge(probeChapters: [TvProbeChapter(index: 0, idString: "c1", title: "Prolog", startSeconds: 0, endSeconds: 90, kind: "intro")], engineChapters: [], mediaDuration: 1800)
        XCTAssertEqual(aetherMerged.map(\.kind), [.intro])

        let screen = CGSize(width: 1920, height: 1080)
        let baseBottomPGS = SubtitleOverlayLayout.BitmapRect(x: 560, y: 900, width: 800, height: 96)
        func placedPGS(_ placement: SubtitleOverlayLayout.VerticalPlacement, isNerdHUDVisible: Bool) throws -> CGRect {
            let rect = try XCTUnwrap(SubtitleOverlayLayout.layoutBitmapCues(
                baseRects: [baseBottomPGS], containerWidth: screen.width, containerHeight: screen.height,
                placement: placement, isNerdHUDVisible: isNerdHUDVisible
            ).first)
            return CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        }

        let liftedForSkip = try placedPGS(
            SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: false, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .skipPrompt),
            isNerdHUDVisible: false
        )
        XCTAssertLessThanOrEqual(liftedForSkip.maxY, 1080 - 168 + 0.01)

        let relocatedPGS = try placedPGS(
            SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: true, isQuickPanelOpen: true, isNerdHUDVisible: true, activeSeriesOverlay: .none),
            isNerdHUDVisible: true
        )
        XCTAssertFalse(relocatedPGS.intersects(CGRect(x: 90, y: 60, width: 740, height: 368)))
        XCTAssertGreaterThanOrEqual(relocatedPGS.minX, 856 - 0.01)

        XCTAssertEqual(PlayerQuickPanelView.resolvedPanelLeadingX(triggerFrame: CGRect(x: 412, y: 950, width: 130, height: 48), tab: .source), 80, accuracy: 0.1)
        XCTAssertEqual(PlayerQuickPanelView.resolvedPanelLeadingX(triggerFrame: CGRect(x: 1700, y: 950, width: 120, height: 48), tab: .picture), 80, accuracy: 0.1)
        XCTAssertEqual(PlayerQuickPanelView.panelWidth(for: .audio), 960)
        XCTAssertEqual(PlayerQuickPanelView.panelWidth(for: .picture), 960)
        XCTAssertEqual(SeriesSkipPromptPillView.resolvedLabel(for: .postCredits), LunaCopy.skipToPostCreditsTitle)
        XCTAssertEqual(NerdHUDView.cardWidth, 740)
        XCTAssertEqual(NerdHUDView.keyColumnWidth, 208)
        XCTAssertEqual(NerdHUDView.glassBaseOpacity, 0.84, accuracy: 0.001)
        XCTAssertEqual(SeriesFlowOverlays.resumeBannerAlignment(isNerdHUDVisible: false), .top)
        XCTAssertEqual(SeriesFlowOverlays.resumeBannerAlignment(isNerdHUDVisible: true), .topTrailing)
        XCTAssertEqual(NerdHUDView.formatSessionCacheBytes(2_621_440), "+2,5 MiB RAM-buffer")
        XCTAssertEqual(NerdHUDView.localizedVideoRouteLabel(.none), "inaktiv")
        XCTAssertEqual(NerdHUDView.localizedVideoRouteLabel(.loopback), "maskinvare")
        XCTAssertEqual(NerdHUDView.localizedVideoRouteLabel(.software), "programvare")
        XCTAssertEqual(NerdHUDView.localizedAudioDeliveryLabel(.none), "inaktiv")
        XCTAssertEqual(NerdHUDView.localizedAudioDeliveryLabel(.bridged), "lydbro")
        XCTAssertEqual(PlayerQuickPanelView.maxScrollAreaHeight, 620)
        XCTAssertEqual(PlayerQuickPanelView.maxScrollAreaHeight(for: .picture), 556)
        XCTAssertEqual(PlayerQuickPanelView.glassBaseOpacity(for: .subtitles), 0.92, accuracy: 0.001)
        XCTAssertEqual(PlayerQuickPanelView.glassBaseOpacity(for: .audio), 0.90, accuracy: 0.001)
        let pictureScrollLayout = PlayerQuickPanelView.resolvedScrollLayout(
            rawContentHeight: 520,
            maxHeight: PlayerQuickPanelView.maxScrollAreaHeight(for: .picture)
        )
        XCTAssertFalse(pictureScrollLayout.isScrollable)
        XCTAssertEqual(pictureScrollLayout.containerHeight, 546, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(ResolvingCurtainView.statusLineMaxWidth, 760)

        let bottomPos = CGRect(x: 0.25, y: 0.80, width: 0.50, height: 0.10)
        let goodLines = [SubtitleOCRLineInput(text: "Dialoglinje", confidence: 0.90)]
        XCTAssertEqual(SubtitleOverlayView.resolveOCRCuePlacement(recognizedText: "Dialoglinje", lines: goodLines, imagePosition: bottomPos, placementAlignment: nil, relocateToTop: true, useBitmapOCR: true)?.slot, .top)
        XCTAssertNil(SubtitleOverlayView.resolveOCRCuePlacement(
            recognizedText: "SKILT", lines: [SubtitleOCRLineInput(text: "SKILT", confidence: 0.98)],
            imagePosition: CGRect(x: 0.30, y: 0.42, width: 0.40, height: 0.08), placementAlignment: nil, relocateToTop: false, useBitmapOCR: true
        ))
    }

    // MARK: - Series EOF Flow, SystemCaptionRequest & Post-Dismissal Prewarm Guard

    @MainActor
    func testIsolatedStartupObservationSystemCaptionRequestDismissedNextEOFAndHeartbeatGuard() async throws {
        let h = try PlayerVMTestHarness(scopePrefix: "luna.test.series", currentTime: 120)
        defer { h.cleanup() }
        let engine = h.engine, comfort = h.comfort

        // SubtitleOverlayView & PlayerPreviewSubtitleView with .standard vs .cinemaLow placement
        for (mode, expectedBottomInset) in [(SubtitlePlacementMode.standard, 74.0), (.cinemaLow, 28.0)] {
            comfort.subtitlePlacement = mode
            let placement = SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: false, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .none, placementMode: comfort.subtitlePlacement)
            XCTAssertEqual(placement.bottomInset, expectedBottomInset)
            let overlayFit = UIHostingController(
                rootView: ZStack {
                    PlayerPreviewSubtitleView(comfort: comfort, activeQuickPanel: nil, isBottomBarShown: false, isQuickPanelOpen: false)
                    SubtitleOverlayView(engine: engine, comfort: comfort)
                }
            ).sizeThatFits(in: CGSize(width: 1920, height: 1080))
            XCTAssertEqual(overlayFit.width, 1920, accuracy: 1.0)
        }
        comfort.subtitlePlacement = .standard

        // SkipStepPreset integration with PlayerViewModel coalesced seek and touch scrub stepping
        h.vm.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-skip-1")
        h.vm.isResolving = false
        comfort.skipStep = .thirty
        h.vm.coalesceRelativeSeek(delta: comfort.skipStep.stepSeconds)
        XCTAssertEqual(h.vm.coalescedSeekDelta, 30, accuracy: 0.01)
        h.vm.beginTouchScrub()
        h.vm.stepTouchScrub(by: -comfort.skipStep.stepSeconds)
        XCTAssertEqual(h.vm.scrubState.targetSeconds, 90, accuracy: 0.5)
        h.vm.cancelTouchScrub()
        h.vm.teardownAndStop()
        comfort.skipStep = .ten

        let vm = PlayerViewModel(engine: engine, comfort: comfort)
        vm.isResolving = false

        let vmChanges = TestLockedBox(0)
        withObservationTracking {
            _ = vm.isResolving
            _ = vm.playbackPhase
            _ = vm.hasFirstFrameReadyForDisplay
        } onChange: {
            vmChanges.withLock { $0 += 1 }
        }
        vm.startupState.resolvePercent = 45
        vm.startupState.resolveStageLabel = "Buffrer segmenter…"
        vm.startupState.updateEngineStartupFraction(0.642)
        XCTAssertEqual(vmChanges.withLock { $0 }, 0)
        XCTAssertEqual(vm.startupState.engineStartupPercentBucket, 64)

        // Kveldslys lock & tvOS SystemCaptionRequest track activation
        vm.activeSubtitleTrackIndex = nil
        XCTAssertEqual(vm.trackController.kveldslysLockReason, "Slå på undertekst for å justere")
        vm.trackController.previewSubtitleOptions = [
            PlayerDrawerSubtitleOption(id: 10, languageCode: "en", rawTitle: "English", isForced: false, isHearingImpaired: false, isExternal: false),
            PlayerDrawerSubtitleOption(id: 11, languageCode: "nob", rawTitle: "Norsk", isForced: false, isHearingImpaired: false, isExternal: true),
        ]
        vm.trackController.subtitleTracks = [LunaTrackInfo(id: 10, name: "English", codec: "subrip", language: "eng", channels: 0, isDefault: false), LunaTrackInfo(id: 11, name: "Norsk", codec: "subrip", language: "nob", channels: 0, isExternal: true, isDefault: false),]
        engine.systemCaptionRequest.send(LunaSystemCaptionRequest(language: "nb-NO"))
        XCTAssertEqual(vm.activeSubtitleTrackIndex, 11)
        XCTAssertNil(vm.trackController.kveldslysLockReason)
        vm.teardownAndStop()

        // Explicitly dismissed Neste episode closes cleanly at EOF instead of forcing advance
        let nextEp = TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow")
        let eofSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-series-eof-1", nextEpisode: nextEp)
        let eofVM = PlayerViewModel(engine: engine, comfort: comfort, transport: MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 3179), bindOnInit: false)
        eofVM.activeSession = eofSession
        eofVM.isResolving = false
        let osd = PlayerOSDCoordinator()
        osd.dismissedNextForSessionID = "sess-series-eof-1"
        var closeCount = 0
        osd.handlePlaybackPhaseChange(oldPhase: .playing, newPhase: .ended, viewModel: eofVM, autoPlayNextEpisode: true, onClosePlayer: { closeCount += 1 })
        XCTAssertEqual(closeCount, 1)

        // In-flight heartbeat completing after prepareForDismissal() / teardownAndStop() skips nextEpisodePrewarm & secret registration
        let hbPrewarmBody = #"{"ok":true,"sessionId":"sess-hb-1","state":"playing","vfsTelemetry":{"streamSource":"vfs"},"nextEpisodePrewarm":{"itemId":"episode:tmdb:95396:s2:e4","sessionId":"sess-next-prewarm-1","streamToken":"next_ep_secret_token_987654","streamUrl":"/api/tv/v2/stream/sess-next-prewarm-1/next_ep_secret_token_987654/video.mkv","canClientPrewarmBytes":true,"nextEpisode":{"itemId":"episode:tmdb:95396:s2:e4","season":2,"episode":4,"title":"Woe's Hollow"}},"pendingCommand":{"type":"subtitles_on","language":"nob"}}"#
        for triggerTeardown in [false, true] {
            let host = "hb-guard-\(UUID().uuidString.lowercased()).local"
            defer { MockURLProtocol.unregister(host: host) }
            let gate = TestStepGate()
            let log = TestLockedBox<[String]>([])
            MockURLProtocol.registerAsync(host: host) { req in
                let url = try XCTUnwrap(req.url), bodyStr = MockURLProtocol.bodyString(for: req)
                if url.path == "/api/tv/v2/playback/heartbeat", bodyStr.contains("\"state\":\"playing\"") {
                    await gate.wait(label: "hb", log: log)
                    return try MockURLProtocol.okResponse(url, Data(hbPrewarmBody.utf8))
                }
                return try MockURLProtocol.okResponse(url, Data(#"{"ok":true,"state":"stopped"}"#.utf8))
            }
            let guardVM = PlayerViewModel(engine: engine, comfort: comfort, transport: MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 120), preferenceStore: h.prefStore, bindOnInit: false)
            guardVM.activeClient = try MockURLProtocol.makeClient(host: host)
            guardVM.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-hb-1")
            guardVM.isResolving = false; guardVM.qosReporter.playbackPhase = .playing

            let hbTask = Task { @MainActor in await guardVM.qosReporter.sendHeartbeatOnce(overrideState: nil) }
            await gate.waitUntilStarted()
            if triggerTeardown { guardVM.sessionController.teardownAndStop() } else { guardVM.sessionController.prepareForDismissal() }
            await gate.finish(); _ = await hbTask.value
            XCTAssertNil(guardVM.nextEpisodePrewarmer.prewarmedNextEpisodeStreamToken)
            XCTAssertNil(guardVM.nextEpisodePrewarmer.prewarmedNextEpisodeSessionId)
            XCTAssertNil(guardVM.remoteCommandToastMessage)
        }
    }

    // MARK: - QoS Stall Heartbeats, Memory Pressure, Binaural Observation & Embedded Fonts

    @MainActor
    func testQoSStallHeartbeatsMemoryPressureBinauralObservationAndEmbeddedFonts() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "qos-stall", scopePrefix: "luna.v1.test.qos", currentTime: 120)
        defer { h.cleanup() }
        let comfort = h.comfort, transport = h.transport, vm = h.vm
        let nextSummary = TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow")
        let switchedData = try PlayerTestFixtures.sessionPayload(PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-switched-2", nextEpisode: nextSummary))
        let nextData = try PlayerTestFixtures.sessionPayload(PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-next-3", itemId: "episode:tmdb:95396:s2:e4", episode: 4), resolveId: "res-next")
        MockURLProtocol.register(host: h.host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path.contains("/switch") { return try MockURLProtocol.okResponse(url, switchedData) }
            if url.path == "/api/tv/v2/playback/resolve" { return try MockURLProtocol.okResponse(url, nextData) }
            return try MockURLProtocol.okResponse(url, Data(#"{"ok":true,"state":"playing"}"#.utf8))
        }
        vm.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-initial-1", nextEpisode: nextSummary)
        vm.isResolving = false; vm.qosReporter.playbackPhase = .playing; vm.qosReporter.lastObservedPhase = .playing

        // Stall counter increments on playback stalls, ignores restore transitions, and resets on switch / next episode
        vm.qosReporter.recordPlaybackPhaseTransition(from: .playing, to: .rebuffering, isTransientTransition: false)
        vm.qosReporter.recordPlaybackPhaseTransition(from: .rebuffering, to: .stalled(reconnecting: true), isTransientTransition: false)
        vm.qosReporter.recordPlaybackPhaseTransition(from: .stalled(reconnecting: true), to: .playing, isTransientTransition: false)
        vm.qosReporter.recordPlaybackPhaseTransition(from: .playing, to: .stalled(reconnecting: false), isTransientTransition: false)
        vm.qosReporter.recordPlaybackPhaseTransition(from: .stalled(reconnecting: false), to: .playing, isTransientTransition: false)
        XCTAssertEqual(vm.qosReporter.currentStallCount, 2)

        await vm.qosReporter.sendHeartbeatOnce(overrideState: "playing")
        let hbRequests = MockURLProtocol.requests(forHost: h.host).filter { $0.url?.path == "/api/tv/v2/playback/heartbeat" }
        let lastHBBody = try XCTUnwrap(hbRequests.last.map { String(decoding: MockURLProtocol.bodyData(for: $0), as: UTF8.self) })
        XCTAssertTrue(lastHBBody.contains("\"stallCount\":2"))

        vm.isRestoringFromBackground = true
        vm.qosReporter.recordPlaybackPhaseTransition(from: .playing, to: .rebuffering, isTransientTransition: true)
        vm.isRestoringFromBackground = false
        XCTAssertEqual(vm.qosReporter.currentStallCount, 2)

        await vm.sessionController.switchSource(to: "cand-2")
        XCTAssertEqual(vm.qosReporter.currentStallCount, 0)
        XCTAssertEqual(transport.lastDiscardPreservePrewarmedSources, true)

        vm.qosReporter.recordPlaybackPhaseTransition(from: .playing, to: .stalled(reconnecting: false), isTransientTransition: false)
        vm.playNextEpisode(nextSummary)
        await vm.sessionController.resolveTask?.value
        XCTAssertEqual(vm.qosReporter.currentStallCount, 0)
        XCTAssertEqual(transport.lastDiscardPreservePrewarmedSources, false)

        vm.nextEpisodePrewarmer.prewarmedNextEpisodeItemId = nextSummary.itemId
        vm.nextEpisodePrewarmer.prewarmedNextEpisodeSessionId = "sess-next-prewarm-handoff"
        let discardCountBeforeHandoff = transport.discardSessionCachesCallCount
        vm.playNextEpisode(nextSummary)
        await vm.sessionController.resolveTask?.value
        XCTAssertEqual(transport.discardSessionCachesCallCount, discardCountBeforeHandoff + 1)
        XCTAssertEqual(transport.lastDiscardPreservePrewarmedSources, true)

        await vm.remoteCommandHandler.handleRemoteCommand(TvPendingCommand(type: "subtitles_on", language: "no"), expectedSessionId: vm.activeSession?.sessionId, client: nil, currentPosition: 120, alreadyClaimed: false)
        XCTAssertEqual(vm.remoteCommandToastMessage, "Ingen undertekster tilgjengelig")

        // Binaural @Observable route tracking
        let observedBinaural = TestLockedBox(false)
        withObservationTracking { _ = vm.trackController.isBinauralAudioRouteActive } onChange: { observedBinaural.withLock { $0 = true } }
        vm.trackController.handleAudioRouteChange(isWirelessOverride: true, isBinauralOverride: true)
        XCTAssertTrue(observedBinaural.withLock { $0 })
        XCTAssertEqual(vm.trackController.binauralStatus, .active)
        vm.trackController.setSpeakerLayoutLive(.stereo)
        XCTAssertEqual(vm.trackController.binauralStatus, .suppressedByStereo)
        comfort.speakerLayoutOverride = .atmos512
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel, "5.1.2")
        comfort.speakerLayoutOverride = .auto
        comfort.roomProfileLock = .stua
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel, "5.1.2")
        comfort.speakerLayoutOverride = .atmos714
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel, "7.1.4")
        vm.sessionController.teardownAndStop()
    }

    // MARK: - Next-Episode 0-RTT Prewarm Handoff & 4K Quality Formatting

    @MainActor
    func testNextEpisodeZeroRTTPrewarmHandoffAndRoomQualityFormatting() async throws {
        let host = "next-0rtt-\(UUID().uuidString.lowercased()).local"
        let h = try PlayerVMTestHarness(scopePrefix: "luna.v1.test.m2", currentTime: 3000)
        defer { h.cleanup(hosts: [host]) }
        let comfort = h.comfort, transport = h.transport, vm = h.vm

        let nextEpSummary = TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow")
        func makeHDRNextSession(sessionId: String, itemId: String, episode: Int, fps: Double?) -> TvPlaybackSession {
            PlayerTestFixtures.makeEpisodeSession(sessionId: sessionId, streamToken: "tok_next_0rtt_secret_1234", itemId: itemId, title: "Gjensynet ved den frosne bryggen i Øygarden", seriesTitle: "Fortellinger om den blåfjellgrønne øygruppen", episode: episode, runtimeSeconds: 3200, candidateId: "cand-ep-\(episode)", releaseTitle: "Series.2160p", source: "infinidysk", tier: "vfs", audioCodec: "TrueHD Atmos", canClientPrewarmBytes: false, tracks: TvSessionTracks(probeConfidence: "high", video: TvSessionVideoTrack(streamIndex: 0, codec: "hevc", width: 3840, height: 2160, frameRate: fps, videoRangeType: "HDR10Plus", hdr10Plus: true)), dolbyVisionHandling: "baseLayerOnly")
        }

        let resolveGate = TestStepGate(), resolveLog = TestLockedBox<[String]>([]), resolvePrepareTokens = TestLockedBox<[String?]>([])
        let warmEp4Session = makeHDRNextSession(sessionId: "sess-ep4-warm", itemId: nextEpSummary.itemId, episode: 4, fps: 24.0)
        let resolveSuccessData = try PlayerTestFixtures.sessionPayload(warmEp4Session, status: "ready", resolveId: "res-ep4-warm")
        MockURLProtocol.registerAsync(host: host) { request in
            let url = try XCTUnwrap(request.url)
            if url.path == "/api/tv/v2/playback/resolve" {
                let bodyObj = try? JSONSerialization.jsonObject(with: MockURLProtocol.bodyData(for: request)) as? [String: Any]
                resolvePrepareTokens.withLock { $0.append(bodyObj?["prepareToken"] as? String) }
                await resolveGate.wait(label: "resolve", log: resolveLog)
                return try MockURLProtocol.okResponse(url, resolveSuccessData)
            }
            return try MockURLProtocol.okResponse(url, Data(#"{"ok":true,"state":"playing"}"#.utf8))
        }

        let client = try MockURLProtocol.makeClient(host: host)
        vm.activeClient = client

        let currentEp = makeHDRNextSession(sessionId: "sess-ep3", itemId: "episode:tmdb:95396:s2:e3", episode: 3, fps: 23.976)
        vm.activeSession = currentEp
        vm.isResolving = false
        vm.qosReporter.videoRoute = .loopback
        vm.qosReporter.videoFormat = .hdr10Plus
        vm.qosReporter.sourceVideoFrameRate = 23.976

        // 1. Prewarm budget uses next episode source/tier (32 MiB NVMe vs 16 MiB VFS)
        let prewarmUrl = "/api/tv/v2/stream/sess-ep4-warm/tok_next_0rtt_secret_1234/video.mkv"
        let nvmePrewarm = TvNextEpisodePrewarmInfo(itemId: nextEpSummary.itemId, sessionId: "sess-ep4-warm", streamToken: "tok_next_0rtt_secret_1234", streamUrl: prewarmUrl, canClientPrewarmBytes: false, nextEpisode: nextEpSummary, source: "nvme", tier: "nvme")
        let vfsPrewarm = TvNextEpisodePrewarmInfo(
            itemId: nextEpSummary.itemId, sessionId: "sess-ep4-warm", streamToken: "tok_next_0rtt_secret_1234",
            streamUrl: prewarmUrl, canClientPrewarmBytes: false, nextEpisode: nextEpSummary, source: "infinidysk", tier: "vfs",
            playbackSession: makeHDRNextSession(sessionId: "sess-ep4-warm", itemId: nextEpSummary.itemId, episode: 4, fps: 24.0)
        )
        XCTAssertEqual(PlayerNextEpisodePrewarmer.nextEpisodePrewarmBudget(prewarmInfo: nvmePrewarm, fallbackCandidate: currentEp.selectedCandidate, availableMemoryBytes: 2_000 * 1_048_576), 48 * 1024 * 1024)
        XCTAssertEqual(PlayerNextEpisodePrewarmer.nextEpisodePrewarmBudget(prewarmInfo: vfsPrewarm, fallbackCandidate: nil, availableMemoryBytes: 2_000 * 1_048_576), 24 * 1024 * 1024)

        // 2. handleNextEpisodePrewarm updates playbackSession on second heartbeat even when canClientPrewarmBytes == false
        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(nvmePrewarm, client: client)
        XCTAssertEqual(vm.nextEpisodePrewarmer.prewarmedNextEpisodeSessionId, "sess-ep4-warm")
        XCTAssertTrue(vm.nextEpisodePrewarmer.prewarmedNextEpisodeSecretRegistered)
        XCTAssertNil(vm.nextEpisodePrewarmer.prewarmedNextEpisodeSession)

        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(vfsPrewarm, client: client)
        XCTAssertEqual(vm.nextEpisodePrewarmer.prewarmedNextEpisodeSession?.sessionId, "sess-ep4-warm")
        XCTAssertEqual(vm.nextEpisodePrewarmer.prewarmedNextEpisodeSession?.tracks?.video?.frameRate, 24.0)

        let mismatch = vm.nextEpisodePrewarmer.consumePrewarmForNextEpisode(itemId: "episode:other")
        XCTAssertNil(mismatch.matchedSessionId)
        XCTAssertNil(mismatch.preparedSession)
        XCTAssertFalse(mismatch.secretRegistered)

        // 3. Re-arm & test unregisterPrewarmSecretOnTeardown
        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(vfsPrewarm, client: client)
        vm.nextEpisodePrewarmer.unregisterPrewarmSecretOnTeardown()
        XCTAssertNil(vm.nextEpisodePrewarmer.prewarmedNextEpisodeSession)
        XCTAssertNil(vm.nextEpisodePrewarmer.prewarmedNextEpisodeSessionId)
        XCTAssertFalse(vm.nextEpisodePrewarmer.prewarmedNextEpisodeSecretRegistered)

        // 4. Warm 0-RTT playNextEpisode mounts immediately while /resolve is gated & clears continuity flag on reveal
        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(vfsPrewarm, client: client)
        vm.sessionController.isAwaitingDisplaySwitch = true
        vm.sessionController.hasFirstFrameReadyForDisplay = true
        let mounted = expectation(description: "0-RTT next episode mounts")
        transport.onLoadStream = { _, _, _ in mounted.fulfill() }
        vm.playNextEpisode(nextEpSummary)
        await fulfillment(of: [mounted], timeout: 2.0)

        for _ in 0..<200 {
            if vm.activeSession?.sessionId == "sess-ep4-warm",
               !vm.sessionController.isResolving,
               !vm.sessionController.isReplacingSourceItem {
                break
            }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        await resolveGate.waitUntilStarted()

        XCTAssertEqual(vm.activeSession?.sessionId, "sess-ep4-warm")
        XCTAssertFalse(vm.sessionController.isResolving)
        XCTAssertFalse(vm.sessionController.isReplacingSourceItem)
        XCTAssertFalse(vm.sessionController.isAwaitingDisplaySwitch)
        XCTAssertTrue(vm.sessionController.isPictureReadyForReveal)
        XCTAssertTrue(vm.sessionController.skipDisplaySwitchWaitForContinuousNextEpisode)
        XCTAssertEqual(transport.lastDiscardPreservePrewarmedSources, true)
        XCTAssertEqual(resolvePrepareTokens.withLock { $0 }, ["sess-ep4-warm"])
        XCTAssertEqual(resolveLog.withLock { $0 }, ["resolve_start"])

        await resolveGate.finish()
        await vm.sessionController.resolveTask?.value

        XCTAssertEqual(vm.activeSession?.sessionId, "sess-ep4-warm")
        XCTAssertNil(vm.sessionController.fatalError)
        XCTAssertEqual(resolveLog.withLock { $0 }, ["resolve_start", "resolve_end"])

        vm.sessionController.hasFirstFrameReadyForDisplay = true
        XCTAssertFalse(vm.sessionController.skipDisplaySwitchWaitForContinuousNextEpisode)
        XCTAssertFalse(vm.sessionController.isHoldingOutgoingPicture)
        XCTAssertTrue(vm.sessionController.isPictureReadyForReveal)
        vm.sessionController.isAwaitingDisplaySwitch = true
        XCTAssertFalse(vm.sessionController.isPictureReadyForReveal)
        vm.sessionController.isAwaitingDisplaySwitch = false

        // 5. Room-adapted quality summaries, stereo 2.0 guard, and 4K view construction
        comfort.roomProfileLock = .stua
        comfort.speakerLayoutOverride = .auto
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel, "5.1.2")
        XCTAssertEqual(vm.qosReporter.hudFormatBadges, ["4K HDR10+", "TrueHD Atmos"])

        let dvFelSession = PlayerTestFixtures.makeMovieSession(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", headline: "4K Dolby Vision P7 FEL TrueHD Atmos", videoRangeType: "DolbyVision", dvProfile: 7, dvEnhancementLayer: "FEL")
        vm.activeSession = dvFelSession
        vm.qosReporter.videoRoute = .none
        comfort.roomProfileLock = .kjellerstua
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel, "7.1.4")
        XCTAssertEqual(vm.qosReporter.hudFormatBadges, ["4K DV", "TrueHD Atmos"])

        comfort.speakerLayoutOverride = .stereo
        XCTAssertEqual(vm.qosReporter.hudFormatBadges, ["4K DV", "Stereo 2.0"])

        // 5b. $dynamicRangeState & $dolbyVisionFoldState separate source DV P7 FEL from actual HDMI P8.1 / HDR10 output
        comfort.speakerLayoutOverride = .auto
        vm.qosReporter.videoRoute = .loopback
        vm.qosReporter.sourceDVProfile = 7
        vm.qosReporter.dolbyVisionConversion = .profile7ToProfile81
        vm.qosReporter.dolbyVisionFoldState = .active
        vm.qosReporter.dynamicRangeState = .confirmed(.dolbyVision)
        XCTAssertEqual(VideoDynamicRangeFormatter.sourceProfileBadge(for: vm.qosReporter.dynamicRangeSnapshot), "DV P7 FEL")
        XCTAssertEqual(VideoDynamicRangeFormatter.outputRangeBadge(for: vm.qosReporter.dynamicRangeSnapshot, includeFoldDetail: true, includeConfirmationHint: false), "DV P8.1 (FEL-fold)")
        XCTAssertEqual(vm.qosReporter.hudDynamicRangeSummary, "DV P7 FEL → DV P8.1 (FEL-fold)")
        XCTAssertEqual(vm.qosReporter.hudFormatBadges, ["4K DV", "TrueHD Atmos"])
        vm.qosReporter.dynamicRangeState = .confirmed(.hdr10)
        vm.qosReporter.dolbyVisionConversion = nil
        XCTAssertEqual(vm.qosReporter.hudDynamicRangeSummary, "DV P7 FEL → HDR10")
        XCTAssertEqual(SubtitleDynamicRangeMode(dynamicRangeState: .unconfirmedSent(.dolbyVision)), .dolbyVision)
        XCTAssertEqual(SubtitleDynamicRangeMode(dynamicRangeState: .confirmed(.sdr)), .sdr)
        XCTAssertEqual(PlayerQoSReporter.audioFormatSummary(speakerLayoutOverride: .auto, configuredLayout: "2.0", isAtmos: true, isDTSX: false, codec: "eac3", profile: nil, channelLayout: "5.1", audioDelivery: .bridged), "Stereo 2.0")
        XCTAssertEqual(PlayerQoSReporter.audioFormatSummary(speakerLayoutOverride: .auto, configuredLayout: "7.1.4", isAtmos: false, isDTSX: false, codec: "truehd", profile: nil, channelLayout: "7.1", audioDelivery: .bridged), "TrueHD 7.1")
        XCTAssertEqual(PlayerQoSReporter.upscaleBadgeLabel(sourceVideoHeight: 1080, upscaleSourceHeight: nil, scaler: .lanczos, usesEWA: true, lowResUpscaleMode: .auto), "1080p → 4K EWA Lanczos")
        XCTAssertEqual(PlayerQoSReporter.upscaleBadgeLabel(sourceVideoHeight: 1080, upscaleSourceHeight: nil, scaler: .lanczos, usesEWA: false, lowResUpscaleMode: .auto), "1080p → 4K Lanczos-3")
        XCTAssertEqual(PlayerQoSReporter.upscaleBadgeLabel(sourceVideoHeight: 720, upscaleSourceHeight: nil, scaler: .automatic, usesEWA: true, mlScale: 2.0, isDegraded: false, lowResUpscaleMode: .auto), "720p → 4K ML + EWA Lanczos")
        XCTAssertEqual(PlayerQoSReporter.upscaleBadgeLabel(sourceVideoHeight: 1080, upscaleSourceHeight: nil, scaler: .automatic, usesEWA: true, mlScale: nil, isDegraded: false, lowResUpscaleMode: .auto), "1080p → 4K EWA Lanczos")
        XCTAssertEqual(PlayerQoSReporter.upscaleBadgeLabel(sourceVideoHeight: 720, upscaleSourceHeight: nil, scaler: .automatic, usesEWA: false, mlScale: 2.0, isDegraded: true, lowResUpscaleMode: .auto), "720p → 4K Lanczos-3")

        let bottomBar = PlayerBottomBarView(viewModel: vm, fallbackRequest: PlaybackLaunchRequest(itemId: currentEp.item.itemId, title: "Gjensynet ved den frosne bryggen på ytterste øy i Vesterålen om høsten", seriesTitle: "Fortellinger om den blåfjellgrønne øygruppen i Nord-Norge", season: 4, episode: 9))
        let nextCard = SeriesNextEpisodeCardView(next: TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s4:e10", season: 4, episode: 10, title: "På gjensyn i Øygarden før vinterstormen legger is på sundet", stillUrl: nil), seriesTitle: "Fortellinger om den blåfjellgrønne øygruppen", client: nil, autoPlayEnabled: true, remainingCountdownSeconds: 8, focusBinding: FocusState<SeriesPromptControl?>().projectedValue, onPlayNow: {}, onDismiss: {})
        XCTAssertEqual(bottomBar.fallbackRequest.season, 4)
        XCTAssertEqual(nextCard.next.episode, 10)
        vm.sessionController.teardownAndStop()
    }

    // MARK: - Rapid Series Skipping & Exit After 85% Prewarm (L-F3)

    @MainActor
    func testSeriesRapidSkippingAndExitAfterPrewarmStopsAbandonedSessions() async throws {
        let host = "skip-prewarm-\(UUID().uuidString.lowercased()).local"
        let h = try PlayerVMTestHarness(scopePrefix: "luna.v1.test.skip", currentTime: 2900)
        defer { h.cleanup(hosts: [host]) }
        let vm = h.vm

        let stoppedSids = TestLockedBox<Set<String>>([])
        let ep3Data = try PlayerTestFixtures.sessionPayload(PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-ep3", itemId: "ep3", episode: 3), status: "ready", resolveId: "r-ep3")
        let ep4Data = try PlayerTestFixtures.sessionPayload(PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-ep4", itemId: "ep4", episode: 4), status: "ready", resolveId: "r-ep4")
        MockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/resolve" {
                let body = String(data: MockURLProtocol.bodyData(for: req), encoding: .utf8) ?? ""
                return (resp, body.contains("\"ep4\"") ? ep4Data : ep3Data)
            }
            if url.path == "/api/tv/v2/playback/heartbeat",
               let obj = try? JSONSerialization.jsonObject(with: MockURLProtocol.bodyData(for: req)) as? [String: Any],
               obj["state"] as? String == "stopped", let sid = obj["sessionId"] as? String {
                stoppedSids.withLock { _ = $0.insert(sid) }
            }
            return (resp, Data(#"{"ok":true,"state":"stopped"}"#.utf8))
        }

        let client = try MockURLProtocol.makeClient(host: host)
        vm.activeClient = client
        vm.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-ep1", itemId: "ep1", episode: 1)
        vm.isResolving = false

        func makePrewarm(itemId: String, sessionId: String, episode: Int) -> TvNextEpisodePrewarmInfo {
            TvNextEpisodePrewarmInfo(itemId: itemId, sessionId: sessionId, streamToken: "tok_\(sessionId)_12345678", streamUrl: "/api/tv/v2/stream/\(sessionId)/tok/video.mkv", canClientPrewarmBytes: false, nextEpisode: TvNextEpisodeSummary(itemId: itemId, season: 2, episode: episode, title: "E\(episode)"))
        }

        // Skip 1: prewarm for ep2 discarded on mismatch when skipping to ep3
        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(makePrewarm(itemId: "ep2", sessionId: "prewarm-ep2", episode: 2), client: client)
        vm.playNextEpisode(TvNextEpisodeSummary(itemId: "ep3", season: 2, episode: 3, title: "E3"))
        await vm.sessionController.resolveTask?.value

        // Skip 2: replaced prewarm stops prior prewarm-ep4-a, then playNextEpisode(ep4) stops sess-ep3
        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(makePrewarm(itemId: "ep4", sessionId: "prewarm-ep4-a", episode: 4), client: client)
        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(makePrewarm(itemId: "ep4", sessionId: "prewarm-ep4-b", episode: 4), client: client)
        vm.playNextEpisode(TvNextEpisodeSummary(itemId: "ep4", season: 2, episode: 4, title: "E4"))
        await vm.sessionController.resolveTask?.value

        // Skip 3 + exit after 85% prewarm: abandonedPrewarmSessionId stops prewarm-ep5 on teardown
        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(makePrewarm(itemId: "ep5", sessionId: "prewarm-ep5", episode: 5), client: client)
        XCTAssertEqual(vm.sessionController.captureStopSnapshot().abandonedPrewarmSessionId, "prewarm-ep5")
        vm.prepareForDismissal()
        let done = expectation(description: "teardown stops active and abandoned prewarm sessions")
        vm.teardownAndStop { done.fulfill() }
        await fulfillment(of: [done], timeout: 3.0)

        let expected: Set<String> = ["sess-ep1", "prewarm-ep2", "sess-ep3", "prewarm-ep4-a", "sess-ep4", "prewarm-ep5"]
        for _ in 0..<100 where !stoppedSids.withLock({ $0.isSuperset(of: expected) }) {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(stoppedSids.withLock { $0.isSuperset(of: expected) })
    }

    // MARK: - DV Hardware Cold-Mount Failover, Startup Server Failover & Mid-Stream 410 Renewal

    @MainActor
    func testColdMountDVFailoverStartupServerFailoverAndMidStream410Renewal() async throws {
        let badHost = "unreachable-\(UUID().uuidString.lowercased()).local"
        let goodHost = "failover-ok-\(UUID().uuidString.lowercased()).local"
        let h = try PlayerVMTestHarness(scopePrefix: "luna.v1.test.fo410", currentTime: 540)
        defer { h.cleanup(hosts: [badHost, goodHost]) }
        let transport = h.transport, vm = h.vm

        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(for: .dolbyVisionRequiresHardware), "dolby_vision_requires_hardware")
        XCTAssertTrue(PlaybackErrorGuidancePolicy.userMessage(category: .dolbyVisionRequiresHardware, rawMessage: "dv").contains("Dolby Vision"))

        let dvSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-dv-p10", candidateId: "cand-dv-p10", videoRangeType: "DOVI", videoCodec: "av1", dvProfile: 10)
        let hdrFallback = PlayerTestFixtures.makeMovieSession(sessionId: "sess-hdr-fo", candidateId: "cand-hdr10", videoRangeType: "HDR10", videoCodec: "hevc")
        let renewed410 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-renewed-410", candidateId: "cand-renewed")
        let dvSwitchData = try PlayerTestFixtures.sessionPayload(hdrFallback)
        let resolveData = try PlayerTestFixtures.sessionPayload(renewed410, status: "ready", resolveId: "res-410")

        let switchReasons = TestLockedBox<[String]>([])
        let switchMode = TestLockedBox("dv_ok")
        MockURLProtocol.register(host: badHost) { _ in throw URLError(.timedOut) }
        MockURLProtocol.register(host: goodHost) { req in
            let url = try XCTUnwrap(req.url)
            if url.path.contains("/switch") {
                let body = try? JSONSerialization.jsonObject(with: MockURLProtocol.bodyData(for: req)) as? [String: Any]
                if let r = body?["reason"] as? String { switchReasons.withLock { $0.append(r) } }
                if switchMode.withLock({ $0 }) == "expired_410" {
                    return try MockURLProtocol.okResponse(url, Data(#"{"error":"session_ended"}"#.utf8), status: 410)
                }
                return try MockURLProtocol.okResponse(url, dvSwitchData)
            }
            if url.path == "/api/tv/v2/playback/resolve" { return try MockURLProtocol.okResponse(url, resolveData) }
            return try MockURLProtocol.okResponse(url)
        }

        let badClient = try MockURLProtocol.makeClient(host: badHost)
        let goodClient = try MockURLProtocol.makeClient(host: goodHost)

        // 1. Cold-mount failover reason & fallback mount on .dolbyVisionRequiresHardware
        vm.activeClient = goodClient
        vm.activeSession = dvSession
        vm.isResolving = false
        await vm.sessionController.attemptAutomaticStreamFailover(reason: PlaybackFailoverPolicy.serverReason(for: .dolbyVisionRequiresHardware), fallbackErrorMessage: PlaybackErrorGuidancePolicy.userMessage(category: .dolbyVisionRequiresHardware, rawMessage: "dv"))
        XCTAssertEqual(switchReasons.withLock { $0.first }, "dolby_vision_requires_hardware")
        XCTAssertEqual(vm.activeSession?.selectedCandidate.candidateId, "cand-hdr10")
        XCTAssertNil(vm.fatalError)

        // 2. Startup server failover via onServerUnreachable strips stale prepareToken and mounts on goodClient
        var failoverCalls = 0
        vm.onServerUnreachable = { failoverCalls += 1; return goodClient }
        vm.start(request: PlaybackLaunchRequest(itemId: "movie:tmdb:693134", title: "Dune: Part Two", prepareToken: "stale-prep-tok"), client: badClient)
        await vm.sessionController.resolveTask?.value
        XCTAssertEqual(failoverCalls, 1)
        XCTAssertEqual(vm.activeClient?.baseURL, goodClient.baseURL)
        XCTAssertEqual(vm.activeSession?.sessionId, "sess-renewed-410")
        XCTAssertNil(vm.currentRequest?.prepareToken)
        XCTAssertNil(vm.fatalError)

        // 3. 410 during mid-stream failover calls renewExpiredSession at frozen position
        switchMode.withLock { $0 = "expired_410" }
        vm.sessionController.didRenewExpiredSession = false
        vm.sessionController.resetFailoverState()
        transport.currentTime = 540
        vm.isResolving = false
        vm.sessionController.handleObservedPlaybackPhaseChange(.error("HTTP 503 Service Unavailable"), errorInfo: nil)
        await vm.sessionController.failoverTask?.value
        XCTAssertTrue(vm.sessionController.didRenewExpiredSession)
        XCTAssertEqual(vm.activeSession?.sessionId, "sess-renewed-410")
        XCTAssertNil(vm.fatalError)
        XCTAssertEqual(try XCTUnwrap(transport.lastLoadedStartPosition), 540, accuracy: 0.5)

        // 4. Multi-attempt failover stops & discards caches between attempts and holds guards before initial stop()
        switchMode.withLock { $0 = "dv_ok" }
        vm.sessionController.resetFailoverState()
        vm.sessionController.coldStartRetryBackoffOverrideNanoseconds = 0
        vm.activeSession = dvSession
        vm.fatalError = nil
        var loadAttempts = 0, stopSawGuards = false
        transport.events.removeAll()
        transport.onStop = { _, _ in
            if vm.isSwitchingSource && vm.sessionController.isReplacingSourceItem { stopSawGuards = true }
        }
        transport.onLoadStream = { _, _, _ in
            loadAttempts += 1
            if loadAttempts <= 1 { throw URLError(.timedOut) }
        }
        await vm.sessionController.attemptAutomaticStreamFailover(reason: "playback_error", fallbackErrorMessage: "fail")
        vm.sessionController.coldStartRetryBackoffOverrideNanoseconds = nil
        XCTAssertTrue(stopSawGuards)
        XCTAssertEqual(loadAttempts, 2)
        XCTAssertEqual(transport.events.filter { $0 == "stop(false,false)" }.count, 2)
        XCTAssertEqual(transport.events.filter { $0 == "discardSessionCaches(true)" }.count, 2)
        XCTAssertNil(vm.fatalError)
        vm.teardownAndStop()
    }

    @MainActor
    func testPrewarmReadyLateSubtitlesAndRemoteCommands() async throws {
        let spy = SpyNextEpisodePrewarmer()
        let h = try PlayerVMTestHarness(hostPrefix: "m2-ws", scopePrefix: "luna.v1.test.m2ws", currentTime: 400, streamPrewarmer: spy)
        MockURLProtocol.register(host: h.host) { try MockURLProtocol.okResponse(try XCTUnwrap($0.url)) }
        defer { h.cleanup() }
        let vm = h.vm, transport = h.transport
        h.comfort.smartNordicSubtitleRule = true
        vm.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-m2-1", itemId: "ep:1")
        vm.isResolving = false

        // 1. WS prewarm.ready triggers immediate 48 MiB prewarm; heartbeat is idempotent; mismatch ignored; refreshed re-arms
        let nextEp = TvNextEpisodeSummary(itemId: "ep:2", season: 2, episode: 2, title: "E2")
        func mkPW(_ sid: String, _ tok: String) -> TvNextEpisodePrewarmInfo {
            TvNextEpisodePrewarmInfo(itemId: "ep:2", sessionId: sid, streamToken: tok, streamUrl: "/api/tv/v2/stream/\(sid)/tok/v.mkv", canClientPrewarmBytes: true, nextEpisode: nextEp, source: "nvme", tier: "nvme")
        }
        let p1 = mkPW("sess-m2-2a", "tok_m2_prewarm_1234"), p2 = mkPW("sess-m2-2b", "tok_m2_prewarm_5678")
        vm.handleDeviceSocketEvent(.prewarmReady(sessionId: "sess-wrong", parentSessionId: "sess-wrong", refreshed: false, nextEpisodePrewarm: p1, serverTime: nil))
        XCTAssertNil(vm.nextEpisodePrewarmer.nextEpisodePrewarmTask)
        vm.handleDeviceSocketEvent(.prewarmReady(sessionId: "sess-m2-1", parentSessionId: "sess-m2-1", refreshed: false, nextEpisodePrewarm: p1, serverTime: nil))
        await vm.nextEpisodePrewarmer.nextEpisodePrewarmTask?.value
        vm.nextEpisodePrewarmer.handleNextEpisodePrewarm(p1, client: h.client)
        await vm.nextEpisodePrewarmer.nextEpisodePrewarmTask?.value
        XCTAssertEqual(spy.calls.withLock { $0.map(\.byteBudget) }, [48 * 1024 * 1024])
        vm.handleDeviceSocketEvent(.prewarmReady(sessionId: "sess-m2-1", parentSessionId: "sess-m2-1", refreshed: true, nextEpisodePrewarm: p2, serverTime: nil))
        await vm.nextEpisodePrewarmer.nextEpisodePrewarmTask?.value
        XCTAssertEqual(spy.calls.withLock { $0.count }, 2)
        XCTAssertEqual(spy.discardCount.withLock { $0 }, 1)

        // 2. playback.subtitles_attached preserves paused/playing state & manual choice
        transport.audioTrackDescriptors = [PlaybackAudioTrackDescriptor(id: 0, name: "English", codec: "eac3", language: "eng", channels: 6)]
        transport.activeAudioTrackIndex = 0
        var seenAutoplay: [Bool] = []
        transport.onReloadAtCurrentPosition = { opts in
            seenAutoplay.append(opts.autoplay)
            transport.subtitleTrackDescriptors = [SmartTrackDescriptor(id: 9, name: "Norsk", codec: "srt", language: "nob", isExternal: true)]
        }
        let sub1 = TvExternalSubtitle(id: "ext-1", url: "/sub/1.srt", language: "nob", name: "Norsk")
        let sub2 = TvExternalSubtitle(id: "ext-2", url: "/sub/2.srt", language: "eng", name: "English")
        vm.handleDeviceSocketEvent(.subtitlesAttached(sessionId: "sess-wrong", externalSubtitles: [sub1], serverTime: nil))
        XCTAssertNil(vm.trackController.lateSubtitlesAttachTask)
        transport.state = .paused; vm.playbackPhase = .paused
        vm.handleDeviceSocketEvent(.subtitlesAttached(sessionId: "sess-m2-1", externalSubtitles: [sub1], serverTime: nil))
        await vm.trackController.lateSubtitlesAttachTask?.value
        XCTAssertEqual(seenAutoplay, [false]); XCTAssertEqual(vm.activeSubtitleTrackIndex, 9)
        vm.trackController.selectSubtitleManually(99)
        transport.state = .playing; vm.playbackPhase = .playing
        vm.handleDeviceSocketEvent(.subtitlesAttached(sessionId: "sess-m2-1", externalSubtitles: [sub1, sub2], serverTime: nil))
        await vm.trackController.lateSubtitlesAttachTask?.value
        XCTAssertEqual(seenAutoplay, [false, true]); XCTAssertEqual(vm.activeSubtitleTrackIndex, 99)

        // 3. Remote commands: pause, play, commandId dedup across WS + heartbeat, stop_for_handoff
        var dismissed = false
        vm.remoteCommandHandler.onRemoteDismissRequested = { dismissed = true }
        func fireCmd(_ id: String, _ cmd: TvPendingCommand, until ready: () -> Bool) async {
            vm.handleDeviceSocketEvent(.playbackCommand(sessionId: "sess-m2-1", commandId: id, command: cmd, serverTime: nil))
            for _ in 0..<50 where !ready() { await Task.yield(); try? await Task.sleep(nanoseconds: 2_000_000) }
        }
        await fireCmd("cmd-p1", TvPendingCommand(type: "pause", commandId: "cmd-p1")) { transport.state == .paused }
        XCTAssertEqual(transport.state, .paused)
        await fireCmd("cmd-pl1", TvPendingCommand(type: "play", commandId: "cmd-pl1")) { transport.state == .playing }
        XCTAssertEqual(transport.state, .playing)
        await fireCmd("cmd-once", TvPendingCommand(type: "pause", commandId: "cmd-once")) { transport.state == .paused }
        transport.state = .playing
        await vm.remoteCommandHandler.handleRemoteCommand(TvPendingCommand(type: "pause", commandId: "cmd-once"), expectedSessionId: vm.activeSession?.sessionId, client: h.client, currentPosition: 400, alreadyClaimed: false)
        XCTAssertEqual(transport.state, .playing)
        await fireCmd("cmd-ho", TvPendingCommand(type: "stop_for_handoff", commandId: "cmd-ho", targetRoomName: "Kjellerstua")) { dismissed }
        XCTAssertTrue(dismissed); XCTAssertEqual(vm.remoteCommandToastMessage, "Flyttet til Kjellerstua")
    }
}
