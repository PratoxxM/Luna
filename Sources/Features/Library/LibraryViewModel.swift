import Foundation
import Observation

@MainActor
@Observable
public final class LibraryViewModel {
    public var activeSection: LibraryFilterSection = .all
    public var selectedMediaType: LibraryMediaTypeFilter = .all
    public var selectedTier: LibraryTierFilter = .all
    public var selectedSort: LibrarySortOption = .recent
    public var hideWatchedInWatchlist: Bool = false
    public var watchlistSort: LibrarySortOption = .recent
    public var didApplyInitialSectionFallback: Bool = false

    public internal(set) var libraryPayload: TvLibraryResponse?
    public internal(set) var lastKnownCounts: TvLibraryCounts?
    public internal(set) var localItems: [TvMediaCard] = []
    @ObservationIgnored public internal(set) var localOffset: Int = 0
    public internal(set) var localHasMore: Bool = false
    @ObservationIgnored public internal(set) var cachedEtag: String?
    public internal(set) var isLoading: Bool = true
    public internal(set) var isLoadingMoreLocal: Bool = false
    public internal(set) var errorMessage: String?
    public var mutationErrorBanner: String?
    @ObservationIgnored public var lastSeenRefreshNonce: Int = -1
    @ObservationIgnored public internal(set) var isUnloadedForMemoryWarning: Bool = false

    @ObservationIgnored internal var reloadTask: Task<Void, Never>?
    @ObservationIgnored internal var loadMoreTask: Task<Void, Never>?
    @ObservationIgnored internal var reloadGeneration: UInt64 = 0
    @ObservationIgnored internal var loadedQueryKey: String?
    @ObservationIgnored internal let pageSize: Int

    public init(pageSize: Int = DeviceMemoryProfile.current.libraryPageSize) {
        self.pageSize = max(1, pageSize)
    }

    public var effectiveCounts: TvLibraryCounts? {
        libraryPayload?.counts ?? lastKnownCounts
    }

    public func count(for tier: LibraryTierFilter) -> Int? {
        guard supportsTierFilters else { return nil }
        return tier.countValue(from: effectiveCounts, for: activeSection, mediaType: selectedMediaType)
    }

    public var supportsTierFilters: Bool {
        activeSection == .all
    }

    public var supportsServerPaginatedSection: Bool {
        activeSection != .watchlist
    }

    public var supportsWatchlistFilters: Bool {
        activeSection == .watchlist
    }

    public var activeSortOption: LibrarySortOption {
        get { supportsWatchlistFilters ? watchlistSort : selectedSort }
        set {
            if supportsWatchlistFilters {
                watchlistSort = newValue
            } else {
                selectedSort = newValue
            }
        }
    }

    internal var effectiveTierRawValue: String {
        supportsTierFilters ? selectedTier.rawValue : "all"
    }

    internal var effectiveSortRawValue: String {
        supportsServerPaginatedSection ? selectedSort.rawValue : "recent"
    }

    internal var shouldUseDiskSWRStore: Bool {
        effectiveTierRawValue == "all" && effectiveSortRawValue == "recent"
    }

    public var activeMediaCards: [TvMediaCard] {
        switch activeSection {
        case .watchlist:
            let base = libraryPayload?.watchlist ?? []
            let typeFiltered = filterBySelectedMediaType(base)
            let filtered = hideWatchedInWatchlist ? typeFiltered.filter { !$0.isCardWatched } : typeFiltered
            switch watchlistSort {
            case .recent:
                return filtered
            case .rating:
                return filtered.sorted { lhs, rhs in
                    let r0 = lhs.imdbRating ?? -1
                    let r1 = rhs.imdbRating ?? -1
                    if r0 != r1 { return r0 > r1 }
                    return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }
            case .title:
                return filtered.sorted {
                    $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
            }
        case .all, .monitored, .watched:
            return localItems
        }
    }

    internal func filterBySelectedMediaType(_ cards: [TvMediaCard]) -> [TvMediaCard] {
        switch selectedMediaType {
        case .all:
            return cards
        case .movie:
            return cards.filter { $0.mediaType == "movie" }
        case .series:
            return cards.filter { $0.mediaType == "series" || $0.mediaType == "tv" }
        }
    }

    internal func extractPaginatedItems(from payload: TvLibraryResponse) -> (items: [TvMediaCard], hasMore: Bool) {
        switch activeSection {
        case .all:
            return (payload.localItems, payload.localHasMore ?? false)
        case .monitored:
            if let monitored = payload.monitoredItems {
                return (monitored, payload.monitoredHasMore ?? false)
            }
            let combined = (payload.localItems + payload.watchlist).filter { $0.isMonitoredFlag }
            return (filterBySelectedMediaType(combined), false)
        case .watched:
            if let watched = payload.watchedItems {
                return (watched, payload.watchedHasMore ?? false)
            }
            let combined = (payload.localItems + payload.watchlist).filter { $0.isCardWatched }
            return (filterBySelectedMediaType(combined), false)
        case .watchlist:
            return ([], false)
        }
    }

    public nonisolated static func neighborCardID(afterRemoving removedID: String, from orderedIDs: [String]) -> String? {
        guard let index = orderedIDs.firstIndex(of: removedID) else {
            return orderedIDs.first
        }
        let nextIndex = index + 1
        if nextIndex < orderedIDs.count {
            return orderedIDs[nextIndex]
        }
        let prevIndex = index - 1
        if prevIndex >= 0 {
            return orderedIDs[prevIndex]
        }
        return nil
    }

    public func queryKey(for session: any TabSessionContext) -> String {
        "\(session.serverBaseURL?.absoluteString ?? "")#\(activeSection.rawValue)#\(selectedMediaType.rawValue)#\(effectiveTierRawValue)#\(effectiveSortRawValue)#\(session.roomName)#\(session.hardwareProfile)"
    }

    public func loadLibrary(
        forceNetwork: Bool = false,
        session: any TabSessionContext,
        generation: UInt64? = nil,
        didAttemptFailover: Bool = false
    ) async {
        guard let client = session.makeLibraryClient() else { return }
        var targetKey = queryKey(for: session)
        let currentNonce = session.libraryRefreshNonce
        let wasUnloaded = isUnloadedForMemoryWarning

        if loadedQueryKey != targetKey {
            loadedQueryKey = targetKey
            libraryPayload = nil
            localItems = []
            localOffset = 0
            localHasMore = false
            cachedEtag = nil
        }

        if let cached = LibraryBrowseMemoryCache.shared.snapshot(for: targetKey) {
            if libraryPayload != cached.payload { libraryPayload = cached.payload }
            if lastKnownCounts != cached.payload.counts { lastKnownCounts = cached.payload.counts }
            if localItems != cached.localItems { localItems = cached.localItems }
            localOffset = cached.localOffset
            if localHasMore != cached.localHasMore { localHasMore = cached.localHasMore }
            cachedEtag = cached.etag
            if isLoading { isLoading = false }
            isUnloadedForMemoryWarning = false
            let switchedSection = applyInitialSectionResolutionIfNeeded(counts: cached.payload.counts)
            if switchedSection {
                targetKey = queryKey(for: session)
                loadedQueryKey = targetKey
                if libraryPayload != nil { libraryPayload = nil }
                if !localItems.isEmpty { localItems = [] }
                localOffset = 0
                if localHasMore { localHasMore = false }
                cachedEtag = nil
                if !isLoading { isLoading = true }
            } else if !forceNetwork,
                      !wasUnloaded,
                      TabContentFreshnessPolicy.isCacheFresh(
                          hasCachedContent: true,
                          lastValidatedAt: cached.fetchedAt,
                          cachedRefreshNonce: cached.refreshNonce,
                          currentRefreshNonce: currentNonce,
                          freshnessInterval: TabContentFreshnessPolicy.effectiveFreshnessInterval
                      ) {
                if errorMessage != nil { errorMessage = nil }
                return
            }
        } else if shouldUseDiskSWRStore {
            let host = session.serverBaseURL?.host
            let room = session.roomName
            let profile = session.hardwareProfile
            let sectionApi = activeSection.apiSection
            let mediaApi = selectedMediaType.apiMediaType
            let memDisk = DiskSWRStore.libraryMemorySnapshot(
                section: sectionApi,
                mediaType: mediaApi,
                serverHost: host,
                roomName: room,
                hardwareProfile: profile
            )
            let diskSnap: CachedLibrarySnapshot?
            if let memDisk {
                diskSnap = memDisk
            } else {
                diskSnap = await DiskSWRStore.loadLibraryAsync(
                    section: sectionApi,
                    mediaType: mediaApi,
                    serverHost: host,
                    roomName: room,
                    hardwareProfile: profile
                )
            }
            guard !Task.isCancelled, (generation == nil || generation == reloadGeneration), queryKey(for: session) == targetKey else {
                if generation == nil || generation == reloadGeneration {
                    isLoading = false
                }
                return
            }
            if let diskSnap {
                libraryPayload = diskSnap.payload
                lastKnownCounts = diskSnap.payload.counts
                let extracted = extractPaginatedItems(from: diskSnap.payload)
                localItems = extracted.items
                localOffset = extracted.items.count
                localHasMore = extracted.hasMore
                cachedEtag = diskSnap.etag
                isLoading = false
                isUnloadedForMemoryWarning = false
                if applyInitialSectionResolutionIfNeeded(counts: diskSnap.payload.counts) {
                    targetKey = queryKey(for: session)
                    loadedQueryKey = targetKey
                    libraryPayload = nil
                    localItems = []
                    localOffset = 0
                    localHasMore = false
                    cachedEtag = nil
                    isLoading = true
                }
            } else {
                libraryPayload = nil
                localItems = []
                localOffset = 0
                localHasMore = false
                cachedEtag = nil
                isLoading = true
            }
        } else {
            if libraryPayload != nil { libraryPayload = nil }
            if !localItems.isEmpty { localItems = [] }
            localOffset = 0
            if localHasMore { localHasMore = false }
            cachedEtag = nil
            if !isLoading { isLoading = true }
        }
        if errorMessage != nil { errorMessage = nil }

        do {
            let effectiveIfNoneMatch = (forceNetwork || libraryPayload == nil) ? nil : cachedEtag
            let result = try await client.fetchLibrary(
                section: activeSection.apiSection,
                tier: effectiveTierRawValue,
                mediaType: selectedMediaType.apiMediaType,
                sort: effectiveSortRawValue,
                offset: 0,
                limit: pageSize,
                ifNoneMatch: effectiveIfNoneMatch
            )
            guard !Task.isCancelled,
                  (generation == nil || generation == reloadGeneration),
                  queryKey(for: session) == targetKey else {
                if generation == nil || generation == reloadGeneration {
                    isLoading = false
                }
                return
            }
            switch result {
            case .notModified:
                isUnloadedForMemoryWarning = false
                if let payload = libraryPayload {
                    persistLibrarySnapshot(
                        for: targetKey,
                        payload: payload,
                        fetchedAt: Date(),
                        refreshNonce: session.libraryRefreshNonce
                    )
                }
            case .updated(let res, let newEtag, let rawData):
                if libraryPayload != res { libraryPayload = res }
                if lastKnownCounts != res.counts { lastKnownCounts = res.counts }
                let extracted = extractPaginatedItems(from: res)
                if localItems != extracted.items { localItems = extracted.items }
                localOffset = extracted.items.count
                if localHasMore != extracted.hasMore { localHasMore = extracted.hasMore }
                cachedEtag = newEtag
                isUnloadedForMemoryWarning = false
                persistLibrarySnapshot(
                    for: targetKey,
                    payload: res,
                    fetchedAt: Date(),
                    refreshNonce: session.libraryRefreshNonce,
                    preserveExistingEtag: false
                )
                if shouldUseDiskSWRStore {
                    DiskSWRStore.saveLibraryInBackground(
                        rawPayloadData: rawData,
                        etag: newEtag,
                        section: activeSection.apiSection,
                        mediaType: selectedMediaType.apiMediaType,
                        serverHost: session.serverBaseURL?.host,
                        roomName: session.roomName,
                        hardwareProfile: session.hardwareProfile,
                        decodedPayload: res
                    )
                }
                if applyInitialSectionResolutionIfNeeded(counts: res.counts) {
                    loadedQueryKey = nil
                    cachedEtag = nil
                    libraryPayload = nil
                    localItems = []
                    localOffset = 0
                    localHasMore = false
                    isLoading = true
                    return
                }
            }
        } catch where LunaCoreError.isCancellation(error) {
            if generation == nil || generation == reloadGeneration {
                isLoading = false
            }
            return
        } catch LunaCoreError.unauthorized {
            LibraryBrowseMemoryCache.shared.clear()
            session.unpairDevice()
        } catch where ServerFailoverPolicy.isFailoverEligibleError(error) {
            if !didAttemptFailover, await session.probeAndFailoverServerURLIfNeeded() {
                guard !Task.isCancelled, (generation == nil || generation == reloadGeneration) else { return }
                lastSeenRefreshNonce = session.libraryRefreshNonce
                await loadLibrary(
                    forceNetwork: forceNetwork,
                    session: session,
                    generation: generation,
                    didAttemptFailover: true
                )
                return
            }
            guard !Task.isCancelled, (generation == nil || generation == reloadGeneration) else { return }
            if libraryPayload == nil {
                errorMessage = LunaCopy.friendlyErrorMessage(error)
            }
        } catch {
            guard !Task.isCancelled, (generation == nil || generation == reloadGeneration) else { return }
            if libraryPayload == nil {
                errorMessage = LunaCopy.friendlyErrorMessage(error)
            }
        }
        if generation == nil || generation == reloadGeneration {
            if isLoading { isLoading = false }
        }
    }

    public func cancelAllTasks() {
        reloadTask?.cancel()
        reloadTask = nil
        loadMoreTask?.cancel()
        loadMoreTask = nil
        reloadGeneration &+= 1
        if isLoading { isLoading = false }
        if isLoadingMoreLocal { isLoadingMoreLocal = false }
    }

    internal func cancelPendingLoadsForOptimisticMutation() {
        reloadTask?.cancel()
        reloadTask = nil
        loadMoreTask?.cancel()
        loadMoreTask = nil
        if isLoadingMoreLocal { isLoadingMoreLocal = false }
        reloadGeneration &+= 1
    }

    @discardableResult
    internal func applyInitialSectionResolutionIfNeeded(counts: TvLibraryCounts) -> Bool {
        let resolution = LibraryFilterSection.resolveInitialSection(
            counts: counts,
            didApplyInitialFallback: didApplyInitialSectionFallback,
            current: activeSection
        )
        if didApplyInitialSectionFallback != resolution.didApplyInitialFallback {
            didApplyInitialSectionFallback = resolution.didApplyInitialFallback
        }
        if resolution.section != activeSection {
            activeSection = resolution.section
            return true
        }
        return false
    }

    internal func persistLibrarySnapshot(
        for key: String,
        payload: TvLibraryResponse,
        fetchedAt: Date? = nil,
        refreshNonce: Int,
        preserveExistingEtag: Bool = true
    ) {
        let existing = LibraryBrowseMemoryCache.shared.snapshot(for: key)
        LibraryBrowseMemoryCache.shared.store(
            LibraryBrowseSnapshot(
                payload: payload,
                localItems: localItems,
                localOffset: localOffset,
                localHasMore: localHasMore,
                fetchedAt: fetchedAt ?? existing?.fetchedAt ?? Date(),
                refreshNonce: refreshNonce,
                etag: preserveExistingEtag ? (cachedEtag ?? existing?.etag) : cachedEtag
            ),
            for: key
        )
    }

    internal func showMutationError(_ error: Error) {
        mutationErrorBanner = "Kunne ikke lagre endringen: \(LunaCopy.friendlyErrorMessage(error))"
    }
}
