import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization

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

    private struct TeardownState: Sendable {
        var runTask: Task<Void, Never>?
        var activeConnection: (any DeviceEventWebSocketConnection)?
    }

    private final class ConnectionSessionState {
        var pingIntervalSeconds: Double
        var lastInboundInstant: ContinuousClock.Instant
        var didTimeoutPong = false

        init(pingIntervalSeconds: Double, now: ContinuousClock.Instant) {
            self.pingIntervalSeconds = pingIntervalSeconds
            self.lastInboundInstant = now
        }
    }

    private var currentPingIntervalSeconds: Double
    private var connectionGeneration: UInt64 = 0
    private let clock = ContinuousClock()
    private var pendingCommandAcks: [String] = []
    private let teardownState = Mutex(TeardownState())

    nonisolated private func drainTeardownState() -> (Task<Void, Never>?, (any DeviceEventWebSocketConnection)?) {
        teardownState.withLock { state in
            let pair = (state.runTask, state.activeConnection)
            state.runTask = nil
            state.activeConnection = nil
            return pair
        }
    }

    nonisolated deinit {
        let (task, conn) = drainTeardownState()
        task?.cancel()
        conn?.close(code: 1000, reason: nil)
    }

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
        teardownActiveTransport()
        isConnected = false
        launchConnectionLoop()
    }

    public func stop() {
        isRunning = false
        connectionGeneration &+= 1
        pendingCommandAcks.removeAll()
        isConnected = false
        teardownActiveTransport()
    }

    public func sendCommandAck(sessionId: String?, commandId: String?) {
        guard isRunning else { return }
        let payload = Self.encodeCommandAckJSON(sessionId: sessionId, commandId: commandId)
        let conn = teardownState.withLock(\.activeConnection)
        guard let conn, isConnected else {
            if pendingCommandAcks.count >= 16 { pendingCommandAcks.removeFirst(pendingCommandAcks.count - 15) }
            pendingCommandAcks.append(payload)
            return
        }
        Task { try? await conn.sendText(payload) }
    }

    private func flushPendingCommandAcks(using conn: any DeviceEventWebSocketConnection) {
        guard !pendingCommandAcks.isEmpty else { return }
        let queued = pendingCommandAcks
        pendingCommandAcks.removeAll()
        Task {
            for payload in queued { try? await conn.sendText(payload) }
        }
    }

    private func teardownActiveTransport() {
        let (task, conn) = drainTeardownState()
        task?.cancel()
        conn?.close(code: 1000, reason: nil)
    }

    private func launchConnectionLoop() {
        connectionGeneration &+= 1
        let generation = connectionGeneration
        let prevTask = teardownState.withLock { state -> Task<Void, Never>? in
            let existing = state.runTask
            state.runTask = nil
            return existing
        }
        prevTask?.cancel()
        let task = Task<Void, Never> { @MainActor [weak self] in
            await self?.runLoop(generation: generation)
        }
        teardownState.withLock { $0.runTask = task }
    }

    private func runLoop(generation: UInt64) async {
        var attempt = 0
        while !Task.isCancelled && isRunning && generation == connectionGeneration {
            guard let config = connectionProvider() else {
                if generation == connectionGeneration {
                    isRunning = false
                    isConnected = false
                }
                return
            }

            currentPingIntervalSeconds = defaultPingIntervalSeconds
            do {
                let conn = try await transport.connect(config: config)
                if Task.isCancelled || !isRunning || generation != connectionGeneration {
                    conn.close(code: 1000, reason: nil)
                    return
                }
                teardownState.withLock { $0.activeConnection = conn }
                let connState = ConnectionSessionState(
                    pingIntervalSeconds: defaultPingIntervalSeconds,
                    now: clock.now
                )

                let keepaliveTask = Task { @MainActor [weak self] in
                    await self?.runKeepaliveLoop(for: conn, state: connState, generation: generation)
                }
                defer {
                    keepaliveTask.cancel()
                    if self.connectionGeneration == generation {
                        teardownState.withLock { $0.activeConnection = nil }
                        isConnected = false
                    }
                }

                do {
                    while !Task.isCancelled && isRunning && generation == connectionGeneration {
                        let rawText = try await conn.receiveText()
                        guard !Task.isCancelled && isRunning && generation == connectionGeneration else {
                            conn.close(code: 1000, reason: nil)
                            return
                        }
                        connState.lastInboundInstant = clock.now
                        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            continue
                        }
                        if !isConnected {
                            isConnected = true
                            flushPendingCommandAcks(using: conn)
                        }
                        guard let event = try? Self.decodeEventData(Data(rawText.utf8)) else {
                            continue
                        }
                        if case .hello(_, _, _, _, let pingMs) = event {
                            attempt = 0
                            if let pingMs, pingMs > 0 {
                                let clampedPing = max(0.01, Double(pingMs) / 1000.0)
                                connState.pingIntervalSeconds = clampedPing
                                currentPingIntervalSeconds = clampedPing
                            }
                        }
                        onEvent(event)
                    }
                    conn.close(code: 1000, reason: nil)
                    return
                } catch {
                    conn.close(code: connState.didTimeoutPong ? 1001 : 1000, reason: nil)
                    throw connState.didTimeoutPong ? DeviceEventSocketDisconnectReason.pongTimeout : error
                }
            } catch DeviceEventSocketDisconnectReason.unauthorized, DeviceEventSocketDisconnectReason.revoked {
                guard generation == connectionGeneration else { return }
                isRunning = false
                isConnected = false
                teardownState.withLock { $0.activeConnection = nil }
                pendingCommandAcks.removeAll()
                onUnauthorized()
                return
            } catch {
                if generation == connectionGeneration {
                    teardownState.withLock { $0.activeConnection = nil }
                    isConnected = false
                }
                if Task.isCancelled || !isRunning || generation != connectionGeneration {
                    return
                }
                if let onFailoverProbe, await onFailoverProbe() {
                    if Task.isCancelled || !isRunning || generation != connectionGeneration {
                        return
                    }
                    attempt = 0
                    continue
                }
                if Task.isCancelled || !isRunning || generation != connectionGeneration {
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

    private func runKeepaliveLoop(
        for conn: any DeviceEventWebSocketConnection,
        state: ConnectionSessionState,
        generation: UInt64
    ) async {
        while !Task.isCancelled && isRunning && generation == connectionGeneration {
            let intervalNs = UInt64((state.pingIntervalSeconds * 1_000_000_000).rounded())
            try? await sleepNanoseconds(max(10_000_000, intervalNs))
            guard !Task.isCancelled && isRunning && generation == connectionGeneration else { return }

            let pingSentAt = clock.now
            do {
                try await conn.sendText(Self.encodePingJSON())
            } catch {
                return
            }
            let timeoutNs = UInt64((pongTimeoutSeconds * 1_000_000_000).rounded())
            try? await sleepNanoseconds(max(10_000_000, timeoutNs))
            guard !Task.isCancelled && isRunning && generation == connectionGeneration else { return }
            if state.lastInboundInstant < pingSentAt {
                state.didTimeoutPong = true
                conn.close(code: 1001, reason: "pong_timeout")
                return
            }
        }
    }
}
