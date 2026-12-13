import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import XCTest
@testable import LunaCore

final class DetailAndSourcePickerViewModelsTests: XCTestCase {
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

    // MARK: - MediaDetailViewModel Stop-Receipt Wakeup, Replay, Generation Guard & Season 0

    @MainActor
    func testMediaDetailViewModelStopReceiptReplayOptimisticPreservationAndSeasonZero() async throws {
        let host = "detail-vm-\(UUID().uuidString.lowercased()).local"
        defer {
            LunaCoreMockURLProtocol.unregister(host: host)
            ItemDetailMemoryCache.shared.clear()
        }
        ItemDetailMemoryCache.shared.clear()

        // 1. Extreme & non-finite heroPrimaryPlayTitle overflow guard
        let overflowVM = MediaDetailViewModel(mediaType: "movie", itemId: "movie:tmdb:1", initialTitle: "Test")
        let extremeMovie = TvItemDetail(itemId: "movie:tmdb:1", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "Test", inWatchlist: false, watched: false, progress: TvWatchProgress(positionSeconds: 40, durationSeconds: 1e30, percent: 50))
        let infMovie = TvItemDetail(itemId: "movie:tmdb:2", mediaType: "movie", ids: TvMediaIds(tmdb: 2), title: "Test", inWatchlist: false, watched: false, progress: TvWatchProgress(positionSeconds: 40, durationSeconds: .infinity, percent: 50))
        let normalMovie = TvItemDetail(itemId: "movie:tmdb:3", mediaType: "movie", ids: TvMediaIds(tmdb: 3), title: "Test", inWatchlist: false, watched: false, progress: TvWatchProgress(positionSeconds: 600, durationSeconds: 5400, percent: 11))
        XCTAssertEqual(overflowVM.heroPrimaryPlayTitle(extremeMovie), "Fortsett")
        XCTAssertEqual(overflowVM.heroPrimaryPlayTitle(infMovie), "Fortsett")
        XCTAssertEqual(overflowVM.heroPrimaryPlayTitle(normalMovie), "Fortsett")

        // 2. Optimistic stop receipt preserves castMembers, ratings, creators & tagline while advancing nextUp
        let richDetail = TvItemDetail(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396), title: "Severance",
            tagline: "We're all different people.", imdbRating: 8.7, imdbVotes: 340000,
            castMembers: [TvCastMember(name: "Adam Scott", character: "Mark Scout")],
            creators: ["Dan Erickson"],
            inWatchlist: true, watched: false, selectedSeason: 1, nextUp: TvNextUpPointer(season: 1, episode: 1),
            seasons: [TvSeasonSummary(seasonNumber: 1, name: "Sesong 1", episodeCount: 2, posterUrl: nil, airDate: nil)],
            episodes: [
                TvEpisodeCard(itemId: "episode:tmdb:95396:s1:e1", seasonNumber: 1, episodeNumber: 1, title: "E1", watched: false),
                TvEpisodeCard(itemId: "episode:tmdb:95396:s1:e2", seasonNumber: 1, episodeNumber: 2, title: "E2", watched: false),
            ]
        )
        let optVM = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:95396", initialTitle: "Severance")
        optVM.detail = richDetail
        optVM.episodes = richDetail.episodes ?? []
        optVM.applyOptimisticStopReceipt(PlaybackStopReceipt(itemId: "episode:tmdb:95396:s1:e1", mediaType: "episode", seasonNumber: 1, episodeNumber: 1, positionSeconds: 900, durationSeconds: 1800, completed: false))
        XCTAssertEqual(optVM.episodes[0].progress?.positionSeconds, 900)
        XCTAssertEqual(optVM.detail?.castMembers?.count, 1)
        XCTAssertEqual(optVM.detail?.creators, ["Dan Erickson"])
        XCTAssertEqual(optVM.detail?.imdbVotes, 340000)
        XCTAssertEqual(optVM.detail?.tagline, "We're all different people.")

        optVM.applyOptimisticStopReceipt(PlaybackStopReceipt(itemId: "episode:tmdb:95396:s1:e1", mediaType: "episode", seasonNumber: 1, episodeNumber: 1, positionSeconds: 1800, durationSeconds: 1800, completed: true))
        XCTAssertTrue(optVM.episodes[0].watched)
        XCTAssertEqual(optVM.detail?.nextUp, TvNextUpPointer(season: 1, episode: 2))

        // 3. Zero-delay async receipt wakeup, rapid same-item replay & cancelled generation task guard
        let fetches = CoreLockedBox(0)
        let secondReceiptCommitted = CoreLockedBox(false)
        let beforeJSON = #"{"ok":true,"item":{"itemId":"series:tmdb:95396","mediaType":"series","ids":{"tmdb":95396},"title":"Severance","inWatchlist":false,"watched":false,"selectedSeason":1,"nextUp":{"season":1,"episode":1},"seasons":[{"seasonNumber":1,"name":"Sesong 1","episodeCount":2}],"episodes":[{"itemId":"episode:tmdb:95396:s1:e1","seasonNumber":1,"episodeNumber":1,"title":"E1","watched":false},{"itemId":"episode:tmdb:95396:s1:e2","seasonNumber":1,"episodeNumber":2,"title":"E2","watched":false}]}}"#
        let afterJSON = #"{"ok":true,"item":{"itemId":"series:tmdb:95396","mediaType":"series","ids":{"tmdb":95396},"title":"Severance","inWatchlist":false,"watched":false,"selectedSeason":1,"nextUp":{"season":1,"episode":2},"seasons":[{"seasonNumber":1,"name":"Sesong 1","episodeCount":2}],"episodes":[{"itemId":"episode:tmdb:95396:s1:e1","seasonNumber":1,"episodeNumber":1,"title":"E1","watched":true},{"itemId":"episode:tmdb:95396:s1:e2","seasonNumber":1,"episodeNumber":2,"title":"E2","watched":false}]}}"#
        let s0JSON = #"{"ok":true,"item":{"itemId":"series:tmdb:100","mediaType":"series","ids":{"tmdb":100},"title":"Specials Show","inWatchlist":false,"watched":false,"selectedSeason":0,"seasons":[{"seasonNumber":0,"name":"Specials","episodeCount":1}],"episodes":[{"itemId":"episode:tmdb:100:s0:e1","seasonNumber":0,"episodeNumber":1,"title":"Pilot Special","watched":false}]}}"#

        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/items/series/series:tmdb:100" {
                return (resp, Data(s0JSON.utf8))
            }
            if url.path.contains("/items/series/") {
                let n = fetches.withLock { c -> Int in c += 1; return c }
                let useAfter = (n >= 3 && secondReceiptCommitted.get())
                return (resp, Data((useAfter ? afterJSON : beforeJSON).utf8))
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let context = LinuxDetailSessionContext()
        context.client = LunaCoreMockURLProtocol.makeClient(host: host, scheme: "http", port: 8090)
        let vm = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:95396", initialTitle: "Severance")
        vm.stopReceiptTimeout = .milliseconds(300)
        await vm.handleTaskAppearance(scopeKey: vm.currentScopeKey, sessionContext: context)
        XCTAssertEqual(fetches.get(), 1)

        let req1 = PlaybackLaunchRequest(itemId: "episode:tmdb:95396:s1:e1", title: "E1", seriesTitle: "Severance", season: 1, episode: 1)
        context.activePlaybackTarget = req1
        vm.handlePlaybackTargetChange(oldTarget: nil, newTarget: req1)
        context.receiptStore.record(PlaybackStopReceipt(itemId: "episode:tmdb:95396:s1:e1", mediaType: "episode", seasonNumber: 1, episodeNumber: 1, positionSeconds: 120, durationSeconds: 2800, completed: false))
        context.activePlaybackTarget = nil
        vm.handlePlaybackTargetChange(oldTarget: req1, newTarget: nil)
        context.notifyContentMutated()
        vm.handleHomeRefreshNonceChange(context.homeRefreshNonce)
        await vm.postPlaybackReloadFallbackTask?.value
        XCTAssertEqual(fetches.get(), 2, "homeRefreshNonce during postPlaybackReloadFallbackTask must not double-fetch")

        // Rapid replay ignores stale pre-launch receipt and waits for fresh receipt #2
        context.activePlaybackTarget = req1
        vm.handlePlaybackTargetChange(oldTarget: nil, newTarget: req1)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 35_000_000)
            secondReceiptCommitted.set(true)
            context.receiptStore.record(PlaybackStopReceipt(itemId: "episode:tmdb:95396:s1:e1", mediaType: "episode", seasonNumber: 1, episodeNumber: 1, positionSeconds: 2800, durationSeconds: 2800, completed: true))
        }
        context.activePlaybackTarget = nil
        vm.handlePlaybackTargetChange(oldTarget: req1, newTarget: nil)
        await vm.postPlaybackReloadFallbackTask?.value
        XCTAssertEqual(vm.detail?.nextUp, TvNextUpPointer(season: 1, episode: 2))

        // Season 0 specials detail & reload preservation
        let s0VM = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:100", initialTitle: "Specials Show")
        s0VM.bind(sessionContext: context)
        await s0VM.handleTaskAppearance(scopeKey: s0VM.currentScopeKey, sessionContext: context)
        XCTAssertEqual(s0VM.selectedSeasonNumber, 0)
        let loadedS0 = try XCTUnwrap(s0VM.detail)
        XCTAssertEqual(s0VM.primaryPlayLabel(loadedS0), "Spill S0:E1")
        await s0VM.markLocalMutationAndReload()
        XCTAssertEqual(s0VM.selectedSeasonNumber, 0)

        try? await Task.sleep(nanoseconds: 50_000_000)
        vm.handleDisappear(sessionContext: context)
        s0VM.handleDisappear(sessionContext: context)
        XCTAssertEqual(context.disappearCalls.count, 2)
    }

    // MARK: - DetailPreResolveController Cleanup, Candidate Mismatch & Nil-Client Modal Disappear (L-F7)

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
        preController.unregisterHandedOverSecret(matched.preparedSession?.streamToken)
        XCTAssertEqual(prewarmer.lock.withLock { $0.unregisteredSecrets }, ["stream-tok-chaos-1234"])

        // 2. handleDisappear cancels prewarmTask, unregisters secret & sends stopped heartbeat
        nextPrepareConfig.set(("prep-2", "sess-2", "stream-tok-chaos-5678", "cand-pre"))
        preController.schedule(targetItemId: "movie:tmdb:550", title: "Fight Club", seriesTitle: nil, startPos: 0, immediate: true, client: client)
        try await waitUntilPrepared(expectedStarts: 2, controller: preController, spy: prewarmer)
        preController.handleDisappear(isLaunchingPlayback: false, isShowingSourcePicker: false, client: client)
        XCTAssertFalse(preController.isPreResolvedReady)
        for _ in 0..<50 where prewarmer.lock.withLock({ $0.prewarmCancelledCount }) < 2 || !stoppedHeartbeats.withLock({ $0.contains("sess-2") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertEqual(prewarmer.lock.withLock { $0.prewarmCancelledCount }, 2)
        XCTAssertTrue(prewarmer.lock.withLock { $0.unregisteredSecrets }.contains("stream-tok-chaos-5678"))
        XCTAssertTrue(stoppedHeartbeats.withLock { $0.contains("sess-2") })

        // 3. Mismatched consumeHandoffForPlayback cancels prewarmTask, unregisters secret & stops session
        nextPrepareConfig.set(("prep-3", "sess-3", "stream-tok-chaos-9012", "cand-pre"))
        preController.schedule(targetItemId: "movie:tmdb:550", title: "Fight Club", seriesTitle: nil, startPos: 0, immediate: true, client: client)
        try await waitUntilPrepared(expectedStarts: 3, controller: preController, spy: prewarmer)
        let mismatched = preController.consumeHandoffForPlayback(itemId: "movie:tmdb:999", startPosition: 0, client: client)
        XCTAssertNil(mismatched.prepareToken)
        for _ in 0..<50 where prewarmer.lock.withLock({ $0.prewarmCancelledCount }) < 3 || !stoppedHeartbeats.withLock({ $0.contains("sess-3") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertEqual(prewarmer.lock.withLock { $0.prewarmCancelledCount }, 3)
        XCTAssertTrue(prewarmer.lock.withLock { $0.unregisteredSecrets }.contains("stream-tok-chaos-9012"))
        XCTAssertTrue(stoppedHeartbeats.withLock { $0.contains("sess-3") })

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
    func testMakeLaunchRequestSentinelAndDetailFailoverCancelAndUnauthorized() async throws {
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

        // 2. Detail failover, loadDetail cancellation clearing isLoading, rapid scheduleSelectSeason, and 401 unpair
        let badHost = "detail-bad-\(UUID().uuidString.lowercased()).invalid"
        let goodHost = "detail-good-\(UUID().uuidString.lowercased()).invalid"
        let s1Gate = WireGate()
        let seasonMode = CoreLockedBox("normal")
        let s1Json = #"{"ok":true,"tmdbId":9991,"seasonNumber":1,"title":"Sesong 1","episodes":[{"itemId":"ep:1:1","seasonNumber":1,"episodeNumber":1,"title":"S1E1","watched":false}]}"#
        let s2Json = #"{"ok":true,"tmdbId":9991,"seasonNumber":2,"title":"Sesong 2","episodes":[{"itemId":"ep:2:1","seasonNumber":2,"episodeNumber":1,"title":"S2E1","watched":false}]}"#
        let seriesDetailJson = #"{"ok":true,"item":{"itemId":"series:tmdb:9991","mediaType":"series","ids":{"tmdb":9991},"title":"SeriesFailover","inWatchlist":false,"watched":false,"seasons":[{"seasonNumber":1,"name":"Sesong 1","episodeCount":1},{"seasonNumber":2,"name":"Sesong 2","episodeCount":1}],"episodes":[{"itemId":"ep:1:1","seasonNumber":1,"episodeNumber":1,"title":"S1E1","watched":false}]}}"#

        LunaCoreMockURLProtocol.register(host: badHost) { _ in throw URLError(.cannotConnectToHost) }
        LunaCoreMockURLProtocol.register(host: goodHost, background: true) { req in
            let url = req.url!
            let resp: (Int) -> HTTPURLResponse = { HTTPURLResponse(url: url, statusCode: $0, httpVersion: nil, headerFields: nil)! }
            if url.path.contains("/seasons/1") {
                if seasonMode.get() == "gate" { s1Gate.suspendHandlerOnWire() }
                if seasonMode.get() == "unauth" { return (resp(401), Data()) }
                return (resp(200), Data(s1Json.utf8))
            }
            if url.path.contains("/seasons/2") { return (resp(200), Data(s2Json.utf8)) }
            if url.path == "/api/tv/v2/watchlist" { return (resp(401), Data()) }
            return (resp(200), Data(seriesDetailJson.utf8))
        }
        defer {
            LunaCoreMockURLProtocol.unregister(host: badHost)
            LunaCoreMockURLProtocol.unregister(host: goodHost)
        }

        let context = LinuxDetailSessionContext()
        context.client = LunaCoreMockURLProtocol.makeClient(host: badHost)
        context.onProbeAndFailover = {
            context.client = LunaCoreMockURLProtocol.makeClient(host: goodHost)
            context.homeRefreshNonce &+= 1
            return true
        }
        let vm = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:9991", initialTitle: "SeriesFailover")
        ItemDetailMemoryCache.shared.clear()
        await vm.handleTaskAppearance(scopeKey: vm.currentScopeKey, sessionContext: context)
        XCTAssertEqual(vm.detail?.title, "SeriesFailover")
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.isLoading)

        ItemDetailMemoryCache.shared.clear()
        seasonMode.set("gate")
        vm.scheduleSelectSeason(1)
        await s1Gate.waitUntilRequestOnWire()
        vm.scheduleSelectSeason(2)
        await vm.seasonLoadTask?.value
        XCTAssertEqual(vm.selectedSeasonNumber, 2)
        XCTAssertEqual(vm.episodes.map(\.title), ["S2E1"])
        s1Gate.release()
        try? await Task.sleep(nanoseconds: 25_000_000)
        XCTAssertEqual(vm.selectedSeasonNumber, 2)
        XCTAssertEqual(vm.episodes.map(\.title), ["S2E1"])

        seasonMode.set("unauth")
        ItemDetailMemoryCache.shared.clear()
        _ = await vm.loadSeasonEpisodes(detail: try XCTUnwrap(vm.detail), seasonNumber: 1, previousSeason: 2)
        XCTAssertEqual(vm.selectedSeasonNumber, 2)
        XCTAssertEqual(context.unpairCount, 1)

        await vm.toggleWatchlist()
        XCTAssertEqual(context.unpairCount, 2)

        // loadDetail cancellation clears isLoading
        let slowHost = "detail-cancel-\(UUID().uuidString.lowercased()).invalid"
        let cancelGate = WireGate()
        LunaCoreMockURLProtocol.register(host: slowHost, background: true) { req in
            cancelGate.suspendHandlerOnWire()
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(seriesDetailJson.utf8))
        }
        defer { LunaCoreMockURLProtocol.unregister(host: slowHost) }
        let cancelCtx = LinuxDetailSessionContext()
        cancelCtx.client = LunaCoreMockURLProtocol.makeClient(host: slowHost)
        let cancelVM = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:9992", initialTitle: "CancelTest")
        cancelVM.bind(sessionContext: cancelCtx)
        cancelVM.launchSerializedDetailLoad(preserveSeason: false)
        await cancelGate.waitUntilRequestOnWire()
        XCTAssertTrue(cancelVM.isLoading)
        let loadTask = cancelVM.detailLoadTask
        cancelVM.handleDisappear(sessionContext: cancelCtx)
        cancelGate.release()
        await loadTask?.value
        XCTAssertFalse(cancelVM.isLoading)
    }

    @MainActor
    func testEffectiveStartPositionAndWatchedEpisodePreResolveReuse() async throws {
        let host = "ep-90pct-\(UUID().uuidString.lowercased()).local"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }

        let unwatchedEp = TvEpisodeCard(itemId: "episode:tmdb:95396:s1:e1", seasonNumber: 1, episodeNumber: 1, title: "E1", watched: false, progress: nil)
        let resumedEp = TvEpisodeCard(itemId: "episode:tmdb:95396:s1:e2", seasonNumber: 1, episodeNumber: 2, title: "E2", watched: false, progress: TvWatchProgress(positionSeconds: 420, durationSeconds: 2800, percent: 15))
        let boundary90Ep = TvEpisodeCard(itemId: "episode:tmdb:95396:s1:e3", seasonNumber: 1, episodeNumber: 3, title: "E3", watched: true, progress: TvWatchProgress(positionSeconds: 2520, durationSeconds: 2800, percent: 90))
        let watched95Ep = TvEpisodeCard(itemId: "episode:tmdb:95396:s1:e4", seasonNumber: 1, episodeNumber: 4, title: "E4", watched: true, progress: TvWatchProgress(positionSeconds: 2900, durationSeconds: 3000, percent: 95))
        let nanEp = TvEpisodeCard(itemId: "episode:tmdb:95396:s1:e5", seasonNumber: 1, episodeNumber: 5, title: "E5", watched: false, progress: TvWatchProgress(positionSeconds: .nan, durationSeconds: 2800, percent: 10))

        XCTAssertEqual(MediaDetailViewModel.effectiveStartPosition(for: unwatchedEp), 0)
        XCTAssertEqual(MediaDetailViewModel.effectiveStartPosition(for: resumedEp), 420)
        XCTAssertEqual(MediaDetailViewModel.effectiveStartPosition(for: boundary90Ep), 0)
        XCTAssertEqual(MediaDetailViewModel.effectiveStartPosition(for: watched95Ep), 0)
        XCTAssertEqual(MediaDetailViewModel.effectiveStartPosition(for: nanEp), 0)

        let preparedPositions = CoreLockedBox<[Double?]>([])
        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/prepare" {
                let obj = try? JSONSerialization.jsonObject(with: LunaCoreMockURLProtocol.bodyData(for: req)) as? [String: Any]
                preparedPositions.withLock { $0.append(obj?["startPositionSeconds"] as? Double) }
                let sess = CoreTestFixtures.makeSession(
                    sessionId: "sess-watched-ep4",
                    streamToken: "tok-watched-12345678",
                    itemId: watched95Ep.itemId,
                    mediaType: "episode",
                    tmdbId: 95396,
                    title: "E4",
                    seriesTitle: "Severance",
                    season: 1,
                    episode: 4
                )
                let data = try JSONEncoder().encode(TvPrepareResponse(ok: true, prepareToken: "prep-watched-ep4", playbackSession: sess))
                return (resp, data)
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let ctx = LinuxDetailSessionContext()
        ctx.client = LunaCoreMockURLProtocol.makeClient(host: host)
        let vm = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:95396", initialTitle: "Severance")
        vm.bind(sessionContext: ctx)
        vm.detail = TvItemDetail(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
            title: "Severance", inWatchlist: false, watched: false, selectedSeason: 1,
            nextUp: TvNextUpPointer(season: 1, episode: 4),
            episodes: [watched95Ep]
        )
        vm.episodes = [watched95Ep]
        vm.handleEpisodeFocusChanged(watched95Ep)
        for _ in 0..<80 where !vm.preResolve.isPreResolvedReady {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(vm.preResolve.isPreResolvedReady)
        XCTAssertEqual(preparedPositions.withLock { $0.last ?? nil }, 0)

        vm.openEpisodeSourcePicker(watched95Ep)
        XCTAssertEqual(vm.sourcePickerContext?.startPositionSeconds, 0)
        XCTAssertEqual(vm.sourcePickerContext?.existingPrepareToken, "prep-watched-ep4")
        vm.sourcePickerContext = nil

        vm.playEpisode(watched95Ep)
        XCTAssertEqual(ctx.activePlaybackTarget?.startPositionSeconds, 0)
        XCTAssertEqual(ctx.activePlaybackTarget?.prepareToken, "prep-watched-ep4")
        XCTAssertEqual(ctx.activePlaybackTarget?.preparedSession?.sessionId, "sess-watched-ep4")
    }

    @MainActor
    func testSprint3SeasonWatchedShowSeasonModalAndMarathonStopReceipt() async throws {
        XCTAssertEqual(LunaCopy.markSeasonWatched(0), "Marker Spesialer som sett")
        XCTAssertEqual(LunaCopy.markSeasonUnwatched(0), "Marker Spesialer som usett")
        XCTAssertEqual(LunaCopy.markSeasonWatched(2), "Marker sesong 2 som sett")
        XCTAssertEqual(LunaCopy.markSeasonUnwatched(2), "Marker sesong 2 som usett")

        ItemDetailMemoryCache.shared.clear()
        defer { ItemDetailMemoryCache.shared.clear() }

        let host = "sprint3-detail-\(UUID().uuidString.lowercased()).invalid"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }

        let detailFetchCount = CoreLockedBox(0)
        let seasonWatchedPayloads = CoreLockedBox<[Data]>([])
        let ep1 = TvEpisodeCard(itemId: "episode:tmdb:95396:s2:e1", seasonNumber: 2, episodeNumber: 1, title: "E1", watched: false)
        let ep2 = TvEpisodeCard(itemId: "episode:tmdb:95396:s2:e2", seasonNumber: 2, episodeNumber: 2, title: "E2", watched: false)
        let ep3 = TvEpisodeCard(itemId: "episode:tmdb:95396:s2:e3", seasonNumber: 2, episodeNumber: 3, title: "E3", watched: false)
        let seriesDetail = TvItemDetail(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
            title: "Severance", inWatchlist: false, watched: false, selectedSeason: 2,
            nextUp: TvNextUpPointer(season: 2, episode: 1),
            seasons: [TvSeasonSummary(seasonNumber: 2, name: "Sesong 2", episodeCount: 3, posterUrl: nil, airDate: nil)],
            episodes: [ep1, ep2, ep3]
        )
        let marathonStopped = CoreLockedBox(false)

        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/watched" {
                seasonWatchedPayloads.withLock { $0.append(LunaCoreMockURLProtocol.bodyData(for: req)) }
                return (resp, try JSONEncoder().encode(TvWatchedMutationResponse(ok: true, mediaType: "season", tmdbId: 95396, watched: true, season: 2, scope: "season", seriesWatched: false)))
            }
            if url.path.hasPrefix("/api/tv/v2/items/series/") {
                detailFetchCount.withLock { $0 += 1 }
                if marathonStopped.withLock({ $0 }) {
                    var ep2Watched = ep2; ep2Watched.watched = true
                    let updatedDetail = TvItemDetail(
                        itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
                        title: "Severance", inWatchlist: false, watched: false, selectedSeason: 2,
                        nextUp: TvNextUpPointer(season: 2, episode: 3),
                        seasons: [TvSeasonSummary(seasonNumber: 2, name: "Sesong 2", episodeCount: 3, posterUrl: nil, airDate: nil)],
                        episodes: [ep1, ep2Watched, ep3]
                    )
                    return (resp, try JSONEncoder().encode(TvItemDetailResponse(ok: true, item: updatedDetail)))
                }
                return (resp, try JSONEncoder().encode(TvItemDetailResponse(ok: true, item: seriesDetail)))
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let ctx = LinuxDetailSessionContext()
        ctx.client = LunaCoreMockURLProtocol.makeClient(host: host)
        let vm = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:95396", initialTitle: "Severance")
        vm.stopReceiptTimeout = .seconds(3)
        vm.bind(sessionContext: ctx)
        vm.detail = seriesDetail
        vm.selectedSeasonNumber = 2
        vm.episodes = [ep1, ep2, ep3]

        vm.showSeasonPickerSheet = true
        XCTAssertTrue(vm.isShowingModal)
        vm.showSeasonPickerSheet = false
        XCTAssertFalse(vm.isShowingModal)

        await vm.toggleSeasonWatched(season: 2)
        let rawPayload = try XCTUnwrap(seasonWatchedPayloads.withLock { $0.first })
        let sentPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: rawPayload) as? [String: Any])
        XCTAssertEqual(sentPayload["watched"] as? Bool, true)
        XCTAssertEqual(sentPayload["scope"] as? String, "season")
        XCTAssertEqual(sentPayload["season"] as? Int, 2)
        let sentItem = try XCTUnwrap(sentPayload["item"] as? [String: Any])
        XCTAssertEqual(sentItem["scope"] as? String, "season")
        let loadsAfterSeasonToggle = detailFetchCount.withLock { $0 }

        // Marathon S2E1 -> S2E2 receipt matches immediately via series tmdbId (0s wait vs 3s timeout)
        vm.selectedSeasonNumber = 2
        vm.episodes = [ep1, ep2, ep3]
        vm.detail = seriesDetail
        let req1 = PlaybackLaunchRequest(itemId: ep1.itemId, title: "E1", seriesTitle: "Severance", season: 2, episode: 1, startPositionSeconds: 0)
        ctx.activePlaybackTarget = req1
        vm.handlePlaybackTargetChange(oldTarget: nil, newTarget: req1)
        marathonStopped.withLock { $0 = true }
        let marathonReceipt = PlaybackStopReceipt(itemId: ep2.itemId, tmdbId: 95396, mediaType: "episode", seasonNumber: 2, episodeNumber: 2, positionSeconds: 2600, durationSeconds: 2700, completed: true, didStartPlayback: true)
        ctx.receiptStore.record(marathonReceipt)
        let t0 = ContinuousClock.now
        ctx.activePlaybackTarget = nil
        vm.handlePlaybackTargetChange(oldTarget: req1, newTarget: nil)
        await vm.postPlaybackReloadFallbackTask?.value
        XCTAssertLessThan(ContinuousClock.now - t0, .seconds(1))
        XCTAssertEqual(vm.episodes.first(where: { $0.id == ep2.id })?.watched, true)
        let loadsAfterMarathon = detailFetchCount.withLock { $0 }
        XCTAssertGreaterThan(loadsAfterMarathon, loadsAfterSeasonToggle)

        // Curtain cancel before first playback (`didStartPlayback == false`) skips redundant reload
        let reqCancel = PlaybackLaunchRequest(itemId: ep3.itemId, title: "E3", seriesTitle: "Severance", season: 2, episode: 3, startPositionSeconds: 0)
        ctx.activePlaybackTarget = reqCancel
        vm.handlePlaybackTargetChange(oldTarget: nil, newTarget: reqCancel)
        ctx.receiptStore.record(PlaybackStopReceipt(itemId: ep3.itemId, tmdbId: 95396, mediaType: "episode", seasonNumber: 2, episodeNumber: 3, positionSeconds: 0, durationSeconds: 0, completed: false, didStartPlayback: false))
        ctx.activePlaybackTarget = nil
        vm.handlePlaybackTargetChange(oldTarget: reqCancel, newTarget: nil)
        await vm.postPlaybackReloadFallbackTask?.value
        XCTAssertEqual(detailFetchCount.withLock { $0 }, loadsAfterMarathon)
    }
}
