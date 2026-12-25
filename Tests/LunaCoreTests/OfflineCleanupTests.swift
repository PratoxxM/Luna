import Foundation
import XCTest
@testable import LunaCore

private struct StubWatchStatus: OfflineWatchStatusTransport {
    var movieWatched = true
    var moviePosition = 0.0
    var episodes: [TvEpisodeCard] = []
    var statusFails = false
    var syncFails = false

    func syncOfflineProgressBatch(_ events: [OfflineProgressEvent]) async throws -> OfflineSyncBatchResponse {
        throw URLError(syncFails ? .notConnectedToInternet : .badServerResponse)
    }

    func fetchItemDetail(mediaType: String, itemId: String, seasonNumber: Int?) async throws -> TvItemDetail {
        if statusFails { throw URLError(.badServerResponse) }
        return TvItemDetail(
            itemId: itemId, mediaType: "movie", ids: TvMediaIds(tmdb: 603), title: "The Matrix",
            inWatchlist: false, watched: movieWatched,
            progress: TvWatchProgress(positionSeconds: moviePosition, durationSeconds: 8000)
        )
    }

    func fetchSeasonEpisodes(tmdbId: Int, seasonNumber: Int) async throws -> TvSeasonDetailResponse {
        if statusFails { throw URLError(.badServerResponse) }
        return TvSeasonDetailResponse(
            ok: true, tmdbId: tmdbId, seasonNumber: seasonNumber, title: "",
            episodes: episodes.filter { $0.seasonNumber == seasonNumber }
        )
    }
}

@MainActor
final class OfflineCleanupTests: XCTestCase {
    private let downloadedAt = Date(timeIntervalSince1970: 1_766_300_000)

    private func movie(watchedBefore: Bool? = false, tmdbId: Int? = 603) -> OfflineDownloadManifest {
        manifest(
            OfflineMediaMetadata(
                itemId: "movie:tmdb:603", mediaType: "movie", tmdbId: tmdbId, title: "The Matrix", runtimeSeconds: 8000
            ),
            watchedBefore: watchedBefore
        )
    }

    private func episode(_ season: Int, _ number: Int, tmdbId: Int = 7, series: String = "Dark") -> OfflineDownloadManifest {
        manifest(OfflineMediaMetadata(
            itemId: "episode:tmdb:\(tmdbId):s\(season):e\(number)", mediaType: "episode", tmdbId: tmdbId,
            title: "E\(number)", seriesTitle: series, season: season, episode: number
        ))
    }

    private func manifest(_ meta: OfflineMediaMetadata, watchedBefore: Bool? = false) -> OfflineDownloadManifest {
        OfflineDownloadManifest(
            downloadId: meta.itemId, status: .completed, downloadUrl: "/d", tokenExpiresAt: "", sourceId: "s",
            etag: "", filename: "a.mkv", sizeBytes: 100, qualityProfile: .travel, qualitySummary: "",
            sourceTier: "nvme", mediaMetadata: meta,
            createdAt: OfflineDateCodec.format(downloadedAt), watchedWhenDownloaded: watchedBefore
        )
    }

    private func plan(
        _ manifests: [OfflineDownloadManifest],
        queue: OfflineProgressQueue = OfflineProgressQueue(),
        transport: StubWatchStatus?
    ) async -> OfflineCleanupPlan {
        await OfflineCleanupPolicy.planWatchedCleanup(
            manifests: manifests,
            syncCoordinator: OfflineSyncCoordinator(queue: queue),
            transport: transport
        )
    }

    func testServerStatusDecidesAndEveryDoubtKeepsTheFile() async {
        let watched = await plan([movie()], transport: StubWatchStatus())
        XCTAssertEqual(watched.manifests.count, 1)
        XCTAssertTrue(watched.usedServerStatus)

        let unwatched = await plan([movie()], transport: StubWatchStatus(movieWatched: false))
        XCTAssertTrue(unwatched.manifests.isEmpty)

        let seenAgain = await plan([movie()], transport: StubWatchStatus(moviePosition: 2400))
        XCTAssertTrue(seenAgain.manifests.isEmpty, "Half way through a second viewing")

        let noAnswer = await plan([movie()], transport: StubWatchStatus(statusFails: true))
        XCTAssertTrue(noAnswer.manifests.isEmpty)
        XCTAssertEqual(noAnswer.uncheckedCount, 1)

        let unknownTitle = await plan([movie(tmdbId: nil)], transport: StubWatchStatus())
        XCTAssertTrue(unknownTitle.manifests.isEmpty)

        let queue = OfflineProgressQueue()
        queue.recordProgress(metadata: movie().mediaMetadata, positionSeconds: 7900, durationSeconds: 8000)
        let unsent = await plan([movie()], queue: queue, transport: StubWatchStatus())
        XCTAssertTrue(unsent.manifests.isEmpty, "The server has not received this device's progress yet")
    }

    func testEpisodesAreMatchedBySeasonAndNumber() async {
        let transport = StubWatchStatus(episodes: [
            TvEpisodeCard(itemId: "a", seasonNumber: 1, episodeNumber: 1, title: "", watched: true),
            TvEpisodeCard(itemId: "b", seasonNumber: 1, episodeNumber: 2, title: "", watched: false),
            TvEpisodeCard(itemId: "c", seasonNumber: 2, episodeNumber: 1, title: "", watched: true),
        ])
        let result = await plan([episode(1, 1), episode(1, 2), episode(2, 1), episode(2, 9)], transport: transport)
        XCTAssertEqual(Set(result.manifests.map(\.downloadId)), ["episode:tmdb:7:s1:e1", "episode:tmdb:7:s2:e1"])
        XCTAssertEqual(result.uncheckedCount, 1)
        XCTAssertEqual(
            result.confirmationMessage(),
            "Dark (2 episoder)\nTitler LunaCore ikke svarte for, beholdes."
        )
    }

    func testTitlesWatchedBeforeTheDownloadStayUntilFinishedHere() async {
        for watchedBefore in [true, nil] {
            let file = movie(watchedBefore: watchedBefore)
            let kept = await plan([file], transport: StubWatchStatus())
            XCTAssertTrue(kept.manifests.isEmpty)

            let old = OfflineProgressQueue()
            old.recordProgress(
                metadata: file.mediaMetadata, positionSeconds: 7900, durationSeconds: 8000,
                now: downloadedAt.addingTimeInterval(-60)
            )
            let before = await plan([file], queue: old, transport: nil)
            XCTAssertTrue(before.manifests.isEmpty, "Finished before this download was made")

            let queue = OfflineProgressQueue()
            queue.recordProgress(
                metadata: file.mediaMetadata, positionSeconds: 7900, durationSeconds: 8000,
                now: downloadedAt.addingTimeInterval(9000)
            )
            let finished = await plan([file], queue: queue, transport: nil)
            XCTAssertEqual(finished.manifests.count, 1)
        }
    }

    func testWithoutServerOnlyLocallyKnownStatusCounts() async {
        let queue = OfflineProgressQueue()
        let unknown = await plan([movie()], queue: queue, transport: nil)
        XCTAssertTrue(unknown.manifests.isEmpty)

        queue.recordProgress(metadata: movie().mediaMetadata, positionSeconds: 7900, durationSeconds: 8000)
        let unreachable = await plan([movie()], queue: queue, transport: StubWatchStatus(syncFails: true))
        XCTAssertFalse(unreachable.usedServerStatus)
        XCTAssertEqual(unreachable.manifests.count, 1)
        XCTAssertEqual(
            unreachable.confirmationMessage(),
            "The Matrix\nUten kontakt med LunaCore brukes sist kjente status."
        )
    }

    func testServerProgressKeepsRewatchesAndClearsUnwatchedTitles() {
        let queue = OfflineProgressQueue()
        let meta = movie().mediaMetadata
        func adopt(_ position: Double, duration: Double = 8000, _ watched: Bool?) {
            queue.adoptServerProgress(metadata: meta, positionSeconds: position, durationSeconds: duration, watched: watched)
        }
        adopt(0, true)
        XCTAssertEqual(queue.localProgress(for: meta)?.completed, true)
        adopt(2400, duration: 0, true)
        XCTAssertEqual(queue.localProgress(for: meta)?.completed, false, "Watched, but being seen again")
        XCTAssertEqual(queue.localProgress(for: meta)?.positionSeconds, 2400)

        adopt(7900, true)
        XCTAssertEqual(queue.localProgress(for: meta)?.completed, true)
        adopt(0, nil)
        XCTAssertNotNil(queue.localProgress(for: meta), "A missing status changes nothing")
        adopt(0, false)
        XCTAssertNil(queue.localProgress(for: meta))
    }

    func testSeriesAreGroupedByIdentityWithSizeAndEpisodeOrder() {
        let groups = OfflineCleanupPolicy.groups([
            episode(2, 1), episode(1, 10), episode(1, 2), episode(1, 1, tmdbId: 8), episode(1, 1, tmdbId: 9, series: "Andor"),
        ])
        XCTAssertEqual(groups.map(\.id), ["series:9", "series:7", "series:8"])
        XCTAssertEqual(groups[1].sizeBytes, 300)
        XCTAssertEqual(
            groups[1].manifests.map { "\($0.mediaMetadata.season ?? 0)x\($0.mediaMetadata.episode ?? 0)" },
            ["1x2", "1x10", "2x1"]
        )
    }
}
