import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation
import Synchronization
import XCTest
@testable import LunaCore

final class CatalogAndLibraryViewModelsTests: XCTestCase {
    // MARK: - Policies: CustomRowContextPolicy, LibraryFilterSection & TabMemoryEvictionPolicy

    func testCustomRowContextLibrarySectionsAndTabEvictionPolicies() {
        XCTAssertEqual(CustomRowContextPolicy.extractRowId(from: "/api/tv/v2/rows/custom%3Anordic-noir?limit=24"), "custom:nordic-noir")
        XCTAssertTrue(CustomRowContextPolicy.isOngoingList(explicitFlag: false, rowId: "custom:pagaende", sourceKind: "active_series"))
        XCTAssertEqual(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "custom:mine-pagaende-serier", sourceKind: "active_series"), "Fjern fra pågående")
        XCTAssertEqual(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "custom:nordic", sourceKind: "custom"), "Fjern fra listen")
        XCTAssertNil(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "genre:movie:action", sourceKind: "genre"))
        XCTAssertNil(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "local-movies", sourceKind: "local_library"))
        XCTAssertTrue(CustomRowContextPolicy.isPersonRow("person:505710"))
        XCTAssertTrue(CustomRowContextPolicy.isPersonRow("/api/tv/v2/rows/person%3Aname%3AStellan%20Skarsg%C3%A5rd?kind=movie"))
        XCTAssertFalse(CustomRowContextPolicy.isPersonRow("genre:movie:action"))
        XCTAssertEqual(CustomRowContextPolicy.pageSize(for: "person:505710"), 80)
        XCTAssertEqual(CustomRowContextPolicy.pageSize(for: "custom:nordic"), 36)
        XCTAssertNil(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "person:505710", sourceKind: "person"))
        XCTAssertNil(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "person:name:Jane", sourceKind: nil))

        XCTAssertEqual(LibraryFilterSection.allCases.map(\.label), ["Alle", "Filmer", "Serier"])
        let counts = TvLibraryCounts(
            watchlist: 3, localTotal: 5, localMovies: 2, localSeries: 3,
            nvme: 5, archive: 0, vfs: 0, customLists: 0,
            monitored: 7, watched: 12
        )
        XCTAssertEqual(LibraryFilterSection.all.countValue(from: counts), 3)
        XCTAssertNil(LibraryFilterSection.movies.countValue(from: counts))
        XCTAssertNil(LibraryFilterSection.series.countValue(from: counts))
        XCTAssertNil(LibraryFilterSection.all.countValue(from: nil))
        XCTAssertEqual(LibraryFilterSection.all.emptyTargetTab, .movies)
        XCTAssertEqual(LibraryFilterSection.movies.emptyTargetTab, .movies)
        XCTAssertEqual(LibraryFilterSection.series.emptyTargetTab, .series)

        let nvmeUsage = TvStorageTierUsage(usedBytes: 1_400_000_000_000, totalBytes: 2_000_000_000_000, freeBytes: 600_000_000_000, usedPct: 70.0)
        let archiveUsage = TvStorageTierUsage(usedBytes: 12_800_000_000_000, totalBytes: 20_000_000_000_000, freeBytes: 7_200_000_000_000, usedPct: 64.0)
        let smallUsage = TvStorageTierUsage(usedBytes: 420_000_000_000, totalBytes: 960_000_000_000)
        XCTAssertEqual(nvmeUsage.formattedCapacityRange, "1,4 / 2,0 TB")
        XCTAssertEqual(nvmeUsage.formattedCapacityWithFreeSpace, "1,4 / 2,0 TB\u{00A0}· 600 GB ledig")
        XCTAssertEqual(nvmeUsage.clampedUsedFraction, 0.70, accuracy: 0.001)
        XCTAssertEqual(archiveUsage.formattedCapacityRange, "12,8 / 20 TB")
        XCTAssertEqual(archiveUsage.formattedCapacityWithFreeSpace, "12,8 / 20,0 TB\u{00A0}· 7,2 TB ledig")
        XCTAssertEqual(smallUsage.formattedCapacityRange, "420 / 960 GB")
        XCTAssertEqual(smallUsage.formattedCapacityWithFreeSpace, "420 / 960 GB\u{00A0}· 540 GB ledig")
        XCTAssertEqual(smallUsage.clampedUsedFraction, 420.0 / 960.0, accuracy: 0.001)

        XCTAssertEqual(TabMemoryEvictionPolicy.inactiveTabsToUnload(activeTab: .home), [.movies, .series, .library, .search])
        XCTAssertEqual(TabMemoryEvictionPolicy.inactiveTabsToUnload(activeTab: .home, forceOnMemoryWarning: false), [])

        // Person row request path encoding (escapes `/` without double encoding) and kind parameter
        XCTAssertEqual(
            LunaCoreClient.buildRowRequestPath(pathOrRowId: "person:505710", offset: 0, limit: 80, kind: "movie"),
            "/api/tv/v2/rows/person:505710?offset=0&limit=80&kind=movie"
        )
        XCTAssertEqual(
            LunaCoreClient.buildRowRequestPath(pathOrRowId: "person:name:Jane/Doe", offset: 0, limit: 24, kind: "series"),
            "/api/tv/v2/rows/person:name:Jane%2FDoe?offset=0&limit=24&kind=series"
        )
        XCTAssertEqual(
            LunaCoreClient.buildRowRequestPath(pathOrRowId: "/api/tv/v2/rows/person:505710?kind=all", offset: 0, limit: 24, kind: "series"),
            "/api/tv/v2/rows/person:505710?offset=0&limit=24&kind=series"
        )
        let stellanPath = LunaCoreClient.buildRowRequestPath(pathOrRowId: "person:name:Stellan Skarsgård", offset: 0, limit: 80, kind: "all")
        XCTAssertEqual(stellanPath, "/api/tv/v2/rows/person:name:Stellan%20Skarsg%C3%A5rd?offset=0&limit=80&kind=all")
        let nextStellanPath = LunaCoreClient.buildRowRequestPath(
            pathOrRowId: "/api/tv/v2/rows/person:name:Stellan%20Skarsg%C3%A5rd?kind=movie",
            offset: 80,
            limit: 80,
            kind: "movie"
        )
        XCTAssertEqual(nextStellanPath, "/api/tv/v2/rows/person:name:Stellan%20Skarsg%C3%A5rd?offset=80&limit=80&kind=movie")
        XCTAssertFalse(nextStellanPath.contains("%25"))
    }

    // MARK: - CatalogBrowseViewModel SWR, Pagination, Rollback, Filter Switch & LoadMore Race

    @MainActor
    func testCatalogBrowseViewModelSWRPaginationFilterSwitchesAndLoadMoreRace() async throws {
        try await DiskSWRTestGate.shared.withLock { @MainActor in
            CatalogBrowseMemoryCache.shared.clear()
            defer { CatalogBrowseMemoryCache.shared.clear() }

            let client = HomeEdgeMockClient()
            let session = HomeEdgeTabSession(client: client)
            let card1 = TvMediaCard(itemId: "movie:tmdb:1", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "Film 1", inWatchlist: false)
            let card2 = TvMediaCard(itemId: "movie:tmdb:2", mediaType: "movie", ids: TvMediaIds(tmdb: 2), title: "Film 2", inWatchlist: false)
            let page1 = TvCatalogResponse(ok: true, mediaType: "movie", title: "Filmer", sort: "popular", localOnly: false, unwatchedOnly: false, page: 1, limit: 24, hasMore: true, items: [card1])
            let page2 = TvCatalogResponse(ok: true, mediaType: "movie", title: "Filmer", sort: "popular", localOnly: false, unwatchedOnly: false, page: 2, limit: 24, hasMore: false, items: [card1, card2])
            let page1Data = try JSONEncoder().encode(page1)

            client.lock.withLock { s in
                s.shouldFailWatchlist = true
                s.catalogHandlers = [
                    { _, _, _, _ in .updated(payload: page1, etag: "\"cat-1\"", rawPayloadData: page1Data) },
                    { _, _, _, _ in .updated(payload: page2, etag: nil, rawPayloadData: Data()) },
                    { _, _, _, etag in
                        XCTAssertEqual(etag, "\"cat-1\"")
                        return .notModified
                    },
                    { _, genre, _, etag in
                        XCTAssertEqual(genre, "drama")
                        XCTAssertNil(etag)
                        return .updated(payload: page2, etag: "\"etag-drama\"", rawPayloadData: Data())
                    },
                    { _, genre, _, etag in
                        XCTAssertEqual(genre, "sci-fi")
                        XCTAssertNil(etag)
                        throw LunaCoreError.serverMessage(500, "Nettverksfeil")
                    },
                ]
            }

            let vm = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
            await vm.handleActivation(session: session, isActive: true)
            XCTAssertEqual(vm.items.map(\.title), ["Film 1"])
            XCTAssertTrue(vm.hasMore)

            await vm.loadNextPage(session: session)
            XCTAssertEqual(vm.items.map(\.title), ["Film 1", "Film 2"])
            XCTAssertFalse(vm.hasMore)

            // Failed watchlist mutation rolls back optimistic toggle
            await vm.toggleWatchlist(card1, session: session)
            XCTAssertEqual(vm.items.first?.inWatchlist, false)
            XCTAssertNotNil(vm.mutationErrorBanner)

            // Memory warning unload recovers via DiskSWR + 304
            await DiskSWRStore.drainPendingWrites()
            CatalogBrowseMemoryCache.shared.clear()
            vm.unloadForMemoryWarning()
            XCTAssertTrue(vm.items.isEmpty)
            await vm.handleActivation(session: session, isActive: true)
            XCTAssertEqual(vm.items.map(\.title), ["Film 1"])

            // Filter switch resets ETag; error on fresh filter clears previous items
            vm.selectedGenreSlug = "drama"
            await vm.handleActivation(session: session, isActive: true)
            XCTAssertEqual(vm.items.map(\.title), ["Film 1", "Film 2"])
            vm.selectedGenreSlug = "sci-fi"
            await vm.handleActivation(session: session, isActive: true)
            XCTAssertTrue(vm.items.isEmpty)
            XCTAssertNotNil(vm.errorMessage)
            XCTAssertNil(vm.cachedEtag)

            // Filtered unload with evicted cache never sends stale ETag
            let dramaClient = HomeEdgeMockClient()
            let dramaSession = HomeEdgeTabSession(client: dramaClient)
            dramaClient.lock.withLock { s in
                s.catalogHandlers = [
                    { _, _, _, _ in .updated(payload: page1, etag: "\"etag-d1\"", rawPayloadData: Data()) },
                    { _, _, _, etag in
                        XCTAssertNil(etag)
                        return .updated(payload: page1, etag: "\"etag-d2\"", rawPayloadData: Data())
                    },
                ]
            }
            let filteredVM = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
            filteredVM.selectedGenreSlug = "drama"
            await filteredVM.handleActivation(session: dramaSession, isActive: true)
            filteredVM.unloadForMemoryWarning()
            CatalogBrowseMemoryCache.shared.clear()
            await filteredVM.handleActivation(session: dramaSession, isActive: true)
            XCTAssertEqual(filteredVM.items.map(\.title), ["Film 1"])

            // scheduleLoadNextPage + scheduleReloadFirstPage race guard prevents stuck isLoadingMore
            let raceClient = HomeEdgeMockClient()
            let raceSession = HomeEdgeTabSession(client: raceClient)
            let p1New = TvMediaCard(itemId: "movie:tmdb:20", mediaType: "movie", ids: TvMediaIds(tmdb: 20), title: "NewFilterP1")
            let p2New = TvMediaCard(itemId: "movie:tmdb:21", mediaType: "movie", ids: TvMediaIds(tmdb: 21), title: "NewFilterP2")
            let resNew1 = TvCatalogResponse(ok: true, mediaType: "movie", title: "Filmer", sort: "popular", localOnly: false, unwatchedOnly: false, page: 1, limit: 24, hasMore: true, items: [p1New])
            let resNew2 = TvCatalogResponse(ok: true, mediaType: "movie", title: "Filmer", sort: "popular", localOnly: false, unwatchedOnly: false, page: 2, limit: 24, hasMore: false, items: [p2New])
            let oldPage2Started = Mutex(false)

            raceClient.lock.withLock { s in
                s.catalogHandlers = [
                    { _, _, _, _ in .updated(payload: page1, etag: "\"e1\"", rawPayloadData: Data()) },
                    { _, _, _, _ in
                        oldPage2Started.withLock { $0 = true }
                        try await Task.sleep(nanoseconds: 5_000_000_000)
                        return .notModified
                    },
                    { _, _, _, _ in .updated(payload: resNew1, etag: "\"e2\"", rawPayloadData: Data()) },
                    { _, _, _, _ in
                        try await Task.sleep(nanoseconds: 25_000_000)
                        return .updated(payload: resNew2, etag: nil, rawPayloadData: Data())
                    },
                ]
            }
            let raceVM = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
            await raceVM.handleActivation(session: raceSession, isActive: true)
            raceVM.scheduleLoadNextPage(session: raceSession)
            for _ in 0..<250 where !oldPage2Started.withLock({ $0 }) {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            XCTAssertTrue(raceVM.isLoadingMore)

            raceVM.selectedGenreSlug = "action"
            raceVM.scheduleReloadFirstPage(forceNetwork: false, session: raceSession)
            XCTAssertFalse(raceVM.isLoadingMore)
            for _ in 0..<250 where raceVM.items.map(\.title) != ["NewFilterP1"] {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            raceVM.scheduleLoadNextPage(session: raceSession)
            for _ in 0..<250 where raceVM.items.count != 2 || raceVM.isLoadingMore {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            XCTAssertEqual(raceVM.items.map(\.title), ["NewFilterP1", "NewFilterP2"])
            raceVM.cancelAllTasks()
            XCTAssertFalse(raceVM.isLoading || raceVM.isLoadingMore)

            // Diff-guarded SWR: identical refresh triggers zero @Observable churn & preserves items buffer
            CatalogBrowseMemoryCache.shared.clear()
            let genreChip = try JSONDecoder().decode(
                TvGenreChip.self,
                from: Data(#"{"slug":"drama","label":"Drama","browsePath":"/api/tv/v2/catalog/movie?genre=drama"}"#.utf8)
            )
            let swrPage = TvCatalogResponse(
                ok: true, mediaType: "movie", title: "Filmer", sort: "popular",
                localOnly: false, unwatchedOnly: false, page: 1, limit: 24,
                hasMore: true, availableGenres: [genreChip], items: [card1]
            )
            let swrPageChanged = TvCatalogResponse(
                ok: true, mediaType: "movie", title: "Filmer", sort: "popular",
                localOnly: false, unwatchedOnly: false, page: 1, limit: 24,
                hasMore: true, availableGenres: [genreChip], items: [card1, card2]
            )
            let swrClient = HomeEdgeMockClient()
            let swrSession = HomeEdgeTabSession(client: swrClient)
            swrClient.lock.withLock { s in
                s.catalogHandlers = [
                    { _, _, _, _ in .updated(payload: swrPage, etag: "\"swr-1\"", rawPayloadData: Data()) },
                    { _, _, _, _ in .updated(payload: swrPage, etag: "\"swr-1\"", rawPayloadData: Data()) },
                    { _, _, _, _ in .updated(payload: swrPageChanged, etag: "\"swr-2\"", rawPayloadData: Data()) },
                ]
            }
            let swrVM = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
            await swrVM.handleActivation(session: swrSession, isActive: true)
            let basePtr = swrVM.items.withUnsafeBufferPointer { $0.baseAddress }

            let mutatedOnIdentical = Mutex(false)
            withObservationTracking {
                _ = swrVM.items
                _ = swrVM.availableGenres
                _ = swrVM.hasMore
                _ = swrVM.currentPage
                _ = swrVM.selectedGenreLabel
            } onChange: {
                mutatedOnIdentical.withLock { $0 = true }
            }
            await swrVM.loadFirstPage(forceNetwork: true, session: swrSession)
            XCTAssertFalse(mutatedOnIdentical.withLock { $0 })
            XCTAssertEqual(swrVM.items.withUnsafeBufferPointer { $0.baseAddress }, basePtr)

            let mutatedOnChange = Mutex(false)
            withObservationTracking {
                _ = swrVM.items
            } onChange: {
                mutatedOnChange.withLock { $0 = true }
            }
            await swrVM.loadFirstPage(forceNetwork: true, session: swrSession)
            XCTAssertTrue(mutatedOnChange.withLock { $0 })
            XCTAssertEqual(swrVM.items.map(\.title), ["Film 1", "Film 2"])
        }
    }

    // MARK: - LibraryViewModel Sections, Tier/Sort Filters, Storage & Section Fallbacks

    @MainActor
    func testLibraryViewModelListsSWRTierSortFiltersAndSectionFallbacks() async throws {
        try await DiskSWRTestGate.shared.withLock { @MainActor in
            LibraryBrowseMemoryCache.shared.clear()
            defer { LibraryBrowseMemoryCache.shared.clear() }

            // 1. Watchlist DiskSWR, storage retention & memory unload recovery
            let client = HomeEdgeMockClient()
            let session = HomeEdgeTabSession(client: client)
            let watchedMovie = TvMediaCard(itemId: "movie:tmdb:88", mediaType: "movie", ids: TvMediaIds(tmdb: 88), title: "Arrival", progress: TvWatchProgress(percent: 100, watched: true))
            let unwatchedMovie = TvMediaCard(itemId: "movie:tmdb:89", mediaType: "movie", ids: TvMediaIds(tmdb: 89), title: "Dune: Part Two")
            let unwatchedSeries = TvMediaCard(itemId: "series:tmdb:90", mediaType: "series", ids: TvMediaIds(tmdb: 90), title: "Silo")
            let storage = TvLibraryStorageSummary(
                nvme: TvStorageTierUsage(usedBytes: 1_400_000_000_000, totalBytes: 2_000_000_000_000, usedPct: 70.0),
                archive: TvStorageTierUsage(usedBytes: 12_800_000_000_000, totalBytes: 20_000_000_000_000, usedPct: 64.0)
            )
            let libWatchlist = TvLibraryResponse(
                ok: true, section: "watchlist", storage: storage,
                counts: TvLibraryCounts(watchlist: 3, localTotal: 1, localMovies: 1, localSeries: 0, nvme: 1, archive: 0, vfs: 0),
                watchlist: [watchedMovie, unwatchedMovie, unwatchedSeries], localItems: [], localHasMore: false
            )
            let libWatchlistData = try JSONEncoder().encode(libWatchlist)
            client.lock.withLock { s in
                s.libraryHandlers = [
                    { section, mediaType, _, etag in
                        XCTAssertEqual(section, "watchlist")
                        XCTAssertEqual(mediaType, "all")
                        XCTAssertNil(etag)
                        return .updated(payload: libWatchlist, etag: "\"lib-w1\"", rawPayloadData: libWatchlistData)
                    },
                    { _, _, _, etag in
                        XCTAssertEqual(etag, "\"lib-w1\"")
                        return .notModified
                    },
                ]
            }

            let vm = LibraryViewModel()
            await vm.handleActivation(session: session, isActiveTab: true)
            XCTAssertEqual(vm.activeSection, .all)
            XCTAssertEqual(vm.activeMediaCards.map(\.title), ["Arrival", "Dune: Part Two", "Silo"])
            vm.activeSection = .movies
            XCTAssertEqual(vm.activeMediaCards.map(\.title), ["Arrival", "Dune: Part Two"])
            vm.activeSection = .series
            XCTAssertEqual(vm.activeMediaCards.map(\.title), ["Silo"])
            vm.activeSection = .all
            vm.hideWatched = true
            XCTAssertEqual(vm.activeMediaCards.map(\.title), ["Dune: Part Two", "Silo"])
            vm.hideWatched = false
            XCTAssertEqual(vm.effectiveStorage?.nvme?.formattedCapacityRange, "1,4 / 2,0 TB")

            await DiskSWRStore.drainPendingWrites()
            LibraryBrowseMemoryCache.shared.clear()
            vm.unloadForMemoryWarning()
            XCTAssertTrue(vm.activeMediaCards.isEmpty)
            XCTAssertNil(vm.lastKnownStorage)
            await vm.handleActivation(session: session, isActiveTab: true)
            XCTAssertEqual(vm.activeMediaCards.map(\.title), ["Arrival", "Dune: Part Two", "Silo"])

            // 2. Watchlist error handling preserves nil cachedEtag on cold error & clears counts on unload
            LibraryBrowseMemoryCache.shared.clear()
            let edgeClient = HomeEdgeMockClient()
            let edgeSession = HomeEdgeTabSession(client: edgeClient)
            edgeClient.lock.withLock { s in
                s.libraryHandlers = [
                    { _, _, _, _ in throw LunaCoreError.serverMessage(500, "Huskelistefeil") },
                    { _, _, _, _ in .updated(payload: libWatchlist, etag: "\"w-ok\"", rawPayloadData: Data()) },
                    { _, _, _, _ in throw LunaCoreError.serverMessage(503, "Midlertidig feil") },
                ]
            }

            let edgeVM = LibraryViewModel()
            await edgeVM.handleActivation(session: edgeSession, isActiveTab: true)
            XCTAssertTrue(edgeVM.activeMediaCards.isEmpty)
            XCTAssertNotNil(edgeVM.errorMessage)
            XCTAssertNil(edgeVM.cachedEtag)

            await edgeVM.loadLibrary(forceNetwork: true, session: edgeSession)
            XCTAssertEqual(edgeVM.effectiveCounts?.watchlist, 3)
            XCTAssertTrue(edgeVM.queryKey(for: edgeSession).contains("#watchlist#all#all#recent#"))

            edgeVM.unloadForMemoryWarning()
            XCTAssertNil(edgeVM.lastKnownCounts)
        }
    }

    private func cardForSplitCount(_ id: String) -> TvMediaCard {
        TvMediaCard(itemId: "movie:tmdb:\(id)", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "Split \(id)")
    }

    func testFetchRowWithKindAndPersonPathEncoding() async throws {
        let host = "person-row-\(UUID().uuidString.lowercased()).invalid"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }
        let capturedQuery = Mutex<String?>(nil)
        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            capturedQuery.withLock { $0 = url.absoluteString }
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (resp, Data(#"{"ok":true,"rowId":"person:505710","title":"Zendaya","offset":0,"limit":80,"hasMore":false,"items":[]}"#.utf8))
        }
        let client = LunaCoreMockURLProtocol.makeClient(host: host)
        let row = try await client.fetchRow(pathOrRowId: "person:505710", offset: 0, limit: 80, kind: "movie")
        XCTAssertEqual(row.rowId, "person:505710")
        XCTAssertTrue(capturedQuery.withLock { $0 }?.contains("/api/tv/v2/rows/person:505710?offset=0&limit=80&kind=movie") == true)
    }

    @MainActor
    func testCatalogAndLibraryFailoverRecovery() async throws {
        CatalogBrowseMemoryCache.shared.clear()
        LibraryBrowseMemoryCache.shared.clear()
        defer {
            CatalogBrowseMemoryCache.shared.clear()
            LibraryBrowseMemoryCache.shared.clear()
        }

        let card = cardForSplitCount("failover-1")
        let catResp = TvCatalogResponse(ok: true, mediaType: "movie", title: "Filmer", sort: "popular", localOnly: false, unwatchedOnly: false, page: 1, limit: 24, hasMore: false, items: [card])
        let libCounts = TvLibraryCounts(watchlist: 1, localTotal: 0, nvme: 0, archive: 0, vfs: 0, customLists: 0)
        let libResp = TvLibraryResponse(ok: true, section: "watchlist", counts: libCounts, watchlist: [card], localItems: [])

        let catClient = HomeEdgeMockClient()
        let catSession = HomeEdgeTabSession(client: catClient)
        var catFailovers = 0
        catClient.lock.withLock { s in
            s.catalogHandlers = [
                { _, _, _, _ in throw URLError(.cannotConnectToHost) },
                { _, _, _, _ in .updated(payload: catResp, etag: "\"fo-cat\"", rawPayloadData: Data()) },
            ]
        }
        catSession.onProbeAndFailover = {
            catFailovers += 1
            catSession.serverBaseURL = URL(string: "http://failover-cat.local:8090")
            catSession.homeRefreshNonce &+= 1
            return true
        }
        let catVM = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
        await catVM.handleActivation(session: catSession, isActive: true)
        XCTAssertEqual(catFailovers, 1)
        XCTAssertEqual(catVM.items.map(\.itemId), [card.itemId])
        XCTAssertNil(catVM.errorMessage)

        let libClient = HomeEdgeMockClient()
        let libSession = HomeEdgeTabSession(client: libClient)
        var libFailovers = 0
        libClient.lock.withLock { s in
            s.libraryHandlers = [
                { _, _, _, _ in throw URLError(.timedOut) },
                { _, _, _, _ in .updated(payload: libResp, etag: "\"fo-lib\"", rawPayloadData: Data()) },
            ]
        }
        libSession.onProbeAndFailover = {
            libFailovers += 1
            libSession.serverBaseURL = URL(string: "http://failover-lib.local:8090")
            libSession.homeRefreshNonce &+= 1
            return true
        }
        let libVM = LibraryViewModel()
        await libVM.handleActivation(session: libSession, isActiveTab: true)
        XCTAssertEqual(libFailovers, 1)
        XCTAssertEqual(libVM.activeMediaCards.map(\.itemId), [card.itemId])
        XCTAssertNil(libVM.errorMessage)
    }

    @MainActor
    func testWatchlistFiltersSortNeighborFocusAndOptimisticMutations() async throws {
        await DiskSWRTestGate.shared.withLock { @MainActor in
            LibraryBrowseMemoryCache.shared.clear()
            await DiskSWRStore.clearAllAsync()
            defer { LibraryBrowseMemoryCache.shared.clear() }

            let cardA = TvMediaCard(itemId: "movie:tmdb:1", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "Alpha", year: 2020, imdbRating: 9.0, inWatchlist: true, progress: TvWatchProgress(percent: 100, watched: true))
            let cardB = TvMediaCard(itemId: "movie:tmdb:2", mediaType: "movie", ids: TvMediaIds(tmdb: 2), title: "Beta", year: 2021, imdbRating: 7.5, inWatchlist: true)
            let cardC = TvMediaCard(itemId: "movie:tmdb:3", mediaType: "movie", ids: TvMediaIds(tmdb: 3), title: "Charlie", year: 2022, imdbRating: 8.8, inWatchlist: true)
            let cardD = TvMediaCard(itemId: "series:tmdb:4", mediaType: "series", ids: TvMediaIds(tmdb: 4), title: "Delta", year: 2023, imdbRating: 8.1, inWatchlist: true)
            let counts = TvLibraryCounts(watchlist: 4, localTotal: 1, nvme: 1, archive: 0, vfs: 0, customLists: 0)
            let resp = TvLibraryResponse(ok: true, section: "local", counts: counts, watchlist: [cardA, cardB, cardC, cardD], localItems: [cardA])

            let client = HomeEdgeMockClient()
            let session = HomeEdgeTabSession(client: client)
            client.lock.withLock { s in
                s.libraryHandlers = [{ _, _, _, _ in .updated(payload: resp, etag: "\"w1\"", rawPayloadData: Data()) }]
            }
            let vm = LibraryViewModel()
            await vm.handleActivation(session: session, isActiveTab: true)
            vm.activeSection = .movies
            XCTAssertEqual(vm.activeMediaCards.map(\.id), ["movie:tmdb:1", "movie:tmdb:2", "movie:tmdb:3"])
            vm.activeSection = .series
            XCTAssertEqual(vm.activeMediaCards.map(\.id), ["series:tmdb:4"])
            vm.activeSection = .all
            vm.hideWatched = true
            XCTAssertEqual(vm.activeMediaCards.map(\.id), ["movie:tmdb:2", "movie:tmdb:3", "series:tmdb:4"])
            vm.hideWatched = false

            vm.watchlistSort = .recent
            XCTAssertEqual(vm.activeMediaCards.map(\.id), ["movie:tmdb:1", "movie:tmdb:2", "movie:tmdb:3", "series:tmdb:4"])
            vm.watchlistSort = .rating
            XCTAssertEqual(vm.activeMediaCards.map(\.id), ["movie:tmdb:1", "movie:tmdb:3", "series:tmdb:4", "movie:tmdb:2"])
            vm.watchlistSort = .title
            XCTAssertEqual(vm.activeMediaCards.map(\.id), ["movie:tmdb:1", "movie:tmdb:2", "movie:tmdb:3", "series:tmdb:4"])
            vm.activeSortOption = .rating
            XCTAssertEqual(vm.watchlistSort, .rating)

            XCTAssertEqual(LibraryViewModel.neighborCardID(afterRemoving: "b", from: ["a", "b", "c"]), "c")
            XCTAssertEqual(LibraryViewModel.neighborCardID(afterRemoving: "c", from: ["a", "b", "c"]), "b")
            XCTAssertNil(LibraryViewModel.neighborCardID(afterRemoving: "a", from: ["a"]))

            await vm.toggleWatchlist(cardA, session: session)
            XCTAssertEqual(vm.libraryPayload?.watchlist.contains(where: { $0.id == "movie:tmdb:1" }), false)
            XCTAssertEqual(vm.activeMediaCards.map(\.id), ["movie:tmdb:3", "series:tmdb:4", "movie:tmdb:2"])
        }
    }

    @MainActor
    func testCanonicalSeriesRollupAndPaginationPreserving304() async throws {
        try await DiskSWRTestGate.shared.withLock { @MainActor in
            CatalogBrowseMemoryCache.shared.clear()
            await DiskSWRStore.clearAllAsync()
            defer { CatalogBrowseMemoryCache.shared.clear() }

            let series = TvMediaCard(
                itemId: "series:tmdb:100", mediaType: "series", ids: TvMediaIds(tmdb: 100),
                title: "Silo", episodeCode: "S01E01", nextUp: TvNextUpPointer(season: 1, episode: 1),
                progress: TvWatchProgress(season: 1, episode: 1, watched: false)
            )
            let updatedEp = series.applyingWatchedMutation(
                TvWatchedMutationResponse(ok: true, mediaType: "episode", tmdbId: 100, watched: true, season: 1, episode: 1, seriesWatched: false, watchedEpisodes: 1, totalEpisodes: 10, nextEpisode: TvWatchedNextEpisode(itemId: "episode:tmdb:100:s1:e2", season: 1, episode: 2, title: "Holston's Pick")),
                requestedWatched: true,
                targetedEpisode: true
            )
            XCTAssertFalse(updatedEp.isCardWatched)
            XCTAssertEqual(updatedEp.episodeCode, "S01E02")
            XCTAssertEqual(updatedEp.nextUp, TvNextUpPointer(season: 1, episode: 2))

            let host = "sprint3-rollup-\(UUID().uuidString.lowercased()).invalid"
            defer { LunaCoreMockURLProtocol.unregister(host: host) }
            let seenIfNoneMatch = CoreLockedBox<[String?]>([])
            let watchedStep = CoreLockedBox(0)
            let page1 = TvCatalogResponse(ok: true, mediaType: "series", title: "Serier", sort: "popular", localOnly: false, unwatchedOnly: true, page: 1, limit: 1, hasMore: true, items: [series])
            let page2Card = TvMediaCard(itemId: "series:tmdb:200", mediaType: "series", ids: TvMediaIds(tmdb: 200), title: "Dark")
            let page2 = TvCatalogResponse(ok: true, mediaType: "series", title: "Serier", sort: "popular", localOnly: false, unwatchedOnly: true, page: 2, limit: 1, hasMore: false, items: [page2Card])

            LunaCoreMockURLProtocol.register(host: host) { req in
                let url = try XCTUnwrap(req.url)
                if url.path == "/api/tv/v2/catalog/series" {
                    let q = url.query ?? ""
                    if q.contains("page=1") {
                        let inm = req.value(forHTTPHeaderField: "If-None-Match")
                        seenIfNoneMatch.withLock { $0.append(inm) }
                        if inm == "\"cat-p1\"" {
                            return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 304, httpVersion: nil, headerFields: nil)), Data())
                        }
                        return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "\"cat-p1\""])), try JSONEncoder().encode(page1))
                    }
                    return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), try JSONEncoder().encode(page2))
                }
                if url.path == "/api/tv/v2/watched" {
                    let step = watchedStep.withLock { s -> Int in s += 1; return s }
                    let bodyRes = step == 1
                        ? TvWatchedMutationResponse(ok: true, mediaType: "episode", tmdbId: 100, watched: true, season: 1, episode: 1, seriesWatched: false, nextEpisode: TvWatchedNextEpisode(itemId: "episode:tmdb:100:s1:e2", season: 1, episode: 2, title: "Next"))
                        : TvWatchedMutationResponse(ok: true, mediaType: "episode", tmdbId: 100, watched: true, season: 1, episode: 2, seriesWatched: true)
                    return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), try JSONEncoder().encode(bodyRes))
                }
                return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), Data(#"{"ok":true}"#.utf8))
            }

            let session = HomeEdgeTabSession(wireHost: host)
            let vm = CatalogBrowseViewModel(mediaType: "series", isRootTab: true, pageSize: 1)
            vm.unwatchedOnly = true
            await vm.handleActivation(session: session, isActive: true)
            await vm.loadNextPage(session: session)
            XCTAssertEqual(vm.items.map(\.id), ["series:tmdb:100", "series:tmdb:200"])

            // Refresh nonce triggers conditional GET (304) and preserves pages 1 + 2!
            session.homeRefreshNonce &+= 1
            vm.handleHomeRefreshNonceChange(session.catalogRefreshNonce, isActiveTab: true, session: session)
            for _ in 0..<50 where seenIfNoneMatch.withLock({ $0.count }) < 2 {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            XCTAssertEqual(seenIfNoneMatch.withLock { $0.last ?? nil }, "\"cat-p1\"")
            XCTAssertEqual(vm.items.map(\.id), ["series:tmdb:100", "series:tmdb:200"])

            // Episode watched keep series visible in unwatchedOnly when seriesWatched == false
            await vm.toggleWatched(series, session: session)
            XCTAssertEqual(vm.items.first?.id, "series:tmdb:100")
            XCTAssertEqual(vm.items.first?.episodeCode, "S01E02")
            // Series completed removes it from unwatchedOnly
            if let currentSeries = vm.items.first {
                await vm.toggleWatched(currentSeries, session: session)
            }
            XCTAssertEqual(vm.items.map(\.id), ["series:tmdb:200"])
        }
    }

    @MainActor
    func testBrowseLibraryPoliciesAndNilClientLoadingGuards() async {
        XCTAssertNil(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "popular-movies", sourceKind: "system_popular_movies"))
        XCTAssertNil(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "popular-series", sourceKind: "system_popular_series"))
        XCTAssertNil(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "row-cat", sourceKind: "catalog"))
        XCTAssertEqual(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "continue", sourceKind: "system_continue"), "Fjern fra pågående")
        XCTAssertEqual(CustomRowContextPolicy.removeActionTitle(explicitFlag: false, rowId: "custom:fav", sourceKind: "custom"), "Fjern fra listen")

        XCTAssertEqual(CatalogSortOption.defaultSortId, "popular")
        XCTAssertEqual(CatalogSortOption.label(for: "top_rated"), "Høyest vurdert")

        let nilSession = HomeEdgeTabSession(client: HomeEdgeMockClient())
        nilSession.client = nil

        let catalogVM = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
        XCTAssertTrue(catalogVM.isLoading)
        await catalogVM.loadFirstPage(session: nilSession)
        XCTAssertFalse(catalogVM.isLoading)

        let libraryVM = LibraryViewModel()
        XCTAssertTrue(libraryVM.isLoading)
        await libraryVM.loadLibrary(session: nilSession)
        XCTAssertFalse(libraryVM.isLoading)

        let watchedMovie = TvMediaCard(
            itemId: "movie:tmdb:550",
            mediaType: "movie",
            ids: TvMediaIds(tmdb: 550),
            title: "Fight Club",
            progress: TvWatchProgress(watched: true)
        )
        libraryVM.libraryPayload = TvLibraryResponse(
            ok: true,
            section: "watchlist",
            counts: TvLibraryCounts(watchlist: 1, localTotal: 0, localMovies: 0, localSeries: 0, nvme: 0, archive: 0, vfs: 0, customLists: 0, monitored: 0, watched: 1),
            watchlist: [watchedMovie],
            localItems: []
        )
        libraryVM.hideWatched = true
        XCTAssertTrue(libraryVM.activeMediaCards.isEmpty)
        XCTAssertTrue(libraryVM.hasItemsHiddenByWatchedFilter)
        libraryVM.hideWatched = false
        XCTAssertFalse(libraryVM.hasItemsHiddenByWatchedFilter)
        XCTAssertEqual(libraryVM.activeMediaCards.map(\.id), ["movie:tmdb:550"])
    }

    @MainActor
    func testCatalogNorskAndLogicAutoPaginationAndGenreModalCounts() async throws {
        let baseURL = try XCTUnwrap(URL(string: "http://norsk-and.local:8090"))
        let baseKey = CatalogBrowseViewModel.makeCacheKey(serverBaseURL: baseURL, mediaType: "movie", roomName: "Stua", hardwareProfile: "hdr10-512")
        XCTAssertEqual(baseKey, "http://norsk-and.local:8090#movie#all#popular#false#false#Stua#hdr10-512")
        XCTAssertEqual(CatalogBrowseViewModel.makeCacheKey(serverBaseURL: baseURL, mediaType: "movie", norskOnly: true, roomName: "Stua", hardwareProfile: "hdr10-512"), "\(baseKey)#norsk")

        let norsk1 = TvMediaCard(itemId: "movie:tmdb:10", mediaType: "movie", ids: TvMediaIds(tmdb: 10), title: "Norsk 1")
        let norsk2 = TvMediaCard(itemId: "movie:tmdb:11", mediaType: "movie", ids: TvMediaIds(tmdb: 11), title: "Norsk 2")
        let foreign = TvMediaCard(itemId: "movie:tmdb:12", mediaType: "movie", ids: TvMediaIds(tmdb: 12), title: "Foreign")
        let host = "norsk-and-\(UUID().uuidString.lowercased()).invalid"
        defer { LunaCoreMockURLProtocol.unregister(host: host); CatalogBrowseMemoryCache.shared.clear() }
        CatalogBrowseMemoryCache.shared.clear()
        let requestedQueryFlags = Mutex<[String]>([])
        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let genre = q.first(where: { $0.name == "genre" })?.value
            let norskFlag = q.first(where: { $0.name == "norsk" })?.value
            let page = Int(q.first(where: { $0.name == "page" })?.value ?? "1") ?? 1
            requestedQueryFlags.withLock { $0.append("\(genre ?? "nil"):norsk=\(norskFlag ?? "0"):p\(page)") }
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            let items: [TvMediaCard] = (genre == "drama" && norskFlag == "1") ? [norsk1, norsk2] : [norsk1, foreign]
            let payload = TvCatalogResponse(ok: true, mediaType: "movie", title: "Filmer", sort: "popular", localOnly: false, unwatchedOnly: false, page: page, limit: 60, hasMore: false, items: items)
            return (resp, try JSONEncoder().encode(payload))
        }
        let session = HomeEdgeTabSession(wireHost: host)
        let vm = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
        vm.selectedGenreSlug = "drama"; vm.selectedGenreLabel = "Drama"; vm.norskOnly = true
        XCTAssertTrue(vm.hasActiveFilters); XCTAssertEqual(vm.selectedGenreSlug, "drama")
        XCTAssertEqual(vm.headerTitle, "Norsk · Drama · Filmer")
        vm.genreCounts = ["stale": .init(count: 99, hasMore: false)]; vm.allGenresTitleCount = .init(count: 99, hasMore: false); vm.genreCountsScopeKey = "movie#false#false#false"
        await vm.loadGenreCountsIfNeeded(session: session)
        XCTAssertEqual(vm.allGenresTitleCount, .init(count: 2, hasMore: false)); XCTAssertNil(vm.genreCounts["stale"])
        await vm.loadFirstPage(forceNetwork: true, session: session)
        XCTAssertEqual(requestedQueryFlags.withLock { $0.last }, "drama:norsk=1:p1")
        XCTAssertEqual(vm.items.map(\.id), ["movie:tmdb:10", "movie:tmdb:11"])
        vm.norskOnly = false; XCTAssertEqual(vm.selectedGenreSlug, "drama") // independent toggle
        vm.resetFilters(); XCTAssertFalse(vm.norskOnly || vm.hasActiveFilters)
        XCTAssertEqual(CatalogBrowseViewModel.extractExplicitTotalCount(from: Data(#"{"total":42}"#.utf8)), 42)
        XCTAssertNil(CatalogBrowseViewModel.extractExplicitTotalCount(from: Data("{}".utf8)))
        let opts = CatalogBrowseViewModel.buildGenreModalOptions(from: PreviewMockFixtures.genreChips, counts: ["norsk": .init(count: 9, hasMore: false), "drama": .init(count: 4, hasMore: false), "krim": .init(count: 0, hasMore: false), "sci-fi": .init(count: 6, hasMore: true)])
        XCTAssertEqual(opts.map(\.chip.slug), ["sci-fi", "drama", "action", "komedie", "thriller"])
        XCTAssertEqual(opts.first?.countSubtitle, "6+ titler"); XCTAssertEqual(opts.dropFirst().first?.countSubtitle, "4 titler")
        let previewSession = HomeEdgeTabSession(wireHost: host); previewSession.client = PreviewMockFixtures.makeClient()
        let seriesVM = CatalogBrowseViewModel(mediaType: "series", isRootTab: true)
        await seriesVM.handleActivation(session: previewSession, isActive: true); await seriesVM.loadGenreCountsIfNeeded(session: previewSession)
        let seriesOpts = CatalogBrowseViewModel.buildGenreModalOptions(from: seriesVM.availableGenres, counts: seriesVM.genreCounts)
        XCTAssertFalse(seriesOpts.contains { $0.chip.slug == "norsk" || $0.chip.slug == "krim" })
        XCTAssertEqual(seriesOpts.first?.chip.slug, "drama")
        XCTAssertFalse(seriesVM.realGenres.contains { CatalogBrowseViewModel.isNorwegianGenreChip($0) })
        let libVM = LibraryViewModel()
        let m1 = TvMediaCard(itemId: "movie:tmdb:1", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "B", imdbRating: 7.0)
        let s1 = TvMediaCard(itemId: "series:tmdb:2", mediaType: "series", ids: TvMediaIds(tmdb: 2), title: "A", imdbRating: 9.0, progress: TvWatchProgress(positionSeconds: 100, durationSeconds: 100, percent: 100, watched: true))
        libVM.libraryPayload = TvLibraryResponse(ok: true, section: "watchlist", counts: TvLibraryCounts(watchlist: 2, localTotal: 0, nvme: 0, archive: 0, vfs: 0, customLists: 0), watchlist: [m1, s1], localItems: [])
        XCTAssertEqual(libVM.activeMediaCards.map(\.id), ["movie:tmdb:1", "series:tmdb:2"])
        libVM.watchlistSort = .rating; XCTAssertEqual(libVM.activeMediaCards.map(\.id), ["series:tmdb:2", "movie:tmdb:1"])
        libVM.hideWatched = true; XCTAssertEqual(libVM.activeMediaCards.map(\.id), ["movie:tmdb:1"])
        libVM.activeSection = .series; XCTAssertTrue(libVM.activeMediaCards.isEmpty)
    }
}
