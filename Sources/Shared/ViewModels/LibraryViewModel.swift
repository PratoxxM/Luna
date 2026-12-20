import Foundation
import Observation

@MainActor
@Observable
public final class LibraryViewModel {
    public var activeSection: LibraryFilterSection = .all {
        didSet {
            if activeSection != oldValue {
                recomputeActiveMediaCards()
            }
        }
    }
    public var hideWatched: Bool = false {
        didSet {
            if hideWatched != oldValue {
                recomputeActiveMediaCards()
            }
        }
    }
    public var watchlistSort: LibrarySortOption = .recent {
        didSet {
            if watchlistSort != oldValue {
                recomputeActiveMediaCards()
            }
        }
    }
    public var didApplyInitialSectionFallback: Bool = false

    public internal(set) var libraryPayload: TvLibraryResponse? {
        didSet {
            recomputeActiveMediaCards()
        }
    }
    public private(set) var activeMediaCards: [TvMediaCard] = []
    public internal(set) var lastKnownCounts: TvLibraryCounts?
    public internal(set) var lastKnownStorage: TvLibraryStorageSummary?
    @ObservationIgnored public internal(set) var cachedEtag: String?
    public internal(set) var isLoading: Bool = true
    public internal(set) var errorMessage: String?
    public var mutationErrorBanner: String?
    @ObservationIgnored public var lastSeenRefreshNonce: Int = -1
    @ObservationIgnored public internal(set) var isUnloadedForMemoryWarning: Bool = false

    @ObservationIgnored internal var reloadTask: Task<Void, Never>?
    @ObservationIgnored internal var reloadGeneration: UInt64 = 0
    @ObservationIgnored internal var loadedQueryKey: String?
    @ObservationIgnored internal let pageSize: Int

    public init(pageSize: Int = DeviceMemoryProfile.current.libraryPageSize) {
        self.pageSize = max(1, pageSize)
    }

    public var effectiveCounts: TvLibraryCounts? {
        libraryPayload?.counts ?? lastKnownCounts
    }

    public var effectiveStorage: TvLibraryStorageSummary? {
        libraryPayload?.storage ?? lastKnownStorage
    }

    public var activeSortOption: LibrarySortOption {
        get { watchlistSort }
        set { watchlistSort = newValue }
    }

    internal var shouldUseDiskSWRStore: Bool { true }

    public var hasItemsHiddenByWatchedFilter: Bool {
        guard hideWatched else { return false }
        let base = libraryPayload?.watchlist ?? []
        return base.contains { card in
            let matchesSection = switch activeSection {
            case .all: true
            case .movies: card.mediaType == "movie"
            case .series: card.mediaType == "series"
            }
            return matchesSection && card.isCardWatched
        }
    }

    private func recomputeActiveMediaCards() {
        let base = libraryPayload?.watchlist ?? []
        let filtered = base.filter { card in
            switch activeSection {
            case .all:
                break
            case .movies:
                guard card.mediaType == "movie" else { return false }
            case .series:
                guard card.mediaType == "series" else { return false }
            }
            if hideWatched && card.isCardWatched {
                return false
            }
            return true
        }
        let nextCards: [TvMediaCard]
        switch watchlistSort {
        case .recent:
            nextCards = filtered
        case .rating:
            nextCards = filtered.sorted { lhs, rhs in
                let r0 = lhs.imdbRating ?? -1
                let r1 = rhs.imdbRating ?? -1
                if r0 != r1 { return r0 > r1 }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .title:
            nextCards = filtered.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        }
        if activeMediaCards != nextCards {
            activeMediaCards = nextCards
        }
    }

    public func queryKey(for session: any TabSessionContext) -> String {
        "\(session.serverBaseURL?.absoluteString ?? "")#\(activeSection.apiSection)#all#all#recent#\(session.roomName)#\(session.hardwareProfile)"
    }

    public func loadLibrary(
        forceNetwork: Bool = false,
        session: any TabSessionContext,
        generation: UInt64? = nil,
        didAttemptFailover: Bool = false
    ) async {
        guard let client = session.makeLibraryClient() else {
            if isLoading {
                isLoading = false
            }
            return
        }
        var targetKey = queryKey(for: session)
        let currentNonce = session.libraryRefreshNonce
        let wasUnloaded = isUnloadedForMemoryWarning

        if loadedQueryKey != targetKey {
            loadedQueryKey = targetKey
            libraryPayload = nil
            cachedEtag = nil
        }

        if let cached = LibraryBrowseMemoryCache.shared.snapshot(for: targetKey) {
            if libraryPayload != cached.payload { libraryPayload = cached.payload }
            if lastKnownCounts != cached.payload.counts { lastKnownCounts = cached.payload.counts }
            if let storage = cached.payload.storage, lastKnownStorage != storage { lastKnownStorage = storage }
            cachedEtag = cached.etag
            if isLoading { isLoading = false }
            isUnloadedForMemoryWarning = false
            let switchedSection = applyInitialSectionResolutionIfNeeded(counts: cached.payload.counts)
            if switchedSection {
                targetKey = queryKey(for: session)
                loadedQueryKey = targetKey
                if libraryPayload != nil { libraryPayload = nil }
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
            let mediaApi = "all"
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
                if let storage = diskSnap.payload.storage {
                    lastKnownStorage = storage
                }
                cachedEtag = diskSnap.etag
                isLoading = false
                isUnloadedForMemoryWarning = false
                if applyInitialSectionResolutionIfNeeded(counts: diskSnap.payload.counts) {
                    targetKey = queryKey(for: session)
                    loadedQueryKey = targetKey
                    libraryPayload = nil
                    cachedEtag = nil
                    isLoading = true
                }
            } else {
                libraryPayload = nil
                cachedEtag = nil
                isLoading = true
            }
        } else {
            if libraryPayload != nil { libraryPayload = nil }
            cachedEtag = nil
            if !isLoading { isLoading = true }
        }
        if errorMessage != nil { errorMessage = nil }

        do {
            let effectiveIfNoneMatch = (forceNetwork || libraryPayload == nil) ? nil : cachedEtag
            let result = try await client.fetchLibrary(
                section: activeSection.apiSection,
                tier: "all",
                mediaType: "all",
                sort: "recent",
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
                if let storage = res.storage, lastKnownStorage != storage { lastKnownStorage = storage }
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
                        mediaType: "all",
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
        reloadGeneration &+= 1
        if isLoading { isLoading = false }
    }

    internal func cancelPendingLoadsForOptimisticMutation() {
        reloadTask?.cancel()
        reloadTask = nil
        reloadGeneration &+= 1
    }

    @discardableResult
    internal func applyInitialSectionResolutionIfNeeded(counts: TvLibraryCounts) -> Bool {
        didApplyInitialSectionFallback = true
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
                fetchedAt: fetchedAt ?? existing?.fetchedAt ?? Date(),
                refreshNonce: refreshNonce,
                etag: preserveExistingEtag ? (cachedEtag ?? existing?.etag) : cachedEtag
            ),
            for: key
        )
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

    internal func showMutationError(_ error: Error) {
        mutationErrorBanner = "Kunne ikke lagre endringen: \(LunaCopy.friendlyErrorMessage(error))"
    }
}
