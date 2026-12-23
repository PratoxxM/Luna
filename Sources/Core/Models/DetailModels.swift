import Foundation

public struct TvSeasonSummary: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let seasonNumber: Int
    public let name: String
    public let episodeCount: Int
    public let posterUrl: String?
    public let airDate: String?
    public let watchedCount: Int?
    public let watched: Bool?

    public var id: Int { seasonNumber }

    public var localizedName: String {
        LunaCopy.localizedSeasonTitle(name, seasonNumber: seasonNumber)
    }

    public init(
        seasonNumber: Int,
        name: String,
        episodeCount: Int,
        posterUrl: String? = nil,
        airDate: String? = nil,
        watchedCount: Int? = nil,
        watched: Bool? = nil
    ) {
        self.seasonNumber = seasonNumber
        self.name = name
        self.episodeCount = episodeCount
        self.posterUrl = posterUrl
        self.airDate = airDate
        self.watchedCount = watchedCount
        self.watched = watched
    }
}

public struct TvEpisodeCard: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let itemId: String
    public let seasonNumber: Int
    public let episodeNumber: Int
    public let title: String
    public let overview: String?
    public let stillUrl: String?
    public let airDate: String?
    public let isUpcoming: Bool?
    public let airDateBadge: String?
    public let voteAverage: Double?
    public let runtimeSeconds: Double?
    public var watched: Bool
    public let availability: TvAvailabilityInfo?
    public var progress: TvWatchProgress?

    public var id: String { itemId }

    public var codeLabel: String {
        String(format: "E%02d", episodeNumber)
    }

    public var seasonEpisodeCode: String {
        String(format: "S%02dE%02d", seasonNumber, episodeNumber)
    }

    public var nonGenericTitle: String? {
        EpisodeTitleFormatter.nonGenericEpisodeTitle(
            title,
            season: seasonNumber,
            episode: episodeNumber,
            episodeCode: seasonEpisodeCode
        )
    }

    public init(
        itemId: String,
        seasonNumber: Int,
        episodeNumber: Int,
        title: String,
        overview: String? = nil,
        stillUrl: String? = nil,
        airDate: String? = nil,
        isUpcoming: Bool? = nil,
        airDateBadge: String? = nil,
        voteAverage: Double? = nil,
        runtimeSeconds: Double? = nil,
        watched: Bool,
        availability: TvAvailabilityInfo? = nil,
        progress: TvWatchProgress? = nil
    ) {
        self.itemId = itemId
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.title = title
        self.overview = overview
        self.stillUrl = stillUrl
        self.airDate = airDate
        self.isUpcoming = isUpcoming
        self.airDateBadge = airDateBadge
        self.voteAverage = voteAverage
        self.runtimeSeconds = runtimeSeconds
        self.watched = watched
        self.availability = availability
        self.progress = progress
    }

    public var formattedRuntime: String? {
        guard let runtimeSeconds, runtimeSeconds.isFinite, runtimeSeconds >= 60,
              let mins = Int(exactly: (runtimeSeconds / 60.0).rounded()) else { return nil }
        return "\(mins) min"
    }

    public var remainingMinutesLabel: String? {
        guard !watched,
              isUpcoming != true,
              let prog = progress,
              prog.positionSeconds.isFinite,
              prog.percent.isFinite,
              prog.positionSeconds > 30,
              prog.percent > 2,
              prog.percent < 95 else {
            return nil
        }
        let totalSec: Double
        if prog.durationSeconds.isFinite, prog.durationSeconds > prog.positionSeconds {
            totalSec = prog.durationSeconds
        } else if let rt = runtimeSeconds, rt.isFinite, rt > prog.positionSeconds {
            totalSec = rt
        } else {
            return nil
        }
        let mins = max(1, Int(floor((totalSec - prog.positionSeconds) / 60.0)))
        return "\(mins) min igjen"
    }

    public var cardMetaDurationLabel: String? {
        remainingMinutesLabel ?? formattedRuntime
    }
}

public struct TvCastMember: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let personId: Int?
    public let name: String
    public let character: String?
    public let profileUrl: String?

    public var id: String {
        personId.map { "person:\($0)#\(character ?? "")" } ?? "\(name)#\(character ?? "")"
    }

    public var filmographyRowPath: String {
        if let personId, personId > 0 {
            return "person:\(personId)"
        }
        return "person:name:\(name)"
    }

    public init(
        personId: Int? = nil,
        name: String,
        character: String? = nil,
        profileUrl: String? = nil
    ) {
        self.personId = personId
        self.name = name
        self.character = character
        self.profileUrl = profileUrl
    }
}

public struct TvItemDetail: Codable, Equatable, Sendable {
    public let itemId: String
    public let mediaType: String
    public let ids: TvMediaIds
    public let title: String
    public let originalTitle: String?
    public let tagline: String?
    public let overview: String?
    public let overviewNo: String?
    public let overviewEn: String?
    public let year: Int?
    public let status: String?
    public let runtimeSeconds: Double?
    public let genres: [String]?
    public let voteAverage: Double?
    public let rating: Double?
    public let imdbRating: Double?
    public let imdbVotes: Int?
    public let cast: [String]?
    public let castMembers: [TvCastMember]?
    public let directors: [String]?
    public let creators: [String]?
    public let posterUrl: String?
    public let backdropUrl: String?
    public let cardBackdropUrl: String?
    public let logoUrl: String?
    public let dominantColor: String?
    public let blurHash: String?
    public let badges: [String]?
    public let nextAirDateBadge: String?
    public var inWatchlist: Bool
    public var watched: Bool
    public var monitored: Bool?
    public var monitorMode: String?
    public let availability: TvAvailabilityInfo?
    public let progress: TvWatchProgress?
    public let selectedSeason: Int?
    public let nextUp: TvNextUpPointer?
    public let nextEpisode: TvNextEpisodeSummary?
    public let seasons: [TvSeasonSummary]?
    public let episodes: [TvEpisodeCard]?

    public init(
        itemId: String,
        mediaType: String,
        ids: TvMediaIds,
        title: String,
        originalTitle: String? = nil,
        tagline: String? = nil,
        overview: String? = nil,
        overviewNo: String? = nil,
        overviewEn: String? = nil,
        year: Int? = nil,
        status: String? = nil,
        runtimeSeconds: Double? = nil,
        genres: [String]? = nil,
        voteAverage: Double? = nil,
        rating: Double? = nil,
        imdbRating: Double? = nil,
        imdbVotes: Int? = nil,
        cast: [String]? = nil,
        castMembers: [TvCastMember]? = nil,
        directors: [String]? = nil,
        creators: [String]? = nil,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        cardBackdropUrl: String? = nil,
        logoUrl: String? = nil,
        dominantColor: String? = nil,
        blurHash: String? = nil,
        badges: [String]? = nil,
        nextAirDateBadge: String? = nil,
        inWatchlist: Bool,
        watched: Bool,
        monitored: Bool? = nil,
        monitorMode: String? = nil,
        availability: TvAvailabilityInfo? = nil,
        progress: TvWatchProgress? = nil,
        selectedSeason: Int? = nil,
        nextUp: TvNextUpPointer? = nil,
        nextEpisode: TvNextEpisodeSummary? = nil,
        seasons: [TvSeasonSummary]? = nil,
        episodes: [TvEpisodeCard]? = nil
    ) {
        self.itemId = itemId
        self.mediaType = mediaType
        self.ids = ids
        self.title = title
        self.originalTitle = originalTitle
        self.tagline = tagline
        self.overview = overview
        self.overviewNo = overviewNo
        self.overviewEn = overviewEn
        self.year = year
        self.status = status
        self.runtimeSeconds = runtimeSeconds
        self.genres = genres
        self.voteAverage = voteAverage
        self.rating = rating
        self.imdbRating = imdbRating
        self.imdbVotes = imdbVotes
        self.cast = cast
        self.castMembers = castMembers
        self.directors = directors
        self.creators = creators
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.cardBackdropUrl = cardBackdropUrl
        self.logoUrl = logoUrl
        self.dominantColor = dominantColor
        self.blurHash = blurHash
        self.badges = badges
        self.nextAirDateBadge = nextAirDateBadge
        self.inWatchlist = inWatchlist
        self.watched = watched
        self.monitored = monitored
        self.monitorMode = monitorMode
        self.availability = availability
        self.progress = progress
        self.selectedSeason = selectedSeason
        self.nextUp = nextUp
        self.nextEpisode = nextEpisode
        self.seasons = seasons
        self.episodes = episodes
    }

    public var isMonitoredFlag: Bool {
        monitored ?? false
    }

    public var displayRating: (value: Double, isImdb: Bool)? {
        if let im = imdbRating, im > 0 { return (im, true) }
        if let r = rating, r > 0 { return (r, false) }
        if let v = voteAverage, v > 0 { return (v, false) }
        return nil
    }

    public var preferredOverview: String? {
        for candidate in [overviewNo, overview, overviewEn] {
            if let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return text
            }
        }
        return nil
    }

    public nonisolated static func synopsisPreviewResult(_ raw: String, maxCharacters: Int) -> (text: String, isTruncated: Bool) {
        let normalized = raw
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map(String.init)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !normalized.isEmpty, maxCharacters > 0 else { return ("", false) }
        if normalized.count <= maxCharacters {
            return (normalized, false)
        }

        var cutIndex = normalized.index(normalized.startIndex, offsetBy: maxCharacters)
        if cutIndex < normalized.endIndex {
            let beforeCut = normalized[normalized.index(before: cutIndex)]
            let atCut = normalized[cutIndex]
            if !beforeCut.isWhitespace && !atCut.isWhitespace,
               let lastSpace = normalized[..<cutIndex].lastIndex(where: \.isWhitespace) {
                let keptCount = normalized.distance(from: normalized.startIndex, to: lastSpace)
                if keptCount >= max(1, maxCharacters / 3) {
                    cutIndex = lastSpace
                }
            }
        }

        let trailingPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?", "-", "–", "—", "…"]
        var preview = String(normalized[..<cutIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = preview.last, (last.isWhitespace || trailingPunctuation.contains(last)) {
            preview.removeLast()
        }
        return preview.isEmpty ? (normalized, false) : ("\(preview)…", true)
    }

    public nonisolated static func cleanSynopsisPreview(_ raw: String, maxCharacters: Int) -> String {
        synopsisPreviewResult(raw, maxCharacters: maxCharacters).text
    }

    public var compactCreditsLine: String? {
        let cleanPeople: ([String]?) -> [String] = { raw in
            guard let raw else { return [] }
            return raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(2)
                .map { $0 }
        }
        if mediaType == "series" {
            let lead = cleanPeople(creators)
            return lead.isEmpty ? nil : "Skapt av: \(lead.joined(separator: ", "))"
        }
        let lead = cleanPeople(directors)
        return lead.isEmpty ? nil : "Regi: \(lead.joined(separator: ", "))"
    }

    public var formattedRuntime: String? {
        guard let runtimeSeconds, runtimeSeconds.isFinite, runtimeSeconds >= 60,
              let totalMins = Int(exactly: (runtimeSeconds / 60.0).rounded()) else { return nil }
        if mediaType == "movie", totalMins >= 60 {
            let hours = totalMins / 60
            let mins = totalMins % 60
            return mins > 0 ? "\(hours) t \(mins) min" : "\(hours) t"
        }
        return "\(totalMins) min"
    }

    public nonisolated static func activeProgressRemainingAndEndTime(
        item: TvItemDetail,
        episodes: [TvEpisodeCard] = [],
        referenceDate: Date = Date(),
        timeZone: TimeZone = .current
    ) -> (remainingMinutes: Int, remainingLabel: String, endTimeLabel: String, fraction: Double)? {
        let resolvedProgress: (position: Double, duration: Double, percent: Double)? = {
            if item.mediaType == "series" {
                if let next = item.nextUp,
                   let match = episodes.first(where: { $0.seasonNumber == next.season && $0.episodeNumber == next.episode }),
                   let epProg = match.progress,
                   !match.watched,
                   epProg.positionSeconds.isFinite,
                   epProg.positionSeconds > 30,
                   epProg.percent.isFinite,
                   epProg.percent > 2,
                   epProg.percent < 90 {
                    let dur = (epProg.durationSeconds.isFinite && epProg.durationSeconds > epProg.positionSeconds)
                        ? epProg.durationSeconds
                        : (match.runtimeSeconds ?? item.runtimeSeconds ?? 0)
                    if dur.isFinite, dur > epProg.positionSeconds {
                        return (epProg.positionSeconds, dur, epProg.percent)
                    }
                }
                if let itemProg = item.progress,
                   itemProg.positionSeconds.isFinite,
                   itemProg.positionSeconds > 30,
                   itemProg.percent.isFinite,
                   itemProg.percent > 2,
                   itemProg.percent < 90,
                   (item.nextUp == nil || (itemProg.season == item.nextUp?.season && itemProg.episode == item.nextUp?.episode)) {
                    let dur = (itemProg.durationSeconds.isFinite && itemProg.durationSeconds > itemProg.positionSeconds)
                        ? itemProg.durationSeconds
                        : (item.runtimeSeconds ?? 0)
                    if dur.isFinite, dur > itemProg.positionSeconds {
                        return (itemProg.positionSeconds, dur, itemProg.percent)
                    }
                }
                return nil
            }
            guard !item.watched,
                  let prog = item.progress,
                  prog.positionSeconds.isFinite,
                  prog.positionSeconds > 30,
                  prog.percent.isFinite,
                  prog.percent > 2,
                  prog.percent < 90 else {
                return nil
            }
            let dur = (prog.durationSeconds.isFinite && prog.durationSeconds > prog.positionSeconds)
                ? prog.durationSeconds
                : (item.runtimeSeconds ?? 0)
            guard dur.isFinite, dur > prog.positionSeconds else { return nil }
            return (prog.positionSeconds, dur, prog.percent)
        }()

        guard let resolvedProgress else { return nil }
        let remainingSeconds = resolvedProgress.duration - resolvedProgress.position
        let remainingMinutes = max(1, Int(floor(remainingSeconds / 60.0)))
        let endTimeLabel = PlayerTimelinePolicy.formatFinishTimeText(
            remainingSeconds: Double(remainingMinutes) * 60.0,
            now: referenceDate,
            timeZone: timeZone
        ) ?? "Slutter --:--"
        let fraction = min(0.95, max(0.02, resolvedProgress.position / resolvedProgress.duration))
        return (remainingMinutes, "\(remainingMinutes) min igjen", endTimeLabel, fraction)
    }
}

public struct TvItemDetailResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let item: TvItemDetail
}

public struct TvSeasonDetailResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let tmdbId: Int
    public let seasonNumber: Int
    public let title: String
    public let episodes: [TvEpisodeCard]
}

public enum TvSearchKindFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case movie
    case series
    case person

    public static let mediaOnlyCases: [TvSearchKindFilter] = [.all, .movie, .series]

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "Alle"
        case .movie: return "Filmer"
        case .series: return "Serier"
        case .person: return "Personer"
        }
    }
}

public struct TvSearchResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let query: String
    public let kind: String?
    public let localCount: Int?
    public let items: [TvMediaCard]
    public let people: [TvCastMember]?
    /// Set when the server could not reach its metadata source; an empty result then means "unknown".
    public let degraded: Bool?

    public init(
        ok: Bool,
        query: String,
        kind: String? = nil,
        localCount: Int?,
        items: [TvMediaCard],
        people: [TvCastMember]? = nil,
        degraded: Bool? = nil
    ) {
        self.degraded = degraded
        self.ok = ok
        self.query = query
        self.kind = kind
        self.localCount = localCount
        self.items = items
        self.people = people
    }
}

public struct TvMutationAckResponse: Codable, Equatable, Sendable {
    public let ok: Bool

    public init(ok: Bool) {
        self.ok = ok
    }
}

public struct TvWatchedNextEpisode: Codable, Equatable, Hashable, Sendable {
    public let itemId: String
    public let season: Int
    public let episode: Int
    public let title: String
    public let stillUrl: String?
    public let runtimeSeconds: Double?

    public init(
        itemId: String,
        season: Int,
        episode: Int,
        title: String,
        stillUrl: String? = nil,
        runtimeSeconds: Double? = nil
    ) {
        self.itemId = itemId
        self.season = season
        self.episode = episode
        self.title = title
        self.stillUrl = stillUrl
        self.runtimeSeconds = runtimeSeconds
    }
}

public struct TvWatchedMutationResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let mediaType: String?
    public let tmdbId: Int?
    public let watched: Bool?
    public let season: Int?
    public let episode: Int?
    public let scope: String?
    public let affectedEpisodes: Int?
    public let seriesWatched: Bool?
    public let watchedEpisodes: Int?
    public let totalEpisodes: Int?
    public let nextEpisode: TvWatchedNextEpisode?

    public init(
        ok: Bool,
        mediaType: String? = nil,
        tmdbId: Int? = nil,
        watched: Bool? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        scope: String? = nil,
        affectedEpisodes: Int? = nil,
        seriesWatched: Bool? = nil,
        watchedEpisodes: Int? = nil,
        totalEpisodes: Int? = nil,
        nextEpisode: TvWatchedNextEpisode? = nil
    ) {
        self.ok = ok
        self.mediaType = mediaType
        self.tmdbId = tmdbId
        self.watched = watched
        self.season = season
        self.episode = episode
        self.scope = scope
        self.affectedEpisodes = affectedEpisodes
        self.seriesWatched = seriesWatched
        self.watchedEpisodes = watchedEpisodes
        self.totalEpisodes = totalEpisodes
        self.nextEpisode = nextEpisode
    }
}

public struct TvMonitorResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let monitored: Bool?
    public let monitorMode: String?
    public let profileId: String?

    public init(ok: Bool, monitored: Bool? = nil, monitorMode: String? = nil, profileId: String? = nil) {
        self.ok = ok
        self.monitored = monitored
        self.monitorMode = monitorMode
        self.profileId = profileId
    }
}

public struct TvNvmeStageResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let status: String?
    public let staged: Bool?
    public let alreadyLocal: Bool?
    public let alreadyQueued: Bool?
    public let expiresAt: String?
    public let stageExpiresAt: String?
    public let releaseTitle: String?
    public let jobId: String?
    public let reason: String?
    public let error: String?

    public init(
        ok: Bool,
        status: String? = nil,
        staged: Bool? = nil,
        alreadyLocal: Bool? = nil,
        alreadyQueued: Bool? = nil,
        expiresAt: String? = nil,
        stageExpiresAt: String? = nil,
        releaseTitle: String? = nil,
        jobId: String? = nil,
        reason: String? = nil,
        error: String? = nil
    ) {
        self.ok = ok
        self.status = status
        self.staged = staged
        self.alreadyLocal = alreadyLocal
        self.alreadyQueued = alreadyQueued
        self.expiresAt = expiresAt
        self.stageExpiresAt = stageExpiresAt
        self.releaseTitle = releaseTitle
        self.jobId = jobId
        self.reason = reason
        self.error = error
    }
}
