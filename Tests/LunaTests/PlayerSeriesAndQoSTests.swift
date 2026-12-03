import AetherBridge
import CoreGraphics
import Foundation
import Observation
import SwiftUI
import XCTest
@testable import Luna

final class PlayerSeriesAndQoSTests: XCTestCase {
    // MARK: - PGS Bitmap Lifting, OCR Cue Placement & Quick-Panel / NerdHUD Geometry

    @MainActor
    func testChapterAdapterPGSBitmapLiftingOCRCuePlacementAndQuickPanelAnchoring() {
        let aetherMerged = PlaybackChapter.merge(
            probeChapters: [TvProbeChapter(index: 0, idString: "c1", title: "Prolog", startSeconds: 0, endSeconds: 90, kind: "intro")],
            engineChapters: [],
            mediaDuration: 1800
        )
        XCTAssertEqual(aetherMerged.map(\.kind), [.intro])

        let screen = CGSize(width: 1920, height: 1080)
        let baseBottomPGS = CGRect(x: 560, y: 900, width: 800, height: 96)

        let liftedForSkip = SubtitleOverlayView.adjustedBitmapRect(
            baseRect: baseBottomPGS, containerSize: screen,
            placement: SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: false, isQuickPanelOpen: false, isNerdHUDVisible: false, activeSeriesOverlay: .skipPrompt),
            isNerdHUDVisible: false
        )
        XCTAssertLessThanOrEqual(liftedForSkip.maxY, 1080 - 168 + 0.01)

        let relocatedPGS = SubtitleOverlayView.adjustedBitmapRect(
            baseRect: baseBottomPGS, containerSize: screen,
            placement: SubtitleOverlayLayout.verticalPlacement(isBottomBarVisible: true, isQuickPanelOpen: true, isNerdHUDVisible: true, activeSeriesOverlay: .none),
            isNerdHUDVisible: true
        )
        XCTAssertFalse(relocatedPGS.intersects(SubtitleOverlayLayout.nerdHUDProtectedRect))
        XCTAssertGreaterThanOrEqual(relocatedPGS.minX, 856 - 0.01)

        XCTAssertEqual(PlayerQuickPanelView.resolvedPanelLeadingX(triggerFrame: CGRect(x: 412, y: 950, width: 130, height: 48), tab: .source), 412, accuracy: 0.1)
        XCTAssertEqual(PlayerQuickPanelView.resolvedPanelLeadingX(triggerFrame: CGRect(x: 1700, y: 950, width: 120, height: 48), tab: .source), 910, accuracy: 0.1)
        XCTAssertEqual(SeriesSkipPromptPillView.resolvedLabel(for: .postCredits), LunaCopy.skipToPostCreditsTitle)
        XCTAssertEqual(NerdHUDView.cardWidth, 740)
        XCTAssertEqual(NerdHUDView.keyColumnWidth, 208)
        XCTAssertEqual(NerdHUDView.formatSessionCacheBytes(2_621_440), "+2,5 MiB RAM-buffer")
        XCTAssertEqual(NerdHUDView.localizedVideoRouteLabel(.none), "inaktiv")
        XCTAssertEqual(NerdHUDView.localizedVideoRouteLabel(.loopback), "maskinvare")
        XCTAssertEqual(NerdHUDView.localizedVideoRouteLabel(.software), "programvare")
        XCTAssertEqual(NerdHUDView.localizedAudioDeliveryLabel(.none), "inaktiv")
        XCTAssertEqual(NerdHUDView.localizedAudioDeliveryLabel(.bridged), "lydbro")
        XCTAssertEqual(PlayerQuickPanelView.maxScrollAreaHeight, 512)

        let bottomPos = CGRect(x: 0.25, y: 0.80, width: 0.50, height: 0.10)
        let goodLines = [SubtitleOCRLineInput(text: "Dialoglinje", confidence: 0.90)]
        XCTAssertEqual(
            SubtitleOverlayView.resolveOCRCuePlacement(recognizedText: "Dialoglinje", lines: goodLines, imagePosition: bottomPos, placementAlignment: nil, relocateToTop: true, useBitmapOCR: true)?.slot,
            .top
        )
        XCTAssertNil(SubtitleOverlayView.resolveOCRCuePlacement(
            recognizedText: "SKILT", lines: [SubtitleOCRLineInput(text: "SKILT", confidence: 0.98)],
            imagePosition: CGRect(x: 0.30, y: 0.42, width: 0.40, height: 0.08), placementAlignment: nil, relocateToTop: false, useBitmapOCR: true
        ))
    }

    // MARK: - Series EOF Flow, SystemCaptionRequest & Post-Dismissal Prewarm Guard

    @MainActor
    func testIsolatedStartupObservationSystemCaptionRequestDismissedNextEOFAndHeartbeatGuard() async throws {
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.series")
        let engineScope = try SharedTestEngineScope()
        defer {
            engineScope.stop()
            scope.cleanup()
        }
        let engine = engineScope.engine
        let comfort = ComfortPreferences(defaults: scope.defaults)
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
        vm.resolvePercent = 45
        vm.resolveStageLabel = "Buffrer segmenter…"
        vm.startupState.updateEngineStartupFraction(0.642)
        XCTAssertEqual(vmChanges.withLock { $0 }, 0)
        XCTAssertEqual(vm.startupState.engineStartupPercentBucket, 64)

        // Kveldslys lock & tvOS SystemCaptionRequest track activation
        vm.activeSubtitleTrackIndex = nil
        XCTAssertEqual(vm.kveldslysLockReason, "Slå på undertekst for å justere")
        vm.previewSubtitleOptions = [
            PlayerDrawerSubtitleOption(id: 10, languageCode: "en", rawTitle: "English", isForced: false, isHearingImpaired: false, isExternal: false),
            PlayerDrawerSubtitleOption(id: 11, languageCode: "nob", rawTitle: "Norsk", isForced: false, isHearingImpaired: false, isExternal: true),
        ]
        vm.subtitleTracks = [
            TrackInfo(id: 10, name: "English", codec: "subrip", language: "eng", channels: 0, isDefault: false),
            TrackInfo(id: 11, name: "Norsk", codec: "subrip", language: "nob", channels: 0, isDefault: false, isExternal: true),
        ]
        engine.systemCaptionRequest.send(SystemCaptionRequest(language: "nb-NO"))
        XCTAssertEqual(vm.activeSubtitleTrackIndex, 11)
        XCTAssertNil(vm.kveldslysLockReason)
        vm.teardownAndStop()

        // Explicitly dismissed Neste episode closes cleanly at EOF instead of forcing advance
        let nextEp = TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow")
        let eofSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-series-eof-1", nextEpisode: nextEp)
        let eofVM = PlayerViewModel(engine: engine, comfort: comfort, transport: FakePlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 3179), bindOnInit: false)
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
            MockURLProtocol.registerAsync(host: host) { request in
                let url = try XCTUnwrap(request.url)
                let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                let bodyStr = String(data: MockURLProtocol.bodyData(for: request), encoding: .utf8) ?? ""
                if url.path == "/api/tv/v2/playback/heartbeat", bodyStr.contains("\"state\":\"playing\"") {
                    await gate.wait(label: "hb", log: log)
                    return (resp, Data(hbPrewarmBody.utf8))
                }
                return (resp, Data(#"{"ok":true,"state":"stopped"}"#.utf8))
            }

            let guardVM = PlayerViewModel(
                engine: engine, comfort: comfort,
                transport: MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 120),
                audioActivator: MockNativeAudioActivator { _ in },
                preferenceStore: PlaybackPreferenceStore(suiteName: scope.suiteName), bindOnInit: false
            )
            guardVM.activeClient = try MockURLProtocol.makeClient(host: host)
            guardVM.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-hb-1")
            guardVM.isResolving = false
            guardVM.qosReporter.playbackPhase = .playing

            let hbTask = Task { @MainActor in await guardVM.qosReporter.sendHeartbeatOnce(overrideState: nil) }
            await gate.waitUntilStarted()
            if triggerTeardown { guardVM.sessionController.teardownAndStop() } else { guardVM.sessionController.prepareForDismissal() }
            await gate.finish()
            _ = await hbTask.value

            XCTAssertNil(guardVM.qosReporter.prewarmedNextEpisodeStreamToken)
            XCTAssertNil(guardVM.qosReporter.prewarmedNextEpisodeSessionId)
            XCTAssertNil(guardVM.qosReporter.remoteCommandToastMessage)
        }
    }

    // MARK: - QoS Stall Heartbeats, Memory Pressure, Binaural Observation & Embedded Fonts

    @MainActor
    func testQoSStallHeartbeatsMemoryPressureBinauralObservationAndEmbeddedFonts() async throws {
        let host = "qos-stall-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.v1.test.qos")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            ArtworkPipeline.shared.exitPlaybackMemoryMode()
            engineScope.stop()
            scope.cleanup()
        }

        let nextSummary = TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow")
        let switchedData = try JSONSerialization.data(withJSONObject: [
            "ok": true,
            "playbackSession": try PlayerTestFixtures.sessionJSONObject(
                PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-switched-2", nextEpisode: nextSummary)
            ),
        ])
        let nextData = try JSONSerialization.data(withJSONObject: [
            "ok": true, "resolveId": "res-next",
            "playbackSession": try PlayerTestFixtures.sessionJSONObject(
                PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-next-3", itemId: "episode:tmdb:95396:s2:e4", episode: 4)
            ),
        ])

        MockURLProtocol.register(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path.contains("/switch") { return (resp, switchedData) }
            if url.path == "/api/tv/v2/playback/resolve" { return (resp, nextData) }
            return (resp, Data(#"{"ok":true,"state":"playing"}"#.utf8))
        }

        let comfort = ComfortPreferences(defaults: scope.defaults)
        let transport = MockPlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .loopback, currentTime: 120)
        let vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort, transport: transport,
            audioActivator: MockNativeAudioActivator { _ in },
            preferenceStore: PlaybackPreferenceStore(suiteName: scope.suiteName), bindOnInit: false
        )
        vm.activeClient = try MockURLProtocol.makeClient(host: host)
        vm.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-initial-1", nextEpisode: nextSummary)
        vm.isResolving = false
        vm.qosReporter.playbackPhase = .playing
        vm.qosReporter.lastObservedPhase = .playing

        // Stall counter increments on playback stalls, ignores restore transitions, and resets on switch / next episode
        vm.qosReporter.recordPlaybackPhaseTransition(from: .playing, to: .rebuffering, isTransientTransition: false)
        vm.qosReporter.recordPlaybackPhaseTransition(from: .rebuffering, to: .stalled(reconnecting: true), isTransientTransition: false)
        vm.qosReporter.recordPlaybackPhaseTransition(from: .stalled(reconnecting: true), to: .playing, isTransientTransition: false)
        vm.qosReporter.recordPlaybackPhaseTransition(from: .playing, to: .stalled(reconnecting: false), isTransientTransition: false)
        vm.qosReporter.recordPlaybackPhaseTransition(from: .stalled(reconnecting: false), to: .playing, isTransientTransition: false)
        XCTAssertEqual(vm.qosReporter.currentStallCount, 2)

        await vm.qosReporter.sendHeartbeatOnce(overrideState: "playing")
        let hbRequests = MockURLProtocol.requests(forHost: host).filter { $0.url?.path == "/api/tv/v2/playback/heartbeat" }
        let lastHBBody = try XCTUnwrap(hbRequests.last.map { String(decoding: MockURLProtocol.bodyData(for: $0), as: UTF8.self) })
        XCTAssertTrue(lastHBBody.contains("\"stallCount\":2"))

        vm.isRestoringFromBackground = true
        vm.qosReporter.recordPlaybackPhaseTransition(from: .playing, to: .rebuffering, isTransientTransition: true)
        vm.isRestoringFromBackground = false
        XCTAssertEqual(vm.qosReporter.currentStallCount, 2)

        await vm.switchSource(to: "cand-2")
        XCTAssertEqual(vm.qosReporter.currentStallCount, 0)
        XCTAssertEqual(transport.lastDiscardPreservePrewarmedSources, true)

        vm.qosReporter.recordPlaybackPhaseTransition(from: .playing, to: .stalled(reconnecting: false), isTransientTransition: false)
        vm.playNextEpisode(nextSummary)
        await vm.sessionController.resolveTask?.value
        XCTAssertEqual(vm.qosReporter.currentStallCount, 0)
        XCTAssertEqual(transport.lastDiscardPreservePrewarmedSources, false)

        vm.qosReporter.prewarmedNextEpisodeItemId = nextSummary.itemId
        vm.qosReporter.prewarmedNextEpisodeSessionId = "sess-next-prewarm-handoff"
        let discardCountBeforeHandoff = transport.discardSessionCachesCallCount
        vm.playNextEpisode(nextSummary)
        await vm.sessionController.resolveTask?.value
        XCTAssertEqual(transport.discardSessionCachesCallCount, discardCountBeforeHandoff + 1)
        XCTAssertEqual(transport.lastDiscardPreservePrewarmedSources, true)

        await vm.handleHeartbeatPendingCommand(TvPendingCommand(type: "subtitles_on", language: "no"), client: nil, currentPosition: 120)
        XCTAssertEqual(vm.remoteCommandToastMessage, "Ingen undertekster tilgjengelig")

        // Binaural @Observable route tracking
        let observedBinaural = TestLockedBox(false)
        withObservationTracking { _ = vm.trackController.isBinauralAudioRouteActive } onChange: { observedBinaural.withLock { $0 = true } }
        vm.handleAudioRouteChange(isWirelessOverride: true, isBinauralOverride: true)
        XCTAssertTrue(observedBinaural.withLock { $0 })
        XCTAssertEqual(vm.trackController.binauralStatus, .active)
        vm.trackController.setSpeakerLayoutLive(.stereo)
        XCTAssertEqual(vm.trackController.binauralStatus, .suppressedByStereo)
        comfort.speakerLayoutOverride = .atmos512
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel(isDTSX: true), "5.1.2")
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel(isDTSX: false), "5.1.2")
        comfort.speakerLayoutOverride = .auto
        comfort.roomProfileLock = .stua
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel(isDTSX: true), "5.1.2")
        comfort.speakerLayoutOverride = .atmos714
        XCTAssertEqual(vm.qosReporter.effectiveSpeakerLayoutLabel(isDTSX: true), "7.1.4")
        vm.sessionController.teardownAndStop()
    }

    // MARK: - Del 1 Next-Episode 0-RTT Prewarm Handoff & Del 4 4K Quality Formatting

    @MainActor
    func testNextEpisodeZeroRTTPrewarmHandoffAndDel4RoomQualityFormatting() async throws {
        let host = "next-0rtt-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.v1.test.m2")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            ArtworkPipeline.shared.exitPlaybackMemoryMode()
            engineScope.stop()
            scope.cleanup()
        }

        let nextEpSummary = TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow")
        func makeHDRNextSession(sessionId: String, itemId: String, episode: Int, fps: Double?) -> TvPlaybackSession {
            TvPlaybackSession(
                sessionId: sessionId,
                streamToken: "tok_next_0rtt_secret_1234",
                roomName: "Stua",
                hardwareProfile: "hdr10-512",
                item: TvPlaybackItemContext(
                    itemId: itemId, mediaType: "episode", ids: TvMediaIds(tmdb: 95396),
                    title: "Gjensynet ved den frosne bryggen i Øygarden",
                    seriesTitle: "Fortellinger om den blåfjellgrønne øygruppen",
                    season: 2, episode: episode, runtimeSeconds: 3200
                ),
                selectedCandidate: TvCandidateInfo(
                    candidateId: "cand-ep-\(episode)", displayHeadline: "4K HDR10+", releaseTitle: "Series.2160p",
                    source: "infinidysk", tier: "vfs", resolution: "2160p", videoRangeType: "HDR10Plus",
                    dvProfile: nil, dvEnhancementLayer: nil, audioCodec: "TrueHD Atmos",
                    sizeBytes: nil, tvScore: 1100, isActive: true, explanationChips: nil,
                    releaseGroup: nil, isNorwegian: false
                ),
                stream: TvStreamEndpoint(url: "/api/tv/v2/stream/\(sessionId)/tok_next_0rtt_secret_1234/video.mkv", canClientPrewarmBytes: false),
                tracks: TvSessionTracks(
                    probeConfidence: "high",
                    video: TvSessionVideoTrack(streamIndex: 0, codec: "hevc", width: 3840, height: 2160, frameRate: fps, videoRangeType: "HDR10Plus", hdr10Plus: true)
                ),
                aetherConfig: TvAetherConfig(
                    preferDualLayerDolbyVision: false, dolbyVisionHandling: "baseLayerOnly",
                    matchContentEnabled: true, audioBridgeMode: "lossless"
                )
            )
        }

        let resolveGate = TestStepGate()
        let resolveLog = TestLockedBox<[String]>([])
        let resolvePrepareTokens = TestLockedBox<[String?]>([])
        let warmEp4Session = makeHDRNextSession(
            sessionId: "sess-ep4-warm", itemId: nextEpSummary.itemId, episode: 4, fps: 24.0
        )
        let resolveSuccessData = try JSONSerialization.data(withJSONObject: [
            "ok": true,
            "status": "ready",
            "resolveId": "res-ep4-warm",
            "playbackSession": try PlayerTestFixtures.sessionJSONObject(warmEp4Session),
        ])
        MockURLProtocol.registerAsync(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/resolve" {
                let bodyObj = try? JSONSerialization.jsonObject(with: MockURLProtocol.bodyData(for: request)) as? [String: Any]
                let token = bodyObj?["prepareToken"] as? String
                resolvePrepareTokens.withLock { $0.append(token) }
                await resolveGate.wait(label: "resolve", log: resolveLog)
                return (resp, resolveSuccessData)
            }
            return (resp, Data(#"{"ok":true,"state":"playing"}"#.utf8))
        }

        let comfort = ComfortPreferences(defaults: scope.defaults)
        let transport = MockPlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .loopback, currentTime: 3000)
        let vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort, transport: transport,
            audioActivator: MockNativeAudioActivator { _ in },
            preferenceStore: PlaybackPreferenceStore(suiteName: scope.suiteName), bindOnInit: false
        )
        let client = try MockURLProtocol.makeClient(host: host)
        vm.activeClient = client

        let currentEp = makeHDRNextSession(sessionId: "sess-ep3", itemId: "episode:tmdb:95396:s2:e3", episode: 3, fps: 23.976)
        vm.activeSession = currentEp
        vm.isResolving = false
        vm.qosReporter.videoRoute = .loopback
        vm.qosReporter.videoFormat = .hdr10Plus
        vm.qosReporter.sourceVideoFrameRate = 23.976

        // 1. Prewarm budget uses next episode source/tier (32 MiB NVMe vs 16 MiB VFS)
        let nvmePrewarm = TvNextEpisodePrewarmInfo(
            itemId: nextEpSummary.itemId, sessionId: "sess-ep4-warm",
            streamToken: "tok_next_0rtt_secret_1234",
            streamUrl: "/api/tv/v2/stream/sess-ep4-warm/tok_next_0rtt_secret_1234/video.mkv",
            canClientPrewarmBytes: false, nextEpisode: nextEpSummary,
            source: "nvme", tier: "nvme"
        )
        let vfsPrewarm = TvNextEpisodePrewarmInfo(
            itemId: nextEpSummary.itemId, sessionId: "sess-ep4-warm",
            streamToken: "tok_next_0rtt_secret_1234",
            streamUrl: "/api/tv/v2/stream/sess-ep4-warm/tok_next_0rtt_secret_1234/video.mkv",
            canClientPrewarmBytes: false, nextEpisode: nextEpSummary,
            source: "infinidysk", tier: "vfs",
            playbackSession: makeHDRNextSession(sessionId: "sess-ep4-warm", itemId: nextEpSummary.itemId, episode: 4, fps: 24.0)
        )
        XCTAssertEqual(
            PlayerQoSReporter.nextEpisodePrewarmBudget(
                prewarmInfo: nvmePrewarm, fallbackCandidate: currentEp.selectedCandidate, availableMemoryBytes: 2_000 * 1_048_576
            ),
            32 * 1024 * 1024
        )
        XCTAssertEqual(
            PlayerQoSReporter.nextEpisodePrewarmBudget(
                prewarmInfo: vfsPrewarm, fallbackCandidate: nil, availableMemoryBytes: 2_000 * 1_048_576
            ),
            16 * 1024 * 1024
        )

        // 2. handleNextEpisodePrewarm updates playbackSession on second heartbeat even when canClientPrewarmBytes == false
        vm.qosReporter.handleNextEpisodePrewarm(nvmePrewarm, client: client)
        XCTAssertEqual(vm.qosReporter.prewarmedNextEpisodeSessionId, "sess-ep4-warm")
        XCTAssertTrue(vm.qosReporter.prewarmedNextEpisodeSecretRegistered)
        XCTAssertNil(vm.qosReporter.prewarmedNextEpisodeSession)

        vm.qosReporter.handleNextEpisodePrewarm(vfsPrewarm, client: client)
        XCTAssertEqual(vm.qosReporter.prewarmedNextEpisodeSession?.sessionId, "sess-ep4-warm")
        XCTAssertEqual(vm.qosReporter.prewarmedNextEpisodeSession?.tracks?.video?.frameRate, 24.0)

        let mismatch = vm.qosReporter.consumePrewarmForNextEpisode(itemId: "episode:other")
        XCTAssertNil(mismatch.matchedSessionId)
        XCTAssertNil(mismatch.preparedSession)
        XCTAssertFalse(mismatch.secretRegistered)

        // 3. Re-arm & test unregisterPrewarmSecretOnTeardown
        vm.qosReporter.handleNextEpisodePrewarm(vfsPrewarm, client: client)
        vm.qosReporter.unregisterPrewarmSecretOnTeardown()
        XCTAssertNil(vm.qosReporter.prewarmedNextEpisodeSession)
        XCTAssertNil(vm.qosReporter.prewarmedNextEpisodeSessionId)
        XCTAssertFalse(vm.qosReporter.prewarmedNextEpisodeSecretRegistered)

        // 4. Warm 0-RTT playNextEpisode mounts immediately while /resolve is gated & clears continuity flag on reveal
        vm.qosReporter.handleNextEpisodePrewarm(vfsPrewarm, client: client)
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

        // 5. Del 4 room-adapted quality summaries, stereo 2.0 guard, and 4K view construction
        comfort.roomProfileLock = .stua
        comfort.speakerLayoutOverride = .auto
        XCTAssertEqual(vm.qosReporter.liveQualitySummaryBadge, "4K HDR10+ · 5.1.2 Atmos")

        let dvFelSession = PlayerTestFixtures.makeMovieSession(
            roomName: "Kjellerstua", hardwareProfile: "dv-fel-714",
            headline: "4K Dolby Vision P7 FEL TrueHD Atmos", videoRangeType: "DolbyVision",
            dvProfile: 7, dvEnhancementLayer: "FEL"
        )
        vm.activeSession = dvFelSession
        comfort.roomProfileLock = .kjellerstua
        XCTAssertEqual(vm.qosReporter.liveQualitySummaryBadge, "4K Dolby Vision P7 FEL · 7.1.4 Atmos")

        comfort.speakerLayoutOverride = .stereo
        XCTAssertEqual(vm.qosReporter.liveQualitySummaryBadge, "4K Dolby Vision P7 FEL · Stereo 2.0")
        XCTAssertEqual(
            PlayerQoSReporter.audioFormatSummary(
                speakerLayoutOverride: .auto, configuredLayout: "2.0",
                isAtmos: true, isDTSX: false, codec: "eac3", profile: nil, channelLayout: "5.1", audioDelivery: .bridged
            ),
            "Stereo 2.0"
        )
        XCTAssertEqual(
            PlayerQoSReporter.audioFormatSummary(
                speakerLayoutOverride: .auto, configuredLayout: "7.1.4",
                isAtmos: false, isDTSX: false, codec: "truehd", profile: nil, channelLayout: "7.1", audioDelivery: .bridged
            ),
            "TrueHD 7.1"
        )
        XCTAssertEqual(
            PlayerQoSReporter.metalFXBadgeLabel(
                sourceVideoHeight: 1080, upscaleSourceHeight: nil, scaler: nil, lowResUpscaleMode: .auto
            ),
            "1080p → 4K MetalFX"
        )

        let bottomBar = PlayerBottomBarView(
            viewModel: vm,
            fallbackRequest: PlaybackLaunchRequest(
                itemId: currentEp.item.itemId,
                title: "Gjensynet ved den frosne bryggen på ytterste øy i Vesterålen om høsten",
                seriesTitle: "Fortellinger om den blåfjellgrønne øygruppen i Nord-Norge",
                season: 4, episode: 9
            )
        )
        let nextCard = SeriesNextEpisodeCardView(
            next: TvNextEpisodeSummary(
                itemId: "episode:tmdb:95396:s4:e10", season: 4, episode: 10,
                title: "På gjensyn i Øygarden før vinterstormen legger is på sundet", stillUrl: nil
            ),
            seriesTitle: "Fortellinger om den blåfjellgrønne øygruppen",
            client: nil,
            autoPlayEnabled: true,
            remainingCountdownSeconds: 8,
            focusBinding: FocusState<SeriesPromptControl?>().projectedValue,
            onPlayNow: {},
            onDismiss: {}
        )
        XCTAssertEqual(bottomBar.fallbackRequest.season, 4)
        XCTAssertEqual(nextCard.next.episode, 10)
        vm.sessionController.teardownAndStop()
    }

    // MARK: - Rapid Series Skipping & Exit After 85% Prewarm (L-F3)

    @MainActor
    func testSeriesRapidSkippingAndExitAfterPrewarmStopsAbandonedSessions() async throws {
        let host = "skip-prewarm-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.v1.test.skip")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            ArtworkPipeline.shared.exitPlaybackMemoryMode()
            engineScope.stop()
            scope.cleanup()
        }

        let stoppedSids = TestLockedBox<Set<String>>([])
        let ep3Data = try JSONSerialization.data(withJSONObject: ["ok": true, "status": "ready", "resolveId": "r-ep3", "playbackSession": try PlayerTestFixtures.sessionJSONObject(PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-ep3", itemId: "ep3", episode: 3))])
        let ep4Data = try JSONSerialization.data(withJSONObject: ["ok": true, "status": "ready", "resolveId": "r-ep4", "playbackSession": try PlayerTestFixtures.sessionJSONObject(PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-ep4", itemId: "ep4", episode: 4))])
        MockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/resolve" {
                let body = String(data: MockURLProtocol.bodyData(for: req), encoding: .utf8) ?? ""
                return (resp, body.contains("\"ep4\"") ? ep4Data : ep3Data)
            }
            if url.path == "/api/tv/v2/playback/heartbeat" {
                let body = MockURLProtocol.bodyData(for: req)
                if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   obj["state"] as? String == "stopped",
                   let sid = obj["sessionId"] as? String {
                    stoppedSids.withLock { _ = $0.insert(sid) }
                }
            }
            return (resp, Data(#"{"ok":true,"state":"stopped"}"#.utf8))
        }

        let comfort = ComfortPreferences(defaults: scope.defaults)
        let client = try MockURLProtocol.makeClient(host: host)
        let vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort,
            transport: MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 2900),
            audioActivator: MockNativeAudioActivator { _ in },
            preferenceStore: PlaybackPreferenceStore(suiteName: scope.suiteName), bindOnInit: false
        )
        vm.activeClient = client
        vm.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-ep1", itemId: "ep1", episode: 1)
        vm.isResolving = false

        func makePrewarm(itemId: String, sessionId: String, episode: Int) -> TvNextEpisodePrewarmInfo {
            TvNextEpisodePrewarmInfo(
                itemId: itemId, sessionId: sessionId, streamToken: "tok_\(sessionId)_12345678",
                streamUrl: "/api/tv/v2/stream/\(sessionId)/tok/video.mkv", canClientPrewarmBytes: false,
                nextEpisode: TvNextEpisodeSummary(itemId: itemId, season: 2, episode: episode, title: "E\(episode)")
            )
        }

        // Skip 1: prewarm for ep2 discarded on mismatch when skipping to ep3
        vm.qosReporter.handleNextEpisodePrewarm(makePrewarm(itemId: "ep2", sessionId: "prewarm-ep2", episode: 2), client: client)
        vm.playNextEpisode(TvNextEpisodeSummary(itemId: "ep3", season: 2, episode: 3, title: "E3"))
        await vm.sessionController.resolveTask?.value

        // Skip 2: replaced prewarm stops prior prewarm-ep4-a, then playNextEpisode(ep4) stops sess-ep3
        vm.qosReporter.handleNextEpisodePrewarm(makePrewarm(itemId: "ep4", sessionId: "prewarm-ep4-a", episode: 4), client: client)
        vm.qosReporter.handleNextEpisodePrewarm(makePrewarm(itemId: "ep4", sessionId: "prewarm-ep4-b", episode: 4), client: client)
        vm.playNextEpisode(TvNextEpisodeSummary(itemId: "ep4", season: 2, episode: 4, title: "E4"))
        await vm.sessionController.resolveTask?.value

        // Skip 3 + exit after 85% prewarm: abandonedPrewarmSessionId stops prewarm-ep5 on teardown
        vm.qosReporter.handleNextEpisodePrewarm(makePrewarm(itemId: "ep5", sessionId: "prewarm-ep5", episode: 5), client: client)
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
        let scope = try IsolatedDefaultsScope(prefix: "luna.v1.test.fo410")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: badHost)
            MockURLProtocol.unregister(host: goodHost)
            ArtworkPipeline.shared.exitPlaybackMemoryMode()
            engineScope.stop()
            scope.cleanup()
        }

        XCTAssertEqual(PlayerResolvePipeline.errorCategory(for: .dolbyVisionRequiresHardware), .dolbyVisionRequiresHardware)
        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(for: .dolbyVisionRequiresHardware), "dolby_vision_requires_hardware")

        let dvSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-dv-p10", candidateId: "cand-dv-p10", videoRangeType: "DOVI", videoCodec: "av1", dvProfile: 10)
        let hdrFallback = PlayerTestFixtures.makeMovieSession(sessionId: "sess-hdr-fo", candidateId: "cand-hdr10", videoRangeType: "HDR10", videoCodec: "hevc")
        let renewed410 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-renewed-410", candidateId: "cand-renewed")
        let dvSwitchData = try JSONSerialization.data(withJSONObject: ["ok": true, "playbackSession": try PlayerTestFixtures.sessionJSONObject(hdrFallback)])
        let resolveData = try JSONSerialization.data(withJSONObject: ["ok": true, "status": "ready", "resolveId": "res-410", "playbackSession": try PlayerTestFixtures.sessionJSONObject(renewed410)])

        let switchReasons = TestLockedBox<[String]>([])
        let switchMode = TestLockedBox("dv_ok")
        MockURLProtocol.register(host: badHost) { _ in throw URLError(.timedOut) }
        MockURLProtocol.register(host: goodHost) { req in
            let url = try XCTUnwrap(req.url)
            if url.path.contains("/switch") {
                let body = try? JSONSerialization.jsonObject(with: MockURLProtocol.bodyData(for: req)) as? [String: Any]
                if let r = body?["reason"] as? String { switchReasons.withLock { $0.append(r) } }
                if switchMode.withLock({ $0 }) == "expired_410" {
                    return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 410, httpVersion: nil, headerFields: nil)), Data(#"{"error":"session_ended"}"#.utf8))
                }
                return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), dvSwitchData)
            }
            if url.path == "/api/tv/v2/playback/resolve" {
                return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), resolveData)
            }
            return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), Data(#"{"ok":true}"#.utf8))
        }

        let comfort = ComfortPreferences(defaults: scope.defaults)
        let transport = MockPlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .loopback, currentTime: 540)
        let badClient = try MockURLProtocol.makeClient(host: badHost)
        let goodClient = try MockURLProtocol.makeClient(host: goodHost)
        let vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort, transport: transport,
            audioActivator: MockNativeAudioActivator { _ in },
            preferenceStore: PlaybackPreferenceStore(suiteName: scope.suiteName), bindOnInit: false
        )

        // 1. Cold-mount failover reason & fallback mount on .dolbyVisionRequiresHardware
        vm.activeClient = goodClient
        vm.activeSession = dvSession
        vm.isResolving = false
        await vm.sessionController.attemptAutomaticStreamFailover(
            reason: PlaybackFailoverPolicy.serverReason(for: .dolbyVisionRequiresHardware),
            fallbackErrorMessage: PlaybackErrorGuidancePolicy.userMessage(category: .dolbyVisionRequiresHardware, rawMessage: "dv")
        )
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
        vm.teardownAndStop()
    }
}
