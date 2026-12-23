import Foundation
import Observation

@MainActor
@Observable
public final class SearchViewModel {
    public struct SearchKindCounts: Equatable, Sendable {
        public let all: Int
        public let movies: Int
        public let series: Int
        public let people: Int

        public init(all: Int, movies: Int, series: Int, people: Int) {
            self.all = all
            self.movies = movies
            self.series = series
            self.people = people
        }

        public func count(for kind: TvSearchKindFilter) -> Int {
            switch kind {
            case .all: return all
            case .movie: return movies
            case .series: return series
            case .person: return people
            }
        }
    }

    public static let maxQueryLength = 80
    public static let degradedMessage = "Søket svarer ikke akkurat nå. Prøv igjen om litt."

    public static func filterSegmentTitle(
        for kind: TvSearchKindFilter,
        counts: SearchKindCounts?,
        hasCompletedSearch: Bool
    ) -> String {
        guard hasCompletedSearch, let counts else {
            return kind.label
        }
        return "\(kind.label)\u{00A0}· \(counts.count(for: kind))"
    }

    public let initialQuery: String
    public let isRootTab: Bool

    public var query: String {
        didSet {
            if query.count > Self.maxQueryLength {
                query = String(query.prefix(Self.maxQueryLength))
                return
            }
            if query != oldValue {
                hasCompletedSearchForCurrentQuery = false
            }
        }
    }
    public var selectedKind: TvSearchKindFilter = .all {
        didSet {
            if selectedKind != oldValue {
                hasCompletedSearchForCurrentQuery = false
            }
        }
    }
    public private(set) var results: [TvMediaCard] = []
    public private(set) var people: [TvCastMember] = []
    public private(set) var popularItems: [TvMediaCard] = []
    public private(set) var localCount: Int = 0
    public private(set) var isSearching: Bool = false
    public private(set) var hasCompletedSearchForCurrentQuery: Bool = false
    public private(set) var errorMessage: String?
    public var mutationErrorBanner: String?
    public private(set) var recentSearches: [String] = []
    public private(set) var searchRetryNonce: Int = 0
    public private(set) var cachedKindCountsQuery: String = ""
    public private(set) var cachedKindCounts: SearchKindCounts? = nil

    @ObservationIgnored public private(set) var lastCompletedQuery: String = ""
    @ObservationIgnored public private(set) var lastCompletedKind: TvSearchKindFilter = .all
    @ObservationIgnored public private(set) var didConsumeInitialQuery: Bool = false
    @ObservationIgnored public private(set) var lastHandledRetryNonce: Int = 0
    @ObservationIgnored public var lastSeenRefreshNonce: Int = -1
    @ObservationIgnored public private(set) var isUnloadedForMemoryWarning: Bool = false

    @ObservationIgnored private var searchGeneration: UInt64 = 0
    @ObservationIgnored private var skipNextDebounce: Bool = false

    public init(initialQuery: String = "", isRootTab: Bool = false) {
        self.initialQuery = initialQuery
        self.isRootTab = isRootTab
        self.query = String(initialQuery.prefix(Self.maxQueryLength))
    }

    public var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var resultsSummaryText: String {
        LunaCopy.searchHits(results.count)
    }

    public func filterSegmentTitle(for kind: TvSearchKindFilter) -> String {
        let counts = (cachedKindCountsQuery == trimmedQuery) ? cachedKindCounts : nil
        return Self.filterSegmentTitle(
            for: kind,
            counts: counts,
            hasCompletedSearch: counts != nil
        )
    }

    public func loadRecentSearches(session: any SearchSessionContext) {
        recentSearches = SideloadSafeStorage.sanitizeRecentSearches(session.loadRecentSearches())
    }

    public func commitRecentSearch(term: String? = nil, session: any SearchSessionContext) {
        let candidate = (term ?? trimmedQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard candidate.count >= 2 else { return }
        let recorded = session.recordRecentSearch(candidate)
        recentSearches = SideloadSafeStorage.sanitizeRecentSearches(recorded)
    }

    public func selectRecentSearch(_ term: String, session: any SearchSessionContext) {
        let normalized = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        skipNextDebounce = true
        hasCompletedSearchForCurrentQuery = false
        isSearching = true
        query = normalized
        commitRecentSearch(term: normalized, session: session)
    }

    public func clearRecentSearches(session: any SearchSessionContext) {
        recentSearches = []
        session.clearRecentSearches()
    }

    public func triggerRetry() {
        searchRetryNonce &+= 1
    }

    public func clearQuery() {
        searchGeneration &+= 1
        skipNextDebounce = false
        query = ""
        results = []
        people = []
        localCount = 0
        lastCompletedQuery = ""
        lastCompletedKind = .all
        errorMessage = nil
        isSearching = false
        hasCompletedSearchForCurrentQuery = false
        cachedKindCountsQuery = ""
        cachedKindCounts = nil
    }

    public func loadPopularIfNeeded(session: any SearchSessionContext) async {
        guard popularItems.isEmpty else { return }
        let host = session.serverBaseURL?.host
        let room = session.roomName
        let profile = session.hardwareProfile
        if let memSnap = DiskSWRStore.memorySnapshot(
            serverHost: host,
            roomName: room,
            hardwareProfile: profile
        ) {
            popularItems = Self.extractPopularLandscapeCards(from: memSnap.payload.rows)
            if !popularItems.isEmpty { return }
        }
        if let diskSnap = await DiskSWRStore.loadHomeAsync(
            serverHost: host,
            roomName: room,
            hardwareProfile: profile
        ) {
            let cards = Self.extractPopularLandscapeCards(from: diskSnap.payload.rows)
            if !cards.isEmpty {
                popularItems = cards
                return
            }
        }
        guard let homeClient = session.makeHomeClient() else { return }
        if let res = try? await homeClient.fetchHomeConditional(ifNoneMatch: nil),
           case .updated(let payload, _, _) = res {
            popularItems = Self.extractPopularLandscapeCards(from: payload.rows)
        }
    }

    private static func extractPopularLandscapeCards(from rows: [TvShelfRow]) -> [TvMediaCard] {
        var prioritized: [TvShelfRow] = []
        var fallback: [TvShelfRow] = []
        for row in rows {
            let isPopular = row.sourceKind == "catalog"
                || row.sourceKind == "active_series"
                || row.title.localizedCaseInsensitiveContains("popul")
            if isPopular {
                prioritized.append(row)
            } else {
                fallback.append(row)
            }
        }
        var seenIDs: Set<String> = []
        var picked: [TvMediaCard] = []
        for row in prioritized + fallback {
            for card in row.items {
                guard card.preferredLandscapePath != nil,
                      seenIDs.insert(card.itemId).inserted else { continue }
                picked.append(card)
                if picked.count >= 10 { return picked }
            }
        }
        return picked
    }

    public func handleSearchTrigger(
        session: any SearchSessionContext,
        isActiveTab: Bool,
        debounceNanoseconds: UInt64 = 150_000_000
    ) async {
        searchGeneration &+= 1
        let gen = searchGeneration

        let nonceChanged = lastSeenRefreshNonce != -1 && lastSeenRefreshNonce != session.homeRefreshNonce
        lastSeenRefreshNonce = session.homeRefreshNonce
        guard isActiveTab || !isRootTab else {
            if nonceChanged {
                lastCompletedQuery = ""
            }
            isSearching = false
            return
        }

        let trimmed = trimmedQuery
        guard trimmed.count >= 2 else {
            skipNextDebounce = false
            results = []
            people = []
            localCount = 0
            lastCompletedQuery = ""
            errorMessage = nil
            isSearching = false
            hasCompletedSearchForCurrentQuery = false
            cachedKindCountsQuery = ""
            cachedKindCounts = nil
            return
        }

        let initialTrimmed = initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let isRetry = searchRetryNonce != lastHandledRetryNonce
        if isRetry {
            lastHandledRetryNonce = searchRetryNonce
        }
        let bypassDebounce = skipNextDebounce
        skipNextDebounce = false
        let skipDebounce = (!didConsumeInitialQuery && !initialTrimmed.isEmpty && trimmed == initialTrimmed)
            || isRetry
            || bypassDebounce
            || nonceChanged
            || isUnloadedForMemoryWarning
        didConsumeInitialQuery = true

        if !skipDebounce && debounceNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: debounceNanoseconds)
        }
        guard !Task.isCancelled, gen == searchGeneration else {
            if gen == searchGeneration {
                isSearching = false
            }
            return
        }

        if !isRetry && !nonceChanged && !isUnloadedForMemoryWarning && trimmed == lastCompletedQuery && selectedKind == lastCompletedKind && (!results.isEmpty || !people.isEmpty) && errorMessage == nil {
            hasCompletedSearchForCurrentQuery = true
            isSearching = false
            return
        }
        await executeSearch(trimmed: trimmed, session: session, generation: gen)
    }

    public func executeSearch(
        trimmed: String,
        session: any SearchSessionContext,
        generation: UInt64? = nil,
        didAttemptFailover: Bool = false
    ) async {
        guard let client = session.makeSearchClient() else {
            if generation == nil || generation == searchGeneration {
                isSearching = false
            }
            return
        }
        isSearching = true
        errorMessage = nil
        let requestedKind = selectedKind

        do {
            let res = try await client.searchFull(query: trimmed, limit: 30, kind: requestedKind.rawValue)
            guard !Task.isCancelled, (generation == nil || generation == searchGeneration) else {
                if generation == nil || generation == searchGeneration {
                    isSearching = false
                }
                return
            }
            if res.degraded == true && res.items.isEmpty && (res.people ?? []).isEmpty {
                results = []
                people = []
                cachedKindCountsQuery = ""
                cachedKindCounts = nil
                errorMessage = Self.degradedMessage
                hasCompletedSearchForCurrentQuery = (trimmed == trimmedQuery && requestedKind == selectedKind)
                isSearching = false
                return
            }
            results = res.items
            people = res.people ?? []
            localCount = res.localCount ?? 0
            if requestedKind == .all {
                let moviesCount = res.items.filter { $0.mediaType == "movie" }.count
                let seriesCount = res.items.filter { $0.mediaType == "series" }.count
                let peopleCount = (res.people ?? []).count
                cachedKindCountsQuery = trimmed
                cachedKindCounts = SearchKindCounts(
                    all: res.items.count + peopleCount,
                    movies: moviesCount,
                    series: seriesCount,
                    people: peopleCount
                )
            } else if cachedKindCountsQuery != trimmed {
                cachedKindCountsQuery = ""
                cachedKindCounts = nil
            }
            lastCompletedQuery = trimmed
            lastCompletedKind = requestedKind
            isUnloadedForMemoryWarning = false
            hasCompletedSearchForCurrentQuery = (trimmed == trimmedQuery && requestedKind == selectedKind)
        } catch where LunaCoreError.isCancellation(error) {
            if generation == nil || generation == searchGeneration {
                isSearching = false
            }
            return
        } catch LunaCoreError.unauthorized {
            guard !Task.isCancelled, (generation == nil || generation == searchGeneration) else { return }
            session.unpairDevice()
        } catch where ServerFailoverPolicy.isFailoverEligibleError(error) {
            if !didAttemptFailover, await session.probeAndFailoverServerURLIfNeeded() {
                guard !Task.isCancelled, (generation == nil || generation == searchGeneration) else { return }
                lastSeenRefreshNonce = session.homeRefreshNonce
                await executeSearch(
                    trimmed: trimmed,
                    session: session,
                    generation: generation,
                    didAttemptFailover: true
                )
                return
            }
            guard !Task.isCancelled, (generation == nil || generation == searchGeneration) else { return }
            errorMessage = LunaCopy.friendlyErrorMessage(error)
            hasCompletedSearchForCurrentQuery = (trimmed == trimmedQuery && requestedKind == selectedKind)
        } catch {
            guard !Task.isCancelled, (generation == nil || generation == searchGeneration) else { return }
            errorMessage = LunaCopy.friendlyErrorMessage(error)
            hasCompletedSearchForCurrentQuery = (trimmed == trimmedQuery && requestedKind == selectedKind)
        }

        if generation == nil || generation == searchGeneration {
            isSearching = false
        }
    }

    public func toggleWatchlist(_ card: TvMediaCard, session: any SearchSessionContext) async {
        guard let client = session.makeSearchClient() else { return }
        searchGeneration &+= 1
        let previous = card.inWatchlist
        let nextListed = !(card.inWatchlist ?? false)
        if let idx = results.firstIndex(where: { $0.id == card.id }) {
            results[idx].inWatchlist = nextListed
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
            lastSeenRefreshNonce = session.homeRefreshNonce &+ 1
            session.notifyContentMutated()
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            if let idx = results.firstIndex(where: { $0.id == card.id }) {
                results[idx].inWatchlist = previous
            }
            showMutationError(error)
        }
    }

    public func toggleWatched(_ card: TvMediaCard, session: any SearchSessionContext) async {
        guard let client = session.makeSearchClient() else { return }
        searchGeneration &+= 1
        let originalCard = card
        let nextWatched = !card.isCardWatched
        let targetedEpisode = card.targetsSeriesEpisodeForWatchedMutation(watched: nextWatched)
        if !targetedEpisode, let idx = results.firstIndex(where: { $0.id == card.id }) {
            results[idx] = card.applyingWatchedMutation(
                TvWatchedMutationResponse(ok: true, watched: nextWatched, seriesWatched: card.mediaType == "series" ? nextWatched : nil),
                requestedWatched: nextWatched,
                targetedEpisode: false
            )
        }
        do {
            let response = try await client.setWatchedResolvingSeriesTarget(for: card, watched: nextWatched)
            let updatedCard = originalCard.applyingWatchedMutation(
                response,
                requestedWatched: nextWatched,
                targetedEpisode: targetedEpisode
            )
            if let idx = results.firstIndex(where: { $0.id == card.id }) {
                results[idx] = updatedCard
            }
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            lastSeenRefreshNonce = session.homeRefreshNonce &+ 1
            session.notifyContentMutated()
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            if let idx = results.firstIndex(where: { $0.id == card.id }) {
                results[idx] = originalCard
            }
            showMutationError(error)
        }
    }

    public func cancelAllTasks() {
        searchGeneration &+= 1
        isSearching = false
    }

    public func unloadForMemoryWarning() {
        cancelAllTasks()
        skipNextDebounce = false
        results = []
        people = []
        localCount = 0
        lastCompletedQuery = ""
        lastCompletedKind = .all
        isSearching = false
        hasCompletedSearchForCurrentQuery = false
        isUnloadedForMemoryWarning = true
        cachedKindCountsQuery = ""
        cachedKindCounts = nil
    }

    private func showMutationError(_ error: Error) {
        mutationErrorBanner = "Kunne ikke lagre endringen: \(LunaCopy.friendlyErrorMessage(error))"
    }
}
