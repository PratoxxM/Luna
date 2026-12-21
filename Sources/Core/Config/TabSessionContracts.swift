import Foundation

public protocol CardMutatingClient: Sendable {
    func setWatchlist(listed: Bool, mediaType: String, ids: TvMediaIds, title: String, year: Int?) async throws
    @discardableResult
    func setWatched(
        watched: Bool,
        mediaType: String,
        ids: TvMediaIds,
        title: String,
        year: Int?,
        season: Int?,
        episode: Int?
    ) async throws -> TvWatchedMutationResponse
    func removeFromOngoing(mediaType: String, itemId: String?, ids: TvMediaIds, title: String?) async throws
    @discardableResult
    func removeFromList(rowId: String, mediaType: String, itemId: String?, ids: TvMediaIds, title: String?) async throws -> Bool
}

public extension CardMutatingClient {
    /// Resolves series episode target (`directPlayTarget` / `nextUp` / `progress`) when toggling watched state from a card.
    @discardableResult
    func setWatchedResolvingSeriesTarget(for card: TvMediaCard, watched: Bool) async throws -> TvWatchedMutationResponse {
        let s = card.directPlayTarget?.season ?? card.nextUp?.season ?? card.progress?.season
        let e = card.directPlayTarget?.episode ?? card.nextUp?.episode ?? card.progress?.episode
        if card.targetsSeriesEpisodeForWatchedMutation(watched: watched),
           let s, let e {
            return try await setWatched(
                watched: watched,
                mediaType: "episode",
                ids: card.ids,
                title: card.title,
                year: card.year,
                season: s,
                episode: e
            )
        } else {
            return try await setWatched(
                watched: watched,
                mediaType: card.mediaType,
                ids: card.ids,
                title: card.title,
                year: card.year,
                season: nil,
                episode: nil
            )
        }
    }
}

public protocol HomeClientProviding: CardMutatingClient {
    func fetchHomeConditional(ifNoneMatch: String?) async throws -> HomeConditionalResult
}

public protocol CatalogClientProviding: CardMutatingClient {
    func fetchCatalogConditional(
        kind: String,
        genre: String?,
        sort: String,
        norskOnly: Bool,
        localOnly: Bool,
        unwatchedOnly: Bool,
        page: Int,
        limit: Int,
        ifNoneMatch: String?
    ) async throws -> ConditionalHTTPResult<TvCatalogResponse>
}

public extension CatalogClientProviding {
    func fetchCatalogConditional(
        kind: String,
        genre: String?,
        sort: String,
        localOnly: Bool,
        unwatchedOnly: Bool,
        page: Int,
        limit: Int,
        ifNoneMatch: String?
    ) async throws -> ConditionalHTTPResult<TvCatalogResponse> {
        try await fetchCatalogConditional(
            kind: kind,
            genre: genre,
            sort: sort,
            norskOnly: false,
            localOnly: localOnly,
            unwatchedOnly: unwatchedOnly,
            page: page,
            limit: limit,
            ifNoneMatch: ifNoneMatch
        )
    }
}

public protocol LibraryClientProviding: CardMutatingClient {
    func fetchLibrary(
        section: String,
        tier: String,
        mediaType: String,
        sort: String,
        offset: Int,
        limit: Int,
        ifNoneMatch: String?
    ) async throws -> ConditionalHTTPResult<TvLibraryResponse>
}

public protocol SearchClientProviding: CardMutatingClient {
    func searchFull(query: String, limit: Int, kind: String) async throws -> TvSearchResponse
}

public extension SearchClientProviding {
    func searchFull(query: String, limit: Int = 30, kind: String = "all") async throws -> TvSearchResponse {
        try await searchFull(query: query, limit: limit, kind: kind)
    }
}

public protocol PairingClientProviding: Sendable {
    func requestPairingCode(
        model: String,
        osVersion: String,
        appVersion: String,
        capabilities: TvDeviceCapabilities,
        deviceKind: String
    ) async throws -> TvPairingRequestResponse
    func pollPairingCode(_ code: String) async throws -> (httpStatus: Int, response: TvPairingPollResponse)
}

extension LunaCoreClient: HomeClientProviding, CatalogClientProviding, LibraryClientProviding, SearchClientProviding, PairingClientProviding {}

@MainActor
public protocol TabSessionContext: AnyObject {
    var serverBaseURL: URL? { get }
    var roomName: String { get }
    var hardwareProfile: String { get }
    var homeRefreshNonce: Int { get }
    var catalogRefreshNonce: Int { get }
    var libraryRefreshNonce: Int { get }
    var hasActivePlayback: Bool { get }
    func makeHomeClient() -> (any HomeClientProviding)?
    func makeCatalogClient() -> (any CatalogClientProviding)?
    func makeLibraryClient() -> (any LibraryClientProviding)?
    func makeSearchClient() -> (any SearchClientProviding)?
    func notifyContentMutated()
    func unpairDevice()
    func probeAndFailoverServerURLIfNeeded() async -> Bool
}

public extension TabSessionContext {
    var catalogRefreshNonce: Int { homeRefreshNonce }
    var libraryRefreshNonce: Int { homeRefreshNonce }
    func probeAndFailoverServerURLIfNeeded() async -> Bool { false }
}

@MainActor
public protocol SearchSessionContext: TabSessionContext {
    func loadRecentSearches() -> [String]
    @discardableResult
    func recordRecentSearch(_ term: String) -> [String]
    func clearRecentSearches()
}

@MainActor
public protocol ServerDiscoveryProviding: AnyObject {
    var servers: [DiscoveredLunaCoreServer] { get }
    var isSearching: Bool { get }
    func start()
    func stop()
}

public struct PairingDeviceMetadata: Sendable, Equatable {
    public let model: String
    public let osVersion: String
    public let appVersion: String
    public let deviceKind: String

    public init(
        model: String,
        osVersion: String,
        appVersion: String,
        deviceKind: String = DeviceHardwareCapabilities.clientDeviceKind
    ) {
        self.model = model
        self.osVersion = osVersion
        self.appVersion = appVersion
        self.deviceKind = deviceKind
    }
}

@MainActor
public protocol PairingSessionContext: AnyObject {
    var deviceMetadata: PairingDeviceMetadata { get }
    func makePairingClient(baseURL: URL) -> (any PairingClientProviding)?
    func completePairing(
        baseURL: URL,
        token: String,
        pairedDevice: TvPairedDeviceInfo,
        localHostnameURL: URL?
    )
}
