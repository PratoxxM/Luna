import Foundation
import XCTest
@testable import LunaMobile

private final class UnreachableSyncTransport: OfflineSyncTransport, @unchecked Sendable {
    func syncOfflineProgressBatch(_ events: [OfflineProgressEvent]) async throws -> OfflineSyncBatchResponse {
        throw URLError(.notConnectedToInternet)
    }
}

@MainActor
final class MobileOfflineDownloadsTests: XCTestCase {
    private func makeTempRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("luna-mobile-offline-\(UUID().uuidString.lowercased())", isDirectory: true)
    }

    func testOfflineStorageExcludesAllFilesFromBackupAndChecksDiskSpace() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = OfflineStorageStore(rootDirectory: root)
        let dirs = try store.ensureDownloadDirectories(for: "dl-backup-test")

        let meta = OfflineMediaMetadata(
            itemId: "movie:tmdb:603",
            mediaType: "movie",
            tmdbId: 603,
            title: "The Matrix",
            runtimeSeconds: 8160,
            chapters: [
                TvProbeChapter(index: 0, idString: "ch-0", title: "Intro", startSeconds: 0, endSeconds: 90, kind: "intro"),
            ]
        )
        let manifest = OfflineDownloadManifest(
            downloadId: "dl-backup-test",
            status: .completed,
            downloadUrl: "/api/offline/stream/tok",
            tokenExpiresAt: "2026-12-22T00:00:00.000Z",
            sourceId: "src-matrix",
            etag: "\"123-456\"",
            filename: "The Matrix (1999).mkv",
            sizeBytes: 1024,
            bytesDownloaded: 1024,
            qualityProfile: .oledHdr,
            qualitySummary: "2160p · HEVC · DV P8.1 · NVMe",
            sourceTier: "nvme",
            mediaMetadata: meta,
            subtitles: [
                OfflineSubtitleEntry(index: 0, lang: "nob", label: "Norsk", filename: "matrix.nob.srt", localFilename: "0_matrix.nob.srt"),
            ]
        )
        try store.writeManifest(manifest)
        let videoURL = store.videoFileURL(for: manifest)
        try store.writeFileExcludedFromBackup(Data(repeating: 0x22, count: 1024), to: videoURL)
        let subURL = store.subtitleFileURL(for: "dl-backup-test", localFilename: "0_matrix.nob.srt")
        try store.writeFileExcludedFromBackup(Data("1\n00:00:01,000 --> 00:00:02,000\nHei\n".utf8), to: subURL)

        for url in [root, dirs.base, dirs.subtitles, store.manifestURL(for: "dl-backup-test"), videoURL, subURL] {
            let excluded = try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
            XCTAssertEqual(excluded, true, "Expected isExcludedFromBackup == true for \(url.lastPathComponent)")
        }

        XCTAssertTrue(store.hasSufficientDiskSpace(requiredBytes: 1024, safetyMarginBytes: 0))
        XCTAssertFalse(store.hasSufficientDiskSpace(requiredBytes: Int64.max - 1024, safetyMarginBytes: 1024))
        XCTAssertGreaterThan(store.totalUsedBytes(), 0)
        XCTAssertEqual(store.loadAllManifests().count, 1)

        store.deleteDownload(downloadId: "dl-backup-test")
        XCTAssertEqual(store.loadAllManifests().count, 0)
    }

    func testAirplaneModeKeepsPairedCredentialsQueuesProgressAndShowsOfflineShelf() async throws {
        let suiteName = "luna.test.airplane.\(UUID().uuidString.lowercased())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let root = makeTempRoot()
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }

        defaults.set("http://127.0.0.1:19999", forKey: SideloadSafeStorage.serverURLKey)
        SideloadSafeStorage.saveDeviceToken("tok-airplane-123456", defaults: defaults)
        let session = AppSessionStore(defaults: defaults)
        XCTAssertTrue(session.isPaired)

        let queue = OfflineProgressQueue(storageURL: root.appendingPathComponent("progress-queue.json"))
        let coordinator = OfflineSyncCoordinator(queue: queue)
        let meta = OfflineMediaMetadata(
            itemId: "movie:tmdb:438631",
            mediaType: "movie",
            tmdbId: 438631,
            title: "Dune",
            runtimeSeconds: 9300
        )
        queue.recordProgress(metadata: meta, positionSeconds: 1800, durationSeconds: 9300)
        let applied = await coordinator.flushIfPossible(transport: UnreachableSyncTransport())
        XCTAssertEqual(applied, 0)
        XCTAssertFalse(coordinator.isServerReachable)
        XCTAssertTrue(session.isPaired, "Paired credentials must remain intact in airplane mode")
        XCTAssertEqual(queue.pendingCount, 1)

        let manifest = OfflineDownloadManifest(
            downloadId: "dl-dune",
            status: .completed,
            downloadUrl: "/api/offline/stream/tok",
            tokenExpiresAt: "2026-12-22T00:00:00.000Z",
            sourceId: "src-dune",
            etag: "\"etag-dune\"",
            filename: "Dune (2021).mkv",
            sizeBytes: 5_000_000_000,
            bytesDownloaded: 5_000_000_000,
            qualityProfile: .travel,
            qualitySummary: "1080p · HEVC",
            sourceTier: "nvme",
            mediaMetadata: meta
        )
        let offlineRows = OfflineProgressQueue.mergeIntoContinueWatching(
            serverRows: [],
            localProgress: queue.localProgressValues,
            downloadedManifests: [manifest]
        )
        XCTAssertEqual(offlineRows.count, 1)
        XCTAssertEqual(offlineRows[0].items.first?.title, "Dune")
        XCTAssertEqual(offlineRows[0].items.first?.origin, "offline")
    }

    func testOfflinePlaybackConfigurationEnforcesZeroCacheLocalSubtitlesChaptersAndBinaural() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = OfflineStorageStore(rootDirectory: root)
        let meta = OfflineMediaMetadata(
            itemId: "movie:tmdb:155",
            mediaType: "movie",
            tmdbId: 155,
            title: "The Dark Knight",
            runtimeSeconds: 9120,
            chapters: [
                TvProbeChapter(index: 0, idString: "c0", title: "Prolog", startSeconds: 0, endSeconds: 360, kind: "chapter"),
            ]
        )
        let manifest = OfflineDownloadManifest(
            downloadId: "dl-tdk",
            status: .completed,
            downloadUrl: "/api/offline/stream/tok",
            tokenExpiresAt: "2026-12-22T00:00:00.000Z",
            sourceId: "src-tdk",
            etag: "\"etag-tdk\"",
            filename: "The Dark Knight.mkv",
            sizeBytes: 15_000_000_000,
            bytesDownloaded: 15_000_000_000,
            qualityProfile: .oledHdr,
            qualitySummary: "2160p · HEVC · HDR10 · NVMe",
            sourceTier: "nvme",
            mediaMetadata: meta,
            subtitles: [
                OfflineSubtitleEntry(index: 0, lang: "nob", label: "Norsk", filename: "tdk.nob.srt", localFilename: "0_tdk.nob.srt"),
            ]
        )
        try store.writeManifest(manifest)
        let subURL = store.subtitleFileURL(for: "dl-tdk", localFilename: "0_tdk.nob.srt")
        try store.writeFileExcludedFromBackup(Data("1\n00:00:01,000 --> 00:00:02,000\nHei\n".utf8), to: subURL)
        let videoURL = store.videoFileURL(for: manifest)
        let session = MobileOfflinePlaybackAdapter.makeLocalPlaybackSession(
            manifest: manifest,
            localVideoURL: videoURL,
            resumePositionSeconds: 420
        )
        XCTAssertTrue(MobileOfflinePlaybackAdapter.isOfflineSession(session))
        XCTAssertEqual(session.chapters?.count, 1)
        XCTAssertEqual(session.stream.startPositionSeconds, 420)

        let cfgSuiteName = "luna.test.offline.cfg.\(UUID().uuidString.lowercased())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: cfgSuiteName))
        defer { defaults.removePersistentDomain(forName: cfgSuiteName) }
        let comfort = ComfortPreferences(defaults: defaults)
        let config = MobileOfflinePlaybackAdapter.buildLoadConfiguration(
            manifest: manifest,
            session: session,
            storage: store,
            comfort: comfort,
            audioEnhancement: .reference,
            audioDelaySeconds: 0,
            binauralAudioActive: true
        )
        XCTAssertEqual(config.sessionCacheByteBudget, 0)
        XCTAssertEqual(config.sourceTailPrefetchBytes, 65_536)
        XCTAssertTrue(config.httpHeaders.isEmpty)
        XCTAssertTrue(config.audioShaping.binaural)
        XCTAssertEqual(config.externalSubtitles.count, 1)
        XCTAssertEqual(config.externalSubtitles[0].formatHint, "srt")
        XCTAssertEqual(config.externalSubtitles[0].url, subURL)
    }
}
