import AetherBridge
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class PlayerQuickPanelAndSwitchTests: XCTestCase {
    // MARK: - Seamless Source/Room Switch & Track Intent Preservation

    @MainActor
    func testSwitchSourcePreservesTimecodeTrackLanguageSubtitleDelayAndSpeakerLayout() async throws {
        let host = "switch-source-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.switch")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            engineScope.stop()
            scope.cleanup()
        }

        let switchedSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-switch-1", candidateId: "cand-remux-2", headline: "4K HDR10+ TrueHD Atmos", objectAudioLayout: "7.1.4"
        )
        let switchedData = try JSONSerialization.data(withJSONObject: ["ok": true, "playbackSession": try PlayerTestFixtures.sessionJSONObject(switchedSession)])
        let switchBodies = TestLockedBox<[Data]>([])

        MockURLProtocol.register(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path.hasSuffix("/switch") {
                switchBodies.withLock { $0.append(MockURLProtocol.bodyData(for: request)) }
                return (resp, switchedData)
            }
            return (resp, Data(#"{"ok":true,"sessionId":"sess-switch-1","state":"playing"}"#.utf8))
        }

        let comfort = ComfortPreferences(defaults: scope.defaults)
        comfort.speakerLayoutOverride = .atmos512
        let transport = FakePlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .software, currentTime: 1842.5)
        transport.audioTrackDescriptors = [
            PlaybackAudioTrackDescriptor(id: 0, name: "English 5.1", codec: "eac3", language: "eng", channels: 6),
            PlaybackAudioTrackDescriptor(id: 1, name: "Japanese Master", codec: "dts-hd", language: "jpn", channels: 6),
        ]
        transport.activeAudioTrackIndex = 1
        transport.subtitleTrackDescriptors = [
            SmartTrackDescriptor(id: 10, name: "Norsk", codec: "srt", language: "nob"),
            SmartTrackDescriptor(id: 11, name: "Norsk (Tvungen)", codec: "srt", language: "nob", isForced: true),
        ]
        transport.activeSubtitleTrackIndex = 11

        let client = try MockURLProtocol.makeClient(host: host)
        let initialSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-switch-1", candidateId: "cand-webdl-1", headline: "4K WEB-DL")
        let vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort, transport: transport,
            audioActivator: MockNativeAudioActivator { _ in }, bindOnInit: false
        )
        vm.activeClient = client
        vm.activeSession = initialSession
        vm.isResolving = false
        vm.selectAudioTrack(1)
        vm.selectSubtitleManually(11)
        vm.setAudioEnhancement(.dialogueLift)
        vm.adjustSubtitleDelay(byMs: 150)

        // Permute audio & subtitle track IDs on switched edition
        transport.onLoadStream = { _, _, _ in
            transport.audioTrackDescriptors = [
                PlaybackAudioTrackDescriptor(id: 4, name: "English TrueHD Atmos", codec: "truehd", language: "eng", channels: 8, isAtmos: true),
                PlaybackAudioTrackDescriptor(id: 5, name: "Japanese FLAC", codec: "flac", language: "ja-JP", channels: 6),
            ]
            transport.activeAudioTrackIndex = 4
            transport.subtitleTrackDescriptors = [
                SmartTrackDescriptor(id: 30, name: "English", codec: "srt", language: "eng"),
                SmartTrackDescriptor(id: 31, name: "Norsk Full", codec: "srt", language: "nor"),
                SmartTrackDescriptor(id: 32, name: "Norsk Tvungen", codec: "srt", language: "nob", isForced: true),
            ]
            transport.activeSubtitleTrackIndex = 30
        }

        await vm.switchSource(to: "cand-remux-2")

        let switchJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(switchBodies.withLock { $0.first })) as? [String: Any])
        XCTAssertEqual(switchJSON["candidateId"] as? String, "cand-remux-2")
        XCTAssertEqual(try XCTUnwrap(switchJSON["positionSeconds"] as? Double), 1842.5, accuracy: 0.01)

        XCTAssertTrue(transport.events.contains("prepareForItemReplacement"))
        XCTAssertEqual(try XCTUnwrap(transport.lastLoadedStartPosition), 1842.5, accuracy: 0.01)
        XCTAssertEqual(transport.lastLoadedOptions?.objectAudioRendering, .render(.l512))
        XCTAssertEqual(try XCTUnwrap(transport.lastLoadedOptions?.audioShaping.dialogueGainDB), 4.0, accuracy: 0.01)
        XCTAssertEqual(vm.activeAudioTrackIndex, 5)
        XCTAssertEqual(vm.activeSubtitleTrackIndex, 32)
        XCTAssertEqual(try XCTUnwrap(transport.lastSubtitleDelaySeconds), 0.15, accuracy: 0.0001)

        vm.clearSubtitleManually()
        await vm.switchSource(to: "cand-webdl-1")
        XCTAssertNil(vm.activeSubtitleTrackIndex)
        XCTAssertNil(transport.activeSubtitleTrackIndex)
    }

    // MARK: - Quick Panel OSD Tabs, Sofa Subtitles, Auto-Align & HDR10 Base-Layer Fallback

    @MainActor
    func testQuickPanelTabsSofaSubtitlesAutoAlignAndHDR10BaseLayerFallback() async throws {
        let host = "quickpanel-subs-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.v1.test.qp")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            engineScope.stop()
            scope.cleanup()
        }

        let autoAlignBodies = TestLockedBox<[Data]>([])
        MockURLProtocol.register(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path.hasSuffix("/subtitles/search-and-attach") {
                return (resp, Data(#"{"ok":true,"sessionId":"sess-qp-1","attached":true,"status":"attached","subtitle":{"id":"ext-nob-1","url":"/api/tv/v2/subtitles/sess-qp-1/0/nob.srt","format":"srt","language":"nob","name":"Norsk (SubDL)","isDefault":true},"externalSubtitles":[{"id":"ext-nob-1","url":"/api/tv/v2/subtitles/sess-qp-1/0/nob.srt","format":"srt","language":"nob","name":"Norsk (SubDL)","isDefault":true}],"subtitleDelayMs":200}"#.utf8))
            }
            if url.path.hasSuffix("/subtitles/auto-align") {
                autoAlignBodies.withLock { $0.append(MockURLProtocol.bodyData(for: request)) }
                return (resp, Data(#"{"ok":true,"sessionId":"sess-qp-1","applied":true,"mode":"reference_srt","offsetMs":-150,"scale":1.0,"subtitleDelayMs":-150}"#.utf8))
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let comfort = ComfortPreferences(defaults: scope.defaults)
        let prefStore = PlaybackPreferenceStore(suiteName: scope.suiteName)
        let transport = FakePlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .software)
        transport.audioTrackDescriptors = [
            PlaybackAudioTrackDescriptor(id: 0, name: "Norsk 5.1", codec: "eac3", language: "nob", channels: 6),
            PlaybackAudioTrackDescriptor(id: 1, name: "Japanese TrueHD Atmos", codec: "truehd", language: "jpn", channels: 8, isAtmos: true),
        ]
        transport.subtitleTrackDescriptors = [
            SmartTrackDescriptor(id: 10, name: "Norsk", codec: "srt", language: "nob"),
            SmartTrackDescriptor(id: 11, name: "Norsk (Tvungen)", codec: "srt", language: "nob", isForced: true),
        ]

        let session = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-qp-1", itemId: "movie:tmdb:129", tmdbId: 129, title: "Chihiro og heksene",
            originalLanguage: "ja", candidateId: "cand-jp-1", preferDualLayerDolbyVision: true, foldsDolbyVisionFEL: true
        )
        let client = try MockURLProtocol.makeClient(host: host)
        let vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort, transport: transport,
            audioActivator: MockNativeAudioActivator { _ in }, preferenceStore: prefStore, bindOnInit: false
        )
        vm.activeClient = client
        vm.activeSession = session
        vm.isResolving = false
        vm.hasFirstFrameReadyForDisplay = true
        vm.playbackPhase = .playing
        vm.videoFormat = .dolbyVision
        vm.qosReporter.sourceDVProfile = 7

        // 1. OSD Quick Panel tab cycling skips .chapters when empty and Menu restores tab pill focus
        let osd = PlayerOSDCoordinator()
        for panel in [nil] + PlayerQuickPanelTab.allCases.map(Optional.some) {
            osd.activeQuickPanel = panel
            XCTAssertTrue(PlayerOSDVisibilityPolicy.shouldShowSubtitleOverlay(
                hasFatalError: vm.fatalError != nil,
                hasSuspendedFatalError: osd.suspendedFatalErrorForPanel != nil,
                isPictureReadyForReveal: vm.isPictureReadyForReveal
            ))
        }
        osd.openQuickPanel(.subtitles)
        osd.switchQuickPanelTab(direction: .right, hasChapters: false)
        osd.switchQuickPanelTab(direction: .right, hasChapters: false)
        osd.switchQuickPanelTab(direction: .right, hasChapters: false)
        osd.switchQuickPanelTab(direction: .right, hasChapters: false)
        XCTAssertEqual(osd.activeQuickPanel, .picture)
        osd.handleExitCommand(viewModel: vm, onClosePlayer: { XCTFail("Should not exit player") })
        XCTAssertNil(osd.activeQuickPanel)
        XCTAssertEqual(osd.requestedBottomBarAction, .panel(.picture))
        for preset in HDRSubtitlePreset.allCases {
            XCTAssertNotEqual(preset.foregroundColor(isHDR: false), preset.foregroundColor(isHDR: true))
            let sdr = UIColor(preset.foregroundColor(for: .sdr))
            let hdr10 = UIColor(preset.foregroundColor(for: .hdr10))
            let dv = UIColor(preset.foregroundColor(for: .dolbyVision))
            var sr: CGFloat = 0, sg: CGFloat = 0, sb: CGFloat = 0, sa: CGFloat = 0
            var hr: CGFloat = 0, hg: CGFloat = 0, hb: CGFloat = 0, ha: CGFloat = 0
            var dr: CGFloat = 0, dg: CGFloat = 0, db: CGFloat = 0, da: CGFloat = 0
            XCTAssertTrue(sdr.getRed(&sr, green: &sg, blue: &sb, alpha: &sa))
            XCTAssertTrue(hdr10.getRed(&hr, green: &hg, blue: &hb, alpha: &ha))
            XCTAssertTrue(dv.getRed(&dr, green: &dg, blue: &db, alpha: &da))
            XCTAssertLessThan(dr, hr)
            XCTAssertLessThan(hr, sr)
            XCTAssertEqual(sa, 1.0, accuracy: 0.001)
            XCTAssertEqual(ha, 1.0, accuracy: 0.001)
            XCTAssertEqual(da, 1.0, accuracy: 0.001)
        }

        // 2. Original language audio + "Norsk tale" toggle + sofa search-and-attach + auto-align + HDR10 base-layer
        let opts = PlayerViewModel.buildLoadOptions(session: session, client: client, comfort: comfort, audioEnhancement: .reference, audioDelaySeconds: 0)
        XCTAssertEqual(opts.preferredAudioLanguages, ["jpn", "ja", "eng"])

        vm.togglePreferNorwegianAudio()
        XCTAssertTrue(vm.preferNorwegianAudio)
        XCTAssertEqual(vm.activeAudioTrackIndex, 0)
        XCTAssertEqual(vm.activeSubtitleTrackIndex, 11)

        // Ensure stale pendingTrackIntent (from a 0-subtitle stream after audio applied) does not hijack searchAndAttachSubtitles
        vm.trackController.pendingTrackIntent = PlaybackTrackIntent(
            audioIntent: .automatic, subtitleIntent: .off, subtitleDelayMs: 900, audioDelayMs: 0
        )
        vm.trackController.pendingTrackIntentAppliedAudio = true
        vm.trackController.pendingTrackIntentAppliedSubtitle = false

        let attached = await vm.trackController.performSearchAndAttachSubtitles()
        XCTAssertTrue(attached)
        XCTAssertNil(vm.trackController.pendingTrackIntent)
        XCTAssertEqual(transport.reloadCallCount, 1)
        XCTAssertEqual(vm.subtitleDelayMs, 200)

        let aligned = await vm.trackController.performAutoAlignActiveSubtitle()
        XCTAssertTrue(aligned)
        XCTAssertEqual(vm.subtitleDelayMs, -150)
        let alignJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(autoAlignBodies.withLock { $0.first })) as? [String: Any])
        XCTAssertNil(alignJSON["subtitleDelayMs"])

        vm.qosReporter.recordDolbyVisionTelemetrySample(droppedFrameCount: 30)
        XCTAssertTrue(vm.suggestsHDR10BaseLayer && vm.canSwitchToHDR10BaseLayer)
        await vm.trackController.performSwitchToHDR10BaseLayer()
        XCTAssertEqual(comfort.dualLayerOverride, .forceOff)
        XCTAssertEqual(transport.lastReloadedOptions?.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertFalse(vm.suggestsHDR10BaseLayer)
    }

    // MARK: - Alternatives Coalescing & Seamless Outgoing Picture Hold Lifecycle

    @MainActor
    func testLoadAlternativesCoalescingAndOutgoingPictureHoldSwitchAndNextEpisodeGuards() async throws {
        let host = "switch-hold-\(UUID().uuidString.lowercased()).invalid"
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.holdswitch")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            engineScope.stop()
            scope.cleanup()
        }

        let altGate = TestStepGate()
        let altLog = TestLockedBox<[String]>([])
        let altFetches = TestLockedBox(0)
        let fallbackResolveMode = TestLockedBox(false)
        let switchedData = try JSONSerialization.data(withJSONObject: [
            "ok": true,
            "playbackSession": try PlayerTestFixtures.sessionJSONObject(
                PlayerTestFixtures.makeMovieSession(sessionId: "sess-hold-1", candidateId: "cand-remux-2", headline: "4K DV FEL")
            ),
        ])
        let ep2Obj = try PlayerTestFixtures.sessionJSONObject(
            PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-ep2", itemId: "ep-2", episode: 2)
        )
        let ep2ReadyData = try JSONSerialization.data(withJSONObject: ["ok": true, "status": "ready", "resolveId": "res-next-ep2", "playbackSession": ep2Obj])
        let ep2FallbackData = try JSONSerialization.data(withJSONObject: ["type": "resolve.ready", "resolveId": "res-next-fb", "playbackSession": ep2Obj])

        MockURLProtocol.registerAsync(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path.hasSuffix("/alternatives") {
                altFetches.withLock { $0 += 1 }
                await altGate.wait(label: "alt", log: altLog)
                return (resp, Data(#"{"ok":true,"sessionId":"sess-hold-1","roomName":"Kjellerstua","hardwareProfile":"dv-fel-714","activeCandidateId":"cand-1","alternatives":[{"candidateId":"cand-1","displayHeadline":"4K HDR10","releaseTitle":"Dune.2160p","source":"nvme"}]}"#.utf8))
            }
            if url.path.hasSuffix("/switch") {
                return (resp, switchedData)
            }
            if url.path == "/api/tv/v2/playback/resolve" {
                if fallbackResolveMode.withLock({ $0 }) {
                    return (resp, Data(#"{"ok":true,"status":"resolving","resolveId":"res-next-fb","wsPath":"/api/tv/v2/ws/playback/res-next-fb"}"#.utf8))
                }
                return (resp, ep2ReadyData)
            }
            if url.path == "/api/tv/v2/playback/resolve/res-next-fb" {
                return (resp, ep2FallbackData)
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let comfort = ComfortPreferences(defaults: scope.defaults)
        let client = try MockURLProtocol.makeClient(host: host)
        let transport = FakePlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .software, currentTime: 500)
        let vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort, transport: transport,
            audioActivator: MockNativeAudioActivator { _ in }, bindOnInit: false
        )
        let s1 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-hold-1", candidateId: "cand-1", headline: "4K WEB-DL")
        vm.activeClient = client
        vm.activeSession = s1
        vm.isResolving = false
        vm.hasFirstFrameReadyForDisplay = true

        // 1. Concurrent loadAlternatives() coalesces into 1 HTTP request
        async let callA: Void = vm.loadAlternatives()
        await altGate.waitUntilStarted()
        async let callB: Void = vm.loadAlternatives()
        await altGate.finish()
        _ = await (callA, callB)
        XCTAssertEqual(altFetches.withLock { $0 }, 1)
        XCTAssertEqual(vm.alternativesSessionId, "sess-hold-1")

        // 2. holdOutgoingPicture precedes prepareForItemReplacement and waits for firstFrame + !isAwaitingDisplaySwitch
        let stillView = AetherStillView()
        vm.sessionController.attachStillView(stillView)
        XCTAssertTrue(transport.attachedStillView === stillView)
        vm.isAwaitingDisplaySwitch = true
        await vm.switchSource(to: "cand-remux-2")
        let holdIdx = try XCTUnwrap(transport.events.firstIndex(of: "holdOutgoingPicture"))
        let prepIdx = try XCTUnwrap(transport.events.firstIndex(of: "prepareForItemReplacement"))
        XCTAssertLessThan(holdIdx, prepIdx)
        XCTAssertTrue(vm.sessionController.isHoldingOutgoingPicture && vm.isPictureReadyForReveal)
        vm.hasFirstFrameReadyForDisplay = true
        XCTAssertTrue(vm.sessionController.isHoldingOutgoingPicture)
        vm.isAwaitingDisplaySwitch = false
        XCTAssertFalse(vm.sessionController.isHoldingOutgoingPicture)

        // 3. holdOutgoingPicture == false falls back to curtain; error & watchdog timeout release stuck holds
        transport.holdOutgoingPictureResult = false
        await vm.switchSource(to: "cand-remux-2")
        XCTAssertFalse(vm.isPictureReadyForReveal)
        vm.hasFirstFrameReadyForDisplay = true
        XCTAssertTrue(vm.isPictureReadyForReveal)

        let s2 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-hold-1", candidateId: "cand-2", headline: "4K Remux")
        transport.holdOutgoingPictureResult = true
        transport.onLoadStream = { _, _, _ in throw URLError(.cannotConnectToHost) }
        await vm.sessionController.applyServerSwitchedSession(s2, client: client, fallbackPosition: 250)
        XCTAssertFalse(vm.sessionController.isHoldingOutgoingPicture)

        transport.onLoadStream = nil
        transport.heldPictureFrameWaitSeconds = 0.05
        await vm.sessionController.applyServerSwitchedSession(s2, client: client, fallbackPosition: 250)
        XCTAssertTrue(vm.sessionController.isHoldingOutgoingPicture)
        try await Task.sleep(nanoseconds: 160_000_000)
        XCTAssertTrue(vm.firstFrameFallbackUnlocked)
        XCTAssertFalse(vm.sessionController.isHoldingOutgoingPicture)

        // 4. Warm playNextEpisode fallback to slow resolveId releases held picture so curtain shows
        fallbackResolveMode.withLock { $0 = true }
        let nextEp = TvNextEpisodeSummary(itemId: "ep-2", season: 1, episode: 2, title: "Episode 2")
        vm.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-ep1", itemId: "ep-1", season: 1, episode: 1, nextEpisode: nextEp)
        vm.isResolving = false
        vm.hasFirstFrameReadyForDisplay = true
        vm.qosReporter.prewarmedNextEpisodeItemId = "ep-2"
        vm.qosReporter.prewarmedNextEpisodeSessionId = "prep-ep2"
        let releaseExp = expectation(description: "Fallback resolveId releases outgoing hold")
        transport.onReleaseOutgoingPicture = { releaseExp.fulfill() }
        vm.playNextEpisode(nextEp)
        await fulfillment(of: [releaseExp], timeout: 3.0)
        XCTAssertFalse(vm.sessionController.isHoldingOutgoingPicture)
        vm.sessionController.resolveTask?.cancel()

        // 5. Overlapping holdA (true) superseded by holdB (false) releases orphaned hold cleanly
        let overlapTransport = MockPlayerTransport(state: .playing, playbackPhase: .playing)
        let gateA = TestStepGate(), gateB = TestStepGate(), log = TestLockedBox<[String]>([])
        let holdCalls = TestLockedBox(0)
        overlapTransport.onHoldOutgoingPicture = {
            let n = holdCalls.withLock { $0 += 1; return $0 }
            if n == 1 { await gateA.wait(label: "A", log: log); return true }
            await gateB.wait(label: "B", log: log); return false
        }
        let overlapVM = PlayerViewModel(engine: engineScope.engine, comfort: comfort, transport: overlapTransport, bindOnInit: false)
        let taskA = Task { @MainActor in await overlapVM.sessionController.beginOutgoingPictureHold() }
        await gateA.waitUntilStarted()
        let taskB = Task { @MainActor in await overlapVM.sessionController.beginOutgoingPictureHold() }
        await gateB.waitUntilStarted()
        await gateA.finish(); let tokA = await taskA.value
        await gateB.finish(); let tokB = await taskB.value
        XCTAssertNil(tokA); XCTAssertNil(tokB)
        XCTAssertFalse(overlapVM.sessionController.isHoldingOutgoingPicture)
        XCTAssertEqual(overlapTransport.releaseOutgoingPictureCallCount, 1)
    }

    // MARK: - Automatic Mid-Stream Failover, Stall Watchdog Immunity & Async Track Intent

    @MainActor
    func testAutomaticMidStreamFailoverWatchdogImmunityExhaustionAndAsyncTrackIntent() async throws {
        let host = "failover-player-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.v1.test.failover")
        let engineScope = try SharedTestEngineScope()
        defer {
            MockURLProtocol.unregister(host: host)
            engineScope.stop()
            scope.cleanup()
        }

        let switchGate = TestStepGate()
        let switchLog = TestLockedBox<[String]>([])
        let switchBodies = TestLockedBox<[Data]>([])
        let heartbeats = TestLockedBox<[String]>([])
        let serverMode = TestLockedBox("failover_ok")

        let cand2Session = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-fo-1", candidateId: "cand-2", headline: "4K HDR10 Reserve"
        )
        let cand2Data = try JSONSerialization.data(withJSONObject: [
            "ok": true,
            "playbackSession": try PlayerTestFixtures.sessionJSONObject(cand2Session),
            "failoverInfo": [
                "mode": "failover",
                "reason": "playback_error",
                "failedCandidateId": "cand-1",
                "excludedCandidateIds": ["cand-1"],
                "selectedCandidateId": "cand-2",
                "blacklistedCandidateId": "cand-1",
            ],
        ])

        MockURLProtocol.registerAsync(host: host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path.hasSuffix("/switch") {
                switchBodies.withLock { $0.append(MockURLProtocol.bodyData(for: req)) }
                let mode = serverMode.withLock { $0 }
                if mode == "gate_ok" {
                    await switchGate.wait(label: "switch", log: switchLog)
                }
                if mode == "conflict" {
                    return (
                        try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: nil)),
                        Data(#"{"ok":false,"code":"no_failover_candidate","error":"Ingen reservekilde"}"#.utf8)
                    )
                }
                return (
                    try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)),
                    cand2Data
                )
            }
            if url.path.hasSuffix("/heartbeat") {
                heartbeats.withLock { $0.append(String(data: MockURLProtocol.bodyData(for: req), encoding: .utf8) ?? "") }
            }
            return (
                try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)),
                Data(#"{"ok":true,"sessionId":"sess-fo-1","state":"playing"}"#.utf8)
            )
        }

        let comfort = ComfortPreferences(defaults: scope.defaults)
        let client = try MockURLProtocol.makeClient(host: host)
        let transport = FakePlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .software, currentTime: 420)
        transport.audioTrackDescriptors = [
            PlaybackAudioTrackDescriptor(id: 0, name: "English", codec: "eac3", language: "eng", channels: 6),
            PlaybackAudioTrackDescriptor(id: 1, name: "Japanese", codec: "truehd", language: "jpn", channels: 8),
        ]
        transport.activeAudioTrackIndex = 1
        transport.subtitleTrackDescriptors = [
            SmartTrackDescriptor(id: 10, name: "English", codec: "srt", language: "eng"),
            SmartTrackDescriptor(id: 11, name: "Norsk", codec: "srt", language: "nob"),
        ]
        transport.activeSubtitleTrackIndex = 11

        let vm = PlayerViewModel(
            engine: engineScope.engine, comfort: comfort, transport: transport,
            audioActivator: MockNativeAudioActivator { _ in }, bindOnInit: false
        )
        vm.activeClient = client
        vm.activeSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-fo-1", candidateId: "cand-1")
        vm.isResolving = false
        vm.hasFirstFrameReadyForDisplay = true
        vm.durationSeconds = 3600
        vm.selectAudioTrack(1)
        vm.selectSubtitleManually(11)
        vm.trackController.applyAndPersistSubtitleDelayMs(250)

        // 1. Recoverable .error freezes activeSeekTargetSeconds + TrackIntent and shows failover pill
        serverMode.withLock { $0 = "gate_ok" }
        vm.seekToPosition(905, exact: true)
        transport.onLoadStream = { _, _, _ in
            transport.audioTrackDescriptors = []
            transport.subtitleTrackDescriptors = []
            transport.activeAudioTrackIndex = nil
            transport.activeSubtitleTrackIndex = nil
        }
        vm.sessionController.handleObservedPlaybackPhaseChange(.error("HTTP 503 Service Unavailable"), errorInfo: nil)
        await switchGate.waitUntilStarted()
        let osd = PlayerOSDCoordinator()
        XCTAssertTrue(vm.isSwitchingSource && vm.isAutomaticFailoverInProgress)
        XCTAssertEqual(osd.activeTopStatusToast(viewModel: vm)?.message, "Bytter til reservekilde…")
        await switchGate.finish()
        await vm.sessionController.failoverTask?.value

        XCTAssertNil(vm.fatalError)
        XCTAssertFalse(vm.isSwitchingSource || vm.isAutomaticFailoverInProgress)
        XCTAssertEqual(vm.activeSession?.selectedCandidate.candidateId, "cand-2")
        XCTAssertEqual(try XCTUnwrap(transport.lastLoadedStartPosition), 905, accuracy: 0.01)
        let foJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(switchBodies.withLock { $0.first })) as? [String: Any])
        XCTAssertEqual(foJSON["mode"] as? String, "failover")
        XCTAssertEqual(foJSON["failedCandidateId"] as? String, "cand-1")
        XCTAssertEqual(foJSON["excludeCandidateIds"] as? [String], ["cand-1"])

        // 2. Async track publication restores pendingTrackIntent BEFORE smart rule overrides it
        transport.audioTrackDescriptors = [
            PlaybackAudioTrackDescriptor(id: 3, name: "English", codec: "eac3", language: "eng", channels: 6),
            PlaybackAudioTrackDescriptor(id: 4, name: "Japanese", codec: "flac", language: "jpn", channels: 6),
        ]
        vm.handlePublishedAudioTracks([
            TrackInfo(id: 3, name: "English", codec: "eac3", language: "eng", channels: 6, isDefault: true),
            TrackInfo(id: 4, name: "Japanese", codec: "flac", language: "jpn", channels: 6, isDefault: false),
        ])
        XCTAssertEqual(vm.activeAudioTrackIndex, 4)
        XCTAssertNotNil(vm.trackController.pendingTrackIntent)

        transport.subtitleTrackDescriptors = [
            SmartTrackDescriptor(id: 20, name: "English", codec: "srt", language: "eng"),
            SmartTrackDescriptor(id: 21, name: "Norsk", codec: "srt", language: "nob"),
        ]
        vm.handlePublishedSubtitleTracks([
            TrackInfo(id: 20, name: "English", codec: "srt", language: "eng", channels: 0, isDefault: false),
            TrackInfo(id: 21, name: "Norsk", codec: "srt", language: "nob", channels: 0, isDefault: false),
        ])
        XCTAssertEqual(vm.activeSubtitleTrackIndex, 21)
        XCTAssertEqual(try XCTUnwrap(transport.lastSubtitleDelaySeconds), 0.25, accuracy: 0.0001)
        XCTAssertNil(vm.trackController.pendingTrackIntent)

        // 2b. 0-subtitle stream clears pendingTrackIntent regardless of audio vs empty $subtitleTracks order
        transport.audioTrackDescriptors = []
        transport.subtitleTrackDescriptors = []
        transport.activeAudioTrackIndex = nil
        transport.activeSubtitleTrackIndex = nil
        vm.trackController.audioTracks = []
        vm.trackController.subtitleTracks = []
        vm.trackController.applyResolvedTrackIntent(
            PlaybackTrackIntent(
                audioIntent: .matching(languageCode: "jpn", isCommentary: false, prefersObjectAudio: false, preferredChannels: 6),
                subtitleIntent: .off,
                subtitleDelayMs: 100,
                audioDelayMs: 0
            )
        )
        transport.audioTrackDescriptors = [
            PlaybackAudioTrackDescriptor(id: 4, name: "Japanese", codec: "flac", language: "jpn", channels: 6),
        ]
        vm.handlePublishedAudioTracks([
            TrackInfo(id: 4, name: "Japanese", codec: "flac", language: "jpn", channels: 6, isDefault: true),
        ])
        XCTAssertNotNil(vm.trackController.pendingTrackIntent)
        vm.handlePublishedSubtitleTracks([])
        XCTAssertNil(vm.trackController.pendingTrackIntent)

        transport.audioTrackDescriptors = []
        vm.trackController.audioTracks = []
        vm.trackController.applyResolvedTrackIntent(
            PlaybackTrackIntent(
                audioIntent: .matching(languageCode: "jpn", isCommentary: false, prefersObjectAudio: false, preferredChannels: 6),
                subtitleIntent: .off,
                subtitleDelayMs: 100,
                audioDelayMs: 0
            )
        )
        vm.handlePublishedSubtitleTracks([])
        XCTAssertNotNil(vm.trackController.pendingTrackIntent)
        transport.audioTrackDescriptors = [
            PlaybackAudioTrackDescriptor(id: 4, name: "Japanese", codec: "flac", language: "jpn", channels: 6),
        ]
        vm.handlePublishedAudioTracks([
            TrackInfo(id: 4, name: "Japanese", codec: "flac", language: "jpn", channels: 6, isDefault: true),
        ])
        XCTAssertNil(vm.trackController.pendingTrackIntent)

        // 3. Stall watchdog immunity: paused, scrubbing, in-flight seek, restoring -> NEVER triggers
        vm.playbackPhase = .paused
        transport.state = .paused
        XCTAssertNil(vm.sessionController.evaluateStallWatchdog(atNowSeconds: 100, clockSeconds: 905))
        XCTAssertNil(vm.sessionController.evaluateStallWatchdog(atNowSeconds: 130, clockSeconds: 905))

        transport.state = .playing
        vm.playbackPhase = .stalled(reconnecting: false)
        vm.isScrubbing = true
        XCTAssertNil(vm.sessionController.evaluateStallWatchdog(atNowSeconds: 140, clockSeconds: 905))
        vm.isScrubbing = false
        vm.isRestoringFromBackground = true
        XCTAssertNil(vm.sessionController.evaluateStallWatchdog(atNowSeconds: 160, clockSeconds: 905))
        vm.isRestoringFromBackground = false

        // 4. Playing stall >= 10 s without clock progress triggers attempt #2 -> 409 exhausts cleanly to fatalError
        serverMode.withLock { $0 = "conflict" }
        XCTAssertNil(vm.sessionController.evaluateStallWatchdog(atNowSeconds: 200, clockSeconds: 905))
        XCTAssertEqual(vm.sessionController.evaluateStallWatchdog(atNowSeconds: 210.5, clockSeconds: 905), .stalled)
        await vm.sessionController.failoverTask?.value
        XCTAssertNotNil(vm.fatalError)
        XCTAssertNotNil(vm.activeSession)
        XCTAssertFalse(vm.isSwitchingSource || vm.isAutomaticFailoverInProgress)
        XCTAssertTrue(heartbeats.withLock { $0.contains { $0.contains("\"stopped\"") } })

        // 5. Non-recoverable certificate error goes straight to fatalError without /switch
        let switchCountBeforeFatal = switchBodies.withLock { $0.count }
        vm.sessionController.resetFailoverState()
        vm.fatalError = nil
        vm.sessionController.handleObservedPlaybackPhaseChange(.error("TLS certificate untrusted"), errorInfo: nil)
        XCTAssertNotNil(vm.fatalError)
        XCTAssertEqual(switchBodies.withLock { $0.count }, switchCountBeforeFatal)
    }

    // MARK: - Late Promote After Switch, Unauthorized Apply & Stale Subtitle Guards (L-F2, L-F8, L-F9)

    @MainActor
    func testLatePromoteAfterSwitchUnauthorizedAndStaleSubtitleSessionGuards() async throws {
        let host = "chaos-switch-\(UUID().uuidString.lowercased()).local"
        let scope = try IsolatedDefaultsScope(prefix: "luna.v1.test.swchaos")
        let engineScope = try SharedTestEngineScope()
        defer { MockURLProtocol.unregister(host: host); ArtworkPipeline.shared.exitPlaybackMemoryMode(); engineScope.stop(); scope.cleanup() }

        let promoteGate = TestStepGate(), subGate = TestStepGate(), gateLog = TestLockedBox<[String]>([]), stoppedSids = TestLockedBox<Set<String>>([])
        let prepSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-prep-1", candidateId: "cand-1")
        let latePromo = PlayerTestFixtures.makeMovieSession(sessionId: "sess-late-promo-9", streamToken: "tok_late_promo_secret_9", candidateId: "cand-9")
        let switched = PlayerTestFixtures.makeMovieSession(sessionId: "sess-switch-2", candidateId: "cand-2")
        let promoData = try JSONSerialization.data(withJSONObject: ["ok": true, "status": "ready", "resolveId": "res-p9", "playbackSession": try PlayerTestFixtures.sessionJSONObject(latePromo)])
        let switchData = try JSONSerialization.data(withJSONObject: ["ok": true, "playbackSession": try PlayerTestFixtures.sessionJSONObject(switched)])

        MockURLProtocol.registerAsync(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/resolve" { await promoteGate.wait(label: "promote", log: gateLog); return (resp, promoData) }
            if url.path.hasSuffix("/switch") { return (resp, switchData) }
            if url.path.hasSuffix("/subtitles/search-and-attach") {
                await subGate.wait(label: "sub", log: gateLog)
                return (resp, Data(#"{"ok":true,"sessionId":"sess-switch-2","attached":true,"status":"attached","externalSubtitles":[{"id":"e1","url":"/sub.srt","language":"nob","name":"Norsk"}]}"#.utf8))
            }
            if url.path.hasSuffix("/subtitles/auto-align") {
                await subGate.wait(label: "align", log: gateLog)
                return (resp, Data(#"{"ok":true,"sessionId":"sess-switch-2","applied":true,"offsetMs":-300,"subtitleDelayMs":-300}"#.utf8))
            }
            if url.path.hasSuffix("/heartbeat"), let obj = try? JSONSerialization.jsonObject(with: MockURLProtocol.bodyData(for: req)) as? [String: Any],
               obj["state"] as? String == "stopped", let sid = obj["sessionId"] as? String { stoppedSids.withLock { _ = $0.insert(sid) } }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let comfort = ComfortPreferences(defaults: scope.defaults), client = try MockURLProtocol.makeClient(host: host)
        let transport = FakePlayerTransport(state: .playing, playbackPhase: .playing, videoRoute: .software, currentTime: 100)
        let vm = PlayerViewModel(engine: engineScope.engine, comfort: comfort, transport: transport, audioActivator: MockNativeAudioActivator { _ in }, bindOnInit: false)
        vm.activeClient = client

        // 1. L-F2: late promoteTask after /switch ignores promoted session & stops bypassed sessionId
        let prepReq = PlaybackLaunchRequest(itemId: prepSession.item.itemId, title: prepSession.item.title, prepareToken: "sess-prep-1", preparedSession: prepSession)
        let warmTask = Task { @MainActor in await vm.sessionController.runResolveAndLoad(request: prepReq, client: client) }
        await promoteGate.waitUntilStarted()
        for _ in 0..<200 where vm.activeSession?.sessionId != "sess-prep-1" { await Task.yield(); try? await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertEqual(vm.activeSession?.sessionId, "sess-prep-1"); await vm.switchSource(to: "cand-2")
        await promoteGate.finish(); await warmTask.value
        XCTAssertEqual(vm.activeSession?.sessionId, "sess-switch-2")
        for _ in 0..<50 where !stoppedSids.withLock({ $0.contains("sess-late-promo-9") }) { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertTrue(stoppedSids.withLock { $0.contains("sess-late-promo-9") })

        // 2. L-F9: applyServerSwitchedSession unauthorized triggers onUnauthorized without banner
        var unauthCount = 0; vm.onUnauthorized = { unauthCount += 1 }
        transport.onLoadStream = { _, _, _ in throw LunaCoreError.unauthorized }
        await vm.sessionController.applyServerSwitchedSession(PlayerTestFixtures.makeMovieSession(sessionId: "sess-unauth-3", candidateId: "cand-3"), client: client, fallbackPosition: 50)
        XCTAssertEqual(unauthCount, 1); XCTAssertNil(vm.qosReporter.transientBannerMessage); XCTAssertFalse(vm.isSwitchingSource)

        // 3. L-F8: stale session after subtitle search & auto-align await aborts cleanly
        transport.onLoadStream = nil; vm.activeSession = switched; vm.isResolving = false; vm.isSwitchingSource = false
        let reloadsBefore = transport.reloadCallCount
        async let searchOK = vm.trackController.performSearchAndAttachSubtitles()
        await subGate.waitUntilStarted()
        vm.activeSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-other-3", candidateId: "cand-1")
        await subGate.finish()
        let didSearch = await searchOK
        XCTAssertFalse(didSearch); XCTAssertEqual(transport.reloadCallCount, reloadsBefore); XCTAssertEqual(vm.activeSession?.sessionId, "sess-other-3")

        vm.activeSession = switched; await subGate.reset()
        async let alignOK = vm.trackController.performAutoAlignActiveSubtitle()
        await subGate.waitUntilStarted()
        vm.activeSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-other-4", candidateId: "cand-1")
        await subGate.finish()
        let didAlign = await alignOK
        XCTAssertFalse(didAlign); XCTAssertNotEqual(vm.subtitleDelayMs, -300); XCTAssertEqual(transport.reloadCallCount, reloadsBefore)
        vm.teardownAndStop()
    }
}
