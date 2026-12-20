import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension LunaCoreClient {
    // MARK: - Library, Item Detail, Search & Mutations

    public func fetchLibrary(
        section: String = "all",
        tier: String = "all",
        mediaType: String = "all",
        sort: String = "recent",
        offset: Int = 0,
        limit: Int = 36,
        ifNoneMatch: String? = nil
    ) async throws -> ConditionalHTTPResult<TvLibraryResponse> {
        let items: [URLQueryItem] = [
            URLQueryItem(name: "section", value: section),
            URLQueryItem(name: "tier", value: tier),
            URLQueryItem(name: "mediaType", value: mediaType),
            URLQueryItem(name: "sort", value: sort),
            URLQueryItem(name: "offset", value: String(max(0, offset))),
            URLQueryItem(name: "limit", value: String(max(1, limit))),
        ]
        let path = buildQueryPath("/api/tv/v2/library", queryItems: items)
        return try await sendConditionalGET(path: path, ifNoneMatch: ifNoneMatch)
    }

    public func fetchItemDetail(mediaType: String, itemId: String, seasonNumber: Int? = nil) async throws -> TvItemDetail {
        let encodedMediaType = Self.percentEncodePathSegment(mediaType)
        let encodedId = Self.percentEncodePathSegment(itemId)
        var path = "/api/tv/v2/items/\(encodedMediaType)/\(encodedId)"
        if let seasonNumber, seasonNumber >= 0 {
            path += "?season=\(seasonNumber)"
        }
        let res: TvItemDetailResponse = try await sendJSON(method: "GET", path: path)
        return res.item
    }

    public func fetchSeasonEpisodes(tmdbId: Int, seasonNumber: Int) async throws -> TvSeasonDetailResponse {
        try await sendJSON(
            method: "GET",
            path: "/api/tv/v2/items/series/\(tmdbId)/seasons/\(seasonNumber)"
        )
    }

    public func searchFull(query: String, limit: Int = 30, kind: String = "all") async throws -> TvSearchResponse {
        let items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "kind", value: kind),
            URLQueryItem(name: "limit", value: String(max(1, limit))),
        ]
        let path = buildQueryPath("/api/tv/v2/search", queryItems: items)
        return try await sendJSON(method: "GET", path: path)
    }

    public func setWatchlist(listed: Bool, mediaType: String, ids: TvMediaIds, title: String, year: Int?) async throws {
        struct ItemPayload: Encodable, Sendable {
            let kind: String
            let title: String
            let year: Int?
            let ids: TvMediaIds
        }
        struct BodyPayload: Encodable, Sendable {
            let listed: Bool
            let item: ItemPayload
        }
        let _: TvMutationAckResponse = try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/watchlist",
            body: BodyPayload(
                listed: listed,
                item: ItemPayload(kind: mediaType, title: title, year: year, ids: ids)
            )
        )
    }

    public func removeFromOngoing(mediaType: String, itemId: String? = nil, ids: TvMediaIds, title: String?) async throws {
        struct BodyPayload: Encodable, Sendable {
            let itemId: String?
            let mediaType: String
            let ids: TvMediaIds
            let title: String?
        }
        let _: TvMutationAckResponse = try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/continue/remove",
            body: BodyPayload(itemId: itemId, mediaType: mediaType, ids: ids, title: title)
        )
    }

    @discardableResult
    public func removeFromList(rowId: String, mediaType: String, itemId: String? = nil, ids: TvMediaIds, title: String?) async throws -> Bool {
        struct BodyPayload: Encodable, Sendable {
            let itemId: String?
            let mediaType: String
            let ids: TvMediaIds
            let title: String?
        }
        let cleanId = rowId.split(separator: "/").last.map(String.init) ?? rowId
        let encodedRowId = Self.percentEncodePathSegment(cleanId)
        let res: TvMutationAckResponse = try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/rows/\(encodedRowId)/remove",
            body: BodyPayload(itemId: itemId, mediaType: mediaType, ids: ids, title: title)
        )
        return res.ok
    }

    public func deletePreflight(target: TvDeleteRequestTarget) async throws -> TvDeletePreflightResponse {
        struct BodyPayload: Encodable, Sendable {
            let itemId: String
            let mediaType: String
            let tmdbId: Int?
            let tvdbId: Int?
            let scope: String
            let season: Int?
            let episode: Int?
        }
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/delete/preflight",
            body: BodyPayload(
                itemId: target.itemId,
                mediaType: target.kind,
                tmdbId: target.tmdbId,
                tvdbId: target.tvdbId,
                scope: target.scope.rawValue,
                season: target.season,
                episode: target.episode
            )
        )
    }

    public func executeDelete(
        target: TvDeleteRequestTarget,
        preflightId: String,
        removeFromLibrary: Bool = true
    ) async throws -> TvMutationAckResponse {
        struct BodyPayload: Encodable, Sendable {
            let itemId: String
            let mediaType: String
            let tmdbId: Int?
            let tvdbId: Int?
            let scope: String
            let season: Int?
            let episode: Int?
            let preflightId: String
            let removeFromLibrary: Bool
        }
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/delete",
            body: BodyPayload(
                itemId: target.itemId,
                mediaType: target.kind,
                tmdbId: target.tmdbId,
                tvdbId: target.tvdbId,
                scope: target.scope.rawValue,
                season: target.season,
                episode: target.episode,
                preflightId: preflightId,
                removeFromLibrary: removeFromLibrary
            )
        )
    }

    public func toggleMonitor(
        monitored: Bool? = nil,
        monitorMode: String? = nil,
        mediaType: String,
        ids: TvMediaIds,
        title: String,
        year: Int?
    ) async throws -> TvMonitorResponse {
        struct ItemPayload: Encodable, Sendable {
            let kind: String
            let title: String
            let year: Int?
            let ids: TvMediaIds
        }
        struct BodyPayload: Encodable, Sendable {
            let monitored: Bool?
            let monitorMode: String?
            let item: ItemPayload
        }
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/monitor",
            body: BodyPayload(
                monitored: monitored,
                monitorMode: monitorMode,
                item: ItemPayload(kind: mediaType, title: title, year: year, ids: ids)
            )
        )
    }

    public func stageOnNvme(
        itemId: String,
        mediaType: String,
        tmdbId: Int? = nil,
        tvdbId: Int? = nil,
        imdbId: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        title: String,
        year: Int? = nil
    ) async throws -> TvNvmeStageResponse {
        struct BodyPayload: Encodable, Sendable {
            let itemId: String
            let mediaType: String
            let tmdbId: Int?
            let tvdbId: Int?
            let imdbId: String?
            let season: Int?
            let episode: Int?
            let title: String
            let year: Int?
        }
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/nvme/stage",
            body: BodyPayload(
                itemId: itemId,
                mediaType: mediaType,
                tmdbId: tmdbId,
                tvdbId: tvdbId,
                imdbId: imdbId,
                season: season,
                episode: episode,
                title: title,
                year: year
            )
        )
    }

    @discardableResult
    public func setWatched(
        watched: Bool,
        mediaType: String,
        ids: TvMediaIds,
        title: String,
        year: Int?,
        season: Int? = nil,
        episode: Int? = nil
    ) async throws -> TvWatchedMutationResponse {
        try await postWatched(
            watched: watched,
            mediaType: mediaType,
            ids: ids,
            title: title,
            year: year,
            season: season,
            episode: episode,
            scope: nil
        )
    }

    @discardableResult
    public func setSeasonWatched(
        watched: Bool,
        ids: TvMediaIds,
        title: String,
        year: Int?,
        season: Int
    ) async throws -> TvWatchedMutationResponse {
        try await postWatched(
            watched: watched,
            mediaType: "series",
            ids: ids,
            title: title,
            year: year,
            season: season,
            episode: nil,
            scope: "season"
        )
    }

    private func postWatched(
        watched: Bool,
        mediaType: String,
        ids: TvMediaIds,
        title: String,
        year: Int?,
        season: Int?,
        episode: Int?,
        scope: String?
    ) async throws -> TvWatchedMutationResponse {
        struct ItemPayload: Encodable, Sendable {
            let kind: String
            let title: String
            let year: Int?
            let ids: TvMediaIds
            let season: Int?
            let episode: Int?
            let scope: String?
        }
        struct BodyPayload: Encodable, Sendable {
            let watched: Bool
            let scope: String?
            let season: Int?
            let item: ItemPayload
        }
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/watched",
            body: BodyPayload(
                watched: watched,
                scope: scope,
                season: scope == nil ? nil : season,
                item: ItemPayload(
                    kind: mediaType,
                    title: title,
                    year: year,
                    ids: ids,
                    season: season,
                    episode: episode,
                    scope: scope
                )
            )
        )
    }
}
