import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import XCTest
@testable import LunaCore


final class SourcePickerAndPreResolveTests: XCTestCase {
    // MARK: - PlaybackStopReceiptStore, Pre-Resolve Policy & SourcePickerViewModel

    @MainActor
    func testPlaybackStopReceiptStorePreResolvePolicyAndSourcePickerViewModel() async throws {
        // PlaybackStopReceiptStore wakeup, timeout, excluding, recordedAfter & cancellation
        let store = PlaybackStopReceiptStore()
        let baseDate = Date()
        let oldReceipt = PlaybackStopReceipt(itemId: "movie:tmdb:10", mediaType: "movie", positionSeconds: 100, durationSeconds: 1000, completed: false, recordedAt: baseDate)
        store.record(oldReceipt)

        let excluded = await store.awaitReceipt(for: "movie:tmdb:10", timeout: .milliseconds(25), excluding: oldReceipt)
        XCTAssertNil(excluded)
        let futureCutoff = await store.awaitReceipt(for: "movie:tmdb:10", timeout: .milliseconds(25), recordedAfter: baseDate.addingTimeInterval(60))
        XCTAssertNil(futureCutoff)

        let cancelledWaiter = Task { @MainActor in
            await store.awaitReceipt(for: "movie:tmdb:20", timeout: .seconds(5))
        }
        try? await Task.sleep(for: .milliseconds(10))
        cancelledWaiter.cancel()
        let cancelledVal = await cancelledWaiter.value
        XCTAssertNil(cancelledVal)

        let targetWaiter = Task { @MainActor in
            await store.awaitReceipt(for: "series:tmdb:95396", timeout: .seconds(2))
        }
        try? await Task.sleep(for: .milliseconds(15))
        store.record(PlaybackStopReceipt(itemId: "movie:tmdb:999", mediaType: "movie", positionSeconds: 50, durationSeconds: 200, completed: false))
        let matching = PlaybackStopReceipt(itemId: "series:tmdb:95396", mediaType: "episode", seasonNumber: 2, episodeNumber: 4, positionSeconds: 1800, durationSeconds: 3000, completed: true)
        store.record(matching)
        let received = await targetWaiter.value
        XCTAssertEqual(received, matching)

        // DetailReloadPolicy & DetailPreResolveController
        XCTAssertEqual(DetailReloadPolicy.actionForTaskAppearance(hasLoadedDetail: false, loadedScopeKey: nil, currentScopeKey: "a", lastSeenRefreshNonce: 1, currentRefreshNonce: 1), .loadInitial)
        XCTAssertEqual(DetailReloadPolicy.actionForTaskAppearance(hasLoadedDetail: true, loadedScopeKey: "a", currentScopeKey: "a", lastSeenRefreshNonce: 1, currentRefreshNonce: 2), .reloadPreservingSeason)
        XCTAssertEqual(DetailReloadPolicy.actionForTaskAppearance(hasLoadedDetail: true, loadedScopeKey: "a", currentScopeKey: "a", lastSeenRefreshNonce: 2, currentRefreshNonce: 2), .skip)

        let preController = DetailPreResolveController()
        let handoff = preController.consumeHandoffForPlayback(itemId: "movie:tmdb:1", startPosition: nil, client: nil)
        XCTAssertNil(handoff.prepareToken)
        preController.discardPreparedSession(client: nil)
        XCTAssertFalse(preController.isPreResolvedReady)

        // SourcePickerViewModel fast path and NSURLErrorCancelled handling
        let pickerClient = MockSourcePickerClient()
        let ctx = SourcePickerContext(itemId: "movie:tmdb:550", title: "Fight Club", startPositionSeconds: 0)
        let fastVM = SourcePickerViewModel()
        await fastVM.loadCandidates(context: ctx, client: pickerClient, onUnauthorized: {})
        XCTAssertEqual(fastVM.candidates.count, 1)
        var handedToken: String?
        fastVM.selectCandidate(fastVM.candidates[0], isCurrent: true) { _, tok in
            handedToken = tok
        }
        XCTAssertEqual(handedToken, SourcePickerTokenPolicy.adoptInflightDefaultSentinel)

        pickerClient.lock.withLock { $0.cancelItemCandidates = true }
        let cancelVM = SourcePickerViewModel()
        var unauthCalls = 0
        await cancelVM.loadCandidates(context: ctx, client: pickerClient, onUnauthorized: { unauthCalls += 1 })
        XCTAssertNil(cancelVM.errorMessage)
        XCTAssertEqual(unauthCalls, 0)
    }


    @MainActor
    func testDetailPreResolveCleanupMismatchTokenUnregistrationAndNilClientModalDisappear() async throws {
        let host = "preresolve-chaos-\(UUID().uuidString.lowercased()).local"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }

        let nextPrepareConfig = CoreLockedBox((prep: "prep-1", sid: "sess-1", tok: "stream-tok-chaos-1234", cand: "cand-pre"))
        let stoppedHeartbeats = CoreLockedBox<Set<String>>([])

        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/prepare" {
                let cfg = nextPrepareConfig.get()
                let json = """
                {"ok":true,"prepareToken":"\(cfg.prep)","playbackSession":{"sessionId":"\(cfg.sid)","streamToken":"\(cfg.tok)","roomName":"Kjellerstua","hardwareProfile":"dv-fel-714","item":{"itemId":"movie:tmdb:550","mediaType":"movie","ids":{"tmdb":550},"title":"Fight Club"},"selectedCandidate":{"candidateId":"\(cfg.cand)","displayHeadline":"4K HDR10+","releaseTitle":"Fight.Club.2160p","source":"nvme","tier":"nvme"},"stream":{"url":"/api/tv/v2/stream/\(cfg.sid)/\(cfg.tok)/movie.mkv","supportsByteRanges":true,"canClientPrewarmBytes":true},"aetherConfig":{"preferDualLayerDolbyVision":true,"dolbyVisionHandling":"fel","matchContentEnabled":true,"audioBridgeMode":"objectAudio"}}}
                """
                return (resp, Data(json.utf8))
            }
            if url.path == "/api/tv/v2/playback/heartbeat" {
                let body = LunaCoreMockURLProtocol.bodyString(for: req)
                if body.contains("\"state\":\"stopped\""),
                   let obj = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
                   let sid = obj["sessionId"] as? String {
                    stoppedHeartbeats.withLock { _ = $0.insert(sid) }
                }
                return (resp, Data(#"{"ok":true,"state":"stopped"}"#.utf8))
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let client = LunaCoreMockURLProtocol.makeClient(host: host, scheme: "http", port: 8090)
        let prewarmer = SpyDetailPrewarmer()
        prewarmer.lock.withLock { $0.holdPrewarmForCancellation = true }
        let preController = DetailPreResolveController(prewarmer: prewarmer)

        func waitUntilPrepared(expectedStarts: Int, controller: DetailPreResolveController, spy: SpyDetailPrewarmer) async throws {
            for _ in 0..<100 {
                if spy.lock.withLock({ $0.prewarmStartCount }) >= expectedStarts && controller.isPreResolvedReady {
                    return
                }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            XCTFail("Timed out waiting for DetailPreResolveController prepare #\(expectedStarts)")
        }

        // 1. Matching consumeHandoffForPlayback cancels prewarmTask, retains secret until explicit unregister
        preController.schedule(targetItemId: "movie:tmdb:550", title: "Fight Club", seriesTitle: nil, startPos: 0, immediate: true, client: client)
        try await waitUntilPrepared(expectedStarts: 1, controller: preController, spy: prewarmer)
        XCTAssertEqual(prewarmer.lock.withLock { $0.registeredSecrets }, ["stream-tok-chaos-1234"])

        let matched = preController.consumeHandoffForPlayback(itemId: "movie:tmdb:550", startPosition: 0, client: client)
        XCTAssertEqual(matched.prepareToken, "prep-1")
        XCTAssertTrue(matched.preparedStreamSecretRegistered)
        for _ in 0..<50 where prewarmer.lock.withLock({ $0.prewarmCancelledCount }) < 1 {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertEqual(prewarmer.lock.withLock { $0.prewarmCancelledCount }, 1)
        XCTAssertTrue(prewarmer.lock.withLock { $0.unregisteredSecrets }.isEmpty)
        XCTAssertEqual(prewarmer.lock.withLock { $0.discardCallCount }, 0)
        preController.unregisterHandedOverSecret(matched.preparedSession?.streamToken)
        XCTAssertEqual(prewarmer.lock.withLock { $0.unregisteredSecrets }, ["stream-tok-chaos-1234"])

        // 2. handleDisappear cancels prewarmTask, discards prewarmed bytes, unregisters secret & sends stopped heartbeat
        nextPrepareConfig.set(("prep-2", "sess-2", "stream-tok-chaos-5678", "cand-pre"))
        preController.schedule(targetItemId: "movie:tmdb:550", title: "Fight Club", seriesTitle: nil, startPos: 0, immediate: true, client: client)
        try await waitUntilPrepared(expectedStarts: 2, controller: preController, spy: prewarmer)
        preController.handleDisappear(isLaunchingPlayback: false, isShowingSourcePicker: false, client: client)
        XCTAssertFalse(preController.isPreResolvedReady)
        for _ in 0..<50 where prewarmer.lock.withLock({ $0.prewarmCancelledCount }) < 2 || !stoppedHeartbeats.withLock({ $0.contains("sess-2") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertEqual(prewarmer.lock.withLock { $0.prewarmCancelledCount }, 2)
        XCTAssertEqual(prewarmer.lock.withLock { $0.discardCallCount }, 1)
        XCTAssertTrue(prewarmer.lock.withLock { $0.unregisteredSecrets }.contains("stream-tok-chaos-5678"))
        XCTAssertTrue(stoppedHeartbeats.withLock { $0.contains("sess-2") })

        // 3. Mismatched consumeHandoffForPlayback cancels prewarmTask, discards prewarmed bytes, unregisters secret & stops session
        nextPrepareConfig.set(("prep-3", "sess-3", "stream-tok-chaos-9012", "cand-pre"))
        preController.schedule(targetItemId: "movie:tmdb:550", title: "Fight Club", seriesTitle: nil, startPos: 0, immediate: true, client: client)
        try await waitUntilPrepared(expectedStarts: 3, controller: preController, spy: prewarmer)
        let mismatched = preController.consumeHandoffForPlayback(itemId: "movie:tmdb:999", startPosition: 0, client: client)
        XCTAssertNil(mismatched.prepareToken)
        for _ in 0..<50 where prewarmer.lock.withLock({ $0.prewarmCancelledCount }) < 3 || !stoppedHeartbeats.withLock({ $0.contains("sess-3") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertEqual(prewarmer.lock.withLock { $0.prewarmCancelledCount }, 3)
        XCTAssertEqual(prewarmer.lock.withLock { $0.discardCallCount }, 2)
        XCTAssertTrue(prewarmer.lock.withLock { $0.unregisteredSecrets }.contains("stream-tok-chaos-9012"))
        XCTAssertTrue(stoppedHeartbeats.withLock { $0.contains("sess-3") })

        // 3b. Detail prewarm budget caps resumed playback at 4 MiB and uses PlaybackPrewarmBudgetPolicy.isFastLocalTier
        let a19 = DeviceMemoryProfile(physicalMemoryBytes: 8 * 1_073_741_824, activeProcessorCount: 6)
        let twoGiB: UInt64 = 2_048 * 1_048_576
        XCTAssertEqual(DetailPreResolveController.detailPrewarmByteBudget(source: "nvme", tier: "nvme", startPositionSeconds: 0, memoryProfile: a19, availableMemoryBytes: twoGiB), 48 * 1024 * 1024)
        XCTAssertEqual(DetailPreResolveController.detailPrewarmByteBudget(source: "nvme", tier: "nvme", startPositionSeconds: 42.0, memoryProfile: a19, availableMemoryBytes: twoGiB), 4 * 1024 * 1024)
        XCTAssertEqual(DetailPreResolveController.detailPrewarmByteBudget(source: "vfs", tier: "   ", startPositionSeconds: 0, memoryProfile: a19, availableMemoryBytes: twoGiB), 24 * 1024 * 1024)
        XCTAssertEqual(DetailPreResolveController.detailPrewarmByteBudget(source: "nvme", tier: "nvme", startPositionSeconds: 42.0, memoryProfile: a19, availableMemoryBytes: 256 * 1_048_576), 0)

        // 4. adoptInflightDefaultSentinel candidate mismatch unregisters streamToken & stops mismatched session
        let context = LinuxDetailSessionContext()
        context.client = client
        context.spyPrewarmer.lock.withLock { $0.holdPrewarmForCancellation = false }
        let vm = MediaDetailViewModel(mediaType: "movie", itemId: "movie:tmdb:550", initialTitle: "Fight Club")
        vm.bind(sessionContext: context)
        nextPrepareConfig.set(("prep-4", "sess-4", "stream-tok-mismatch-4444", "cand-pre"))
        vm.preResolve.schedule(targetItemId: "movie:tmdb:550", title: "Fight Club", seriesTitle: nil, startPos: 0, immediate: true, client: client)
        try await waitUntilPrepared(expectedStarts: 1, controller: vm.preResolve, spy: context.spyPrewarmer)

        let pickedAlt = TvCandidateInfo(
            candidateId: "cand-alt", displayHeadline: "1080p", releaseTitle: "Fight.Club.1080p",
            source: "nvme", tier: "nvme", resolution: "1080p", videoRangeType: "SDR",
            dvProfile: nil, dvEnhancementLayer: nil, audioCodec: "AAC", sizeBytes: 1_000_000,
            tvScore: 900, isActive: false, explanationChips: nil, releaseGroup: nil, isNorwegian: false
        )
        let launchCtx = SourcePickerContext(itemId: "movie:tmdb:550", title: "Fight Club", startPositionSeconds: 0)
        vm.launchSelectedSource(pickedAlt, reusedToken: SourcePickerTokenPolicy.adoptInflightDefaultSentinel, context: launchCtx)
        XCTAssertEqual(context.activePlaybackTarget?.candidateId, "cand-alt")
        XCTAssertNil(context.activePlaybackTarget?.prepareToken)
        XCTAssertNil(context.activePlaybackTarget?.preparedSession)
        XCTAssertFalse(context.activePlaybackTarget?.preparedStreamSecretRegistered ?? true)
        XCTAssertTrue(context.spyPrewarmer.lock.withLock { $0.unregisteredSecrets }.contains("stream-tok-mismatch-4444"))
        for _ in 0..<50 where !stoppedHeartbeats.withLock({ $0.contains("sess-4") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertTrue(stoppedHeartbeats.withLock { $0.contains("sess-4") })

        // 5. MediaDetailViewModel.handleDisappear when isShowingModal && currentClient == nil cleans up prewarm
        context.activePlaybackTarget = nil
        nextPrepareConfig.set(("prep-5", "sess-modal-1", "stream-tok-modal-5555", "cand-pre"))
        vm.preResolve.schedule(targetItemId: "movie:tmdb:550", title: "Fight Club", seriesTitle: nil, startPos: 0, immediate: true, client: client)
        try await waitUntilPrepared(expectedStarts: 2, controller: vm.preResolve, spy: context.spyPrewarmer)
        vm.sourcePickerContext = launchCtx
        XCTAssertTrue(vm.isShowingModal)

        vm.handleDisappear(sessionContext: context)
        XCTAssertTrue(vm.preResolve.isPreResolvedReady)
        XCTAssertEqual(context.disappearCalls.last?.0, false)
        XCTAssertEqual(context.disappearCalls.last?.1, true)

        context.client = nil
        vm.handleDisappear(sessionContext: context)
        XCTAssertEqual(context.disappearCalls.last?.0, false)
        XCTAssertEqual(context.disappearCalls.last?.1, false)
        XCTAssertFalse(vm.preResolve.isPreResolvedReady)
        XCTAssertTrue(context.spyPrewarmer.lock.withLock { $0.unregisteredSecrets }.contains("stream-tok-modal-5555"))
    }

    @MainActor
    func testInflightPrepareHandoffNeverSendsStoppedHeartbeatForHandedOverSession() async throws {
        let host = "detail-handoff-race.test"
        let gate = WireGate()
        let stoppedSessions = CoreLockedBox<[String]>([])
        LunaCoreMockURLProtocol.register(host: host, background: true) { request in
            let url = request.url!
            let path = url.path
            let makeResp: (Int) -> HTTPURLResponse = { code in
                HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            }
            if path == "/api/tv/v2/playback/prepare" {
                gate.suspendHandlerOnWire()
                let sess = CoreTestFixtures.makeSession(
                    sessionId: "tvs_handed_over_race_1",
                    streamToken: "sig1234567890",
                    hardwareProfile: "hdr10-512",
                    dolbyVisionHandling: "hdr10",
                    itemId: "movie:tmdb:899112",
                    mediaType: "movie",
                    tmdbId: 899112,
                    title: "Violent Night",
                    seriesTitle: nil,
                    season: nil,
                    episode: nil,
                    candidateId: "nzb:flux",
                    source: "infinidysk",
                    tier: "vfs",
                    streamURL: "/api/tv/v2/stream/tvs_handed_over_race_1/sig1234567890/violent.mkv"
                )
                let data = try JSONEncoder().encode(TvPrepareResponse(ok: true, prepareToken: "tvs_handed_over_race_1", playbackSession: sess))
                return (makeResp(200), data)
            }
            if path == "/api/tv/v2/playback/heartbeat" {
                let body = LunaCoreMockURLProtocol.bodyData(for: request)
                if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   let sid = obj["sessionId"] as? String,
                   let st = obj["state"] as? String, st == "stopped" {
                    stoppedSessions.withLock { $0.append(sid) }
                }
                let ok = #"{"ok":true,"sessionId":"tvs_handed_over_race_1","state":"stopped"}"#
                return (makeResp(200), Data(ok.utf8))
            }
            return (makeResp(404), Data())
        }
        defer { LunaCoreMockURLProtocol.unregister(host: host) }

        let client = LunaCoreMockURLProtocol.makeClient(host: host)
        let controller = DetailPreResolveController()
        controller.schedule(
            targetItemId: "movie:tmdb:899112",
            title: "Violent Night",
            seriesTitle: nil,
            startPos: 0,
            immediate: true,
            client: client
        )
        await gate.waitUntilRequestOnWire()

        let handoff = controller.consumeHandoffForPlayback(
            itemId: "movie:tmdb:899112",
            startPosition: 0,
            client: client
        )
        let inflightTask = try XCTUnwrap(handoff.inflightPrepareTask)
        gate.release()

        let prep = await inflightTask.value
        XCTAssertEqual(prep?.playbackSession?.sessionId, "tvs_handed_over_race_1")
        try? await Task.sleep(nanoseconds: 80_000_000)

        XCTAssertTrue(
            stoppedSessions.withLock { $0 }.isEmpty,
            "Handed-over inflight prepare must NEVER trigger state=stopped heartbeat (causes HTTP 401 on GET /stream)"
        )
    }


    @MainActor
    func testSourcePickerMakeLaunchRequestNeverLeaksInflightSentinel() {
        // 1. SourcePickerTokenPolicy.makeLaunchRequest without preResolve never leaks sentinel
        let cand = TvCandidateInfo(
            candidateId: "cand-home", displayHeadline: "4K", releaseTitle: "Movie.2024",
            source: "nvme", tier: "nvme", resolution: "2160p", videoRangeType: "HDR10",
            dvProfile: nil, dvEnhancementLayer: nil, audioCodec: "EAC3", sizeBytes: 1_000_000,
            tvScore: 1000, isActive: true, explanationChips: nil, releaseGroup: nil, isNorwegian: false
        )
        let ctx = SourcePickerContext(itemId: "movie:tmdb:550", title: "Fight Club", startPositionSeconds: 42)
        let sentinelReq = SourcePickerTokenPolicy.makeLaunchRequest(
            picked: cand, reusedPrepareToken: SourcePickerTokenPolicy.adoptInflightDefaultSentinel, context: ctx
        )
        XCTAssertNil(sentinelReq.prepareToken)
        XCTAssertEqual(sentinelReq.candidateId, "cand-home")
        XCTAssertNil(sentinelReq.preparedSession)

        let reusedReq = SourcePickerTokenPolicy.makeLaunchRequest(
            picked: cand, reusedPrepareToken: "prep-home", context: ctx
        )
        XCTAssertEqual(reusedReq.prepareToken, "prep-home")
        XCTAssertNil(reusedReq.candidateId)
        XCTAssertNil(reusedReq.preparedSession)

        let uncachedReq = SourcePickerTokenPolicy.makeLaunchRequest(picked: cand, reusedPrepareToken: nil, context: ctx)
        XCTAssertNil(uncachedReq.prepareToken)
        XCTAssertEqual(uncachedReq.candidateId, "cand-home")

    }
}
