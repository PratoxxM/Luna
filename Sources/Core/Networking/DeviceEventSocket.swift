import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization

public struct TvContentInvalidationEvent: Equatable, Sendable {
    public let domains: [String]
    public let itemId: String?
    public let tmdbId: Int?
    public let mediaType: String?
    public let originDeviceId: String?
    public let serverRev: Int?
    public let serverTime: String?

    public init(
        domains: [String] = [],
        itemId: String? = nil,
        tmdbId: Int? = nil,
        mediaType: String? = nil,
        originDeviceId: String? = nil,
        serverRev: Int? = nil,
        serverTime: String? = nil
    ) {
        self.domains = domains.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
        self.itemId = itemId?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.tmdbId = tmdbId
        self.mediaType = mediaType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().nilIfEmpty
        self.originDeviceId = originDeviceId?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.serverRev = serverRev
        self.serverTime = serverTime
    }

    public var isWildcardAll: Bool {
        domains.isEmpty || domains.contains("all")
    }

    public var isWildcardItemScope: Bool {
        itemId == nil && (tmdbId == nil || (tmdbId ?? 0) <= 0)
    }

    public var affectsHome: Bool {
        isWildcardAll || !Set(domains).isDisjoint(with: ["watched", "progress", "watchlist", "library", "custom_lists", "home"])
    }

    public var affectsCatalog: Bool {
        isWildcardAll || !Set(domains).isDisjoint(with: ["watched", "watchlist", "library", "catalog"])
    }

    public var affectsLibrary: Bool {
        isWildcardAll || !Set(domains).isDisjoint(with: ["watched", "progress", "watchlist", "library", "custom_lists"])
    }

    public var affectsDetail: Bool {
        isWildcardAll || !Set(domains).isDisjoint(with: ["watched", "progress", "watchlist", "library", "detail"])
    }

    public func matches(mediaType targetMediaType: String?, itemId targetItemId: String?, tmdbId targetTmdbId: Int?) -> Bool {
        if isWildcardItemScope {
            return true
        }
        if let evMedia = mediaType, let tgtMedia = targetMediaType?.lowercased(), !tgtMedia.isEmpty {
            let compatible = (evMedia == tgtMedia) || (evMedia == "episode" && tgtMedia == "series") || (evMedia == "series" && tgtMedia == "episode")
            if !compatible { return false }
        }
        let cleanTargetItem = targetItemId?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let evItem = itemId, let cleanTargetItem, !cleanTargetItem.isEmpty, evItem == cleanTargetItem {
            return true
        }
        let resolvedEventTmdb = tmdbId ?? ItemDetailMemoryCache.extractTmdbId(from: itemId)
        let resolvedTargetTmdb = targetTmdbId ?? ItemDetailMemoryCache.extractTmdbId(from: cleanTargetItem)
        if let resolvedEventTmdb, let resolvedTargetTmdb, resolvedEventTmdb == resolvedTargetTmdb {
            return true
        }
        return false
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

public enum TvDeviceSocketEvent: Equatable, Sendable {
    case hello(deviceId: String, roomName: String, serverRev: Int? = nil, serverTime: String?, pingIntervalMs: Int?)
    case pong(serverTime: String?)
    case profileUpdated(deviceId: String?, device: TvPairedDeviceInfo?, serverTime: String?)
    case playbackCommand(sessionId: String?, commandId: String?, command: TvPendingCommand, serverTime: String?)
    case commandAcked(sessionId: String?, commandId: String?, cleared: Bool)
    case subtitlesAttached(sessionId: String, externalSubtitles: [TvExternalSubtitle], serverTime: String?)
    case prewarmReady(
        sessionId: String?,
        parentSessionId: String?,
        refreshed: Bool,
        nextEpisodePrewarm: TvNextEpisodePrewarmInfo,
        serverTime: String?
    )
    case contentInvalidated(TvContentInvalidationEvent)
    case unknown(type: String)
}

private struct RawTvDeviceSocketEnvelope: Decodable {
    let type: String
    let deviceId: String?
    let roomName: String?
    let serverRev: Int?
    let serverTime: String?
    let pingIntervalMs: Int?
    let sessionId: String?
    let parentSessionId: String?
    let commandId: String?
    let cleared: Bool?
    let refreshed: Bool?
    let domains: [String]?
    let itemId: String?
    let tmdbId: Int?
    let mediaType: String?
    let originDeviceId: String?
    let device: TvPairedDeviceInfo?
    let command: TvPendingCommand?
    let externalSubtitles: [TvExternalSubtitle]?
    let nextEpisodePrewarm: TvNextEpisodePrewarmInfo?
}

public struct DeviceCommandDeduplicator: Sendable {
    public let maxEntries: Int
    private var seenOrder: [String] = []
    private var seenSet: Set<String> = []

    public init(maxEntries: Int = 64) {
        self.maxEntries = max(1, maxEntries)
    }

    public func hasClaimed(commandId: String?) -> Bool {
        guard let trimmed = commandId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return false
        }
        return seenSet.contains(trimmed)
    }

    public mutating func claim(commandId: String?) -> Bool {
        guard let trimmed = commandId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return true
        }
        guard seenSet.insert(trimmed).inserted else {
            return false
        }
        seenOrder.append(trimmed)
        if seenOrder.count > maxEntries {
            let overflow = seenOrder.count - maxEntries
            for removed in seenOrder.prefix(overflow) {
                seenSet.remove(removed)
            }
            seenOrder.removeFirst(overflow)
        }
        return true
    }

    public mutating func reset() {
        seenOrder.removeAll()
        seenSet.removeAll()
    }
}

public enum DeviceSocketReconnectPolicy: Sendable {
    public static let baseDelaySeconds: Double = 1.0
    public static let maxDelaySeconds: Double = 30.0
    public static let jitterRatio: Double = 0.2

    public static func delaySeconds(
        attempt: Int,
        jitterUnit: Double = Double.random(in: 0...1)
    ) -> Double {
        let clampedAttempt = min(max(0, attempt), 8)
        let base = min(maxDelaySeconds, baseDelaySeconds * pow(2.0, Double(clampedAttempt)))
        let clampedUnit = jitterUnit.isFinite ? min(1.0, max(0.0, jitterUnit)) : 0.5
        let factor = (1.0 - jitterRatio) + (2.0 * jitterRatio * clampedUnit)
        return max(0.05, base * factor)
    }
}

public struct DeviceEventSocketConnectionConfig: Equatable, Sendable {
    public let baseURL: URL
    public let wsPath: String
    public let headers: [String: String]
    public let allowSelfSignedLanTLS: Bool

    public init(
        baseURL: URL,
        wsPath: String = "/api/tv/v2/ws/device",
        headers: [String: String],
        allowSelfSignedLanTLS: Bool
    ) {
        self.baseURL = baseURL
        self.wsPath = wsPath
        self.headers = headers
        self.allowSelfSignedLanTLS = allowSelfSignedLanTLS
    }
}

public enum DeviceEventSocketDisconnectReason: Error, Equatable, Sendable {
    case unauthorized
    case revoked
    case pongTimeout
    case closed(code: Int)
}

public protocol DeviceEventWebSocketConnection: Sendable {
    func receiveText() async throws -> String
    func sendText(_ text: String) async throws
    func close(code: Int, reason: String?)
}

public protocol DeviceEventWebSocketTransport: Sendable {
    func connect(config: DeviceEventSocketConnectionConfig) async throws -> any DeviceEventWebSocketConnection
}

#if !os(Linux)
private final class URLSessionDeviceEventConnection: DeviceEventWebSocketConnection, @unchecked Sendable {
    private let wsTask: URLSessionWebSocketTask
    private let closedState = Mutex(false)

    init(wsTask: URLSessionWebSocketTask) {
        self.wsTask = wsTask
    }

    func receiveText() async throws -> String {
        while true {
            do {
                let message = try await wsTask.receive()
                switch message {
                case .string(let text):
                    return text
                case .data(let data):
                    return String(data: data, encoding: .utf8) ?? ""
                @unknown default:
                    continue
                }
            } catch {
                if let http = wsTask.response as? HTTPURLResponse, http.statusCode == 401 {
                    throw DeviceEventSocketDisconnectReason.unauthorized
                }
                if let urlErr = error as? URLError, urlErr.code == .userAuthenticationRequired {
                    throw DeviceEventSocketDisconnectReason.unauthorized
                }
                if wsTask.closeCode == .policyViolation {
                    throw DeviceEventSocketDisconnectReason.revoked
                }
                if wsTask.closeCode != .invalid {
                    throw DeviceEventSocketDisconnectReason.closed(code: wsTask.closeCode.rawValue)
                }
                throw error
            }
        }
    }

    func sendText(_ text: String) async throws {
        try await wsTask.send(.string(text))
    }

    func close(code: Int, reason: String?) {
        let alreadyClosed = closedState.withLock { flag -> Bool in
            if flag { return true }
            flag = true
            return false
        }
        guard !alreadyClosed else { return }
        let closeCode = URLSessionWebSocketTask.CloseCode(rawValue: code) ?? .normalClosure
        wsTask.cancel(with: closeCode, reason: reason.flatMap { $0.data(using: .utf8) })
    }
}
#endif

public struct URLSessionDeviceEventWebSocketTransport: DeviceEventWebSocketTransport {
    public init() {}

    public func connect(config: DeviceEventSocketConnectionConfig) async throws -> any DeviceEventWebSocketConnection {
        #if !os(Linux)
        guard let wsURL = PlaybackResolveSocket.makeWebSocketURL(baseURL: config.baseURL, wsPath: config.wsPath) else {
            throw LunaCoreError.invalidURL(config.wsPath)
        }
        let urlSession = LunaCoreSessionPool.shared.deviceEventWebSocketSession(
            for: config.baseURL,
            allowSelfSignedLanTLS: config.allowSelfSignedLanTLS
        )
        var request = URLRequest(url: wsURL)
        for (k, v) in PlaybackResolveSocket.effectiveHeaders(for: wsURL, baseURL: config.baseURL, headers: config.headers) {
            request.setValue(v, forHTTPHeaderField: k)
        }
        let wsTask = urlSession.webSocketTask(with: request)
        wsTask.resume()
        return URLSessionDeviceEventConnection(wsTask: wsTask)
        #else
        throw URLError(.unsupportedURL)
        #endif
    }
}

@MainActor
public final class DeviceEventSocket {
    public private(set) var isRunning: Bool = false
    public private(set) var isConnected: Bool = false

    private let transport: any DeviceEventWebSocketTransport
    private let connectionProvider: @MainActor () -> DeviceEventSocketConnectionConfig?
    private let onEvent: @MainActor (TvDeviceSocketEvent) -> Void
    private let onUnauthorized: @MainActor () -> Void
    private let onFailoverProbe: (@MainActor () async -> Bool)?
    private let jitterProvider: @Sendable () -> Double
    private let defaultPingIntervalSeconds: Double
    private let pongTimeoutSeconds: Double
    private let sleepNanoseconds: @Sendable (UInt64) async throws -> Void

    private var runTask: Task<Void, Never>?
    private var activeConnection: (any DeviceEventWebSocketConnection)?
    private var currentPingIntervalSeconds: Double
    private var lastInboundTimestamp: Date = .distantPast
    private var didTimeoutPong: Bool = false

    public init(
        transport: any DeviceEventWebSocketTransport = URLSessionDeviceEventWebSocketTransport(),
        defaultPingIntervalSeconds: Double = 30.0,
        pongTimeoutSeconds: Double = 10.0,
        jitterProvider: @escaping @Sendable () -> Double = { Double.random(in: 0...1) },
        sleepNanoseconds: @escaping @Sendable (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) },
        connectionProvider: @escaping @MainActor () -> DeviceEventSocketConnectionConfig?,
        onEvent: @escaping @MainActor (TvDeviceSocketEvent) -> Void,
        onUnauthorized: @escaping @MainActor () -> Void,
        onFailoverProbe: (@MainActor () async -> Bool)? = nil
    ) {
        self.transport = transport
        self.defaultPingIntervalSeconds = max(0.01, defaultPingIntervalSeconds)
        self.pongTimeoutSeconds = max(0.01, pongTimeoutSeconds)
        self.currentPingIntervalSeconds = max(0.01, defaultPingIntervalSeconds)
        self.jitterProvider = jitterProvider
        self.sleepNanoseconds = sleepNanoseconds
        self.connectionProvider = connectionProvider
        self.onEvent = onEvent
        self.onUnauthorized = onUnauthorized
        self.onFailoverProbe = onFailoverProbe
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        launchConnectionLoop()
    }

    public func reconnectIfRunning() {
        guard isRunning else { return }
        runTask?.cancel()
        runTask = nil
        activeConnection?.close(code: 1000, reason: nil)
        activeConnection = nil
        isConnected = false
        launchConnectionLoop()
    }

    public func stop() {
        isRunning = false
        runTask?.cancel()
        runTask = nil
        activeConnection?.close(code: 1000, reason: nil)
        activeConnection = nil
        isConnected = false
        didTimeoutPong = false
    }

    public func sendCommandAck(sessionId: String?, commandId: String?) {
        guard let conn = activeConnection, isConnected else { return }
        let payload = Self.encodeCommandAckJSON(sessionId: sessionId, commandId: commandId)
        Task {
            try? await conn.sendText(payload)
        }
    }

    private func launchConnectionLoop() {
        runTask?.cancel()
        runTask = Task { @MainActor [weak self] in
            await self?.runLoop()
        }
    }

    private func runLoop() async {
        var attempt = 0
        while !Task.isCancelled && isRunning {
            guard let config = connectionProvider() else {
                isRunning = false
                isConnected = false
                return
            }

            currentPingIntervalSeconds = defaultPingIntervalSeconds
            didTimeoutPong = false
            do {
                let conn = try await transport.connect(config: config)
                if Task.isCancelled || !isRunning {
                    conn.close(code: 1000, reason: nil)
                    return
                }
                activeConnection = conn
                isConnected = true
                lastInboundTimestamp = Date()

                let keepaliveTask = Task { @MainActor [weak self] in
                    await self?.runKeepaliveLoop(for: conn)
                }
                defer {
                    keepaliveTask.cancel()
                    if activeConnection != nil {
                        activeConnection = nil
                    }
                    isConnected = false
                }

                do {
                    while !Task.isCancelled && isRunning {
                        let rawText = try await conn.receiveText()
                        lastInboundTimestamp = Date()
                        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            continue
                        }
                        guard let event = try? Self.decodeEventData(Data(rawText.utf8)) else {
                            continue
                        }
                        if case .hello(_, _, _, _, let pingMs) = event {
                            attempt = 0
                            if let pingMs, pingMs > 0 {
                                currentPingIntervalSeconds = max(0.01, Double(pingMs) / 1000.0)
                            }
                        }
                        onEvent(event)
                    }
                    conn.close(code: 1000, reason: nil)
                    return
                } catch {
                    conn.close(code: didTimeoutPong ? 1001 : 1000, reason: nil)
                    throw didTimeoutPong ? DeviceEventSocketDisconnectReason.pongTimeout : error
                }
            } catch DeviceEventSocketDisconnectReason.unauthorized, DeviceEventSocketDisconnectReason.revoked {
                isRunning = false
                isConnected = false
                activeConnection = nil
                onUnauthorized()
                return
            } catch {
                activeConnection = nil
                isConnected = false
                if Task.isCancelled || !isRunning {
                    return
                }
                if let onFailoverProbe, await onFailoverProbe() {
                    if Task.isCancelled || !isRunning {
                        return
                    }
                    attempt = 0
                    continue
                }
                if Task.isCancelled || !isRunning {
                    return
                }
                let delaySeconds = DeviceSocketReconnectPolicy.delaySeconds(
                    attempt: attempt,
                    jitterUnit: jitterProvider()
                )
                attempt += 1
                let delayNs = UInt64((delaySeconds * 1_000_000_000).rounded())
                try? await sleepNanoseconds(delayNs)
            }
        }
    }

    private func runKeepaliveLoop(for conn: any DeviceEventWebSocketConnection) async {
        while !Task.isCancelled && isRunning {
            let intervalNs = UInt64((currentPingIntervalSeconds * 1_000_000_000).rounded())
            try? await sleepNanoseconds(max(10_000_000, intervalNs))
            guard !Task.isCancelled && isRunning else { return }

            let pingSentAt = Date()
            do {
                try await conn.sendText(Self.encodePingJSON())
            } catch {
                return
            }
            let timeoutNs = UInt64((pongTimeoutSeconds * 1_000_000_000).rounded())
            try? await sleepNanoseconds(max(10_000_000, timeoutNs))
            guard !Task.isCancelled && isRunning else { return }
            if lastInboundTimestamp < pingSentAt {
                didTimeoutPong = true
                conn.close(code: 1001, reason: "pong_timeout")
                return
            }
        }
    }

    public nonisolated static func encodePingJSON() -> String {
        #"{"type":"ping"}"#
    }

    public nonisolated static func encodeCommandAckJSON(sessionId: String?, commandId: String?) -> String {
        struct AckPayload: Encodable {
            let type = "command.ack"
            let sessionId: String
            let commandId: String?
        }
        let body = AckPayload(sessionId: sessionId ?? "", commandId: commandId)
        guard let data = try? LunaCoreClient.encodeJSON(body),
              let text = String(data: data, encoding: .utf8) else {
            return #"{"type":"command.ack"}"#
        }
        return text
    }

    public nonisolated static func decodeEventData(_ data: Data) throws -> TvDeviceSocketEvent {
        let env: RawTvDeviceSocketEnvelope
        do {
            env = try LunaCoreClient.decodeJSON(RawTvDeviceSocketEnvelope.self, from: data)
        } catch {
            throw LunaCoreError.decodingFailed(error.localizedDescription)
        }
        switch env.type {
        case "device.hello":
            return .hello(
                deviceId: env.deviceId ?? "",
                roomName: env.roomName ?? "",
                serverRev: env.serverRev,
                serverTime: env.serverTime,
                pingIntervalMs: env.pingIntervalMs
            )
        case "pong":
            return .pong(serverTime: env.serverTime)
        case "device.profile_updated":
            return .profileUpdated(
                deviceId: env.deviceId,
                device: env.device,
                serverTime: env.serverTime
            )
        case "playback.command":
            guard let rawCmd = env.command else {
                throw LunaCoreError.decodingFailed("Missing command payload for playback.command")
            }
            let normalizedId = rawCmd.commandId ?? env.commandId
            let cmd = TvPendingCommand(
                type: rawCmd.type,
                commandId: normalizedId,
                language: rawCmd.language,
                issuedAt: rawCmd.issuedAt,
                switchedAt: rawCmd.switchedAt,
                playbackSession: rawCmd.playbackSession,
                itemId: rawCmd.itemId,
                title: rawCmd.title,
                seriesTitle: rawCmd.seriesTitle,
                season: rawCmd.season,
                episode: rawCmd.episode,
                positionSeconds: rawCmd.positionSeconds,
                startPositionSeconds: rawCmd.startPositionSeconds,
                candidateId: rawCmd.candidateId,
                prepareToken: rawCmd.prepareToken,
                backdropUrl: rawCmd.backdropUrl,
                logoUrl: rawCmd.logoUrl,
                sourceRoomName: rawCmd.sourceRoomName,
                targetRoomName: rawCmd.targetRoomName,
                reason: rawCmd.reason
            )
            return .playbackCommand(
                sessionId: env.sessionId,
                commandId: normalizedId,
                command: cmd,
                serverTime: env.serverTime
            )
        case "command.acked":
            return .commandAcked(
                sessionId: env.sessionId,
                commandId: env.commandId,
                cleared: env.cleared ?? false
            )
        case "playback.subtitles_attached":
            return .subtitlesAttached(
                sessionId: env.sessionId ?? "",
                externalSubtitles: env.externalSubtitles ?? [],
                serverTime: env.serverTime
            )
        case "prewarm.ready":
            guard let prewarm = env.nextEpisodePrewarm else {
                throw LunaCoreError.decodingFailed("Missing nextEpisodePrewarm payload for prewarm.ready")
            }
            return .prewarmReady(
                sessionId: env.sessionId,
                parentSessionId: env.parentSessionId,
                refreshed: env.refreshed ?? false,
                nextEpisodePrewarm: prewarm,
                serverTime: env.serverTime
            )
        case "content.invalidated":
            return .contentInvalidated(
                TvContentInvalidationEvent(
                    domains: env.domains ?? [],
                    itemId: env.itemId,
                    tmdbId: env.tmdbId,
                    mediaType: env.mediaType,
                    originDeviceId: env.originDeviceId,
                    serverRev: env.serverRev,
                    serverTime: env.serverTime
                )
            )
        default:
            return .unknown(type: env.type)
        }
    }
}
