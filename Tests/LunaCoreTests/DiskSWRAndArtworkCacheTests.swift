import Foundation
import LunaEngineCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LunaCore

final class DiskSWRAndArtworkCacheTests: XCTestCase {
    private static func makePaddedHomeData(roomName: String, marker: String, padLength: Int = 320) throws -> Data {
        let payload = TvHomeResponse(
            ok: true,
            roomName: roomName,
            hardwareProfile: "hdr10-512",
            rows: [TvShelfRow(rowId: "row-\(marker)", title: marker + "-" + String(repeating: "x", count: padLength), rowStyle: "poster", items: [])]
        )
        return try JSONEncoder().encode(payload)
    }

    // MARK: - DiskSWRStore Multi-Tab Persistence, Hostless Scope, Races & Corrupt Recovery

    func testDiskSWRStoreMultiTabPersistenceHostlessIsolationRacesAndCorruptRecovery() async throws {
        try await DiskSWRTestGate.shared.withLock {
            await DiskSWRStore.clearAllAsync()
            do {

            XCTAssertEqual(DiskSWRStore.defaultMaxBytes, 128 * 1024 * 1024)
            let host = "swr-core-\(UUID().uuidString.lowercased()).local"
            let homePayload = TvHomeResponse(
                ok: true,
                roomName: "Kjellerstua",
                hardwareProfile: "dv-fel-714",
                rows: [TvShelfRow(rowId: "popular-movies", title: "Populære filmer", rowStyle: "poster", items: [TvMediaCard(itemId: "movie:tmdb:550", mediaType: "movie", ids: TvMediaIds(tmdb: 550), title: "Fight Club")])]
            )
            let homeData = try JSONEncoder().encode(homePayload)
            let moviesPayload = TvCatalogResponse(
                ok: true, mediaType: "movie", title: "Filmer", sort: "popular", localOnly: false, unwatchedOnly: false,
                page: 1, limit: 24, hasMore: true,
                items: [TvMediaCard(itemId: "movie:tmdb:693134", mediaType: "movie", ids: TvMediaIds(tmdb: 693134), title: "Dune: Part Two")]
            )
            let seriesPayload = TvCatalogResponse(
                ok: true, mediaType: "series", title: "Serier", sort: "popular", localOnly: false, unwatchedOnly: false,
                page: 1, limit: 24, hasMore: false,
                items: [TvMediaCard(itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396), title: "Severance")]
            )
            let libraryListsPayload = TvLibraryResponse(
                ok: true, section: "lists",
                counts: TvLibraryCounts(watchlist: 1, localTotal: 2, localMovies: 1, localSeries: 1, nvme: 2, archive: 0, vfs: 0, customLists: 2, customListsCount: 2),
                watchlist: [], localItems: [],
                customLists: [TvLibraryCustomList(id: "custom:nordic", name: "Nordisk", itemCount: 5, browsePath: "/api/tv/v2/rows/custom%3Anordic")]
            )

            DiskSWRStore.saveHomeInBackground(rawPayloadData: homeData, etag: "\"home-etag\"", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", decodedPayload: homePayload)
            DiskSWRStore.saveCatalogInBackground(rawPayloadData: try JSONEncoder().encode(moviesPayload), etag: "\"movies-etag\"", kind: "movie", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", decodedPayload: moviesPayload)
            DiskSWRStore.saveCatalogInBackground(rawPayloadData: try JSONEncoder().encode(seriesPayload), etag: "\"series-etag\"", kind: "series", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", decodedPayload: seriesPayload)
            DiskSWRStore.saveLibraryInBackground(rawPayloadData: try JSONEncoder().encode(libraryListsPayload), etag: "\"lib-lists-etag\"", section: "lists", mediaType: "all", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", decodedPayload: libraryListsPayload)

            XCTAssertEqual(DiskSWRStore.memorySnapshot(serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")?.etag, "\"home-etag\"")
            XCTAssertEqual(DiskSWRStore.catalogMemorySnapshot(kind: "movie", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")?.etag, "\"movies-etag\"")
            XCTAssertEqual(DiskSWRStore.catalogMemorySnapshot(kind: "series", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")?.etag, "\"series-etag\"")
            XCTAssertEqual(DiskSWRStore.libraryMemorySnapshot(section: "lists", mediaType: "all", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")?.etag, "\"lib-lists-etag\"")
            XCTAssertNil(DiskSWRStore.memorySnapshot(serverHost: host, roomName: "Stua", hardwareProfile: "hdr10-512"))
            XCTAssertNil(DiskSWRStore.memorySnapshot(serverHost: "other-\(host)", roomName: "Kjellerstua", hardwareProfile: "dv-fel-714"))

            // Hostless saves stay isolated under fallback scope and never bleed into a fresh serverHost
            DiskSWRStore.saveHomeInBackground(rawPayloadData: homeData, etag: "\"legacy-etag\"", serverHost: nil, roomName: "Stua", hardwareProfile: "hdr10-512")
            await DiskSWRStore.drainPendingWrites()
            let diskBytesAfterSave = await DiskSWRStore.diskUsageBytesAsync()
            XCTAssertGreaterThan(diskBytesAfterSave, 0)

            DiskSWRStore.clearMemory()
            let freshHostHome = await DiskSWRStore.loadHomeAsync(serverHost: "fresh-\(UUID().uuidString).local", roomName: "Stua", hardwareProfile: "hdr10-512")
            let hostlessHome = await DiskSWRStore.loadHomeAsync(serverHost: nil, roomName: "Stua", hardwareProfile: "hdr10-512")
            let reloadedHome = await DiskSWRStore.loadHomeAsync(serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")
            let reloadedMovies = await DiskSWRStore.loadCatalogAsync(kind: "movie", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")
            let reloadedLibrary = await DiskSWRStore.loadLibraryAsync(section: "lists", mediaType: "all", serverHost: host, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")
            XCTAssertNil(freshHostHome)
            XCTAssertEqual(hostlessHome?.etag, "\"legacy-etag\"")
            XCTAssertEqual(reloadedHome?.payload.rows.first?.items.first?.title, "Fight Club")
            XCTAssertEqual(reloadedMovies?.payload.items.first?.title, "Dune: Part Two")
            XCTAssertEqual(reloadedLibrary?.payload.resolvedCustomLists.first?.name, "Nordisk")

            // 24-task concurrent memory reads & writes under mutex
            let raceHost = "swr-race-\(UUID().uuidString.lowercased()).local"
            await withTaskGroup(of: Void.self) { group in
                for idx in 0..<24 {
                    group.addTask {
                        DiskSWRStore.saveHomeInBackground(rawPayloadData: homeData, etag: "\"e-\(idx)\"", serverHost: raceHost, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", decodedPayload: homePayload)
                        _ = DiskSWRStore.memorySnapshot(serverHost: raceHost, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")
                    }
                }
            }
            XCTAssertEqual(DiskSWRStore.memorySnapshot(serverHost: raceHost, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")?.payload.roomName, "Kjellerstua")

            // Concurrent load + clearAllAsync never resurrects memory or disk files
            let catData = try JSONEncoder().encode(moviesPayload)
            for _ in 0..<4 {
                DiskSWRStore.saveHomeInBackground(rawPayloadData: homeData, etag: "\"h1\"", serverHost: raceHost, roomName: "Stua", hardwareProfile: "hdr10-512")
                DiskSWRStore.saveCatalogInBackground(rawPayloadData: catData, etag: "\"c1\"", kind: "movie", serverHost: raceHost, roomName: "Stua", hardwareProfile: "hdr10-512")
                await DiskSWRStore.drainPendingWrites()
                DiskSWRStore.clearMemory()

                await withTaskGroup(of: Void.self) { group in
                    group.addTask { _ = await DiskSWRStore.loadHomeAsync(serverHost: raceHost, roomName: "Stua", hardwareProfile: "hdr10-512") }
                    group.addTask { _ = await DiskSWRStore.loadCatalogAsync(kind: "movie", serverHost: raceHost, roomName: "Stua", hardwareProfile: "hdr10-512") }
                    group.addTask { await DiskSWRStore.clearAllAsync() }
                }
                XCTAssertNil(DiskSWRStore.memorySnapshot(serverHost: raceHost, roomName: "Stua", hardwareProfile: "hdr10-512"))
                XCTAssertNil(DiskSWRStore.catalogMemorySnapshot(kind: "movie", serverHost: raceHost, roomName: "Stua", hardwareProfile: "hdr10-512"))
                let bytesAfterClear = await DiskSWRStore.diskUsageBytesAsync()
                XCTAssertEqual(bytesAfterClear, 0)
            }

            // Corrupt 0-byte payload & broken .meta.json recovery
            let corruptHost = "swr-corrupt-\(UUID().uuidString.lowercased()).invalid"
            DiskSWRStore.saveHomeInBackground(rawPayloadData: homeData, etag: "\"h-ok\"", serverHost: corruptHost, roomName: "Stua", hardwareProfile: "hdr10-512")
            DiskSWRStore.saveCatalogInBackground(rawPayloadData: catData, etag: "\"c-ok\"", kind: "movie", serverHost: corruptHost, roomName: "Stua", hardwareProfile: "hdr10-512")
            await DiskSWRStore.drainPendingWrites()
            DiskSWRStore.clearMemory()

            let cachesBase = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let swrDir = cachesBase.appendingPathComponent("LunaV2/swr", isDirectory: true)
            var corruptHomePayloadURLs: [URL] = []
            var corruptHomeMetaURLs: [URL] = []
            var corruptCatalogMetaURLs: [URL] = []
            for file in try FileManager.default.contentsOfDirectory(at: swrDir, includingPropertiesForKeys: nil) {
                if file.lastPathComponent.hasPrefix("home-") && file.lastPathComponent.hasSuffix(".json") && !file.lastPathComponent.hasSuffix(".meta.json") {
                    try Data().write(to: file)
                    corruptHomePayloadURLs.append(file)
                    let metaSibling = swrDir.appendingPathComponent(file.deletingPathExtension().lastPathComponent + ".meta.json")
                    corruptHomeMetaURLs.append(metaSibling)
                }
                if file.lastPathComponent.hasPrefix("catalog-") && file.lastPathComponent.hasSuffix(".meta.json") {
                    try Data("{broken-meta".utf8).write(to: file)
                    corruptCatalogMetaURLs.append(file)
                }
            }
            let corruptHome = await DiskSWRStore.loadHomeAsync(serverHost: corruptHost, roomName: "Stua", hardwareProfile: "hdr10-512")
            XCTAssertNil(corruptHome)
            for url in corruptHomePayloadURLs + corruptHomeMetaURLs {
                XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            }
            let recoveredCat = await DiskSWRStore.loadCatalogAsync(kind: "movie", serverHost: corruptHost, roomName: "Stua", hardwareProfile: "hdr10-512")
            XCTAssertNotNil(recoveredCat)
            XCTAssertNil(recoveredCat?.etag)
            for url in corruptCatalogMetaURLs {
                XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            }

            await DiskSWRStore.clearAllAsync()
            } catch {
                await DiskSWRStore.clearAllAsync()
                throw error
            }
        }
    }

    func testDiskSWRStorageActorLRUPruningReadTouchAndOversizedProtection() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("luna-swr-actor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dA = try Self.makePaddedHomeData(roomName: "Stua", marker: "sA", padLength: 300)
        let dB = try Self.makePaddedHomeData(roomName: "Kjeller", marker: "sB", padLength: 300)
        let dC = try Self.makePaddedHomeData(roomName: "Kino", marker: "sC", padLength: 300)

        // Single-actor sub-hour read touch promotes home-a past home-b
        let actor = DiskSWRStorageActor(directoryURL: tempDir, maxBytes: 1_200)
        await actor.saveToDisk(rawPayloadData: dA, etag: "\"eA\"", baseName: "home-a")
        try await Task.sleep(nanoseconds: 20_000_000)
        await actor.saveToDisk(rawPayloadData: dB, etag: "\"eB\"", baseName: "home-b")
        try await Task.sleep(nanoseconds: 20_000_000)
        let hitA = await actor.loadFromDisk(baseName: "home-a", as: TvHomeResponse.self)
        XCTAssertEqual(hitA?.etag, "\"eA\"")

        try Data(#"{"etag":"\"orphan\""}"#.utf8).write(to: tempDir.appendingPathComponent("orphan.meta.json"))
        await actor.saveToDisk(rawPayloadData: dC, etag: "\"eC\"", baseName: "home-c")

        let files = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertTrue(files.contains("home-a.json"))
        XCTAssertTrue(files.contains("home-c.json"))
        XCTAssertFalse(files.contains("home-b.json"))
        XCTAssertFalse(files.contains("home-b.meta.json"))
        XCTAssertFalse(files.contains("orphan.meta.json"))

        // Oversized newly written file never self-deletes
        let hugeData = try Self.makePaddedHomeData(roomName: "Huge", marker: "H", padLength: 1_200)
        await actor.saveToDisk(rawPayloadData: hugeData, etag: "\"huge\"", baseName: "home-huge")
        let loadedHuge = await actor.loadFromDisk(baseName: "home-huge", as: TvHomeResponse.self)
        XCTAssertEqual(loadedHuge?.etag, "\"huge\"")

        // Corrupt .json deletes both .json and .meta.json; corrupt .meta.json deletes only .meta.json
        try Data("{bad-json".utf8).write(to: tempDir.appendingPathComponent("corrupt-both.json"))
        try Data(#"{"etag":"\"x\""}"#.utf8).write(to: tempDir.appendingPathComponent("corrupt-both.meta.json"))
        let corruptBothHit = await actor.loadFromDisk(baseName: "corrupt-both", as: TvHomeResponse.self)
        XCTAssertNil(corruptBothHit)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("corrupt-both.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("corrupt-both.meta.json").path))

        try dA.write(to: tempDir.appendingPathComponent("corrupt-meta.json"))
        try Data("{bad-meta".utf8).write(to: tempDir.appendingPathComponent("corrupt-meta.meta.json"))
        let recoveredActorHit = await actor.loadFromDisk(baseName: "corrupt-meta", as: TvHomeResponse.self)
        XCTAssertEqual(recoveredActorHit?.payload.roomName, "Stua")
        XCTAssertNil(recoveredActorHit?.etag)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("corrupt-meta.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("corrupt-meta.meta.json").path))
    }

    // MARK: - ArtworkSubjectKey, ArtworkDiskCache, ArtworkDecodeTargets & BlurHashDecoder

    func testArtworkSubjectKeyDiskCacheMigrationTrimPrefetchAndBlurHashDecoder() throws {
        let lanHttp = try XCTUnwrap(URL(string: "http://192.0.2.10:8090/api/tv/v2/img/card/tmdb/dune.jpg"))
        let lanHttps = try XCTUnwrap(URL(string: "https://lunacore.example.test:8920/api/tv/v2/img/backdrop4k/tmdb/dune.jpg"))
        let tmdbSmall = try XCTUnwrap(URL(string: "https://image.tmdb.org/t/p/w780/poster.jpg"))
        let tmdbOrig = try XCTUnwrap(URL(string: "https://image.tmdb.org/t/p/original/poster.jpg"))

        XCTAssertEqual(ArtworkSubjectKey.canonicalSubjectIdentity(for: lanHttp), "tvimg-landscape:tmdb/dune.jpg")
        XCTAssertEqual(ArtworkSubjectKey.canonicalSubjectIdentity(for: lanHttps), "tvimg-landscape:tmdb/dune.jpg")
        XCTAssertEqual(ArtworkSubjectKey.canonicalSubjectIdentity(for: tmdbSmall), ArtworkSubjectKey.canonicalSubjectIdentity(for: tmdbOrig))

        XCTAssertEqual(ArtworkDecodeTargets.posterCardMaxPixelSize, 820)
        XCTAssertEqual(ArtworkDecodeTargets.backdropCardMaxPixelSize, 1092)
        XCTAssertEqual(ArtworkDecodeTargets.episodeCardMaxPixelSize, 882)
        XCTAssertEqual(ArtworkDecodeTargets.detailHeroMaxPixelSize, 2560)

        // Legacy LunaV2/img -> Luna/img migration, read-touch LRU trim & 0-byte maxBytes=0 trim
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("luna-artdisk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let legacyDir = tempRoot.appendingPathComponent("LunaV2/img", isDirectory: true)
        let currentDir = tempRoot.appendingPathComponent("Luna/img", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        try Data("cached".utf8).write(to: legacyDir.appendingPathComponent("abc.img"))
        ArtworkDiskCache.migrateLegacyDirectory(from: legacyDir, to: currentDir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: currentDir.appendingPathComponent("abc.img").path))
        XCTAssertEqual(ArtworkDiskCache.diskFileURL(for: lanHttp, directoryURL: currentDir), ArtworkDiskCache.diskFileURL(for: lanHttp, directoryURL: currentDir))

        let trimDir = tempRoot.appendingPathComponent("trim", isDirectory: true)
        try FileManager.default.createDirectory(at: trimDir, withIntermediateDirectories: true)
        let oldTouched = trimDir.appendingPathComponent("old.img")
        let midUntouched = trimDir.appendingPathComponent("mid.img")
        try Data(repeating: 0xAB, count: 1024).write(to: oldTouched)
        try Data(repeating: 0xCD, count: 1024).write(to: midUntouched)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: oldTouched.path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_100)], ofItemAtPath: midUntouched.path)

        let tracker = DiskTouchTracker()
        let now = Date(timeIntervalSince1970: 1_700_005_000)
        XCTAssertTrue(ArtworkDiskCache.touchDiskFileIfNeeded(at: oldTouched, key: "k1", tracker: tracker, now: now))
        XCTAssertFalse(ArtworkDiskCache.touchDiskFileIfNeeded(at: oldTouched, key: "k1", tracker: tracker, now: now.addingTimeInterval(60)))
        ArtworkDiskCache.trimDiskCacheSynchronously(maxBytes: 1500, directoryURL: trimDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: oldTouched.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: midUntouched.path))

        try Data().write(to: trimDir.appendingPathComponent("zero.img"))
        ArtworkDiskCache.trimDiskCacheSynchronously(maxBytes: 0, directoryURL: trimDir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldTouched.path))

        // Prefetch artwork URL window
        let client = LunaCoreClient(
            baseURL: try XCTUnwrap(URL(string: "http://192.0.2.10:8090")),
            deviceID: "dev-1", deviceToken: "tok-1", allowSelfSignedLanTLS: false
        )
        let cards = [
            TvMediaCard(itemId: "m1", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "A", posterUrl: "https://image.tmdb.org/t/p/w342/a.jpg"),
            TvMediaCard(itemId: "m2", mediaType: "movie", ids: TvMediaIds(tmdb: 2), title: "B", backdropUrl: "https://image.tmdb.org/t/p/w780/bd2.jpg", cardBackdropUrl: "https://image.tmdb.org/t/p/w500/cb2.jpg"),
            TvMediaCard(itemId: "m3", mediaType: "movie", ids: TvMediaIds(tmdb: 3), title: "C", backdropUrl: "https://image.tmdb.org/t/p/w500/bd3.jpg"),
        ]
        XCTAssertEqual(
            ArtworkDiskCache.prefetchArtworkURLs(in: cards, afterIndex: 0, isBackdrop: false, window: 2, client: client).map(\.absoluteString),
            ["https://image.tmdb.org/t/p/w780/cb2.jpg", "https://image.tmdb.org/t/p/w780/bd3.jpg"]
        )

        // BlurHashDecoder valid pixels & malformed/non-finite inputs
        let validHash = "LEHV6nWB2yk8pyo0adR*.7kCMdnj"
        let valid = BlurHashDecoder.decodePixels(validHash, width: 32, height: 18, punch: 1.0)
        let punched = BlurHashDecoder.decodePixels(validHash, width: 32, height: 18, punch: 1.5)
        XCTAssertEqual(valid?.rgbaBytes.count, 32 * 18 * 4)
        XCTAssertNotEqual(valid?.rgbaBytes, punched?.rgbaBytes)
        XCTAssertEqual(BlurHashDecoder.makeCacheKey(validHash, width: 32, height: 18, punch: .nan), "\(validHash)#32x18#p100")
        XCTAssertEqual(BlurHashDecoder.makeCacheKey(validHash, width: 32, height: 18, punch: 1e30), "\(validHash)#32x18#p1000")
        XCTAssertEqual(BlurHashDecoder.makeCacheKey(validHash, width: 32, height: 18, punch: -5.0), "\(validHash)#32x18#p0")
        XCTAssertNil(BlurHashDecoder.decodePixels(nil))
        XCTAssertNil(BlurHashDecoder.decodePixels("short"))
        XCTAssertNil(BlurHashDecoder.decodePixels(validHash, width: 32, height: 18, punch: .nan))
        XCTAssertNil(BlurHashDecoder.decodePixels(validHash, width: 32, height: 18, punch: .infinity))
        XCTAssertNil(BlurHashDecoder.decodePixels(validHash, width: -4, height: 18))
        XCTAssertNil(BlurHashDecoder.decodePixels(validHash, width: 513, height: 18))
        XCTAssertNil(BlurHashDecoder.decodePixels("🎬🎬🎬🎬🎬🎬", width: 32, height: 18))
    }

    // MARK: - DeviceMemoryProfile, Prewarm Budgets & LRU Memory Caches

    func testDeviceMemoryProfileBudgetsAndLRUCaches() async throws {
        let gib: UInt64 = 1_073_741_824
        let mib: UInt64 = 1_048_576
        let profile = DeviceMemoryProfile(physicalMemoryBytes: 8 * gib, activeProcessorCount: 6)

        XCTAssertEqual(profile.artworkMemoryBytes, 640 * 1024 * 1024)
        XCTAssertEqual(profile.artworkMemoryCountLimit, 2_400)
        XCTAssertEqual(profile.artworkDiskMaxBytes, 2 * 1_073_741_824)
        XCTAssertEqual(profile.artworkDiskTrimWriteInterval, 128)
        XCTAssertEqual(profile.catalogCacheMaxEntries, 128)
        XCTAssertEqual(profile.libraryCacheMaxEntries, 72)
        XCTAssertEqual(profile.itemDetailCacheMaxEntries, 64)
        XCTAssertEqual(profile.scrollPrefetchCardWindow, 24)
        XCTAssertEqual(profile.playbackMemoryShedFloorBytes, 512 * 1024 * 1024)
        XCTAssertEqual(profile.sessionCacheByteBudget, Int(4 * gib))
        XCTAssertEqual(profile.sessionCacheFreeReserveBytes, Int(2 * gib))
        XCTAssertEqual(profile.sessionCacheMemoryReserveBytes, 1_024 * 1_048_576)
        XCTAssertTrue(profile.enableBackgroundCatalogMetadataWarmup)
        XCTAssertFalse(profile.retainsSessionCacheAfterStop)

        // A19 8 GB RAM / 128 GB NVMe: LunaRoomProfileResolver bounds 4 GiB session cache above 1,024 MiB RAM reserve
        func resolvedBuffer(
            availableMemoryBytes: UInt64,
            isFastLocalTier: Bool = true,
            isSameOrigin: Bool = true,
            serverMaxConcurrent: Int? = nil
        ) -> LunaRoomBufferPolicy {
            LunaRoomProfileResolver.resolve(
                LunaRoomProfileInput(
                    isFastLocalTier: isFastLocalTier,
                    isSameOrigin: isSameOrigin,
                    serverMaxConcurrentSourceRequests: serverMaxConcurrent,
                    availableMemoryBytes: availableMemoryBytes,
                    maxSessionCacheByteBudget: profile.sessionCacheByteBudget,
                    sessionCacheFreeReserveBytes: profile.sessionCacheFreeReserveBytes,
                    sessionCacheMemoryReserveBytes: profile.sessionCacheMemoryReserveBytes,
                    retainsSessionCacheAfterStop: profile.retainsSessionCacheAfterStop
                )
            ).bufferPolicy
        }
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 7 * gib).sessionCacheByteBudget, Int(4 * gib))
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 4 * gib).sessionCacheByteBudget, Int((4_096 - 1_024) * mib))
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 2_048 * mib).sessionCacheByteBudget, Int(1_024 * mib))
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 1_024 * mib).sessionCacheByteBudget, 0)
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 1_024 * mib + 1).sessionCacheByteBudget, 0)
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 1_024 * mib + 64 * mib - 1).sessionCacheByteBudget, 0)
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 1_024 * mib + 64 * mib).sessionCacheByteBudget, Int(64 * mib))
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 900 * mib).sessionCacheByteBudget, 0)
        XCTAssertEqual(DeviceHardwareCapabilities.resolvedAvailableMemoryBytes(procAvailableBytes: 0, physicalMemoryBytes: 8 * gib, fallbackToHalfPhysicalWhenZero: false), 0)
        XCTAssertEqual(DeviceHardwareCapabilities.resolvedAvailableMemoryBytes(procAvailableBytes: 0, physicalMemoryBytes: 8 * gib, fallbackToHalfPhysicalWhenZero: true), 4 * gib)

        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 2_000 * mib).forwardBufferSegments, 96)
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 900 * mib).forwardBufferSegments, 48)
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 2_000 * mib, isFastLocalTier: true, isSameOrigin: true, serverMaxConcurrent: 2).maxConcurrentSourceRequests, 8)
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 2_000 * mib, isFastLocalTier: false, isSameOrigin: true, serverMaxConcurrent: 2).maxConcurrentSourceRequests, 2)
        XCTAssertEqual(resolvedBuffer(availableMemoryBytes: 2_000 * mib, isFastLocalTier: true, isSameOrigin: true, serverMaxConcurrent: 1).maxConcurrentSourceRequests, 1)
        XCTAssertEqual(SideloadSafeStorage.currentAppVersionString(), "4.6.0")

        // PlaybackPrewarmBudgetPolicy
        XCTAssertTrue(PlaybackPrewarmBudgetPolicy.isFastLocalTier(source: "nvme", tier: "nvme"))
        XCTAssertFalse(PlaybackPrewarmBudgetPolicy.isFastLocalTier(source: "easynews", tier: "ssd"))
        XCTAssertFalse(PlaybackPrewarmBudgetPolicy.isFastLocalTier(source: "vfs", tier: "   "))
        XCTAssertEqual(PlaybackPrewarmBudgetPolicy.nextEpisodeByteBudget(source: "nvme", tier: "nvme", memoryProfile: profile, availableMemoryBytes: 2_000 * mib), 48 * 1024 * 1024)
        XCTAssertEqual(PlaybackPrewarmBudgetPolicy.nextEpisodeByteBudget(source: "vfs", tier: "vfs", memoryProfile: profile, availableMemoryBytes: 2_000 * mib), 24 * 1024 * 1024)
        XCTAssertEqual(PlaybackPrewarmBudgetPolicy.nextEpisodeByteBudget(source: "nvme", tier: "nvme", memoryProfile: profile, availableMemoryBytes: 800 * mib), 24 * 1024 * 1024)
        XCTAssertEqual(PlaybackPrewarmBudgetPolicy.nextEpisodeByteBudget(source: "vfs", tier: "vfs", memoryProfile: profile, availableMemoryBytes: 800 * mib), 12 * 1024 * 1024)
        XCTAssertEqual(PlaybackPrewarmBudgetPolicy.nextEpisodeByteBudget(source: "nvme", tier: "nvme", memoryProfile: profile, availableMemoryBytes: 400 * mib), 0)

        let blurCapacityProbe = ThreadSafeLRUMemoryCache<Int>(totalCostLimit: 12 * 1024 * 1024, countLimit: 1_500)
        for idx in 0..<1_505 {
            blurCapacityProbe.insert(idx, forKey: "bh-\(idx)", cost: 2_304)
        }
        XCTAssertEqual(blurCapacityProbe.count, 1_500)

        // BoundedLRUMemoryCache & ItemDetailMemoryCache
        let series95396 = try JSONDecoder().decode(
            TvItemDetail.self,
            from: Data(#"{"itemId":"series:tmdb:95396","mediaType":"series","ids":{"tmdb":95396},"title":"Severance","inWatchlist":true,"watched":false}"#.utf8)
        )
        let movie550 = try JSONDecoder().decode(
            TvItemDetail.self,
            from: Data(#"{"itemId":"movie:tmdb:550","mediaType":"movie","ids":{"tmdb":550},"title":"Fight Club","inWatchlist":false,"watched":false}"#.utf8)
        )
        let base = try XCTUnwrap(URL(string: "http://luna-cache.local:8090"))
        await MainActor.run {
            let bounded = BoundedLRUMemoryCache<Int>(maxEntries: 2)
            bounded.store(1, for: "a")
            bounded.store(2, for: "b")
            _ = bounded.snapshot(for: "a")
            bounded.store(3, for: "c")
            XCTAssertNil(bounded.snapshot(for: "b"))
            XCTAssertEqual(bounded.snapshot(for: "a"), 1)

            ItemDetailMemoryCache.shared.clear()
            let kSeries = ItemDetailMemoryCache.makeKey(baseURL: base, mediaType: "series", itemId: "series:tmdb:95396", roomName: "Stua", hardwareProfile: "hdr10-512")
            let kMovie = ItemDetailMemoryCache.makeKey(baseURL: base, mediaType: "movie", itemId: "movie:tmdb:550", roomName: "Stua", hardwareProfile: "hdr10-512")
            ItemDetailMemoryCache.shared.store(ItemDetailSnapshot(detail: series95396, refreshNonce: 1), for: kSeries)
            ItemDetailMemoryCache.shared.store(ItemDetailSnapshot(detail: movie550, refreshNonce: 1), for: kMovie)
            ItemDetailMemoryCache.invalidate(itemId: "episode:tmdb:95396:s1:e2", tmdbId: nil)
            XCTAssertNil(ItemDetailMemoryCache.shared.snapshot(for: kSeries))
            XCTAssertNotNil(ItemDetailMemoryCache.shared.snapshot(for: kMovie))
            ItemDetailMemoryCache.shared.clear()
        }

        // ThreadSafeLRUMemoryCache subjectBest recomputation & 16-worker concurrent stress
        let subjCache = ThreadSafeLRUMemoryCache<String>(totalCostLimit: 10_000, countLimit: 4)
        subjCache.insert("low-res", forKey: "poster#480", subjectKey: "tmdb:dune", cost: 10, qualityRank: 480)
        subjCache.insert("high-res", forKey: "poster#1280", subjectKey: "tmdb:dune", cost: 20, qualityRank: 1280)
        XCTAssertEqual(subjCache.bestImage(forSubjectKey: "tmdb:dune"), "high-res")
        subjCache.insert("downgraded", forKey: "poster#1280", subjectKey: "tmdb:dune", cost: 10, qualityRank: 200)
        XCTAssertEqual(subjCache.bestImage(forSubjectKey: "tmdb:dune"), "low-res")
        subjCache.insert("zero", forKey: "k0", cost: -5)
        XCTAssertGreaterThanOrEqual(subjCache.totalCost, 1)

        let stressCache = ThreadSafeLRUMemoryCache<Int>(totalCostLimit: 256, countLimit: 24)
        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<16 {
                group.addTask {
                    for iter in 0..<120 {
                        let key = "item-\((worker * 7 + iter) % 40)"
                        stressCache.insert(worker * 1000 + iter, forKey: key, subjectKey: "subj-\(iter % 8)", cost: ((iter % 5) + 1) * 8, qualityRank: 320 + iter)
                        _ = stressCache.image(forKey: key)
                        _ = stressCache.bestImage(forSubjectKey: "subj-\(iter % 8)")
                    }
                }
            }
        }
        XCTAssertLessThanOrEqual(stressCache.count, 24)
        XCTAssertLessThanOrEqual(stressCache.totalCost, 256)
    }

    // MARK: - InflightTaskCoalescer & GET vs POST Coalescing

    func testInflightTaskCoalescerDisambiguationCancellationAndGETvsPOST() async throws {
        let host = "coalesce-\(UUID().uuidString.lowercased()).invalid"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }

        struct ProbeA: Decodable, Sendable { let a: String }
        struct ProbeB: Decodable, Sendable { let b: Int }
        let getCount = CoreLockedBox(0)
        let postCount = CoreLockedBox(0)

        LunaCoreMockURLProtocol.register(host: host, background: true) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "\"v1\""]))
            if req.httpMethod == "GET" && url.path == "/api/tv/v2/bootstrap" {
                getCount.withLock { $0 += 1 }
                Thread.sleep(forTimeInterval: 0.04)
                return (resp, Data(#"{"ok":true,"device":{"deviceId":"d1","deviceName":"TV","roomName":"Stua","hardwareProfile":"hdr10-512"}}"#.utf8))
            }
            if req.httpMethod == "POST" && url.path == "/api/tv/v2/watchlist" {
                postCount.withLock { $0 += 1 }
                Thread.sleep(forTimeInterval: 0.02)
                return (resp, Data(#"{"ok":true}"#.utf8))
            }
            Thread.sleep(forTimeInterval: 0.03)
            return (resp, Data(#"{"a":"ok","b":42}"#.utf8))
        }

        let baseURL = try XCTUnwrap(URL(string: "https://\(host):8920"))
        let prod1 = LunaCoreClient(baseURL: baseURL, deviceID: "d", deviceToken: "t", allowSelfSignedLanTLS: true)
        let prod2 = LunaCoreClient(baseURL: baseURL, deviceID: "d", deviceToken: "t", allowSelfSignedLanTLS: true)
        XCTAssertTrue(prod1.inflightGETRequests === prod2.inflightGETRequests)

        let client = LunaCoreMockURLProtocol.makeClient(host: host)

        let bootstraps = try await withThrowingTaskGroup(of: TvBootstrapResponse.self) { group in
            for _ in 0..<6 {
                group.addTask { try await client.fetchBootstrap() }
            }
            var out: [TvBootstrapResponse] = []
            for try await item in group { out.append(item) }
            return out
        }
        XCTAssertEqual(bootstraps.count, 6)
        XCTAssertEqual(getCount.get(), 1)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for idx in 0..<4 {
                group.addTask {
                    try await client.setWatchlist(listed: idx.isMultiple(of: 2), mediaType: "movie", ids: TvMediaIds(tmdb: 550), title: "Fight Club", year: 1999)
                }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(postCount.get(), 4)

        // Response-type & ETag disambiguation
        async let resA: ProbeA = client.sendJSON(method: "GET", path: "/api/tv/v2/shared")
        async let resB: ProbeB = client.sendJSON(method: "GET", path: "/api/tv/v2/shared")
        let (a, b) = try await (resA, resB)
        XCTAssertEqual(a.a, "ok")
        XCTAssertEqual(b.b, 42)

        async let c1: ConditionalHTTPResult<ProbeA> = client.sendConditionalGET(path: "/api/tv/v2/shared", ifNoneMatch: "\"e1\"")
        async let c2: ConditionalHTTPResult<ProbeA> = client.sendConditionalGET(path: "/api/tv/v2/shared", ifNoneMatch: "\"e2\"")
        _ = try await (c1, c2)

        // Direct InflightTaskCoalescer waiter-cancellation isolation & last-waiter cancellation
        let coalescer = InflightTaskCoalescer<String, String>()
        let underlyingCancelled = CoreLockedBox(false)
        let startedGate = CoreLockedBox(false)

        let survivor = Task {
            try await coalescer.coalesce(key: "shared-key") {
                startedGate.set(true)
                do {
                    try await Task.sleep(nanoseconds: 80_000_000)
                    return "ok"
                } catch {
                    underlyingCancelled.set(true)
                    throw error
                }
            }
        }
        while !startedGate.get() { try await Task.sleep(nanoseconds: 2_000_000) }
        let cancelledWaiter = Task { try await coalescer.coalesce(key: "shared-key") { "bad" } }
        try await Task.sleep(nanoseconds: 8_000_000)
        cancelledWaiter.cancel()
        if case .success = await cancelledWaiter.result { XCTFail("Expected cancellation") }
        let survived = try await survivor.value
        XCTAssertEqual(survived.value, "ok")
        XCTAssertFalse(underlyingCancelled.get())
        XCTAssertEqual(coalescer.inflightCount, 0)

        let lastCancelObserved = CoreLockedBox(false)
        let ephemeralStarted = CoreLockedBox(false)
        let waiterA = Task {
            try await coalescer.coalesce(key: "ephemeral") {
                ephemeralStarted.set(true)
                do {
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                    return "7"
                } catch {
                    lastCancelObserved.set(true)
                    throw error
                }
            }
        }
        while !ephemeralStarted.get() { try await Task.sleep(nanoseconds: 2_000_000) }
        let waiterB = Task { try await coalescer.coalesce(key: "ephemeral") { "8" } }
        try await Task.sleep(nanoseconds: 8_000_000)
        waiterA.cancel()
        try await Task.sleep(nanoseconds: 12_000_000)
        XCTAssertFalse(lastCancelObserved.get())
        waiterB.cancel()
        _ = await waiterA.result
        _ = await waiterB.result
        for _ in 0..<50 where !lastCancelObserved.get() {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(lastCancelObserved.get())
        XCTAssertEqual(coalescer.inflightCount, 0)

        XCTAssertTrue(LunaCoreError.isCancellation(CancellationError()))
        XCTAssertTrue(LunaCoreError.isCancellation(URLError(.cancelled)))
        XCTAssertFalse(LunaCoreError.isCancellation(URLError(.timedOut)))
        XCTAssertFalse(LunaCoreError.isCancellation(LunaCoreError.unauthorized))
    }

    func testMemoryTierScalingBackdropTargetAndScopedDiskSWRClear() async throws {
        let gib: UInt64 = 1_073_741_824
        let tier8 = DeviceMemoryProfile(physicalMemoryBytes: 8 * gib, activeProcessorCount: 6)
        let tier4 = DeviceMemoryProfile(physicalMemoryBytes: 4 * gib, activeProcessorCount: 6)
        let tier2 = DeviceMemoryProfile(physicalMemoryBytes: 2 * gib, activeProcessorCount: 4)
        XCTAssertEqual(tier8.artworkMemoryBytes, 640 * 1024 * 1024)
        XCTAssertEqual(tier8.artworkMemoryCountLimit, 2_400)
        XCTAssertEqual(tier4.artworkMemoryBytes, 320 * 1024 * 1024)
        XCTAssertEqual(tier4.artworkMemoryCountLimit, 1_200)
        XCTAssertEqual(tier2.artworkMemoryBytes, 192 * 1024 * 1024)
        XCTAssertEqual(tier2.artworkMemoryCountLimit, 720)

        let cardURL = try XCTUnwrap(URL(string: "https://lunacore.example.test:8920/api/tv/v2/img/card/tmdb/dune.jpg"))
        let hero4KURL = try XCTUnwrap(URL(string: "https://lunacore.example.test:8920/api/tv/v2/img/backdrop4k/tmdb/dune.jpg"))
        let tmdb780 = try XCTUnwrap(URL(string: "https://image.tmdb.org/t/p/w780/dune.jpg"))
        XCTAssertEqual(LunaCoreClient.upgradeArtworkURL(cardURL, target: .backdrop).path, "/api/tv/v2/img/backdrop/tmdb/dune.jpg")
        XCTAssertEqual(LunaCoreClient.upgradeArtworkURL(hero4KURL, target: .backdrop).path, "/api/tv/v2/img/backdrop/tmdb/dune.jpg")
        XCTAssertEqual(LunaCoreClient.upgradeArtworkURL(tmdb780, target: .backdrop).path, "/t/p/w1280/dune.jpg")

        await DiskSWRTestGate.shared.withLock {
            await DiskSWRStore.clearAllAsync()
            let scopedHost = "swr-prefix-\(UUID().uuidString.lowercased()).local"
            let homePayload = TvHomeResponse(ok: true, roomName: "Stua", hardwareProfile: "hdr10-512", rows: [])
            let catPayload = TvCatalogResponse(ok: true, mediaType: "movie", title: "Filmer", sort: "popular", localOnly: false, unwatchedOnly: false, page: 1, limit: 48, hasMore: false, items: [])
            DiskSWRStore.saveHomeInBackground(rawPayloadData: Data(), etag: "\"h\"", serverHost: scopedHost, roomName: "Stua", hardwareProfile: "hdr10-512", decodedPayload: homePayload)
            DiskSWRStore.saveCatalogInBackground(rawPayloadData: Data(), etag: "\"c\"", kind: "movie", serverHost: scopedHost, roomName: "Stua", hardwareProfile: "hdr10-512", decodedPayload: catPayload)
            XCTAssertNotNil(DiskSWRStore.memorySnapshot(serverHost: scopedHost, roomName: "Stua", hardwareProfile: "hdr10-512"))
            XCTAssertNotNil(DiskSWRStore.catalogMemorySnapshot(kind: "movie", serverHost: scopedHost, roomName: "Stua", hardwareProfile: "hdr10-512"))
            DiskSWRStore.clearMemory(matchingPrefix: "catalog-")
            XCTAssertNil(DiskSWRStore.catalogMemorySnapshot(kind: "movie", serverHost: scopedHost, roomName: "Stua", hardwareProfile: "hdr10-512"))
            XCTAssertNotNil(DiskSWRStore.memorySnapshot(serverHost: scopedHost, roomName: "Stua", hardwareProfile: "hdr10-512"))
            await DiskSWRStore.drainPendingWrites()
            await DiskSWRStore.clearAllAsync()
        }
    }

    func testStaleDiskLoadDoesNotOverwriteFreshRAMAndScheduleClearSerializes() async throws {
        XCTAssertTrue(ArtworkSubjectKey.candidateCachedPixelSizes.contains(2560))
        XCTAssertTrue(ArtworkSubjectKey.candidateCachedPixelSizes.contains(180))
        try await DiskSWRTestGate.shared.withLock {
            await DiskSWRStore.clearAllAsync()
            let host = "swr-race-\(UUID().uuidString.lowercased()).local"
            let oldHome = TvHomeResponse(ok: true, roomName: "Stua", hardwareProfile: "hdr10-512", rows: [])
            let freshHome = TvHomeResponse(ok: true, roomName: "Stua", hardwareProfile: "hdr10-512", rows: [])
            let rawOld = try JSONEncoder().encode(oldHome)
            let rawFresh = try JSONEncoder().encode(freshHome)
            DiskSWRStore.saveHomeInBackground(rawPayloadData: rawOld, etag: "\"old\"", serverHost: host, roomName: "Stua", hardwareProfile: "hdr10-512", decodedPayload: oldHome)
            await DiskSWRStore.drainPendingWrites()
            DiskSWRStore.clearMemory()

            async let staleDiskRead = DiskSWRStore.loadHomeAsync(serverHost: host, roomName: "Stua", hardwareProfile: "hdr10-512")
            DiskSWRStore.saveHomeInBackground(rawPayloadData: rawFresh, etag: "\"fresh\"", serverHost: host, roomName: "Stua", hardwareProfile: "hdr10-512", decodedPayload: freshHome)
            _ = await staleDiskRead
            XCTAssertEqual(DiskSWRStore.memorySnapshot(serverHost: host, roomName: "Stua", hardwareProfile: "hdr10-512")?.etag, "\"fresh\"")

            DiskSWRStore.scheduleClearAll()
            DiskSWRStore.saveHomeInBackground(rawPayloadData: rawFresh, etag: "\"post-clear\"", serverHost: host, roomName: "Stua", hardwareProfile: "hdr10-512", decodedPayload: freshHome)
            await DiskSWRStore.drainPendingWrites()
            DiskSWRStore.clearMemory()
            let postClearDisk = await DiskSWRStore.loadHomeAsync(serverHost: host, roomName: "Stua", hardwareProfile: "hdr10-512")
            XCTAssertEqual(postClearDisk?.etag, "\"post-clear\"")
            await DiskSWRStore.clearAllAsync()
        }
    }
}
