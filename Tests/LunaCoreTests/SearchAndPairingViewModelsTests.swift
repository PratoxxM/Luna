import Foundation
import Synchronization
import XCTest
@testable import LunaCore

private final class MockSearchClient: SearchClientProviding, @unchecked Sendable {
    let lock = Mutex<State>(State())

    struct State: Sendable {
        var queries: [String] = []
        var kinds: [String] = []
        var startedQueries: [String] = []
        var searchDelayNanoseconds: UInt64 = 0
        var failWatchlist = false
        var suspendedQueries: Set<String> = []
        var pendingContinuations: [String: CheckedContinuation<Void, Never>] = [:]
        var peopleByQuery: [String: [TvCastMember]] = [:]
        var nextSearchError: (any Error)? = nil
    }

    func suspendQuery(_ query: String) {
        _ = lock.withLock { $0.suspendedQueries.insert(query) }
    }

    func releaseQuery(_ query: String) {
        let cont = lock.withLock { s -> CheckedContinuation<Void, Never>? in
            s.suspendedQueries.remove(query)
            return s.pendingContinuations.removeValue(forKey: query)
        }
        cont?.resume()
    }

    func searchFull(query: String, limit: Int, kind: String) async throws -> TvSearchResponse {
        let (delay, shouldSuspend, injectedError) = lock.withLock { s -> (UInt64, Bool, (any Error)?) in
            s.startedQueries.append(query)
            let err = s.nextSearchError
            s.nextSearchError = nil
            return (s.searchDelayNanoseconds, s.suspendedQueries.contains(query), err)
        }
        if let injectedError {
            throw injectedError
        }
        if shouldSuspend {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let resumeImmediately = lock.withLock { s -> Bool in
                    if !s.suspendedQueries.contains(query) {
                        return true
                    }
                    s.pendingContinuations[query] = cont
                    return false
                }
                if resumeImmediately {
                    cont.resume()
                }
            }
        }
        if delay > 0 {
            try await Task.sleep(nanoseconds: delay)
        }
        lock.withLock {
            $0.queries.append(query)
            $0.kinds.append(kind)
        }
        if query == "nede" {
            return TvSearchResponse(ok: true, query: query, kind: kind, localCount: 0, items: [], degraded: true)
        }
        let people = lock.withLock { $0.peopleByQuery[query] }
        return TvSearchResponse(
            ok: true,
            query: query,
            kind: kind,
            localCount: 1,
            items: [
                TvMediaCard(itemId: "movie:tmdb:693134", mediaType: "movie", ids: TvMediaIds(tmdb: 693134), title: "Dune: \(query)", inWatchlist: false)
            ],
            people: people
        )
    }

    func setWatchlist(listed: Bool, mediaType: String, ids: TvMediaIds, title: String, year: Int?) async throws {
        if lock.withLock({ $0.failWatchlist }) {
            throw LunaCoreError.serverMessage(500, "Feil")
        }
    }

    @discardableResult
    func setWatched(watched: Bool, mediaType: String, ids: TvMediaIds, title: String, year: Int?, season: Int?, episode: Int?) async throws -> TvWatchedMutationResponse {
        TvWatchedMutationResponse(ok: true, mediaType: mediaType, tmdbId: ids.tmdb, watched: watched, season: season, episode: episode)
    }
    func removeFromOngoing(mediaType: String, itemId: String?, ids: TvMediaIds, title: String?) async throws {}
    func removeFromList(rowId: String, mediaType: String, itemId: String?, ids: TvMediaIds, title: String?) async throws -> Bool { true }
}

@MainActor
private final class MockSearchSession: SearchSessionContext {
    var serverBaseURL: URL? = URL(string: "http://mock-search.local:8090")
    var roomName: String = "Stua"
    var hardwareProfile: String = "hdr10-512"
    var homeRefreshNonce: Int = 1
    var hasActivePlayback: Bool = false
    var recent: [String] = []
    let client: MockSearchClient
    var onProbeAndFailover: (@MainActor () async -> Bool)?

    init(client: MockSearchClient) {
        self.client = client
    }

    func makeHomeClient() -> (any HomeClientProviding)? { homeClient }
    func makeCatalogClient() -> (any CatalogClientProviding)? { nil }
    func makeLibraryClient() -> (any LibraryClientProviding)? { nil }
    func makeSearchClient() -> (any SearchClientProviding)? { client }
    var homeClient: (any HomeClientProviding)? = nil
    func notifyContentMutated() { homeRefreshNonce &+= 1 }
    func unpairDevice() {}
    func probeAndFailoverServerURLIfNeeded() async -> Bool {
        if let onProbeAndFailover {
            return await onProbeAndFailover()
        }
        return false
    }
    func loadRecentSearches() -> [String] {
        SideloadSafeStorage.sanitizeRecentSearches(recent)
    }
    @discardableResult
    func recordRecentSearch(_ term: String) -> [String] {
        let normalized = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count >= 2 else { return recent }
        recent.removeAll { $0.caseInsensitiveCompare(normalized) == .orderedSame }
        recent.insert(normalized, at: 0)
        recent = SideloadSafeStorage.sanitizeRecentSearches(recent)
        return recent
    }
    func clearRecentSearches() { recent.removeAll() }
}

@MainActor
private final class MockServerDiscovery: ServerDiscoveryProviding {
    var servers: [DiscoveredLunaCoreServer] = []
    var isSearching: Bool = false
    func start() { isSearching = true }
    func stop() { isSearching = false }
}

private final class MockPairingClient: PairingClientProviding, @unchecked Sendable {
    let lock = Mutex<State>(State())

    struct State: Sendable {
        var pollSteps: [(Int, TvPairingPollResponse)] = []
        var requestDelayNanoseconds: UInt64 = 0
        var pollIntervalSeconds: Int? = 2
    }

    func requestPairingCode(
        model: String,
        osVersion: String,
        appVersion: String,
        capabilities: TvDeviceCapabilities,
        deviceKind: String
    ) async throws -> TvPairingRequestResponse {
        let (delay, interval) = lock.withLock { s -> (UInt64, Int?) in
            (s.requestDelayNanoseconds, s.pollIntervalSeconds)
        }
        if delay > 0 {
            try await Task.sleep(nanoseconds: delay)
        }
        return TvPairingRequestResponse(
            ok: true,
            pairingCode: "482910",
            displayCode: "482 910",
            expiresAt: "2026-11-26T01:00:00Z",
            pollIntervalSeconds: interval
        )
    }

    func pollPairingCode(_ code: String) async throws -> (httpStatus: Int, response: TvPairingPollResponse) {
        lock.withLock { s in
            if s.pollSteps.isEmpty {
                return (200, TvPairingPollResponse(ok: true, status: "pending", deviceToken: nil, device: nil, error: nil))
            }
            return s.pollSteps.removeFirst()
        }
    }
}

@MainActor
private final class MockPairingSession: PairingSessionContext {
    let deviceMetadata = PairingDeviceMetadata(model: "AppleTV14,1", osVersion: "tvOS 26.0", appVersion: SideloadSafeStorage.appMarketingVersion)
    let client: MockPairingClient
    var completedToken: String?
    var completedDevice: TvPairedDeviceInfo?

    init(client: MockPairingClient) {
        self.client = client
    }

    func makePairingClient(baseURL: URL) -> (any PairingClientProviding)? { client }
    func completePairing(baseURL: URL, token: String, pairedDevice: TvPairedDeviceInfo, localHostnameURL: URL?) {
        completedToken = token
        completedDevice = pairedDevice
    }
}

final class SearchAndPairingViewModelsTests: XCTestCase {
    // MARK: - SearchViewModel Debounce, Kind Filtering, Rollback & Cancellation

    @MainActor
    func testSearchViewModelDebounceKindFilteringRollbackAndInactiveCancellation() async throws {
        let client = MockSearchClient()
        let session = MockSearchSession(client: client)
        let vm = SearchViewModel(isRootTab: true)

        XCTAssertEqual(TvSearchKindFilter.person.rawValue, "person")
        XCTAssertEqual(TvSearchKindFilter.person.label, "Personer")
        XCTAssertEqual(TvSearchKindFilter.mediaOnlyCases, [.all, .movie, .series])

        vm.query = "a"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertTrue(vm.results.isEmpty)

        // Rapid query trigger cancels first search before firing
        vm.query = "Du"
        let firstTask = Task { @MainActor in
            await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 100_000_000)
        }
        try await Task.sleep(nanoseconds: 5_000_000)
        firstTask.cancel()
        vm.query = "Dune"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 10_000_000)
        await firstTask.value

        XCTAssertEqual(client.lock.withLock { $0.queries }, ["Dune"])
        XCTAssertEqual(client.lock.withLock { $0.kinds }, ["all"])
        XCTAssertEqual(vm.results.first?.title, "Dune: Dune")
        XCTAssertEqual(vm.localCount, 1)
        XCTAssertEqual(vm.resultsSummaryText, "1 treff")
        XCTAssertTrue(session.recent.isEmpty)

        // Kind filter triggers wire query with kind=series
        vm.selectedKind = .series
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(vm.lastCompletedKind, .series)
        XCTAssertEqual(client.lock.withLock { $0.kinds.last }, "series")

        client.lock.withLock { $0.failWatchlist = true }
        let card = try XCTUnwrap(vm.results.first)
        await vm.toggleWatchlist(card, session: session)
        XCTAssertEqual(vm.results.first?.inWatchlist, false)
        XCTAssertNotNil(vm.mutationErrorBanner)

        vm.unloadForMemoryWarning()
        XCTAssertTrue(vm.results.isEmpty && vm.isUnloadedForMemoryWarning)

        // Inactive root tab suppression, cancelAllTasks, direct cancel & handleSearchTrigger(isActiveTab: false)
        let tabClient = MockSearchClient()
        let tabSession = MockSearchSession(client: tabClient)
        let tabVM = SearchViewModel(initialQuery: "Dune", isRootTab: true)
        await tabVM.handleSearchTrigger(session: tabSession, isActiveTab: false, debounceNanoseconds: 0)
        XCTAssertTrue(tabClient.lock.withLock { $0.queries.isEmpty })

        await tabVM.handleSearchTrigger(session: tabSession, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(tabVM.lastCompletedQuery, "Dune")

        tabClient.lock.withLock { $0.searchDelayNanoseconds = 5_000_000_000 }
        tabVM.query = "Arrival"
        let slowArrivalTask = Task { @MainActor in
            await tabVM.handleSearchTrigger(session: tabSession, isActiveTab: true, debounceNanoseconds: 0)
        }
        for _ in 0..<50 where !tabClient.lock.withLock({ $0.startedQueries.contains("Arrival") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertTrue(tabVM.isSearching)
        slowArrivalTask.cancel()
        await tabVM.handleSearchTrigger(session: tabSession, isActiveTab: false, debounceNanoseconds: 0)
        await slowArrivalTask.value
        XCTAssertFalse(tabVM.isSearching)

        // Cache-hit early return resets isSearching after cancelling in-flight search
        tabVM.query = "Solaris"
        let slowSolarisTask = Task { @MainActor in
            await tabVM.handleSearchTrigger(session: tabSession, isActiveTab: true, debounceNanoseconds: 0)
        }
        for _ in 0..<50 where !tabClient.lock.withLock({ $0.startedQueries.contains("Solaris") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertTrue(tabVM.isSearching)
        slowSolarisTask.cancel()
        tabVM.query = "Dune"
        await tabVM.handleSearchTrigger(session: tabSession, isActiveTab: true, debounceNanoseconds: 0)
        await slowSolarisTask.value
        XCTAssertFalse(tabVM.isSearching)
    }

    @MainActor
    func testSearchViewModelPeopleCommitRecentSearchDebounceAndStaleGeneration() async throws {
        let client = MockSearchClient()
        let session = MockSearchSession(client: client)
        let vm = SearchViewModel(isRootTab: true)

        // 1. Max query length clamping & clearQuery() resets results + people
        vm.query = String(repeating: "a", count: SearchViewModel.maxQueryLength + 20)
        XCTAssertEqual(vm.query.count, SearchViewModel.maxQueryLength)

        client.lock.withLock { s in
            s.peopleByQuery["Timothée"] = [
                TvCastMember(personId: 1190668, name: "Timothée Chalamet", character: "Dune, Wonka", profileUrl: "/p/tim.jpg")
            ]
        }
        vm.query = "Timothée"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(vm.people.count, 1)
        XCTAssertEqual(vm.people.first?.filmographyRowPath, "person:1190668")
        XCTAssertTrue(session.recent.isEmpty)

        vm.clearQuery()
        XCTAssertEqual(vm.query, "")
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertTrue(vm.people.isEmpty)
        XCTAssertEqual(vm.localCount, 0)
        XCTAssertEqual(vm.lastCompletedQuery, "")

        // 2. Dropping below 2 trimmed chars clears stale results & people
        vm.query = "Timothée"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(vm.people.count, 1)
        vm.query = "T"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertTrue(vm.people.isEmpty)
        XCTAssertEqual(vm.localCount, 0)
        XCTAssertEqual(vm.lastCompletedQuery, "")
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.isSearching)

        // 3. Debounced search never writes recentSearches; commitRecentSearch persists & upgrades prefixes
        session.recent = ["legevakta", "legevak", "legev", "lege", "a"]
        vm.loadRecentSearches(session: session)
        XCTAssertEqual(vm.recentSearches, ["legevakta"])

        vm.query = "tarza"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(vm.lastCompletedQuery, "tarza")
        XCTAssertEqual(vm.recentSearches, ["legevakta"])

        vm.commitRecentSearch(session: session)
        XCTAssertEqual(vm.recentSearches, ["tarza", "legevakta"])
        vm.commitRecentSearch(term: "Tarzan", session: session)
        XCTAssertEqual(vm.recentSearches, ["Tarzan", "legevakta"])

        // 4. Default 150 ms live debounce & hasCompletedSearchForCurrentQuery gating
        vm.clearQuery()
        XCTAssertFalse(vm.hasCompletedSearchForCurrentQuery)
        vm.query = "Dune"
        XCTAssertFalse(vm.hasCompletedSearchForCurrentQuery)
        let debouncedTask = Task { @MainActor in
            await vm.handleSearchTrigger(session: session, isActiveTab: true)
        }
        try await Task.sleep(nanoseconds: 25_000_000)
        XCTAssertFalse(client.lock.withLock { $0.startedQueries.contains("Dune") })
        XCTAssertFalse(vm.hasCompletedSearchForCurrentQuery)
        await debouncedTask.value
        XCTAssertTrue(vm.hasCompletedSearchForCurrentQuery)
        XCTAssertEqual(vm.lastCompletedQuery, "Dune")
        XCTAssertEqual(vm.results.first?.title, "Dune: Dune")
        XCTAssertEqual(vm.recentSearches, ["Tarzan", "legevakta"])

        // Changing selectedKind resets hasCompletedSearchForCurrentQuery until new query completes
        vm.selectedKind = .movie
        XCTAssertFalse(vm.hasCompletedSearchForCurrentQuery)
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertTrue(vm.hasCompletedSearchForCurrentQuery)

        // selectRecentSearch bypasses debounce immediately with isSearching = true
        vm.clearQuery()
        vm.selectRecentSearch("Tarzan", session: session)
        XCTAssertTrue(vm.isSearching)
        XCTAssertFalse(vm.hasCompletedSearchForCurrentQuery)
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 5_000_000_000)
        XCTAssertTrue(vm.hasCompletedSearchForCurrentQuery)
        XCTAssertEqual(vm.lastCompletedQuery, "Tarzan")
        XCTAssertFalse(vm.isSearching)

        // 5. Stale generation response cannot overwrite newer query or cleared state
        client.suspendQuery("SlowFirst")
        vm.query = "SlowFirst"
        let slowFirstTask = Task { @MainActor in
            await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        }
        for _ in 0..<100 where !client.lock.withLock({ $0.startedQueries.contains("SlowFirst") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertTrue(vm.isSearching)

        vm.query = "Arrival"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(vm.lastCompletedQuery, "Arrival")
        XCTAssertEqual(vm.results.map(\.title), ["Dune: Arrival"])

        client.releaseQuery("SlowFirst")
        await slowFirstTask.value
        XCTAssertEqual(vm.lastCompletedQuery, "Arrival")
        XCTAssertEqual(vm.results.map(\.title), ["Dune: Arrival"])
        XCTAssertFalse(vm.isSearching)

        client.suspendQuery("Matrix")
        vm.query = "Matrix"
        let matrixTask = Task { @MainActor in
            await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        }
        for _ in 0..<100 where !client.lock.withLock({ $0.startedQueries.contains("Matrix") }) {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        vm.query = "M"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        client.releaseQuery("Matrix")
        await matrixTask.value
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertEqual(vm.lastCompletedQuery, "")
        XCTAssertFalse(vm.isSearching)
    }

    // MARK: - PairingViewModel Flow, Overflow Bounds & Room Speaker Layout

    @MainActor
    func testPairingViewModelFlowIntervalOverflowBoundsAndSpeakerLayout() async throws {
        XCTAssertEqual(PairingViewModel.pollSleepNanoseconds(pollIntervalSeconds: Int.max, multiplier: 1), 300_000_000_000)
        XCTAssertEqual(PairingViewModel.pollSleepNanoseconds(pollIntervalSeconds: Int.max, multiplier: 2), 600_000_000_000)
        XCTAssertEqual(PairingViewModel.pollSleepNanoseconds(pollIntervalSeconds: Int.min, multiplier: 1), 2_000_000_000)
        XCTAssertEqual(PairingViewModel.pollSleepNanoseconds(pollIntervalSeconds: nil, multiplier: 1), 3_000_000_000)

        let discovery = MockServerDiscovery()
        let client = MockPairingClient()
        let session = MockPairingSession(client: client)
        let vm = PairingViewModel(discovery: discovery)

        vm.manualURLInput = "not a url ://"
        vm.submitManualURL(session: session)
        XCTAssertEqual(vm.errorMessage, "Oppgi en gyldig http:// eller https:// adresse.")

        let pairedDevice = TvPairedDeviceInfo(deviceId: "dev-1", deviceName: "Stua TV", roomName: "Stua", hardwareProfile: "hdr10-512", speakerLayout: "5.1.2")
        client.lock.withLock { s in
            s.pollSteps = [
                (429, TvPairingPollResponse(ok: false, status: "rate_limited", deviceToken: nil, device: nil, error: nil)),
                (200, TvPairingPollResponse(ok: true, status: "approved", deviceToken: "tok-paired", device: pairedDevice, error: nil)),
            ]
        }

        let srvURL = URL(string: "http://lunacore.local:8090")!
        let task = vm.startPairing(against: srvURL, localHostnameURL: srvURL, session: session, pollIntervalOverrideNanoseconds: 1_000_000)
        await task.value
        XCTAssertEqual(session.completedToken, "tok-paired")
        XCTAssertEqual(session.completedDevice?.speakerLayout, "5.1.2")

        // Expired 410 stops polling cleanly
        client.lock.withLock { s in
            s.pollSteps = [(410, TvPairingPollResponse(ok: false, status: "expired", deviceToken: nil, device: nil, error: nil))]
        }
        await vm.startPairing(against: srvURL, session: session, pollIntervalOverrideNanoseconds: 1_000_000).value
        XCTAssertTrue(vm.isCodeExpired)

        // stopDiscovery mid-request resets isRequestingCode and allows manual retry
        client.lock.withLock { $0.requestDelayNanoseconds = 5_000_000_000 }
        let midTask = vm.startPairing(against: srvURL, session: session, pollIntervalOverrideNanoseconds: 1_000_000)
        await Task.yield()
        XCTAssertTrue(vm.isRequestingCode)
        vm.stopDiscovery()
        XCTAssertFalse(vm.isRequestingCode)
        await midTask.value

        client.lock.withLock { s in
            s.requestDelayNanoseconds = 0
            s.pollIntervalSeconds = Int.max
            s.pollSteps = []
        }
        let maxTask = vm.startPairing(against: srvURL, session: session, pollIntervalOverrideNanoseconds: nil)
        for _ in 0..<50 where vm.pairingInfo?.pollIntervalSeconds != Int.max {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(vm.pairingInfo?.pollIntervalSeconds, Int.max)
        vm.stopDiscovery()
        await maxTask.value

        // Room speaker layout resolution
        XCTAssertEqual(SpeakerLayoutOverrideMode.resolveAutoSpeakerLayout(speakerLayout: "5.1.2", equipmentLabel: "7.1.4", hardwareProfile: "dv-fel-714", roomName: "Kjellerstua"), "5.1.2")
        XCTAssertEqual(SpeakerLayoutOverrideMode.resolveAutoSpeakerLayout(speakerLayout: nil, equipmentLabel: "Samsung Frame · 5.1.2", hardwareProfile: "custom", roomName: "Stua"), "5.1.2")
        XCTAssertEqual(SpeakerLayoutOverrideMode.resolveAutoSpeakerLayout(speakerLayout: nil, equipmentLabel: nil, hardwareProfile: "dv-fel-714", roomName: "Kjellerstua"), "7.1.4")
    }

    // MARK: - BonjourServiceParser & ServerFailoverPolicy

    func testBonjourServiceParserDualStackAndServerFailoverPolicy() throws {
        XCTAssertEqual(BonjourDiscoveryPolicy.defaultAPIPath, "/api/tv/v2")

        let ipv4 = BonjourServiceParser.parseDiscoveredService(id: "svc-v4", serviceName: "LunaCore", rawHost: "192.0.2.10", port: 8090, txt: [:])
        XCTAssertEqual(ipv4?.baseURL.absoluteString, "http://192.0.2.10:8090")
        XCTAssertNil(ipv4?.localHostnameURL)

        let ipv6 = BonjourServiceParser.parseDiscoveredService(
            id: "svc-v6", serviceName: "LunaCore-v6", rawHost: "[2001:db8::10]", port: 8090,
            txt: ["https_port": "8920", "hostname": "lunacore"]
        )
        XCTAssertEqual(ipv6?.baseURL.absoluteString, "https://[2001:db8::10]:8920")
        XCTAssertEqual(ipv6?.localHostnameURL?.absoluteString, "https://lunacore.local:8920")
        XCTAssertNil(BonjourServiceParser.parseDiscoveredService(id: "svc-ll", serviceName: "LunaCore", rawHost: "[fe80::1%en0]", port: 8090, txt: [:]))

        XCTAssertTrue(ServerFailoverPolicy.isFailoverEligibleError(URLError(.timedOut)))
        XCTAssertTrue(ServerFailoverPolicy.isFailoverEligibleError(URLError(.cannotConnectToHost)))
        XCTAssertFalse(ServerFailoverPolicy.isFailoverEligibleError(URLError(.cancelled)))
        XCTAssertFalse(ServerFailoverPolicy.isFailoverEligibleError(CancellationError()))
        XCTAssertFalse(ServerFailoverPolicy.isFailoverEligibleError(LunaCoreError.unauthorized))

        let primary = try XCTUnwrap(URL(string: "https://media.example.test:8920"))
        let candidates = ServerFailoverPolicy.orderedFailoverCandidates(
            primary: primary,
            localHostnameURL: URL(string: "http://lunacore.local:8090"),
            fallbackServerURL: URL(string: "https://backup.example.test:8920")
        )
        XCTAssertEqual(candidates.map(\.absoluteString), [
            "http://media.example.test:8090",
            "http://lunacore.local:8090",
            "https://backup.example.test:8920",
        ])
        XCTAssertEqual(
            ServerFailoverPolicy.normalizeServerURL("  https://media.example.test:8920/api/tv/v2/ ")?.absoluteString,
            "https://media.example.test:8920"
        )
        XCTAssertEqual(
            ServerFailoverPolicy.normalizeServerURL("media.example.test:8090/api/tv/v2/")?.absoluteString,
            "http://media.example.test:8090"
        )
        XCTAssertNil(ServerFailoverPolicy.normalizeServerURL("ftp://media.example.test"))
    }

    @MainActor
    func testDegradedEmptySearchShowsRetryableErrorInsteadOfNoHits() async throws {
        let session = MockSearchSession(client: MockSearchClient())
        let vm = SearchViewModel(isRootTab: true)
        vm.query = "nede"
        await vm.handleSearchTrigger(session: session, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(vm.errorMessage, SearchViewModel.degradedMessage)
        XCTAssertTrue(vm.results.isEmpty)
    }

    @MainActor
    func testSearchFailoverRecovery() async throws {
        XCTAssertEqual(TvPairingRequestResponse.codeTileGroups(from: "482 917", isExpired: false), ["482", "917"])
        XCTAssertEqual(TvPairingRequestResponse.codeTileGroups(from: "482-917", isExpired: false), ["482", "917"])
        XCTAssertEqual(TvPairingRequestResponse.codeTileGroups(from: "482917", isExpired: false), ["482", "917"])
        XCTAssertEqual(TvPairingRequestResponse.codeTileGroups(from: "482 917", isExpired: true), ["–––", "–––"])
        XCTAssertEqual(TvPairingRequestResponse.codeTileGroups(from: "12 34", isExpired: false), ["12", "34"])
        XCTAssertEqual(TvPairingRequestResponse.codeTileGroups(from: "  ", isExpired: false), ["–––", "–––"])

        // SearchViewModel recovers via probeAndFailoverServerURLIfNeeded on transport errors
        let searchClient = MockSearchClient()
        searchClient.lock.withLock { $0.nextSearchError = URLError(.cannotConnectToHost) }
        let searchSession = MockSearchSession(client: searchClient)
        var searchFailovers = 0
        searchSession.onProbeAndFailover = {
            searchFailovers += 1
            searchSession.serverBaseURL = URL(string: "http://search-failover.local:8090")
            searchSession.homeRefreshNonce &+= 1
            return true
        }
        let searchVM = SearchViewModel(isRootTab: true)
        searchVM.query = "Oppenheimer"
        await searchVM.handleSearchTrigger(session: searchSession, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(searchFailovers, 1)
        XCTAssertNil(searchVM.errorMessage)
        XCTAssertEqual(searchVM.results.map(\.title), ["Dune: Oppenheimer"])

        let counts = SearchViewModel.SearchKindCounts(all: 6, movies: 2, series: 1, people: 3)
        XCTAssertEqual(SearchViewModel.filterSegmentTitle(for: .all, counts: counts, hasCompletedSearch: true), "Alle\u{00A0}· 6")
        XCTAssertEqual(SearchViewModel.filterSegmentTitle(for: .movie, counts: counts, hasCompletedSearch: true), "Filmer\u{00A0}· 2")
        XCTAssertEqual(SearchViewModel.filterSegmentTitle(for: .series, counts: counts, hasCompletedSearch: true), "Serier\u{00A0}· 1")
        XCTAssertEqual(SearchViewModel.filterSegmentTitle(for: .person, counts: counts, hasCompletedSearch: true), "Personer\u{00A0}· 3")
        XCTAssertEqual(SearchViewModel.filterSegmentTitle(for: .all, counts: counts, hasCompletedSearch: false), "Alle")

        let countClient = MockSearchClient()
        countClient.lock.withLock {
            $0.peopleByQuery["Test"] = [
                TvCastMember(personId: 1, name: "Skuespiller En"),
                TvCastMember(personId: 2, name: "Skuespiller To"),
            ]
        }
        let countSession = MockSearchSession(client: countClient)
        let countVM = SearchViewModel(isRootTab: true)
        countVM.query = "Test"
        await countVM.handleSearchTrigger(session: countSession, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(countVM.filterSegmentTitle(for: .all), "Alle\u{00A0}· 3")
        XCTAssertEqual(countVM.filterSegmentTitle(for: .movie), "Filmer\u{00A0}· 1")
        XCTAssertEqual(countVM.filterSegmentTitle(for: .series), "Serier\u{00A0}· 0")
        XCTAssertEqual(countVM.filterSegmentTitle(for: .person), "Personer\u{00A0}· 2")
        countVM.selectedKind = .movie
        await countVM.handleSearchTrigger(session: countSession, isActiveTab: true, debounceNanoseconds: 0)
        XCTAssertEqual(countVM.filterSegmentTitle(for: .person), "Personer\u{00A0}· 2")
        countVM.clearQuery()
        XCTAssertNil(countVM.cachedKindCounts)
        XCTAssertEqual(countVM.filterSegmentTitle(for: .all), "Alle")
    }
}
