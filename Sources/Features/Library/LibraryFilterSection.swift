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

public enum LibraryFilterSection: String, CaseIterable, Identifiable, Sendable {
    case all
    case movies
    case series

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "Alle"
        case .movies: return "Filmer"
        case .series: return "Serier"
        }
    }

    public var apiSection: String { "watchlist" }

    public var apiMediaType: String { "all" }

    public var supportsTierFilters: Bool { false }

    public func countValue(from counts: TvLibraryCounts?) -> Int? {
        guard let counts else { return nil }
        switch self {
        case .all:
            return counts.watchlist
        case .movies, .series:
            return nil
        }
    }

    public var emptyHeadline: String {
        switch self {
        case .all: return "Huskelisten er tom"
        case .movies: return "Ingen filmer på huskelisten"
        case .series: return "Ingen serier på huskelisten"
        }
    }

    public var emptyActionTitle: String? {
        switch self {
        case .all, .movies: return "Utforsk filmer"
        case .series: return "Utforsk serier"
        }
    }

    public var emptyActionSymbol: String {
        switch self {
        case .series: return "tv"
        case .all, .movies: return "film"
        }
    }

    public var emptyTargetTab: MainNavigationTab {
        switch self {
        case .series: return .series
        case .all, .movies: return .movies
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

    public func pillTitle(count: Int?) -> String {
        if let count {
            return "\(label)\u{00A0}· \(count)"
        }
        return label
    }

    public func countValue(
        from counts: TvLibraryCounts?,
        for section: LibraryFilterSection
    ) -> Int? {
        guard let counts, section.supportsTierFilters else { return nil }
        switch section {
        case .movies:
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
        case .all:
            return nil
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
