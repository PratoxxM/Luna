import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LunaCore

private final class StubSyncTransport: OfflineSyncTransport, @unchecked Sendable {
    private let lock = CoreLockedBox<Int>(0)
    var handler: @Sendable ([OfflineProgressEvent], Int) async throws -> OfflineSyncBatchResponse

    init(handler: @escaping @Sendable ([OfflineProgressEvent], Int) async throws -> OfflineSyncBatchResponse) {
        self.handler = handler
    }

    func syncOfflineProgressBatch(_ events: [OfflineProgressEvent]) async throws -> OfflineSyncBatchResponse {
        let callIndex = lock.withLock { count in
            let current = count
            count += 1
            return current
        }
        return try await handler(events, callIndex)
    }
}

final class OfflineDownloadAndSyncTests: XCTestCase {
    func testManifestAndResolveResponseRoundTrip() throws {
        let json = """
        {
          "ok": true,
          "downloadUrl": "/api/offline/stream/abcdef0123456789abcdef0123456789abcdef0123456789",
          "tokenExpiresAt": "2026-12-21T22:00:00.000Z",
          "sourceId": "cand-oled-4k",
          "etag": "\\"1a2b-3c4d\\"",
          "filename": "Dune (2021).mkv",
          "sizeBytes": 16106127360,
          "qualityProfile": "oled_hdr",
          "qualitySummary": "2160p · HEVC · DV P8.1 · NVMe",
          "sourceTier": "nvme",
          "mediaMetadata": {
            "itemId": "movie:tmdb:438631",
            "mediaType": "movie",
            "tmdbId": 438631,
            "imdbId": "tt1160419",
            "title": "Dune",
            "year": 2021,
            "runtimeSeconds": 9300,
            "posterUrl": "/api/tv/v2/img/poster/tmdb/dune.jpg",
            "backdropUrl": "/api/tv/v2/img/backdrop/tmdb/dune-bg.jpg",
            "chapters": [
              { "index": 0, "id": "ch-0", "title": "Intro", "startSeconds": 0, "endSeconds": 110, "kind": "intro" }
            ]
          },
          "subtitles": [
            { "index": 0, "lang": "nob", "label": "Norsk", "filename": "Dune.nob.srt", "downloadUrl": "/api/offline/stream/abcdef/subtitles/0" }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(OfflineResolveResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.qualityProfile, .oledHdr)
        XCTAssertEqual(decoded.sourceId, "cand-oled-4k")
        XCTAssertEqual(decoded.mediaMetadata.chapters.count, 1)
        XCTAssertEqual(decoded.mediaMetadata.chapters[0].kind, "intro")
        XCTAssertEqual(decoded.subtitles.count, 1)

        var manifest = OfflineDownloadManifest(from: decoded, downloadId: "dl-test-1")
        manifest.status = .completed
        manifest.bytesDownloaded = manifest.sizeBytes
        let encoded = try JSONEncoder().encode(manifest)
        let roundTripped = try JSONDecoder().decode(OfflineDownloadManifest.self, from: encoded)
        XCTAssertEqual(roundTripped, manifest)
        XCTAssertEqual(roundTripped.progressFraction, 1.0)
        XCTAssertEqual(roundTripped.localVideoFilename, "video.mkv")
    }

    @MainActor
    func testProgressQueueCoalescesThrottlesPersistsAndAppliesStaleServerTruth() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("luna-offline-queue-\(UUID().uuidString.lowercased())")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let queueURL = tmpDir.appendingPathComponent("progress-queue.json")

        let movieMeta = OfflineMediaMetadata(
            itemId: "movie:tmdb:603",
            mediaType: "movie",
            tmdbId: 603,
            title: "The Matrix",
            runtimeSeconds: 3600
        )
        let epMeta = OfflineMediaMetadata(
            itemId: "episode:tmdb:95396:s1:e2",
            mediaType: "episode",
            tmdbId: 95396,
            title: "Half Loop",
            seriesTitle: "Severance",
            season: 1,
            episode: 2,
            runtimeSeconds: 3000
        )

        let t0 = Date(timeIntervalSince1970: 1_766_300_000)
        let queue = OfflineProgressQueue(storageURL: queueURL)

        let first = queue.recordProgress(
            metadata: movieMeta,
            positionSeconds: 120,
            durationSeconds: 3600,
            isPeriodic: true,
            now: t0
        )
        XCTAssertNotNil(first)

        // Periodic sample inside 30s window is skipped
        let throttled = queue.recordProgress(
            metadata: movieMeta,
            positionSeconds: 135,
            durationSeconds: 3600,
            isPeriodic: true,
            now: t0.addingTimeInterval(15)
        )
        XCTAssertNil(throttled)

        // Coalesces on same key at >= 30s
        let second = queue.recordProgress(
            metadata: movieMeta,
            positionSeconds: 300,
            durationSeconds: 3600,
            isPeriodic: true,
            now: t0.addingTimeInterval(31)
        )
        XCTAssertNotNil(second)
        XCTAssertEqual(queue.pendingCount, 1)
        XCTAssertEqual(queue.localProgress(for: movieMeta)?.positionSeconds, 300)

        // >= 90% auto-marks completed
        let epEvent = queue.recordProgress(
            metadata: epMeta,
            positionSeconds: 2750,
            durationSeconds: 3000,
            now: t0.addingTimeInterval(60)
        )
        XCTAssertEqual(epEvent?.completed, true)
        XCTAssertEqual(queue.pendingCount, 2)

        // Disk reload preserves state
        let reloaded = OfflineProgressQueue(storageURL: queueURL)
        XCTAssertEqual(reloaded.pendingCount, 2)
        XCTAssertEqual(reloaded.localProgress(for: epMeta)?.completed, true)

        // Apply mixed sync response: movie is skipped_stale, episode is applied
        let batch = reloaded.batchForSync()
        let movieSent = try XCTUnwrap(batch.first { $0.mediaType == "movie" })
        let epSent = try XCTUnwrap(batch.first { $0.mediaType == "episode" })

        reloaded.applySyncResponse(
            OfflineSyncBatchResponse(
                appliedCount: 1,
                skippedStaleCount: 1,
                results: [
                    OfflineSyncResultItem(
                        index: 0,
                        eventId: movieSent.eventId,
                        key: movieSent.key,
                        status: "skipped_stale",
                        serverUpdatedAt: OfflineDateCodec.format(t0.addingTimeInterval(120)),
                        serverPositionSeconds: 1850,
                        serverDurationSeconds: 3600,
                        serverCompleted: false
                    ),
                    OfflineSyncResultItem(
                        index: 1,
                        eventId: epSent.eventId,
                        key: epSent.key,
                        status: "applied",
                        completed: true
                    ),
                ]
            ),
            sentEvents: batch
        )
        XCTAssertEqual(reloaded.pendingCount, 0)
        XCTAssertEqual(reloaded.localProgress(for: movieMeta)?.positionSeconds, 1850)
        XCTAssertEqual(reloaded.localProgress(for: epMeta)?.completed, true)
    }

    @MainActor
    func testMergeIntoContinueWatchingBuildsAirplaneShelfAndMergesOnlineRow() {
        let epMeta = OfflineMediaMetadata(
            itemId: "episode:tmdb:95396:s1:e1",
            mediaType: "episode",
            tmdbId: 95396,
            title: "Good News About Hell",
            seriesTitle: "Severance",
            season: 1,
            episode: 1,
            runtimeSeconds: 3000
        )
        var manifest = OfflineDownloadManifest(
            downloadId: "dl-ep-1",
            status: .completed,
            downloadUrl: "/api/offline/stream/tok",
            tokenExpiresAt: "2026-12-22T00:00:00.000Z",
            sourceId: "src-1",
            etag: "\"abc\"",
            filename: "Severance - S01E01.mkv",
            sizeBytes: 2_000_000_000,
            bytesDownloaded: 2_000_000_000,
            qualityProfile: .travel,
            qualitySummary: "1080p · HEVC",
            sourceTier: "nvme",
            mediaMetadata: epMeta
        )
        manifest.status = .completed

        let localEv = OfflineProgressEvent(
            mediaType: "episode",
            tmdbId: 95396,
            title: "Good News About Hell",
            seriesTitle: "Severance",
            season: 1,
            episode: 1,
            positionSeconds: 900,
            durationSeconds: 3000
        )

        // Airplane mode (no server rows)
        let offlineRows = OfflineProgressQueue.mergeIntoContinueWatching(
            serverRows: [],
            localProgress: [localEv],
            downloadedManifests: [manifest]
        )
        XCTAssertEqual(offlineRows.count, 1)
        XCTAssertEqual(offlineRows[0].rowId, "medialogg-continue")
        XCTAssertEqual(offlineRows[0].items.count, 1)
        XCTAssertEqual(offlineRows[0].items[0].origin, "offline")
        XCTAssertEqual(offlineRows[0].items[0].progress?.positionSeconds, 900)

        // Online merge updates existing card progress
        let serverRow = TvShelfRow(
            rowId: "medialogg-continue",
            title: "Fortsett å se",
            rowStyle: "backdrop",
            items: [
                TvMediaCard(
                    itemId: "series:tmdb:95396",
                    mediaType: "series",
                    ids: TvMediaIds(tmdb: 95396),
                    title: "Severance",
                    progress: TvWatchProgress(positionSeconds: 300, durationSeconds: 3000, percent: 10, season: 1, episode: 1, watched: false)
                ),
            ]
        )
        let merged = OfflineProgressQueue.mergeIntoContinueWatching(
            serverRows: [serverRow],
            localProgress: [localEv],
            downloadedManifests: [manifest]
        )
        XCTAssertEqual(merged[0].items.count, 1)
        XCTAssertEqual(merged[0].items[0].progress?.positionSeconds, 900)
    }

    @MainActor
    func testSyncCoordinatorDrainsMultipleBatchesAndHandlesUnreachableAndUnauthorized() async {
        let queue = OfflineProgressQueue()
        for idx in 1...105 {
            queue.enqueue(
                OfflineProgressEvent(
                    mediaType: "movie",
                    tmdbId: idx,
                    title: "Movie \(idx)",
                    positionSeconds: 600,
                    durationSeconds: 3600
                )
            )
        }
        XCTAssertEqual(queue.pendingCount, 105)

        let coordinator = OfflineSyncCoordinator(queue: queue)
        let didSyncCount = CoreLockedBox(0)
        coordinator.onDidSyncApplied = {
            didSyncCount.withLock { $0 += 1 }
        }

        // First unreachable attempt preserves queue and marks unreachable
        let offlineTransport = StubSyncTransport { _, _ in
            throw URLError(.notConnectedToInternet)
        }
        let offlineApplied = await coordinator.flushIfPossible(transport: offlineTransport)
        XCTAssertEqual(offlineApplied, 0)
        XCTAssertFalse(coordinator.isServerReachable)
        XCTAssertEqual(queue.pendingCount, 105)

        // Online transport drains 100 then 5
        let batchSizes = CoreLockedBox<[Int]>([])
        let onlineTransport = StubSyncTransport { events, _ in
            batchSizes.withLock { $0.append(events.count) }
            return OfflineSyncBatchResponse(
                appliedCount: events.count,
                skippedStaleCount: 0,
                results: events.enumerated().map { idx, ev in
                    OfflineSyncResultItem(index: idx, eventId: ev.eventId, key: ev.key, status: "applied")
                }
            )
        }
        let applied = await coordinator.flushIfPossible(transport: onlineTransport)
        XCTAssertEqual(applied, 105)
        XCTAssertTrue(coordinator.isServerReachable)
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertEqual(batchSizes.get(), [100, 5])
        XCTAssertEqual(didSyncCount.get(), 1)

        // An answer that settles none of the sent events must not send the same batch forever
        queue.enqueue(
            OfflineProgressEvent(mediaType: "movie", tmdbId: 998, title: "Unsettled", positionSeconds: 500, durationSeconds: 3600)
        )
        let unsettledCalls = CoreLockedBox(0)
        let unsettledTransport = StubSyncTransport { _, _ in
            let calls = unsettledCalls.withLock { $0 += 1; return $0 }
            guard calls < 5 else { throw LunaCoreError.serverMessage(500, "HTTP 500") }
            return OfflineSyncBatchResponse(
                appliedCount: 0,
                skippedStaleCount: 0,
                results: [OfflineSyncResultItem(index: 0, eventId: "unknown", key: "unknown", status: "applied")]
            )
        }
        _ = await coordinator.flushIfPossible(transport: unsettledTransport)
        XCTAssertEqual(unsettledCalls.get(), 1)
        XCTAssertEqual(queue.pendingCount, 1)
        _ = await coordinator.flushIfPossible(
            transport: StubSyncTransport { _, _ in throw LunaCoreError.serverMessage(500, "HTTP 500") }
        )
        XCTAssertEqual(coordinator.lastSyncError, "Kunne ikke nå LunaCore akkurat nå. Prøv igjen om litt.")
        _ = await coordinator.flushIfPossible(transport: onlineTransport)
        XCTAssertEqual(queue.pendingCount, 0)

        // Unauthorized triggers callback without deleting queued item
        queue.enqueue(
            OfflineProgressEvent(mediaType: "movie", tmdbId: 999, title: "Auth Test", positionSeconds: 500, durationSeconds: 3600)
        )
        let unauthCount = CoreLockedBox(0)
        coordinator.onUnauthorized = { unauthCount.withLock { $0 += 1 } }
        let unauthTransport = StubSyncTransport { _, _ in throw LunaCoreError.unauthorized }
        let unauthApplied = await coordinator.flushIfPossible(transport: unauthTransport)
        XCTAssertEqual(unauthApplied, 0)
        XCTAssertEqual(unauthCount.get(), 1)
        XCTAssertEqual(queue.pendingCount, 1)
    }

    func testLunaCoreClientOfflineWirePayloads() async throws {
        let host = "offline-wire-\(UUID().uuidString.lowercased()).local"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }

        let resolveJSON = """
        {
          "ok": true,
          "downloadUrl": "/api/offline/stream/111122223333444455556666777788889999aaaabbbbcccc",
          "tokenExpiresAt": "2026-12-21T22:00:00.000Z",
          "sourceId": "cand-renew-1",
          "etag": "\\"dead-beef\\"",
          "filename": "Movie (2024).mkv",
          "sizeBytes": 12000000000,
          "qualityProfile": "oled_hdr",
          "qualitySummary": "2160p · HEVC · HDR10 · NVMe",
          "sourceTier": "nvme",
          "mediaMetadata": {
            "itemId": "movie:tmdb:555",
            "mediaType": "movie",
            "tmdbId": 555,
            "title": "Movie",
            "chapters": []
          },
          "subtitles": []
        }
        """
        let syncJSON = """
        {
          "ok": true,
          "appliedCount": 1,
          "skippedStaleCount": 0,
          "results": [{ "index": 0, "eventId": "ev-1", "key": "movie:555", "status": "applied" }]
        }
        """

        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = req.url!
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            if url.path == "/api/tv/v2/offline/resolve" {
                let body = LunaCoreMockURLProtocol.bodyString(for: req)
                XCTAssertTrue(body.contains("\"oled_hdr\""))
                XCTAssertTrue(body.contains("\"cand-renew-1\""))
                return (resp, Data(resolveJSON.utf8))
            }
            if url.path == "/api/tv/v2/playback/offline-sync" {
                let body = LunaCoreMockURLProtocol.bodyString(for: req)
                XCTAssertTrue(body.contains("\"ev-1\""))
                return (resp, Data(syncJSON.utf8))
            }
            return (resp, Data("{}".utf8))
        }

        let client = LunaCoreMockURLProtocol.makeClient(host: host)
        let resolved = try await client.resolveOfflineDownload(
            itemId: "movie:tmdb:555",
            mediaType: "movie",
            tmdbId: 555,
            qualityProfile: .oledHdr,
            sourceId: "cand-renew-1"
        )
        XCTAssertEqual(resolved.qualityProfile, .oledHdr)
        XCTAssertEqual(resolved.sourceId, "cand-renew-1")

        let syncRes = try await client.syncOfflineProgressBatch([
            OfflineProgressEvent(
                eventId: "ev-1",
                mediaType: "movie",
                tmdbId: 555,
                title: "Movie",
                positionSeconds: 900,
                durationSeconds: 3600
            ),
        ])
        XCTAssertEqual(syncRes.appliedCount, 1)
    }

    func testDownloadPolicyFailuresQueueSpaceAndIntegrity() {
        let episodes = [3, 1, 2].map {
            TvEpisodeCard(itemId: "e\($0)", seasonNumber: 1, episodeNumber: $0, title: "E\($0)", watched: $0 == 1)
        }
        let pick = { (count: Int?) in
            OfflineDownloadPolicy.nextEpisodesToDownload(episodes, count: count) { $0.itemId == "e3" }.map(\.itemId)
        }
        XCTAssertEqual(pick(nil), ["e2"])
        XCTAssertEqual(pick(0), [])
        XCTAssertFalse(OfflineDownloadPolicy.isVisibleProgressChange(previousBytes: 100, newBytes: 105, totalBytes: 1_000))
        XCTAssertTrue(OfflineDownloadPolicy.isVisibleProgressChange(previousBytes: 100, newBytes: 110, totalBytes: 1_000))
        XCTAssertFalse(OfflineDownloadPolicy.isVisibleProgressChange(previousBytes: 0, newBytes: 4_000_000, totalBytes: 0))
        func action(_ status: Int?, _ code: URLError.Code? = nil, retry: TimeInterval? = nil) -> OfflineDownloadFailureAction {
            OfflineDownloadPolicy.failureAction(httpStatus: status, retryAfterSeconds: retry, urlErrorCode: code?.rawValue)
        }
        XCTAssertEqual(action(410), .renewLink)
        XCTAssertEqual(OfflineDownloadPolicy.failureMessage(httpStatus: 503), "LunaCore er opptatt. Prøver igjen om litt.")
        XCTAssertEqual(action(404), .renewLink, "A restarted server forgets its links")
        XCTAssertEqual(action(429, retry: 7), .retryAfter(7))
        XCTAssertEqual(action(503), .retryAfter(OfflineDownloadPolicy.defaultRetryDelaySeconds))
        XCTAssertEqual(action(500), .fail)
        XCTAssertEqual(action(nil, .cancelled), .ignore)
        XCTAssertEqual(action(206, .networkConnectionLost), .waitForNetwork)
        XCTAssertEqual(action(nil, .cannotWriteToFile), .fail)

        XCTAssertEqual(OfflineDownloadPolicy.reconciledStatus(stored: .downloading, hasRunningTask: false), .queued)
        XCTAssertEqual(OfflineDownloadPolicy.reconciledStatus(stored: .paused, hasRunningTask: true), .downloading)
        XCTAssertEqual(OfflineDownloadPolicy.reconciledStatus(stored: .paused, hasRunningTask: false), .paused)
        XCTAssertEqual(OfflineDownloadPolicy.reconciledStatus(stored: .completed, hasRunningTask: true), .completed)

        func manifest(_ id: String, _ status: OfflineDownloadStatus, size: Int64 = 100, done: Int64 = 0) -> OfflineDownloadManifest {
            OfflineDownloadManifest(
                downloadId: id, status: status, downloadUrl: "/d", tokenExpiresAt: "", sourceId: "s",
                etag: "", filename: "a.mkv", sizeBytes: size, bytesDownloaded: done,
                qualityProfile: .travel, qualitySummary: "", sourceTier: "nvme",
                mediaMetadata: OfflineMediaMetadata(itemId: id, mediaType: "movie", title: id)
            )
        }
        let newestFirst = [manifest("c", .queued), manifest("b", .queued), manifest("a", .queued)]
        XCTAssertEqual(
            OfflineDownloadPolicy.downloadsToStart(manifests: newestFirst, activeIds: [], blockedIds: ["a"], limit: 2),
            ["b", "c"]
        )
        XCTAssertEqual(
            OfflineDownloadPolicy.downloadsToStart(manifests: newestFirst, activeIds: ["x", "y"], blockedIds: [], limit: 2),
            []
        )
        XCTAssertEqual(
            OfflineDownloadPolicy.reservedBytes([manifest("a", .downloading, done: 40), manifest("b", .completed), manifest("c", .failed)]),
            60
        )
        XCTAssertTrue(OfflineDownloadPolicy.hasSpace(requiredBytes: 50, reservedBytes: 40, availableBytes: 100, marginBytes: 10))
        XCTAssertFalse(OfflineDownloadPolicy.hasSpace(requiredBytes: 50, reservedBytes: 41, availableBytes: 100, marginBytes: 10))
        XCTAssertFalse(OfflineDownloadPolicy.hasSpace(requiredBytes: .max, reservedBytes: 1, availableBytes: .max, marginBytes: 1))
        XCTAssertTrue(OfflineDownloadPolicy.isCompleteFile(expectedBytes: 1000, actualBytes: 990))
        XCTAssertFalse(OfflineDownloadPolicy.isCompleteFile(expectedBytes: 1000, actualBytes: 700))
        XCTAssertFalse(OfflineDownloadPolicy.isCompleteFile(expectedBytes: 0, actualBytes: 0))
    }

    @MainActor
    func testLibraryLookupServerProgressAndNetworkTransitions() {
        func episode(_ season: Int, _ number: Int, _ status: OfflineDownloadStatus = .completed) -> OfflineDownloadManifest {
            OfflineDownloadManifest(
                downloadId: "d\(season)x\(number)", status: status, downloadUrl: "/d", tokenExpiresAt: "", sourceId: "s",
                etag: "", filename: "a.mkv", sizeBytes: 1, qualityProfile: .travel, qualitySummary: "", sourceTier: "nvme",
                mediaMetadata: OfflineMediaMetadata(
                    itemId: "episode:tmdb:7:s\(season):e\(number)", mediaType: "episode", tmdbId: 7,
                    title: "E\(number)", season: season, episode: number
                )
            )
        }
        let library = [episode(2, 1), episode(1, 4), episode(1, 2), episode(0, 9), episode(1, 3, .downloading)]
        XCTAssertEqual(
            OfflineLibraryLookup.completed(forPageItemId: "series:tmdb:7", in: library).map(\.downloadId),
            ["d0x9", "d1x2", "d1x4", "d2x1"]
        )
        XCTAssertEqual(OfflineLibraryLookup.nextEpisode(after: library[2], in: library)?.downloadId, "d1x4")
        XCTAssertEqual(OfflineLibraryLookup.nextEpisode(after: library[1], in: library)?.downloadId, "d2x1")
        XCTAssertNil(OfflineLibraryLookup.nextEpisode(after: library[0], in: library))
        XCTAssertEqual(
            OfflineLibraryLookup.completed(itemId: "x", tmdbId: 7, season: 1, episode: 2, in: library)?.downloadId,
            "d1x2"
        )
        XCTAssertNil(OfflineLibraryLookup.completed(itemId: "x", tmdbId: 7, season: 1, episode: 3, in: library))

        let queue = OfflineProgressQueue()
        let meta = library[2].mediaMetadata
        queue.adoptServerProgress(metadata: meta, positionSeconds: 600, durationSeconds: 1800, watched: false)
        XCTAssertEqual(queue.localProgress(for: meta)?.positionSeconds, 600)
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertTrue(queue.progressOverridingServerRows(serverIsReachable: true).isEmpty)
        XCTAssertEqual(queue.progressOverridingServerRows(serverIsReachable: false).count, 1)

        queue.recordProgress(metadata: meta, positionSeconds: 900, durationSeconds: 1800)
        queue.adoptServerProgress(metadata: meta, positionSeconds: 60, durationSeconds: 1800, watched: false)
        XCTAssertEqual(queue.localProgress(for: meta)?.positionSeconds, 900, "Unsent progress wins")
        XCTAssertEqual(queue.progressOverridingServerRows(serverIsReachable: true).count, 1)

        func transition(_ was: Bool, _ now: Bool, _ wasWifi: Bool, _ nowWifi: Bool) -> NetworkTransition {
            NetworkTransition.resolve(wasAvailable: was, isAvailable: now, wasUnmetered: wasWifi, isUnmetered: nowWifi)
        }
        XCTAssertEqual(transition(true, false, true, false), .lost)
        XCTAssertEqual(transition(false, false, false, false), .none)
        XCTAssertEqual(transition(false, true, false, false), .reprobe)
        XCTAssertEqual(transition(true, true, true, false), .reprobe)
        XCTAssertEqual(transition(true, true, true, true), .none)
    }
}
