import Foundation

public struct TvMediaIds: Codable, Equatable, Hashable, Sendable {
    public let tmdb: Int?
    public let imdb: String?
    public let tvdb: Int?

    public init(tmdb: Int? = nil, imdb: String? = nil, tvdb: Int? = nil) {
        self.tmdb = tmdb
        self.imdb = imdb
        self.tvdb = tvdb
    }
}

public struct TvNextUpPointer: Codable, Equatable, Hashable, Sendable {
    public let season: Int
    public let episode: Int

    public init(season: Int, episode: Int) {
        self.season = season
        self.episode = episode
    }
}

public struct TvAvailabilityInfo: Codable, Equatable, Hashable, Sendable {
    public let state: String
    public let tier: String?
    public let benefitLabel: String?

    public init(state: String, tier: String? = nil, benefitLabel: String? = nil) {
        self.state = state
        self.tier = tier
        self.benefitLabel = benefitLabel
    }

    public var isLocalNvme: Bool {
        let norm = (tier ?? "").lowercased()
        return state == "instant" && (norm == "ssd" || norm == "nvme")
    }

    public var isLocalArchive: Bool {
        let norm = (tier ?? "").lowercased()
        return state == "instant" && norm == "archive"
    }

    public var isLocalSplit: Bool {
        let norm = (tier ?? "").lowercased()
        return state == "instant" && (norm == "ssd_archive" || norm == "nvme_archive" || norm == "split")
    }

    public var isPhysicalLocal: Bool {
        isLocalNvme || isLocalArchive || isLocalSplit
    }

    public var compactStorageLabel: String? {
        if isLocalSplit { return LunaCopy.storageCompactSplitLabel }
        if isLocalNvme { return LunaCopy.storageCompactNvmeLabel }
        if isLocalArchive { return LunaCopy.storageCompactArchiveLabel }
        return nil
    }

    public var isLocalVfs: Bool {
        let norm = (tier ?? "").lowercased()
        return norm == "vfs" || norm == "infinidysk" || norm == "usenet" || norm == "remote"
    }

    public var resolvedBenefitLabel: String {
        if let benefitLabel {
            let trimmed = benefitLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return LunaCopy.tierBenefitLabel(tier: tier, state: state)
    }

    public var householdBadgeLabel: String {
        if state == "upcoming" { return "Kommer" }
        if isLocalSplit { return LunaCopy.storageCompactSplitLabel }
        if isLocalNvme { return "På NVMe" }
        if isLocalArchive { return "I Arkiv" }
        return "Strømmes ved start"
    }
}

public struct TvWatchProgress: Codable, Equatable, Hashable, Sendable {
    public var positionSeconds: Double
    public var durationSeconds: Double
    public var percent: Double
    public var season: Int?
    public var episode: Int?
    public var watched: Bool?

    public init(
        positionSeconds: Double = 0, durationSeconds: Double = 0, percent: Double = 0,
        season: Int? = nil, episode: Int? = nil, watched: Bool? = nil
    ) {
        self.positionSeconds = positionSeconds; self.durationSeconds = durationSeconds; self.percent = percent
        self.season = season; self.episode = episode; self.watched = watched
    }
}

public struct TvDirectPlayTarget: Codable, Equatable, Hashable, Sendable {
    public let itemId: String
    public let mediaType: String?
    public let tmdbId: Int?
    public let season: Int?
    public let episode: Int?
    public let startPositionSeconds: Double?
    public let mode: String?
    public let prepareToken: String?

    public init(
        itemId: String, mediaType: String? = nil, tmdbId: Int? = nil,
        season: Int? = nil, episode: Int? = nil, startPositionSeconds: Double? = nil,
        mode: String? = nil, prepareToken: String? = nil
    ) {
        self.itemId = itemId; self.mediaType = mediaType; self.tmdbId = tmdbId
        self.season = season; self.episode = episode; self.startPositionSeconds = startPositionSeconds
        self.mode = mode; self.prepareToken = prepareToken
    }
}

public struct TvMediaCard: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let itemId: String
    public let mediaType: String
    public let ids: TvMediaIds
    public let title: String
    public let year: Int?
    public let posterUrl: String?
    public let backdropUrl: String?
    public let cardBackdropUrl: String?
    public let logoUrl: String?
    public let dominantColor: String?
    public let blurHash: String?
    public let imdbRating: Double?
    public let badges: [String]?
    public var inWatchlist: Bool?
    public let contextSubtitle: String?
    public let airDate: String?
    public let daysUntil: Int?
    public var episodeCode: String?
    public var episodeTitle: String?
    public let airDateBadge: String?
    public let origin: String?
    public let originLabel: String?
    public let preparedSessionId: String?
    public var directPlayTarget: TvDirectPlayTarget?
    public var nextUp: TvNextUpPointer?
    public let availability: TvAvailabilityInfo?
    public var progress: TvWatchProgress?
    public var isMonitored: Bool?
    public let fileSizeBytes: Int64?
    public let formatLabel: String?
    public let hasNewEpisode: Bool?

    public var id: String { itemId }

    public init(
        itemId: String, mediaType: String, ids: TvMediaIds, title: String,
        year: Int? = nil, posterUrl: String? = nil, backdropUrl: String? = nil,
        cardBackdropUrl: String? = nil, logoUrl: String? = nil, dominantColor: String? = nil,
        blurHash: String? = nil, imdbRating: Double? = nil, badges: [String]? = nil,
        inWatchlist: Bool? = nil, contextSubtitle: String? = nil, airDate: String? = nil,
        daysUntil: Int? = nil, episodeCode: String? = nil, episodeTitle: String? = nil,
        airDateBadge: String? = nil, origin: String? = nil, originLabel: String? = nil,
        preparedSessionId: String? = nil, directPlayTarget: TvDirectPlayTarget? = nil,
        nextUp: TvNextUpPointer? = nil, availability: TvAvailabilityInfo? = nil,
        progress: TvWatchProgress? = nil,
        isMonitored: Bool? = nil,
        fileSizeBytes: Int64? = nil,
        formatLabel: String? = nil,
        hasNewEpisode: Bool? = nil
    ) {
        self.itemId = itemId; self.mediaType = mediaType; self.ids = ids; self.title = title
        self.year = year; self.posterUrl = posterUrl; self.backdropUrl = backdropUrl
        self.cardBackdropUrl = cardBackdropUrl; self.logoUrl = logoUrl; self.dominantColor = dominantColor
        self.blurHash = blurHash; self.imdbRating = imdbRating; self.badges = badges
        self.inWatchlist = inWatchlist; self.contextSubtitle = contextSubtitle; self.airDate = airDate
        self.daysUntil = daysUntil; self.episodeCode = episodeCode; self.episodeTitle = episodeTitle
        self.airDateBadge = airDateBadge; self.origin = origin; self.originLabel = originLabel
        self.preparedSessionId = preparedSessionId; self.directPlayTarget = directPlayTarget
        self.nextUp = nextUp; self.availability = availability; self.progress = progress
        self.isMonitored = isMonitored
        self.fileSizeBytes = fileSizeBytes
        self.formatLabel = formatLabel
        self.hasNewEpisode = hasNewEpisode
    }

    public var preferredLandscapePath: String? {
        cardBackdropUrl ?? backdropUrl ?? posterUrl
    }

    public var preferredPosterPath: String? {
        posterUrl ?? cardBackdropUrl ?? backdropUrl
    }

    public var formattedSubtitle: String {
        if let contextSubtitle, !contextSubtitle.isEmpty {
            return contextSubtitle
        }
        var parts: [String] = []
        if let year { parts.append(String(year)) }
        parts.append(mediaType == "series" ? "Serie" : "Film")
        if let rating = imdbRating, rating > 0 {
            parts.append(LunaCopy.formatRating(rating))
        }
        if let code = LunaCopy.formatListEpisodeCode(episodeCode) {
            parts.append(code)
        } else if let nextUp, let code = LunaCopy.formatListEpisodeCode(season: nextUp.season, episode: nextUp.episode) {
            parts.append(code)
        }
        return parts.joined(separator: " · ")
    }

    public var compactMetaLine: String {
        var parts: [String] = []
        if let year { parts.append(String(year)) }
        if let rating = imdbRating, rating > 0 {
            parts.append(LunaCopy.formatRating(rating))
        }
        if parts.isEmpty {
            parts.append(mediaType == "series" ? "Serie" : "Film")
        }
        return parts.joined(separator: " · ")
    }

    public var formattedFileSize: String? {
        guard let fileSizeBytes, fileSizeBytes > 0 else { return nil }
        let gb = Double(fileSizeBytes) / 1_000_000_000.0
        if gb >= 1000.0 {
            return "\(LunaCopy.formatDecimal(gb / 1000.0, decimals: 1)) TB"
        }
        if gb >= 10.0 {
            return "\(Int(gb.rounded())) GB"
        }
        if gb >= 1.0 {
            return LunaCopy.formatGigabytes(gb, decimals: 1)
        }
        let mb = Double(fileSizeBytes) / 1_000_000.0
        return "\(max(1, Int(mb.rounded()))) MB"
    }

    public var libraryTechnicalMetaLine: String? {
        var parts: [String] = []
        if let format = formatLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !format.isEmpty {
            parts.append(format)
        }
        if let size = formattedFileSize {
            parts.append(size)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\u{00A0}· ")
    }

    public var isCardWatched: Bool {
        progress?.watched == true
    }

    public var isMonitoredFlag: Bool {
        isMonitored == true
    }

    public func targetsSeriesEpisodeForWatchedMutation(watched: Bool) -> Bool {
        let s = directPlayTarget?.season ?? nextUp?.season ?? progress?.season
        let e = directPlayTarget?.episode ?? nextUp?.episode ?? progress?.episode
        return mediaType == "series" && (watched || directPlayTarget?.season != nil) && s != nil && e != nil
    }

    public func applyingWatchedMutation(
        _ response: TvWatchedMutationResponse,
        requestedWatched: Bool,
        targetedEpisode: Bool
    ) -> TvMediaCard {
        var copy = self
        let effectiveWatched: Bool
        if mediaType == "series" {
            if let seriesWatched = response.seriesWatched {
                effectiveWatched = seriesWatched
            } else if targetedEpisode {
                effectiveWatched = progress?.watched ?? false
            } else {
                effectiveWatched = requestedWatched
            }
        } else {
            effectiveWatched = response.watched ?? requestedWatched
        }

        let prev = progress
        if effectiveWatched {
            copy.progress = TvWatchProgress(
                positionSeconds: 0,
                durationSeconds: prev?.durationSeconds ?? 0,
                percent: 100,
                season: prev?.season,
                episode: prev?.episode,
                watched: true
            )
            if mediaType == "series" {
                copy.nextUp = nil
                copy.directPlayTarget = nil
                copy.episodeCode = nil
                copy.episodeTitle = nil
            }
        } else if let nextEp = response.nextEpisode {
            let code = String(format: "S%02dE%02d", nextEp.season, nextEp.episode)
            copy.nextUp = TvNextUpPointer(season: nextEp.season, episode: nextEp.episode)
            copy.directPlayTarget = TvDirectPlayTarget(
                itemId: nextEp.itemId,
                mediaType: "episode",
                tmdbId: ids.tmdb,
                season: nextEp.season,
                episode: nextEp.episode,
                startPositionSeconds: 0
            )
            copy.episodeCode = code
            copy.episodeTitle = nextEp.title
            copy.progress = TvWatchProgress(
                positionSeconds: 0,
                durationSeconds: nextEp.runtimeSeconds ?? (prev?.durationSeconds ?? 0),
                percent: 0,
                season: nextEp.season,
                episode: nextEp.episode,
                watched: false
            )
        } else {
            copy.progress = TvWatchProgress(
                positionSeconds: (mediaType == "series" && targetedEpisode) ? 0 : (prev?.positionSeconds ?? 0),
                durationSeconds: prev?.durationSeconds ?? 0,
                percent: 0,
                season: prev?.season,
                episode: prev?.episode,
                watched: false
            )
        }
        return copy
    }

    public var nonGenericEpisodeTitle: String? {
        let parsedCode = EpisodeTitleFormatter.parseEpisodeCode(episodeCode)
        return EpisodeTitleFormatter.nonGenericEpisodeTitle(
            episodeTitle,
            seriesTitle: title,
            season: directPlayTarget?.season ?? nextUp?.season ?? progress?.season ?? parsedCode?.season,
            episode: directPlayTarget?.episode ?? nextUp?.episode ?? progress?.episode ?? parsedCode?.episode,
            episodeCode: episodeCode
        )
    }
}
