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
        roomName: String = "Kjellerstua",
        hardwareProfile: String = "dv-fel-714",
        allowSelfSignedLanTLS: Bool = true
    ) -> LunaCoreClient {
        let session = makeSession()
        let baseURL = URL(string: "\(scheme)://\(host):\(port)")!
        return LunaCoreClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            roomName: roomName,
            hardwareProfile: hardwareProfile,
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
                        guard !stopped else { return }
                        proto.client?.urlProtocol(proto, didReceive: response, cacheStoragePolicy: .notAllowed)
                        proto.client?.urlProtocol(proto, didLoad: data)
                        proto.client?.urlProtocolDidFinishLoading(proto)
                    }
                } catch {
                    proto.stoppedState.withLock { stopped in
                        guard !stopped else { return }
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
        var prewarmedURLs: [URL] = []
        var holdPrewarmForCancellation = false
        var prewarmStartCount = 0
        var prewarmCancelledCount = 0
    }

    func registerStreamSecret(_ secret: String) {
        lock.withLock { $0.registeredSecrets.append(secret) }
    }

    func unregisterStreamSecret(_ secret: String) {
        lock.withLock { $0.unregisteredSecrets.append(secret) }
    }

    func prewarmIfNeeded(url: URL, httpHeaders: [String: String], byteBudget: Int) async {
        let shouldHold = lock.withLock { state -> Bool in
            state.prewarmedURLs.append(url)
            state.prewarmStartCount += 1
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
    func awaitPlaybackStopReceipt(for itemId: String, timeout: Duration) async -> PlaybackStopReceipt? {
        await receiptStore.awaitReceipt(for: itemId, timeout: timeout)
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
    func handleDetailDisappear(isLaunchingPlayback: Bool, isShowingSourcePicker: Bool) {
        disappearCalls.append((isLaunchingPlayback, isShowingSourcePicker))
    }
}

final class MockSourcePickerClient: SourcePickerSessionClient, @unchecked Sendable {
    let lock = Mutex<State>(State())

    struct State: Sendable {
        var use404ForItemCandidates = false
        var cancelAlternatives = false
        var stoppedSessions: [String] = []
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

    func preparePlayback(
        itemId: String,
        title: String,
        seriesTitle: String?,
        startPositionSeconds: Double?,
        prepareToken: String?
    ) async throws -> TvPrepareResponse {
        let session = TvPlaybackSession(
            sessionId: "sess-fallback-1",
            streamToken: "stream-tok-12345678",
            roomName: "Kjellerstua",
            hardwareProfile: "dv-fel-714",
            item: TvPlaybackItemContext(itemId: itemId, mediaType: "movie", ids: TvMediaIds(tmdb: 550), title: title, seriesTitle: seriesTitle),
            selectedCandidate: candidate,
            stream: TvStreamEndpoint(url: "/api/tv/v2/streams/sess-fallback-1/master", supportsByteRanges: true, canClientPrewarmBytes: true),
            aetherConfig: TvAetherConfig(preferDualLayerDolbyVision: true, dolbyVisionHandling: "fel", matchContentEnabled: true, audioBridgeMode: "objectAudio")
        )
        return TvPrepareResponse(ok: true, prepareToken: "prep-fallback-1", playbackSession: session)
    }

    func cancelInflightPlayback(sessionId: String?, resolveId: String?, itemId: String?, prepareToken: String?) async throws {}

    func fetchAlternatives(sessionId: String) async throws -> TvAlternativesResponse {
        if lock.withLock({ $0.cancelAlternatives }) {
            throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        }
        return TvAlternativesResponse(ok: true, sessionId: sessionId, roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", activeCandidateId: "cand-1", alternatives: [candidate])
    }

    func fetchItemCandidates(itemId: String, title: String, seriesTitle: String?) async throws -> TvAlternativesResponse {
        if lock.withLock({ $0.use404ForItemCandidates }) {
            throw LunaCoreError.serverMessage(404, "Not found")
        }
        return TvAlternativesResponse(ok: true, sessionId: "", roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", activeCandidateId: "cand-1", alternatives: [candidate])
    }

    func sendHeartbeat(sessionId: String, state: String, positionSeconds: Double, durationSeconds: Double, completed: Bool?) async throws -> TvHeartbeatResponse {
        if state == "stopped" {
            lock.withLock { $0.stoppedSessions.append(sessionId) }
        }
        return TvHeartbeatResponse(ok: true, sessionId: sessionId, state: state)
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
