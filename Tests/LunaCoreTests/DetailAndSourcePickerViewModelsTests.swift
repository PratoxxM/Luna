import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import XCTest
@testable import LunaCore


final class DetailAndSourcePickerViewModelsTests: XCTestCase {
    // MARK: - MediaDetailViewModel Stop-Receipt Wakeup, Replay, Generation Guard & Season 0

    @MainActor
    func testMediaDetailViewModelStopReceiptReplayOptimisticPreservationAndSeasonZero() async throws {
        let host = "detail-vm-\(UUID().uuidString.lowercased()).local"
        defer {
            LunaCoreMockURLProtocol.unregister(host: host)
            ItemDetailMemoryCache.shared.clear()
        }
        ItemDetailMemoryCache.shared.clear()

        // 1. Extreme & non-finite primaryPlayLabel overflow guard
        let overflowVM = MediaDetailViewModel(mediaType: "movie", itemId: "movie:tmdb:1", initialTitle: "Test")
        let extremeMovie = TvItemDetail(itemId: "movie:tmdb:1", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "Test", inWatchlist: false, watched: false, progress: TvWatchProgress(positionSeconds: 40, durationSeconds: 1e30, percent: 50))
        let infMovie = TvItemDetail(itemId: "movie:tmdb:2", mediaType: "movie", ids: TvMediaIds(tmdb: 2), title: "Test", inWatchlist: false, watched: false, progress: TvWatchProgress(positionSeconds: 40, durationSeconds: .infinity, percent: 50))
        let normalMovie = TvItemDetail(itemId: "movie:tmdb:3", mediaType: "movie", ids: TvMediaIds(tmdb: 3), title: "Test", inWatchlist: false, watched: false, progress: TvWatchProgress(positionSeconds: 600, durationSeconds: 5400, percent: 11))
        XCTAssertEqual(overflowVM.primaryPlayLabel(extremeMovie), "Fortsett")
        XCTAssertEqual(overflowVM.primaryPlayLabel(infMovie), "Fortsett")
        XCTAssertEqual(overflowVM.primaryPlayLabel(normalMovie), "Fortsett")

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
        vm.handleDetailRefreshNonceChange(context.homeRefreshNonce)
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
        XCTAssertEqual(s0VM.primaryPlayLabel(loadedS0), "Spill Spesial 1")
        await s0VM.markLocalMutationAndReload()
        XCTAssertEqual(s0VM.selectedSeasonNumber, 0)

        try? await Task.sleep(nanoseconds: 50_000_000)
        vm.handleDisappear(sessionContext: context)
        s0VM.handleDisappear(sessionContext: context)
        XCTAssertEqual(context.disappearCalls.count, 2)
    }

    @MainActor
    func testStageE1ProgressHelpersRestartPlaybackPersonSortAndPairingURL() throws {
        let refUTC = Date(timeIntervalSince1970: 1_795_211_880)
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let movie = TvItemDetail(
            itemId: "movie:tmdb:50001", mediaType: "movie", ids: TvMediaIds(tmdb: 50001),
            title: "Eksempelfilm", runtimeSeconds: 9960, inWatchlist: true, watched: false,
            progress: TvWatchProgress(positionSeconds: 5640, durationSeconds: 9960, percent: 56.6, watched: false)
        )
        let info = try XCTUnwrap(TvItemDetail.activeProgressRemainingAndEndTime(item: movie, referenceDate: refUTC, timeZone: utc))
        XCTAssertEqual(info.remainingMinutes, 72)
        XCTAssertEqual(info.remainingLabel, "72 min igjen")
        XCTAssertEqual(info.endTimeLabel, "Slutter 23:10")
        XCTAssertEqual(info.fraction, 5640.0 / 9960.0, accuracy: 0.001)

        let ep = TvEpisodeCard(
            itemId: "episode:tmdb:50002:s2:e2", seasonNumber: 2, episodeNumber: 2,
            title: "Eksempelepisode", runtimeSeconds: 2640, watched: false,
            progress: TvWatchProgress(positionSeconds: 1110, durationSeconds: 2640, percent: 42.0, season: 2, episode: 2, watched: false)
        )
        XCTAssertEqual(ep.remainingMinutesLabel, "25 min igjen")
        XCTAssertEqual(ep.cardMetaDurationLabel, "25 min igjen")

        let ctx = LinuxDetailSessionContext()
        let vm = MediaDetailViewModel(mediaType: "movie", itemId: movie.itemId, initialTitle: movie.title)
        vm.bind(sessionContext: ctx)
        vm.detail = movie
        vm.launchPrimaryPlaybackFromBeginning()
        XCTAssertEqual(ctx.activePlaybackTarget?.startPositionSeconds, 0)

        let items = [
            TvMediaCard(itemId: "a", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "Zebra", year: 2020, imdbRating: 7.0),
            TvMediaCard(itemId: "b", mediaType: "movie", ids: TvMediaIds(tmdb: 2), title: "Alpha", year: 2024, imdbRating: 8.5),
            TvMediaCard(itemId: "c", mediaType: "movie", ids: TvMediaIds(tmdb: 3), title: "Middle", year: 2022, imdbRating: 7.8),
        ]
        XCTAssertEqual(PersonFilmographySortOption.sort(items, by: .popular).map(\.id), ["a", "b", "c"])
        XCTAssertEqual(PersonFilmographySortOption.sort(items, by: .rating).map(\.id), ["b", "c", "a"])
        XCTAssertEqual(PersonFilmographySortOption.sort(items, by: .newest).map(\.id), ["b", "c", "a"])
        XCTAssertEqual(PersonFilmographySortOption.sort(items, by: .title).map(\.id), ["b", "c", "a"])

        let base = try XCTUnwrap(URL(string: "https://example.invalid"))
        let url = TvPairingRequestResponse.pairingApprovalURL(baseURL: base, displayCode: "482 917", pairingCode: "pair-1")
        XCTAssertEqual(url.absoluteString, "https://example.invalid/tv/pair?code=482917")
    }

    // MARK: - DetailPreResolveController Cleanup, Candidate Mismatch & Nil-Client Modal Disappear (L-F7)


    @MainActor
    func testDetailFailoverSeasonSwitchCancelAndUnauthorizedUnpair() async throws {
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
        await loadTask?.value
        cancelGate.release()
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
    func testSeasonWatchedShowSeasonModalAndMarathonStopReceipt() async throws {
        XCTAssertEqual(LunaCopy.markSeasonWatched(0), "Marker spesialer som sett")
        XCTAssertEqual(LunaCopy.markSeasonUnwatched(0), "Marker spesialer som usett")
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

    func testDetailReturnFocusPolicyResolvesExactNeighborMountedFirstAndEmpty() {
        XCTAssertEqual(
            DetailReturnFocusPolicy.homeCardTransitionID(rowId: "medialogg-continue", itemId: "movie:tmdb:693134"),
            "medialogg-continue#movie:tmdb:693134"
        )
        XCTAssertEqual(
            DetailReturnFocusPolicy.resolveReturnCardID(
                lastOpenedID: "b",
                availableIDs: ["a", "b", "c"],
                beforeIDs: ["a", "b", "c"]
            ),
            "b"
        )
        XCTAssertEqual(
            DetailReturnFocusPolicy.resolveReturnCardID(
                lastOpenedID: "b",
                availableIDs: ["a", "c"],
                beforeIDs: ["a", "b", "c"]
            ),
            "c"
        )
        XCTAssertEqual(
            DetailReturnFocusPolicy.resolveReturnCardID(
                lastOpenedID: "c",
                availableIDs: ["a", "b"],
                beforeIDs: ["a", "b", "c"]
            ),
            "b"
        )
        XCTAssertEqual(
            DetailReturnFocusPolicy.resolveReturnCardID(
                lastOpenedID: "missing",
                availableIDs: ["x", "y", "z"],
                beforeIDs: nil,
                fallbackMountedID: "y"
            ),
            "y"
        )
        XCTAssertEqual(
            DetailReturnFocusPolicy.resolveReturnCardID(
                lastOpenedID: "missing",
                availableIDs: ["x", "y"],
                beforeIDs: nil,
                fallbackMountedID: "not-available"
            ),
            "x"
        )
        XCTAssertNil(
            DetailReturnFocusPolicy.resolveReturnCardID(
                lastOpenedID: "a",
                availableIDs: [],
                beforeIDs: ["a"]
            )
        )
    }
}
