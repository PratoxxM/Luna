import Foundation
import Observation

public struct CatalogSortOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let subtitle: String

    public init(id: String, label: String, subtitle: String) {
        self.id = id
        self.label = label
        self.subtitle = subtitle
    }

    public static let allOptions: [CatalogSortOption] = [
        CatalogSortOption(
            id: "popular",
            label: "Mest populære",
            subtitle: "Titler med høyest interesse nå"
        ),
        CatalogSortOption(
            id: "top_rated",
            label: "Høyest rangert",
            subtitle: "Sortert etter høyeste vurdering"
        ),
        CatalogSortOption(
            id: "newest",
            label: "Nyeste",
            subtitle: "Nyeste utgivelser først"
        ),
        CatalogSortOption(
            id: "local_recent",
            label: "Nylig lagt til lokalt",
            subtitle: "Sist lagret på LunaCore"
        ),
    ]

    public static func label(for sortID: String) -> String {
        allOptions.first(where: { $0.id == sortID })?.label ?? "Mest populære"
    }
}

public struct CatalogBrowseSnapshot: Sendable {
    public var items: [TvMediaCard]
    public var availableGenres: [TvGenreChip]
    public var selectedGenreLabel: String?
    public var hasMore: Bool
    public var currentPage: Int
    public var fetchedAt: Date
    public var refreshNonce: Int
    public var etag: String?

    public init(
        items: [TvMediaCard],
        availableGenres: [TvGenreChip],
        selectedGenreLabel: String?,
        hasMore: Bool,
        currentPage: Int,
        fetchedAt: Date,
        refreshNonce: Int,
        etag: String? = nil
    ) {
        self.items = items
        self.availableGenres = availableGenres
        self.selectedGenreLabel = selectedGenreLabel
        self.hasMore = hasMore
        self.currentPage = currentPage
        self.fetchedAt = fetchedAt
        self.refreshNonce = refreshNonce
        self.etag = etag
    }
}

public enum CatalogBrowseMemoryCache {
    @MainActor
    public static let shared = BoundedLRUMemoryCache<CatalogBrowseSnapshot>(
        maxEntries: DeviceMemoryProfile.current.catalogCacheMaxEntries
    )
}

@MainActor
@Observable
public final class CatalogBrowseViewModel {
    public let mediaType: String
    public let isRootTab: Bool

    public var selectedGenreSlug: String?
    public var selectedGenreLabel: String?
    public var selectedSort: String = "popular"
    public var localOnly: Bool = false
    public var unwatchedOnly: Bool = false

    public private(set) var availableGenres: [TvGenreChip] = []
    public private(set) var items: [TvMediaCard] = []
    public private(set) var hasMore: Bool = false
    public private(set) var isLoading: Bool = true
    public private(set) var isLoadingMore: Bool = false
    public private(set) var errorMessage: String?
    public var mutationErrorBanner: String?

    @ObservationIgnored public private(set) var currentPage: Int = 1
    @ObservationIgnored public private(set) var cachedEtag: String?
    @ObservationIgnored public var lastSeenRefreshNonce: Int = -1
    @ObservationIgnored public private(set) var isUnloadedForMemoryWarning: Bool = false

    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var loadMoreTask: Task<Void, Never>?
    @ObservationIgnored private var reloadGeneration: UInt64 = 0
    @ObservationIgnored private var loadedTriggerKey: String?
    @ObservationIgnored private let pageSize: Int

    public init(
        mediaType: String,
        initialGenre: TvGenreChip? = nil,
        isRootTab: Bool = false,
        pageSize: Int = DeviceMemoryProfile.current.catalogPageSize
    ) {
        self.mediaType = mediaType
        self.isRootTab = isRootTab
        self.selectedGenreSlug = initialGenre?.slug
        self.selectedGenreLabel = initialGenre?.label
        self.pageSize = max(1, pageSize)
    }

    public static func makeCacheKey(
        serverBaseURL: URL?,
        mediaType: String,
        genreSlug: String? = nil,
        sort: String = "popular",
        localOnly: Bool = false,
        unwatchedOnly: Bool = false,
        roomName: String,
        hardwareProfile: String
    ) -> String {
        "\(serverBaseURL?.absoluteString ?? "")#\(mediaType)#\(genreSlug ?? "all")#\(sort)#\(localOnly)#\(unwatchedOnly)#\(roomName)#\(hardwareProfile)"
    }

    public var headerTitle: String {
        let kindLabel = (mediaType == "series" || mediaType == "tv") ? "Serier" : "Filmer"
        if let label = selectedGenreLabel, !label.isEmpty {
            return "\(label) · \(kindLabel)"
        }
        return kindLabel
    }

    public var hasActiveFilters: Bool {
        localOnly || unwatchedOnly || selectedGenreSlug != nil
    }

    public var isDefaultUnfilteredQuery: Bool {
        selectedGenreSlug == nil && selectedSort == "popular" && !localOnly && !unwatchedOnly
    }

    public func reloadTriggerKey(for session: any TabSessionContext) -> String {
        Self.makeCacheKey(
            serverBaseURL: session.serverBaseURL,
            mediaType: mediaType,
            genreSlug: selectedGenreSlug,
            sort: selectedSort,
            localOnly: localOnly,
            unwatchedOnly: unwatchedOnly,
            roomName: session.roomName,
            hardwareProfile: session.hardwareProfile
        )
    }

    public func resetFilters() {
        localOnly = false
        unwatchedOnly = false
        selectedGenreSlug = nil
        selectedGenreLabel = nil
    }

    public func handleActivation(session: any TabSessionContext, isActive: Bool) async {
        guard isActive else { return }
        cancelPendingLoadsAndBumpGeneration()
        let gen = reloadGeneration
        lastSeenRefreshNonce = session.catalogRefreshNonce
        await loadFirstPage(forceNetwork: false, session: session, generation: gen)
    }

    public func handleHomeRefreshNonceChange(
        _ newNonce: Int,
        isActiveTab: Bool,
        session: any TabSessionContext
    ) {
        guard isActiveTab, newNonce != lastSeenRefreshNonce else { return }
        lastSeenRefreshNonce = newNonce
        scheduleReloadFirstPage(forceNetwork: false, session: session)
    }

    public func scheduleReloadFirstPage(forceNetwork: Bool, session: any TabSessionContext) {
        cancelPendingLoadsAndBumpGeneration()
        let gen = reloadGeneration
        reloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadFirstPage(forceNetwork: forceNetwork, session: session, generation: gen)
            if self.reloadGeneration == gen {
                self.reloadTask = nil
            }
        }
    }

    public func scheduleLoadNextPage(session: any TabSessionContext) {
        guard !isLoadingMore, hasMore else { return }
        loadMoreTask?.cancel()
        loadMoreTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadNextPage(session: session)
        }
    }

    public func loadFirstPage(
        forceNetwork: Bool = false,
        session: any TabSessionContext,
        generation: UInt64? = nil,
        didAttemptFailover: Bool = false
    ) async {
        guard let client = session.makeCatalogClient() else { return }
        let triggerKey = reloadTriggerKey(for: session)
        let currentNonce = session.catalogRefreshNonce
        let wasUnloaded = isUnloadedForMemoryWarning

        if loadedTriggerKey != triggerKey {
            loadedTriggerKey = triggerKey
            cachedEtag = nil
            items = []
            hasMore = false
            currentPage = 1
        }

        if let cached = CatalogBrowseMemoryCache.shared.snapshot(for: triggerKey) {
            if items != cached.items {
                items = cached.items
            }
            if availableGenres.isEmpty && !cached.availableGenres.isEmpty && availableGenres != cached.availableGenres {
                availableGenres = cached.availableGenres
            }
            if selectedGenreSlug != nil, selectedGenreLabel == nil, selectedGenreLabel != cached.selectedGenreLabel {
                selectedGenreLabel = cached.selectedGenreLabel
            }
            if hasMore != cached.hasMore {
                hasMore = cached.hasMore
            }
            let cachedPage = max(1, cached.currentPage)
            if currentPage != cachedPage {
                currentPage = cachedPage
            }
            if cachedEtag != cached.etag {
                cachedEtag = cached.etag
            }
            let cachedIsLoading = cached.items.isEmpty
            if isLoading != cachedIsLoading {
                isLoading = cachedIsLoading
            }
            if isUnloadedForMemoryWarning {
                isUnloadedForMemoryWarning = false
            }

            if !forceNetwork,
               !wasUnloaded,
               TabContentFreshnessPolicy.isCacheFresh(
                   hasCachedContent: !cached.items.isEmpty,
                   lastValidatedAt: cached.fetchedAt,
                   cachedRefreshNonce: cached.refreshNonce,
                   currentRefreshNonce: currentNonce,
                   freshnessInterval: TabContentFreshnessPolicy.effectiveFreshnessInterval
               ) {
                if errorMessage != nil {
                    errorMessage = nil
                }
                if isLoading {
                    isLoading = false
                }
                return
            }
        } else if isDefaultUnfilteredQuery {
            let host = session.serverBaseURL?.host
            let room = session.roomName
            let profile = session.hardwareProfile
            let memDisk = DiskSWRStore.catalogMemorySnapshot(
                kind: mediaType,
                serverHost: host,
                roomName: room,
                hardwareProfile: profile
            )
            let diskSnap: CachedCatalogSnapshot?
            if let memDisk {
                diskSnap = memDisk
            } else {
                diskSnap = await DiskSWRStore.loadCatalogAsync(
                    kind: mediaType,
                    serverHost: host,
                    roomName: room,
                    hardwareProfile: profile
                )
            }
            guard !Task.isCancelled, (generation == nil || generation == reloadGeneration), reloadTriggerKey(for: session) == triggerKey else {
                if generation == nil || generation == reloadGeneration {
                    if isLoading {
                        isLoading = false
                    }
                }
                return
            }
            if let diskSnap, !diskSnap.payload.items.isEmpty {
                if items != diskSnap.payload.items {
                    items = diskSnap.payload.items
                }
                if let genres = diskSnap.payload.availableGenres, !genres.isEmpty, availableGenres != genres {
                    availableGenres = genres
                }
                if hasMore != diskSnap.payload.hasMore {
                    hasMore = diskSnap.payload.hasMore
                }
                if currentPage != 1 {
                    currentPage = 1
                }
                if cachedEtag != diskSnap.etag {
                    cachedEtag = diskSnap.etag
                }
                if isLoading {
                    isLoading = false
                }
                if isUnloadedForMemoryWarning {
                    isUnloadedForMemoryWarning = false
                }
            } else {
                if cachedEtag != nil {
                    cachedEtag = nil
                }
                if !isLoading {
                    isLoading = true
                }
            }
        } else {
            if cachedEtag != nil {
                cachedEtag = nil
            }
            if !isLoading {
                isLoading = true
            }
        }
        if errorMessage != nil {
            errorMessage = nil
        }

        do {
            let result = try await client.fetchCatalogConditional(
                kind: mediaType,
                genre: selectedGenreSlug,
                sort: selectedSort,
                localOnly: localOnly,
                unwatchedOnly: unwatchedOnly,
                page: 1,
                limit: pageSize,
                ifNoneMatch: (forceNetwork || items.isEmpty) ? nil : cachedEtag
            )
            guard !Task.isCancelled,
                  (generation == nil || generation == reloadGeneration),
                  reloadTriggerKey(for: session) == triggerKey else {
                if generation == nil || generation == reloadGeneration {
                    if isLoading {
                        isLoading = false
                    }
                }
                return
            }
            switch result {
            case .notModified:
                if isUnloadedForMemoryWarning {
                    isUnloadedForMemoryWarning = false
                }
                persistSnapshot(for: triggerKey, fetchedAt: Date(), refreshNonce: session.catalogRefreshNonce)
            case .updated(let res, let newEtag, let rawData):
                if currentPage != 1 {
                    currentPage = 1
                }
                if items != res.items {
                    items = res.items
                }
                if hasMore != res.hasMore {
                    hasMore = res.hasMore
                }
                if cachedEtag != newEtag {
                    cachedEtag = newEtag
                }
                if isUnloadedForMemoryWarning {
                    isUnloadedForMemoryWarning = false
                }
                if let genres = res.availableGenres, !genres.isEmpty, availableGenres != genres {
                    availableGenres = genres
                }
                if let serverGenre = res.genre, selectedGenreLabel != serverGenre.label {
                    selectedGenreLabel = serverGenre.label
                }
                persistSnapshot(
                    for: triggerKey,
                    fetchedAt: Date(),
                    refreshNonce: session.catalogRefreshNonce,
                    preserveExistingEtag: false
                )
                if isDefaultUnfilteredQuery {
                    DiskSWRStore.saveCatalogInBackground(
                        rawPayloadData: rawData,
                        etag: newEtag,
                        kind: mediaType,
                        serverHost: session.serverBaseURL?.host,
                        roomName: session.roomName,
                        hardwareProfile: session.hardwareProfile,
                        decodedPayload: res
                    )
                }
            }
        } catch where LunaCoreError.isCancellation(error) {
            if generation == nil || generation == reloadGeneration {
                if isLoading {
                    isLoading = false
                }
            }
            return
        } catch LunaCoreError.unauthorized {
            CatalogBrowseMemoryCache.shared.clear()
            session.unpairDevice()
        } catch where ServerFailoverPolicy.isFailoverEligibleError(error) {
            if !didAttemptFailover, await session.probeAndFailoverServerURLIfNeeded() {
                guard !Task.isCancelled, (generation == nil || generation == reloadGeneration) else { return }
                lastSeenRefreshNonce = session.catalogRefreshNonce
                await loadFirstPage(
                    forceNetwork: forceNetwork,
                    session: session,
                    generation: generation,
                    didAttemptFailover: true
                )
                return
            }
            guard !Task.isCancelled, (generation == nil || generation == reloadGeneration) else { return }
            if items.isEmpty {
                errorMessage = LunaCopy.friendlyErrorMessage(error)
            }
        } catch {
            guard !Task.isCancelled, (generation == nil || generation == reloadGeneration) else { return }
            if items.isEmpty {
                errorMessage = LunaCopy.friendlyErrorMessage(error)
            }
        }
        if generation == nil || generation == reloadGeneration {
            if isLoading {
                isLoading = false
            }
        }
    }

    public func loadNextPage(session: any TabSessionContext) async {
        guard !isLoadingMore, hasMore, let client = session.makeCatalogClient() else { return }
        let triggerKey = reloadTriggerKey(for: session)
        let gen = reloadGeneration
        isLoadingMore = true
        let nextPage = currentPage + 1
        defer {
            if gen == reloadGeneration {
                isLoadingMore = false
            }
        }

        do {
            let result = try await client.fetchCatalogConditional(
                kind: mediaType,
                genre: selectedGenreSlug,
                sort: selectedSort,
                localOnly: localOnly,
                unwatchedOnly: unwatchedOnly,
                page: nextPage,
                limit: pageSize,
                ifNoneMatch: nil
            )
            guard !Task.isCancelled, gen == reloadGeneration, reloadTriggerKey(for: session) == triggerKey else {
                return
            }
            guard case .updated(let res, _, _) = result else {
                return
            }
            currentPage = nextPage
            hasMore = res.hasMore
            let existingIDs = Set(items.map(\.id))
            let fresh = res.items.filter { !existingIDs.contains($0.id) }
            items.append(contentsOf: fresh)
            persistSnapshot(for: triggerKey)
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            CatalogBrowseMemoryCache.shared.clear()
            session.unpairDevice()
        } catch {
            guard !Task.isCancelled, gen == reloadGeneration else { return }
            showMutationError(error)
        }
    }

    public func toggleWatchlist(_ card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeCatalogClient() else { return }
        cancelPendingLoadsAndBumpGeneration()
        let nextListed = !(card.inWatchlist ?? false)
        let triggerKey = reloadTriggerKey(for: session)
        if let idx = items.firstIndex(where: { $0.id == card.id }) {
            items[idx].inWatchlist = nextListed
            persistSnapshot(for: triggerKey)
        }
        do {
            try await client.setWatchlist(
                listed: nextListed,
                mediaType: card.mediaType,
                ids: card.ids,
                title: card.title,
                year: card.year
            )
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            let bumped = session.catalogRefreshNonce &+ 1
            lastSeenRefreshNonce = bumped
            session.notifyContentMutated()
            persistSnapshot(for: triggerKey, refreshNonce: session.catalogRefreshNonce)
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            if let idx = items.firstIndex(where: { $0.id == card.id }) {
                items[idx].inWatchlist = card.inWatchlist
                persistSnapshot(for: triggerKey)
            }
            showMutationError(error)
        }
    }

    public func toggleWatched(_ card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeCatalogClient() else { return }
        cancelPendingLoadsAndBumpGeneration()
        let nextWatched = !card.isCardWatched
        let targetedEpisode = card.targetsSeriesEpisodeForWatchedMutation(watched: nextWatched)
        let originalCard = card
        let triggerKey = reloadTriggerKey(for: session)
        if !targetedEpisode, let idx = items.firstIndex(where: { $0.id == card.id }) {
            items[idx] = card.applyingWatchedMutation(
                TvWatchedMutationResponse(ok: true, watched: nextWatched, seriesWatched: card.mediaType == "series" ? nextWatched : nil),
                requestedWatched: nextWatched,
                targetedEpisode: false
            )
            persistSnapshot(for: triggerKey)
        }
        do {
            let response = try await client.setWatchedResolvingSeriesTarget(for: card, watched: nextWatched)
            let updatedCard = originalCard.applyingWatchedMutation(
                response,
                requestedWatched: nextWatched,
                targetedEpisode: targetedEpisode
            )
            if let idx = items.firstIndex(where: { $0.id == card.id }) {
                items[idx] = updatedCard
            }
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            if unwatchedOnly && updatedCard.isCardWatched {
                items.removeAll { $0.id == card.id }
            }
            let bumped = session.catalogRefreshNonce &+ 1
            lastSeenRefreshNonce = bumped
            session.notifyContentMutated()
            persistSnapshot(for: triggerKey, refreshNonce: session.catalogRefreshNonce)
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            if let idx = items.firstIndex(where: { $0.id == card.id }) {
                items[idx] = originalCard
                persistSnapshot(for: triggerKey)
            }
            showMutationError(error)
        }
    }

    private func cancelPendingLoadsAndBumpGeneration() {
        reloadTask?.cancel()
        reloadTask = nil
        loadMoreTask?.cancel()
        loadMoreTask = nil
        if isLoadingMore { isLoadingMore = false }
        reloadGeneration &+= 1
    }

    public func cancelAllTasks() {
        cancelPendingLoadsAndBumpGeneration()
        if isLoading { isLoading = false }
    }

    public func unloadForMemoryWarning() {
        cancelAllTasks()
        items = []
        availableGenres = []
        currentPage = 1
        hasMore = false
        cachedEtag = nil
        loadedTriggerKey = nil
        isLoading = false
        isLoadingMore = false
        isUnloadedForMemoryWarning = true
    }

    private func persistSnapshot(
        for triggerKey: String,
        fetchedAt: Date? = nil,
        refreshNonce: Int? = nil,
        preserveExistingEtag: Bool = true
    ) {
        let existing = CatalogBrowseMemoryCache.shared.snapshot(for: triggerKey)
        CatalogBrowseMemoryCache.shared.store(
            CatalogBrowseSnapshot(
                items: items,
                availableGenres: availableGenres,
                selectedGenreLabel: selectedGenreLabel,
                hasMore: hasMore,
                currentPage: currentPage,
                fetchedAt: fetchedAt ?? existing?.fetchedAt ?? Date(),
                refreshNonce: refreshNonce ?? existing?.refreshNonce ?? 0,
                etag: preserveExistingEtag ? (cachedEtag ?? existing?.etag) : cachedEtag
            ),
            for: triggerKey
        )
    }

    private func showMutationError(_ error: Error) {
        mutationErrorBanner = "Kunne ikke lagre endringen: \(LunaCopy.friendlyErrorMessage(error))"
    }
}
