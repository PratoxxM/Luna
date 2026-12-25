import Foundation

public enum OfflineQualityProfile: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case travel
    case oledHdr = "oled_hdr"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .travel: return "Reise (1080p)"
        case .oledHdr: return "OLED / HDR (4K)"
        }
    }

    public var compactLabel: String {
        switch self {
        case .travel: return "1080p"
        case .oledHdr: return "4K OLED"
        }
    }

    public var detailSubtitle: String {
        switch self {
        case .travel: return "Kompakt HEVC/WEB-DL · Lavere lagringsbruk"
        case .oledHdr: return "2160p HDR10 / DV P8.1 / P5 · Best på OLED"
        }
    }

    /// Upper end of the range in `estimatedSizeRangeLabel`, for warning before a batch.
    public func estimatedUpperBytes(isEpisode: Bool) -> Int64 {
        switch (self, isEpisode) {
        case (.travel, false): return 7_000_000_000
        case (.travel, true): return 2_500_000_000
        case (.oledHdr, false): return 22_000_000_000
        case (.oledHdr, true): return 6_000_000_000
        }
    }

    public func estimatedSizeRangeLabel(isEpisode: Bool) -> String {
        switch (self, isEpisode) {
        case (.travel, false): return "Ca. 3–7 GB per film"
        case (.travel, true): return "Ca. 0,8–2,5 GB per episode"
        case (.oledHdr, false): return "Ca. 10–22 GB per film"
        case (.oledHdr, true): return "Ca. 2,5–6 GB per episode"
        }
    }
}

public enum OfflineDownloadStatus: String, Codable, Equatable, Sendable {
    case queued
    case downloading
    case paused
    case completed
    case failed

    public var isActive: Bool {
        self == .queued || self == .downloading
    }
}

public enum OfflineDateCodec {
    public nonisolated static func format(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    public nonisolated static func parse(_ raw: String?) -> Date? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = withFrac.date(from: trimmed) {
            return parsed
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: trimmed)
    }
}

public struct OfflineSubtitleEntry: Codable, Identifiable, Equatable, Sendable {
    public let index: Int
    public let lang: String
    public let label: String
    public let filename: String
    public let forced: Bool?
    public let hearingImpaired: Bool?
    public let downloadUrl: String?
    public var localFilename: String?

    public var id: Int { index }

    public init(
        index: Int,
        lang: String,
        label: String,
        filename: String,
        forced: Bool? = nil,
        hearingImpaired: Bool? = nil,
        downloadUrl: String? = nil,
        localFilename: String? = nil
    ) {
        self.index = index
        self.lang = lang
        self.label = label
        self.filename = filename
        self.forced = forced
        self.hearingImpaired = hearingImpaired
        self.downloadUrl = downloadUrl
        self.localFilename = localFilename
    }
}

public struct OfflineMediaMetadata: Codable, Equatable, Sendable {
    public let itemId: String
    public let mediaType: String
    public let tmdbId: Int?
    public let imdbId: String?
    public let tvdbId: Int?
    public let title: String
    public let seriesTitle: String?
    public let season: Int?
    public let episode: Int?
    public let year: Int?
    public let overview: String?
    public let runtimeSeconds: Double?
    public let originalLanguage: String?
    public let posterUrl: String?
    public let backdropUrl: String?
    public let chapters: [TvProbeChapter]

    public init(
        itemId: String,
        mediaType: String,
        tmdbId: Int? = nil,
        imdbId: String? = nil,
        tvdbId: Int? = nil,
        title: String,
        seriesTitle: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        year: Int? = nil,
        overview: String? = nil,
        runtimeSeconds: Double? = nil,
        originalLanguage: String? = nil,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        chapters: [TvProbeChapter] = []
    ) {
        self.itemId = itemId
        self.mediaType = mediaType
        self.tmdbId = tmdbId
        self.imdbId = imdbId
        self.tvdbId = tvdbId
        self.title = title
        self.seriesTitle = seriesTitle
        self.season = season
        self.episode = episode
        self.year = year
        self.overview = overview
        self.runtimeSeconds = runtimeSeconds
        self.originalLanguage = originalLanguage
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.chapters = chapters
    }

    enum CodingKeys: String, CodingKey {
        case itemId, mediaType, tmdbId, imdbId, tvdbId, title, seriesTitle
        case season, episode, year, overview, runtimeSeconds, originalLanguage
        case posterUrl, backdropUrl, chapters
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = try c.decode(String.self, forKey: .itemId)
        mediaType = try c.decode(String.self, forKey: .mediaType)
        tmdbId = try c.decodeIfPresent(Int.self, forKey: .tmdbId)
        imdbId = try c.decodeIfPresent(String.self, forKey: .imdbId)
        tvdbId = try c.decodeIfPresent(Int.self, forKey: .tvdbId)
        title = try c.decode(String.self, forKey: .title)
        seriesTitle = try c.decodeIfPresent(String.self, forKey: .seriesTitle)
        season = try c.decodeIfPresent(Int.self, forKey: .season)
        episode = try c.decodeIfPresent(Int.self, forKey: .episode)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        overview = try c.decodeIfPresent(String.self, forKey: .overview)
        runtimeSeconds = try c.decodeIfPresent(Double.self, forKey: .runtimeSeconds)
        originalLanguage = try c.decodeIfPresent(String.self, forKey: .originalLanguage)
        posterUrl = try c.decodeIfPresent(String.self, forKey: .posterUrl)
        backdropUrl = try c.decodeIfPresent(String.self, forKey: .backdropUrl)
        chapters = (try? c.decodeIfPresent([TvProbeChapter].self, forKey: .chapters)) ?? []
    }

    public var isEpisode: Bool {
        mediaType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "episode"
    }

    public var progressKey: String {
        OfflineProgressKey.make(
            mediaType: mediaType,
            tmdbId: tmdbId,
            imdbId: imdbId,
            season: season,
            episode: episode
        )
    }

    /// `S02E05` for fields shared with the server.
    public var episodeCode: String? {
        isEpisode ? EpisodeTitleFormatter.formatEpisodeCode(season: season, episode: episode) : nil
    }

    /// `S2 E5` for the screen.
    public var episodeDisplayCode: String? {
        isEpisode ? EpisodeTitleFormatter.displayCode(season: season, episode: episode) : nil
    }

    /// `S2 E5 · Trojas hest` for episodes, the title for films.
    public var displayTitle: String {
        guard isEpisode else { return title }
        return EpisodeTitleFormatter.episodeLine(
            title: title, seriesTitle: seriesTitle, season: season, episode: episode
        ) ?? title
    }

    public var displayGroupTitle: String {
        isEpisode ? (seriesTitle?.isEmpty == false ? seriesTitle! : title) : title
    }
}

public struct OfflineResolveResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let downloadUrl: String
    public let tokenExpiresAt: String
    public let sourceId: String
    public let etag: String
    public let filename: String
    public let sizeBytes: Int64
    public let qualityProfile: OfflineQualityProfile
    public let qualitySummary: String
    public let sourceTier: String
    public let mediaMetadata: OfflineMediaMetadata
    public let subtitles: [OfflineSubtitleEntry]

    public init(
        ok: Bool = true,
        downloadUrl: String,
        tokenExpiresAt: String,
        sourceId: String,
        etag: String,
        filename: String,
        sizeBytes: Int64,
        qualityProfile: OfflineQualityProfile,
        qualitySummary: String,
        sourceTier: String,
        mediaMetadata: OfflineMediaMetadata,
        subtitles: [OfflineSubtitleEntry] = []
    ) {
        self.ok = ok
        self.downloadUrl = downloadUrl
        self.tokenExpiresAt = tokenExpiresAt
        self.sourceId = sourceId
        self.etag = etag
        self.filename = filename
        self.sizeBytes = sizeBytes
        self.qualityProfile = qualityProfile
        self.qualitySummary = qualitySummary
        self.sourceTier = sourceTier
        self.mediaMetadata = mediaMetadata
        self.subtitles = subtitles
    }
}

public struct OfflineDownloadManifest: Codable, Identifiable, Equatable, Sendable {
    public let downloadId: String
    public var status: OfflineDownloadStatus
    public var downloadUrl: String
    public var tokenExpiresAt: String
    public let sourceId: String
    public var etag: String
    public let filename: String
    public var localVideoFilename: String
    public var localPosterFilename: String?
    public var sizeBytes: Int64
    public var bytesDownloaded: Int64
    public let qualityProfile: OfflineQualityProfile
    public let qualitySummary: String
    public let sourceTier: String
    public let mediaMetadata: OfflineMediaMetadata
    public var subtitles: [OfflineSubtitleEntry]
    public var errorMessage: String?
    public var createdAt: String
    public var updatedAt: String
    /// Unknown for downloads made before this was recorded.
    public var watchedWhenDownloaded: Bool?

    public var id: String { downloadId }

    public var progressFraction: Double {
        guard sizeBytes > 0 else { return status == .completed ? 1.0 : 0.0 }
        return min(1.0, max(0.0, Double(bytesDownloaded) / Double(sizeBytes)))
    }

    public init(
        downloadId: String,
        status: OfflineDownloadStatus,
        downloadUrl: String,
        tokenExpiresAt: String,
        sourceId: String,
        etag: String,
        filename: String,
        localVideoFilename: String? = nil,
        localPosterFilename: String? = nil,
        sizeBytes: Int64,
        bytesDownloaded: Int64 = 0,
        qualityProfile: OfflineQualityProfile,
        qualitySummary: String,
        sourceTier: String,
        mediaMetadata: OfflineMediaMetadata,
        subtitles: [OfflineSubtitleEntry] = [],
        errorMessage: String? = nil,
        createdAt: String = OfflineDateCodec.format(Date()),
        updatedAt: String = OfflineDateCodec.format(Date()),
        watchedWhenDownloaded: Bool? = nil
    ) {
        self.downloadId = downloadId
        self.watchedWhenDownloaded = watchedWhenDownloaded
        self.status = status
        self.downloadUrl = downloadUrl
        self.tokenExpiresAt = tokenExpiresAt
        self.sourceId = sourceId
        self.etag = etag
        self.filename = filename
        let ext = URL(fileURLWithPath: filename).pathExtension
        self.localVideoFilename = localVideoFilename ?? (ext.isEmpty ? "video.mkv" : "video.\(ext.lowercased())")
        self.localPosterFilename = localPosterFilename
        self.sizeBytes = sizeBytes
        self.bytesDownloaded = bytesDownloaded
        self.qualityProfile = qualityProfile
        self.qualitySummary = qualitySummary
        self.sourceTier = sourceTier
        self.mediaMetadata = mediaMetadata
        self.subtitles = subtitles
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from resolved: OfflineResolveResponse, downloadId: String = UUID().uuidString.lowercased(), now: Date = Date()) {
        let stamp = OfflineDateCodec.format(now)
        self.init(
            downloadId: downloadId,
            status: .queued,
            downloadUrl: resolved.downloadUrl,
            tokenExpiresAt: resolved.tokenExpiresAt,
            sourceId: resolved.sourceId,
            etag: resolved.etag,
            filename: resolved.filename,
            sizeBytes: resolved.sizeBytes,
            bytesDownloaded: 0,
            qualityProfile: resolved.qualityProfile,
            qualitySummary: resolved.qualitySummary,
            sourceTier: resolved.sourceTier,
            mediaMetadata: resolved.mediaMetadata,
            subtitles: resolved.subtitles,
            createdAt: stamp,
            updatedAt: stamp
        )
    }
}

public enum OfflineProgressKey {
    public nonisolated static func make(
        mediaType: String,
        tmdbId: Int?,
        imdbId: String? = nil,
        season: Int? = nil,
        episode: Int? = nil
    ) -> String {
        let raw = mediaType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isEpisode = raw == "episode" || raw == "series" || raw == "tv" || raw == "show"
        let idToken: String
        if let tmdbId, tmdbId > 0 {
            idToken = String(tmdbId)
        } else if let imdb = imdbId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !imdb.isEmpty {
            idToken = imdb
        } else {
            idToken = "0"
        }
        if isEpisode {
            return "episode:\(idToken):\(season ?? 0):\(episode ?? 0)"
        }
        return "movie:\(idToken)"
    }
}

public struct OfflineProgressEvent: Codable, Identifiable, Equatable, Sendable {
    public let eventId: String
    public let key: String
    public let mediaType: String
    public let tmdbId: Int?
    public let imdbId: String?
    public let tvdbId: Int?
    public let title: String
    public let seriesTitle: String?
    public let year: Int?
    public let season: Int?
    public let episode: Int?
    public let positionSeconds: Double
    public let durationSeconds: Double
    public let completed: Bool
    public let clientUpdatedAt: String

    public var id: String { key }

    private static let serverEventPrefix = "server-"

    static func makeServerEventId() -> String {
        serverEventPrefix + UUID().uuidString.lowercased()
    }

    /// Taken over from the server, not watched on this device.
    var isFromServer: Bool { eventId.hasPrefix(Self.serverEventPrefix) }

    public var progressFraction: Double {
        guard durationSeconds > 0 else { return completed ? 1.0 : 0.0 }
        return min(1.0, max(0.0, positionSeconds / durationSeconds))
    }

    public init(
        eventId: String = UUID().uuidString.lowercased(),
        mediaType: String,
        tmdbId: Int?,
        imdbId: String? = nil,
        tvdbId: Int? = nil,
        title: String,
        seriesTitle: String? = nil,
        year: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        positionSeconds: Double,
        durationSeconds: Double,
        completed: Bool = false,
        clientUpdatedAt: String = OfflineDateCodec.format(Date())
    ) {
        let normalizedType = (mediaType.lowercased() == "episode" || mediaType.lowercased() == "series") ? "episode" : "movie"
        self.eventId = eventId
        self.mediaType = normalizedType
        self.tmdbId = tmdbId
        self.imdbId = imdbId
        self.tvdbId = tvdbId
        self.title = title
        self.seriesTitle = seriesTitle
        self.year = year
        self.season = normalizedType == "episode" ? season : nil
        self.episode = normalizedType == "episode" ? episode : nil
        let clampedPos = max(0.0, positionSeconds)
        let clampedDur = max(0.0, durationSeconds)
        self.positionSeconds = clampedPos
        self.durationSeconds = clampedDur
        let autoDone = clampedDur > 0 && (clampedPos / clampedDur) >= 0.90
        self.completed = completed || autoDone
        self.clientUpdatedAt = clientUpdatedAt
        self.key = OfflineProgressKey.make(
            mediaType: normalizedType,
            tmdbId: tmdbId,
            imdbId: imdbId,
            season: self.season,
            episode: self.episode
        )
    }
}

public struct OfflineSyncResultItem: Codable, Equatable, Sendable {
    public let index: Int
    public let eventId: String?
    public let key: String?
    public let status: String
    public let action: String?
    public let recorded: Bool?
    public let completed: Bool?
    public let effectiveUpdatedAt: String?
    public let serverUpdatedAt: String?
    public let serverPositionSeconds: Double?
    public let serverDurationSeconds: Double?
    public let serverCompleted: Bool?
    public let reason: String?

    public init(
        index: Int,
        eventId: String? = nil,
        key: String? = nil,
        status: String,
        action: String? = nil,
        recorded: Bool? = nil,
        completed: Bool? = nil,
        effectiveUpdatedAt: String? = nil,
        serverUpdatedAt: String? = nil,
        serverPositionSeconds: Double? = nil,
        serverDurationSeconds: Double? = nil,
        serverCompleted: Bool? = nil,
        reason: String? = nil
    ) {
        self.index = index
        self.eventId = eventId
        self.key = key
        self.status = status
        self.action = action
        self.recorded = recorded
        self.completed = completed
        self.effectiveUpdatedAt = effectiveUpdatedAt
        self.serverUpdatedAt = serverUpdatedAt
        self.serverPositionSeconds = serverPositionSeconds
        self.serverDurationSeconds = serverDurationSeconds
        self.serverCompleted = serverCompleted
        self.reason = reason
    }
}

public struct OfflineSyncBatchResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let appliedCount: Int
    public let skippedStaleCount: Int
    public let results: [OfflineSyncResultItem]

    public init(
        ok: Bool = true,
        appliedCount: Int,
        skippedStaleCount: Int,
        results: [OfflineSyncResultItem]
    ) {
        self.ok = ok
        self.appliedCount = appliedCount
        self.skippedStaleCount = skippedStaleCount
        self.results = results
    }
}
