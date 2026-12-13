import Foundation

public struct LibraryBrowseSnapshot: Sendable {
    public var payload: TvLibraryResponse
    public var localItems: [TvMediaCard]
    public var localOffset: Int
    public var localHasMore: Bool
    public var fetchedAt: Date
    public var refreshNonce: Int
    public var etag: String?

    public init(
        payload: TvLibraryResponse,
        localItems: [TvMediaCard],
        localOffset: Int,
        localHasMore: Bool,
        fetchedAt: Date,
        refreshNonce: Int,
        etag: String? = nil
    ) {
        self.payload = payload
        self.localItems = localItems
        self.localOffset = localOffset
        self.localHasMore = localHasMore
        self.fetchedAt = fetchedAt
        self.refreshNonce = refreshNonce
        self.etag = etag
    }
}

public enum LibraryBrowseMemoryCache {
    @MainActor
    public static let shared = BoundedLRUMemoryCache<LibraryBrowseSnapshot>(
        maxEntries: DeviceMemoryProfile.current.libraryCacheMaxEntries
    )
}

public enum LibraryMediaTypeFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all
    case movie
    case series

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "Alle"
        case .movie: return "Filmer"
        case .series: return "Serier"
        }
    }

    public var apiMediaType: String { rawValue }
}

public enum LibraryFilterSection: String, CaseIterable, Identifiable, Sendable {
    case all
    case monitored
    case watchlist
    case watched

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "Alle"
        case .monitored: return "Følger"
        case .watchlist: return "Huskeliste"
        case .watched: return "Sett"
        }
    }

    public func pillBadgeText(counts: TvLibraryCounts?, mediaType: LibraryMediaTypeFilter = .all) -> String? {
        countValue(from: counts, mediaType: mediaType).map(String.init)
    }

    public var apiSection: String {
        switch self {
        case .all: return "local"
        case .monitored: return "monitored"
        case .watchlist: return "watchlist"
        case .watched: return "watched"
        }
    }

    public func countValue(from counts: TvLibraryCounts?, mediaType: LibraryMediaTypeFilter = .all) -> Int? {
        guard let counts else { return nil }
        switch self {
        case .all:
            switch mediaType {
            case .all: return counts.localTotal
            case .movie: return counts.localMovies ?? counts.localTotal
            case .series: return counts.localSeries ?? counts.localTotal
            }
        case .monitored:
            switch mediaType {
            case .all: return counts.monitored
            case .movie: return counts.monitoredMovies ?? counts.monitored
            case .series: return counts.monitoredSeries ?? counts.monitored
            }
        case .watchlist:
            return counts.watchlist
        case .watched:
            switch mediaType {
            case .all: return counts.watched
            case .movie: return counts.watchedMovies ?? counts.watched
            case .series: return counts.watchedSeries ?? counts.watched
            }
        }
    }

    public static func resolveInitialSection(
        counts: TvLibraryCounts?,
        didApplyInitialFallback: Bool,
        current: LibraryFilterSection
    ) -> (section: LibraryFilterSection, didApplyInitialFallback: Bool) {
        guard !didApplyInitialFallback, let counts else {
            return (current, didApplyInitialFallback)
        }
        if current == .all, counts.localTotal == 0 {
            if (counts.monitored ?? 0) > 0 {
                return (.monitored, true)
            }
            if counts.watchlist > 0 {
                return (.watchlist, true)
            }
        }
        return (current, true)
    }

    public var emptyHeadline: String {
        switch self {
        case .all: return "Biblioteket er tomt"
        case .monitored: return "Ingen serier følges"
        case .watchlist: return "Huskelisten venter"
        case .watched: return "Ingen sette titler ennå"
        }
    }

    public var emptyActionTitle: String? {
        switch self {
        case .all, .watchlist, .watched: return "Utforsk filmer"
        case .monitored: return "Utforsk serier"
        }
    }

    public var emptyActionSymbol: String {
        switch self {
        case .monitored: return "tv"
        case .all, .watchlist, .watched: return "film"
        }
    }

    public var emptyTargetTab: MainNavigationTab {
        switch self {
        case .monitored: return .series
        case .all, .watchlist, .watched: return .movies
        }
    }
}

public enum LibraryTierFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all
    case nvme
    case archive

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        switch raw {
        case "nvme", "ssd":
            self = .nvme
        case "archive", "hdd":
            self = .archive
        case "all", "vfs", "infinidysk", "":
            self = .all
        default:
            self = .all
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var label: String {
        switch self {
        case .all: return LunaCopy.libraryTierAllLabel
        case .nvme: return LunaCopy.libraryTierNvmeLabel
        case .archive: return LunaCopy.libraryTierArchiveLabel
        }
    }

    public func countValue(
        from counts: TvLibraryCounts?,
        for section: LibraryFilterSection,
        mediaType: LibraryMediaTypeFilter = .all
    ) -> Int? {
        guard let counts, section == .all else { return nil }
        switch mediaType {
        case .all:
            switch self {
            case .all:
                return counts.localTotal
            case .nvme:
                if let moviesNvme = counts.localMoviesNvme, let seriesNvme = counts.localSeriesNvme {
                    return moviesNvme + seriesNvme
                }
                return counts.nvme
            case .archive:
                if let moviesArchive = counts.localMoviesArchive, let seriesArchive = counts.localSeriesArchive {
                    return moviesArchive + seriesArchive
                }
                return counts.archive
            }
        case .movie:
            switch self {
            case .all: return counts.localMovies ?? counts.localTotal
            case .nvme: return counts.localMoviesNvme ?? counts.nvme
            case .archive: return counts.localMoviesArchive ?? counts.archive
            }
        case .series:
            switch self {
            case .all: return counts.localSeries ?? counts.localTotal
            case .nvme: return counts.localSeriesNvme ?? counts.nvme
            case .archive: return counts.localSeriesArchive ?? counts.archive
            }
        }
    }
}

public enum LibrarySortOption: String, CaseIterable, Identifiable, Sendable {
    case recent
    case rating
    case title

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .recent: return "Nylig lagt til"
        case .rating: return "Høyest vurdert"
        case .title: return "Alfabetisk"
        }
    }
}
