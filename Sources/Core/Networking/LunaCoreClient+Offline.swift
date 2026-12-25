import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension LunaCoreClient: OfflineWatchStatusTransport {}

extension LunaCoreClient: OfflineSyncTransport {
    public func resolveOfflineDownload(
        itemId: String,
        mediaType: String? = nil,
        tmdbId: Int? = nil,
        imdbId: String? = nil,
        tvdbId: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        title: String? = nil,
        seriesTitle: String? = nil,
        qualityProfile: OfflineQualityProfile = .travel,
        sourceId: String? = nil
    ) async throws -> OfflineResolveResponse {
        struct ResolveOfflineBody: Encodable, Sendable {
            let itemId: String
            let mediaType: String?
            let tmdbId: Int?
            let imdbId: String?
            let tvdbId: Int?
            let season: Int?
            let episode: Int?
            let title: String?
            let seriesTitle: String?
            let qualityProfile: String
            let sourceId: String?
        }
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/offline/resolve",
            body: ResolveOfflineBody(
                itemId: itemId,
                mediaType: mediaType,
                tmdbId: tmdbId,
                imdbId: imdbId,
                tvdbId: tvdbId,
                season: season,
                episode: episode,
                title: title,
                seriesTitle: seriesTitle,
                qualityProfile: qualityProfile.rawValue,
                sourceId: sourceId
            )
        )
    }

    public func syncOfflineProgressBatch(_ events: [OfflineProgressEvent]) async throws -> OfflineSyncBatchResponse {
        struct SyncBatchBody: Encodable, Sendable {
            let events: [OfflineProgressEvent]
        }
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/playback/offline-sync",
            body: SyncBatchBody(events: Array(events.prefix(OfflineProgressQueue.maxBatchSize)))
        )
    }

    public func fetchOfflineAssetData(
        from pathOrURL: String,
        accept: String = "*/*",
        timeoutSeconds: TimeInterval = 30.0
    ) async throws -> (Data, HTTPURLResponse?) {
        guard let url = buildAbsoluteURL(pathOrURL) else {
            throw LunaCoreError.invalidURL(pathOrURL)
        }
        return try await executeOfflineAssetGET(url: url, accept: accept, timeoutSeconds: timeoutSeconds)
    }
}
