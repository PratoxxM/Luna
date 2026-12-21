import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
import Synchronization
@testable import LunaCore

// MARK: - Shared Thread-Safe Box

final class CoreLockedBox<Value: Sendable>: Sendable {
    private let mutex: Mutex<Value>

    init(_ initial: Value) {
        self.mutex = Mutex(initial)
    }

    func get() -> Value {
        mutex.withLock { $0 }
    }

    func set(_ newValue: Value) {
        mutex.withLock { $0 = newValue }
    }

    @discardableResult
    func withLock<R, E: Error>(_ body: (inout sending Value) throws(E) -> sending R) throws(E) -> sending R {
        try mutex.withLock(body)
    }
}

// MARK: - Shared Linux-Safe URLProtocol Test Double

private final class UncheckedTransfer<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

final class LunaCoreMockURLProtocol: URLProtocol {
    typealias SyncHandler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private struct HostEntry: Sendable {
        let handler: SyncHandler
        let background: Bool
    }

    private static let entries = Mutex<[String: HostEntry]>([:])
    private static let recordedRequests = Mutex<[String: [URLRequest]]>([:])
    private let stoppedState = Mutex(false)

    static func register(
        host: String,
        background: Bool = false,
        handler: @escaping SyncHandler
    ) {
        let key = host.lowercased()
        entries.withLock { $0[key] = HostEntry(handler: handler, background: background) }
        recordedRequests.withLock { $0[key] = [] }
    }

    static func unregister(host: String) {
        let key = host.lowercased()
        _ = entries.withLock { $0.removeValue(forKey: key) }
        _ = recordedRequests.withLock { $0.removeValue(forKey: key) }
    }

    static func requests(for host: String) -> [URLRequest] {
        recordedRequests.withLock { $0[host.lowercased()] ?? [] }
    }

    static func bodyData(for request: URLRequest) -> Data {
        if let data = request.httpBody {
            return data
        }
        guard let stream = request.httpBodyStream else {
            return Data()
        }
        stream.open()
        defer { stream.close() }
        var out = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            out.append(buffer, count: count)
        }
        return out
    }

    static func bodyString(for request: URLRequest) -> String {
        String(data: bodyData(for: request), encoding: .utf8) ?? ""
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LunaCoreMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    static func makeClient(
        host: String,
        scheme: String = "https",
        port: Int = 8920,
        deviceID: String = "luna-core-test-device",
        deviceToken: String? = "tok-core-test-device",
        allowSelfSignedLanTLS: Bool = true
    ) -> LunaCoreClient {
        let session = makeSession()
        let baseURL = URL(string: "\(scheme)://\(host):\(port)")!
        return LunaCoreClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: SideloadSafeStorage.currentAppVersionString(),
            osVersion: "tvOS 26.0",
            session: session,
            imageSession: session,
            externalImageSession: session
        )
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host?.lowercased() else { return false }
        return entries.withLock { $0[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let host = request.url?.host?.lowercased(),
              let entry = Self.entries.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.recordedRequests.withLock { $0[host, default: []].append(request) }

        if entry.background {
            let protoBox = UncheckedTransfer(self)
            let reqBox = UncheckedTransfer(request)
            let handler = entry.handler
            DispatchQueue.global().async {
                let proto = protoBox.value
                do {
                    let (response, data) = try handler(reqBox.value)
                    proto.stoppedState.withLock { stopped in
                        guard !stopped, proto.task?.state != .canceling, proto.task?.state != .completed else { return }
                        proto.client?.urlProtocol(proto, didReceive: response, cacheStoragePolicy: .notAllowed)
                        proto.client?.urlProtocol(proto, didLoad: data)
                        proto.client?.urlProtocolDidFinishLoading(proto)
                    }
                } catch {
                    proto.stoppedState.withLock { stopped in
                        guard !stopped, proto.task?.state != .canceling, proto.task?.state != .completed else { return }
                        proto.client?.urlProtocol(proto, didFailWithError: error)
                    }
                }
            }
            return
        }

        do {
            let (response, data) = try entry.handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {
        stoppedState.withLock { $0 = true }
    }
}

// MARK: - Wire Suspension Gate for Race Tests

final class WireGate: Sendable {
    private let entered = Mutex<CheckedContinuation<Void, Never>?>(nil)
    private let didEnter = Mutex(false)
    private let releaseSemaphore = DispatchSemaphore(value: 0)

    func waitUntilRequestOnWire() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let alreadyEntered = didEnter.withLock { enteredFlag -> Bool in
                if enteredFlag { return true }
                entered.withLock { $0 = cont }
                return false
            }
            if alreadyEntered {
                cont.resume()
            }
        }
    }

    func suspendHandlerOnWire() {
        let cont = didEnter.withLock { flag -> CheckedContinuation<Void, Never>? in
            flag = true
            return entered.withLock { c in
                let saved = c
                c = nil
                return saved
            }
        }
        cont?.resume()
        _ = releaseSemaphore.wait(timeout: .now() + .seconds(5))
    }

    func release() {
        releaseSemaphore.signal()
    }
}

// MARK: - Cross-Worker DiskSWRStore Gate

actor DiskSWRTestGate {
    static let shared = DiskSWRTestGate()
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func withLock<T: Sendable>(_ operation: @Sendable () async throws -> T) async rethrows -> T {
        while isLocked {
            await withCheckedContinuation { waiters.append($0) }
        }
        isLocked = true
        defer {
            isLocked = false
            if !waiters.isEmpty {
                waiters.removeFirst().resume()
            }
        }
        let lockPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("luna-diskswr-test.lock")
            .path
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o644)
        if fd >= 0 {
            while flock(fd, LOCK_EX | LOCK_NB) != 0 {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
        }
        defer {
            if fd >= 0 {
                flock(fd, LOCK_UN)
                close(fd)
            }
        }
        return try await operation()
    }
}

// MARK: - Detail & SourcePicker Test Doubles

final class SpyDetailPrewarmer: DetailStreamPrewarming, @unchecked Sendable {
    let lock = Mutex<State>(State())

    struct State: Sendable {
        var registeredSecrets: [String] = []
        var unregisteredSecrets: [String] = []
        var holdPrewarmForCancellation = false
        var prewarmStartCount = 0
        var prewarmCancelledCount = 0
        var discardCallCount = 0
        var lastByteBudget: Int?
    }

    func registerStreamSecret(_ secret: String) {
        lock.withLock { $0.registeredSecrets.append(secret) }
    }

    func unregisterStreamSecret(_ secret: String) {
        lock.withLock { $0.unregisteredSecrets.append(secret) }
    }

    func prewarmIfNeeded(url: URL, httpHeaders: [String: String], byteBudget: Int) async {
        let shouldHold = lock.withLock { state -> Bool in
            state.prewarmStartCount += 1
            state.lastByteBudget = byteBudget
            return state.holdPrewarmForCancellation
        }
        if shouldHold {
            await withTaskCancellationHandler {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            } onCancel: {
                lock.withLock { $0.prewarmCancelledCount += 1 }
            }
        }
    }

    func discardPrewarmedSources() {
        lock.withLock { $0.discardCallCount += 1 }
    }
}

@MainActor
final class LinuxDetailSessionContext: MediaDetailSessionContext {
    var roomName: String = "Kjellerstua"
    var hardwareProfile: String = "dv-fel-714"
    var homeRefreshNonce: Int = 1
    var activePlaybackTarget: PlaybackLaunchRequest?
    var keepDisplayModeInMenuAfterPlayback: Bool = false
    var client: LunaCoreClient?
    let receiptStore = PlaybackStopReceiptStore()
    let spyPrewarmer = SpyDetailPrewarmer()
    var disappearCalls: [(Bool, Bool)] = []
    var unpairCount: Int = 0
    var onProbeAndFailover: (@MainActor () async -> Bool)?

    var lastPlaybackStopReceipt: PlaybackStopReceipt? { receiptStore.lastReceipt }
    var detailStreamPrewarmer: any DetailStreamPrewarming { spyPrewarmer }

    func makeClient() -> LunaCoreClient? { client }
    func notifyContentMutated() { homeRefreshNonce &+= 1 }
    func unpairDevice() { unpairCount += 1 }
    func probeAndFailoverServerURLIfNeeded() async -> Bool {
        if let onProbeAndFailover {
            return await onProbeAndFailover()
        }
        return false
    }
    func awaitPlaybackStopReceipt(
        for itemId: String,
        timeout: Duration,
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        await receiptStore.awaitReceipt(
            for: itemId,
            timeout: timeout,
            recordedAfter: recordedAfter,
            excluding: preLaunchReceipt
        )
    }
    func awaitPlaybackStopReceipt(
        for itemId: String,
        tmdbId: Int?,
        timeout: Duration,
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        await receiptStore.awaitReceipt(
            for: itemId,
            tmdbId: tmdbId,
            timeout: timeout,
            recordedAfter: recordedAfter,
            excluding: preLaunchReceipt
        )
    }
    func handleDetailDisappear(isLaunchingPlayback: Bool, isShowingSourcePicker: Bool) {
        disappearCalls.append((isLaunchingPlayback, isShowingSourcePicker))
    }
}

final class MockSourcePickerClient: SourcePickerSessionClient, @unchecked Sendable {
    let lock = Mutex<State>(State())

    struct State: Sendable {
        var cancelItemCandidates = false
        var failAlternatives = false
    }

    private let candidate = TvCandidateInfo(
        candidateId: "cand-1",
        displayHeadline: "4K HDR10+ TrueHD Atmos",
        releaseTitle: "Film.2024.2160p",
        source: "nvme",
        tier: "nvme",
        resolution: "2160p",
        videoRangeType: "HDR10Plus",
        dvProfile: nil,
        dvEnhancementLayer: nil,
        audioCodec: "TrueHD Atmos",
        sizeBytes: 53_687_091_200,
        tvScore: 1500,
        isActive: true,
        explanationChips: nil,
        releaseGroup: nil,
        isNorwegian: false
    )

    func fetchAlternatives(sessionId: String) async throws -> TvAlternativesResponse {
        if lock.withLock({ $0.failAlternatives }) {
            throw LunaCoreError.serverMessage(404, "Session expired")
        }
        return TvAlternativesResponse(ok: true, sessionId: sessionId, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", activeCandidateId: "cand-1", alternatives: [candidate])
    }

    func fetchItemCandidates(itemId: String, title: String, seriesTitle: String?) async throws -> TvAlternativesResponse {
        if lock.withLock({ $0.cancelItemCandidates }) {
            throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        }
        return TvAlternativesResponse(ok: true, sessionId: "", roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", activeCandidateId: "cand-1", alternatives: [candidate])
    }
}

// MARK: - Mock Device Event WebSocket Transport

final class MockDeviceWSConnection: DeviceEventWebSocketConnection, @unchecked Sendable {
    enum Inbound { case text(String), error(Error) }
    struct State {
        var queue: [Inbound] = []
        var waiter: CheckedContinuation<String, Error>?
        var sentTexts: [String] = []
        var closeCodes: [Int] = []
    }
    let state = Mutex(State())

    func pushText(_ text: String) {
        let cont = state.withLock { s -> CheckedContinuation<String, Error>? in
            if let w = s.waiter { s.waiter = nil; return w }
            s.queue.append(.text(text)); return nil
        }
        cont?.resume(returning: text)
    }

    func pushError(_ err: Error) {
        let cont = state.withLock { s -> CheckedContinuation<String, Error>? in
            if let w = s.waiter { s.waiter = nil; return w }
            s.queue.append(.error(err)); return nil
        }
        cont?.resume(throwing: err)
    }

    func receiveText() async throws -> String {
        if let item = state.withLock({ s -> Inbound? in s.queue.isEmpty ? nil : s.queue.removeFirst() }) {
            switch item {
            case .text(let t): return t
            case .error(let e): throw e
            }
        }
        return try await withCheckedThrowingContinuation { cont in
            let immediate = state.withLock { s -> Inbound? in
                if !s.queue.isEmpty { return s.queue.removeFirst() }
                s.waiter = cont; return nil
            }
            if let immediate {
                switch immediate {
                case .text(let t): cont.resume(returning: t)
                case .error(let e): cont.resume(throwing: e)
                }
            }
        }
    }

    func sendText(_ text: String) async throws { state.withLock { $0.sentTexts.append(text) } }

    func close(code: Int, reason: String?) {
        let waiter = state.withLock { s -> CheckedContinuation<String, Error>? in
            s.closeCodes.append(code)
            let w = s.waiter; s.waiter = nil; return w
        }
        waiter?.resume(throwing: DeviceEventSocketDisconnectReason.closed(code: code))
    }
}

final class MockDeviceWSTransport: DeviceEventWebSocketTransport, @unchecked Sendable {
    typealias ConnectHandler = @Sendable (DeviceEventSocketConnectionConfig, Int) async throws -> MockDeviceWSConnection
    let configs = CoreLockedBox<[DeviceEventSocketConnectionConfig]>([])
    let connectCount = CoreLockedBox(0)
    private let handler: ConnectHandler

    init(handler: @escaping ConnectHandler) { self.handler = handler }

    func connect(config: DeviceEventSocketConnectionConfig) async throws -> any DeviceEventWebSocketConnection {
        configs.withLock { $0.append(config) }
        let idx = connectCount.withLock { $0 += 1; return $0 }
        return try await handler(config, idx)
    }
}

// MARK: - Shared Tab Session Doubles & Core Playback Fixtures

final class HomeEdgeMockClient: HomeClientProviding, CatalogClientProviding, LibraryClientProviding, @unchecked Sendable {
    let lock = Mutex<State>(State())

    struct State: Sendable {
        var homeHandlers: [@Sendable (String?) async throws -> HomeConditionalResult] = []
        var homeETags: [String?] = []
        var catalogHandlers: [@Sendable (String, String?, Int, String?) async throws -> ConditionalHTTPResult<TvCatalogResponse>] = []
        var catalogRequests: [(kind: String, genre: String?, page: Int, etag: String?)] = []
        var libraryHandlers: [@Sendable (String, String, Int, String?) async throws -> ConditionalHTTPResult<TvLibraryResponse>] = []
        var shouldFailWatchlist = false
    }

    func fetchHomeConditional(ifNoneMatch: String?) async throws -> HomeConditionalResult {
        let handler = lock.withLock { s -> (@Sendable (String?) async throws -> HomeConditionalResult)? in
            s.homeETags.append(ifNoneMatch)
            return s.homeHandlers.isEmpty ? nil : s.homeHandlers.removeFirst()
        }
        if let handler { return try await handler(ifNoneMatch) }
        return .notModified
    }

    func fetchCatalogConditional(kind: String, genre: String?, sort: String, norskOnly: Bool, localOnly: Bool, unwatchedOnly: Bool, page: Int, limit: Int, ifNoneMatch: String?) async throws -> ConditionalHTTPResult<TvCatalogResponse> {
        _ = norskOnly
        let handler = lock.withLock { s -> (@Sendable (String, String?, Int, String?) async throws -> ConditionalHTTPResult<TvCatalogResponse>)? in
            s.catalogRequests.append((kind, genre, page, ifNoneMatch))
            return s.catalogHandlers.isEmpty ? nil : s.catalogHandlers.removeFirst()
        }
        if let handler { return try await handler(kind, genre, page, ifNoneMatch) }
        return .notModified
    }

    func fetchLibrary(section: String, tier: String, mediaType: String, sort: String, offset: Int, limit: Int, ifNoneMatch: String?) async throws -> ConditionalHTTPResult<TvLibraryResponse> {
        let handler = lock.withLock { s -> (@Sendable (String, String, Int, String?) async throws -> ConditionalHTTPResult<TvLibraryResponse>)? in
            s.libraryHandlers.isEmpty ? nil : s.libraryHandlers.removeFirst()
        }
        if let handler { return try await handler(section, mediaType, offset, ifNoneMatch) }
        return .notModified
    }

    func setWatchlist(listed: Bool, mediaType: String, ids: TvMediaIds, title: String, year: Int?) async throws {
        if lock.withLock({ $0.shouldFailWatchlist }) {
            throw LunaCoreError.serverMessage(500, "Serverfeil")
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
final class HomeEdgeTabSession: TabSessionContext {
    var serverBaseURL: URL?
    var roomName: String
    var hardwareProfile: String
    var homeRefreshNonce: Int = 1
    var hasActivePlayback: Bool = false
    var client: (any HomeClientProviding & CatalogClientProviding & LibraryClientProviding)?
    private let searchClient: (any SearchClientProviding)?
    var onProbeAndFailover: (@MainActor () async -> Bool)?

    init(
        client: HomeEdgeMockClient,
        host: String = "tab-\(UUID().uuidString.lowercased()).local",
        roomName: String = "Stua",
        hardwareProfile: String = "hdr10-512"
    ) {
        self.client = client
        self.searchClient = nil
        self.roomName = roomName
        self.hardwareProfile = hardwareProfile
        self.serverBaseURL = URL(string: "http://\(host):8090")
    }

    init(wireHost: String) {
        let liveClient = LunaCoreMockURLProtocol.makeClient(host: wireHost)
        self.client = liveClient
        self.searchClient = liveClient
        self.roomName = "Kjellerstua"
        self.hardwareProfile = "dv-fel-714"
        self.serverBaseURL = URL(string: "https://\(wireHost):8920")
    }

    func makeHomeClient() -> (any HomeClientProviding)? { client }
    func makeCatalogClient() -> (any CatalogClientProviding)? { client }
    func makeLibraryClient() -> (any LibraryClientProviding)? { client }
    func makeSearchClient() -> (any SearchClientProviding)? { searchClient }
    func notifyContentMutated() { homeRefreshNonce &+= 1 }
    func unpairDevice() {}
    func probeAndFailoverServerURLIfNeeded() async -> Bool {
        if let onProbeAndFailover {
            return await onProbeAndFailover()
        }
        return false
    }
}

enum CoreTestFixtures {
    static func makeSession(
        sessionId: String = "tvs_next_90",
        streamToken: String = "tok_next_90_secret_1234",
        hardwareProfile: String = "dv-fel-714",
        dolbyVisionHandling: String = "automatic",
        itemId: String = "episode:tmdb:95396:s2:e4",
        mediaType: String = "episode",
        tmdbId: Int = 95396,
        title: String = "Woe's Hollow",
        seriesTitle: String? = "Severance",
        season: Int? = 2,
        episode: Int? = 4,
        candidateId: String = "cand-next",
        source: String = "nvme",
        tier: String? = "nvme",
        candidateRange: String? = "HDR10",
        candidateDVProfile: Int? = nil,
        streamURL: String? = nil,
        trackRange: String? = "HDR10",
        trackDVProfile: Int? = nil,
        hdr10Plus: Bool? = nil,
        frameRate: Double? = 23.976
    ) -> TvPlaybackSession {
        TvPlaybackSession(
            sessionId: sessionId,
            streamToken: streamToken,
            roomName: hardwareProfile == "hdr10-512" ? "Stua" : "Kjellerstua",
            hardwareProfile: hardwareProfile,
            item: TvPlaybackItemContext(
                itemId: itemId, mediaType: mediaType, ids: TvMediaIds(tmdb: tmdbId),
                title: title, seriesTitle: seriesTitle, season: season, episode: episode
            ),
            selectedCandidate: TvCandidateInfo(
                candidateId: candidateId, displayHeadline: "4K", releaseTitle: "Release.2160p",
                source: source, tier: tier, resolution: "2160p", videoRangeType: candidateRange,
                dvProfile: candidateDVProfile, dvEnhancementLayer: nil, audioCodec: "Atmos",
                sizeBytes: nil, tvScore: 1000, isActive: true, explanationChips: nil,
                releaseGroup: nil, isNorwegian: false
            ),
            stream: TvStreamEndpoint(url: streamURL ?? "/api/tv/v2/stream/\(sessionId)/\(streamToken)/video.mkv", supportsByteRanges: true, canClientPrewarmBytes: true),
            tracks: TvSessionTracks(
                probeConfidence: "high",
                video: TvSessionVideoTrack(
                    streamIndex: 0, codec: "hevc", width: 3840, height: 2160,
                    frameRate: frameRate, videoRangeType: trackRange,
                    dvProfile: trackDVProfile, dvEnhancementLayer: nil, hdr10Plus: hdr10Plus
                )
            ),
            aetherConfig: TvAetherConfig(
                preferDualLayerDolbyVision: hardwareProfile == "dv-fel-714",
                dolbyVisionHandling: dolbyVisionHandling,
                matchContentEnabled: true,
                audioBridgeMode: "lossless"
            )
        )
    }
}
