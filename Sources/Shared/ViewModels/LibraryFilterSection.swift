import Foundation

public struct LibraryBrowseSnapshot: Sendable {
    public var payload: TvLibraryResponse
    public var fetchedAt: Date
    public var refreshNonce: Int
    public var etag: String?

    public init(
        payload: TvLibraryResponse,
        fetchedAt: Date,
        refreshNonce: Int,
        etag: String? = nil
    ) {
        self.payload = payload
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
