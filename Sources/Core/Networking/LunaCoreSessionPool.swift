import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif
import Synchronization

public final class LanURLSessionDelegate: NSObject, URLSessionDelegate, Sendable {
    public let trustedHost: String?
    public let allowSelfSignedTLS: Bool

    public init(trustedHost: String?, allowSelfSignedTLS: Bool) {
        self.trustedHost = trustedHost?.lowercased()
        self.allowSelfSignedTLS = allowSelfSignedTLS
    }

    public static func shouldTrustServer(
        host: String,
        trustedHost: String?,
        allowSelfSignedTLS: Bool
    ) -> Bool {
        guard allowSelfSignedTLS else { return false }
        let normalized = host.lowercased()
        guard !normalized.isEmpty else { return false }
        if let trustedHost = trustedHost?.lowercased(), normalized == trustedHost {
            return true
        }
        return normalized.hasSuffix(".local")
    }

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        #if canImport(Security)
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust,
              Self.shouldTrustServer(
                  host: challenge.protectionSpace.host,
                  trustedHost: trustedHost,
                  allowSelfSignedTLS: allowSelfSignedTLS
              ) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: serverTrust))
        #else
        _ = session
        _ = challenge
        completionHandler(.performDefaultHandling, nil)
        #endif
    }
}

/// Shared URLSession pool keyed by `(lane, scheme, host, port, allowSelfSignedLanTLS)`.
/// Prevents leaking ephemeral URLSessions across SwiftUI view body evaluations and
/// preserves HTTP keep-alive / TLS session resumption against LunaCore Caddy.
public final class LunaCoreSessionPool: Sendable {
    public static let shared = LunaCoreSessionPool()

    private struct SessionPoolState: Sendable {
        var sessions: [String: URLSession] = [:]
        var probeOrder: [String] = []
    }

    private static let maxCachedProbeSessions = 8

    private let poolState = Mutex(SessionPoolState())
    private let mutationEpoch = Mutex<UInt64>(0)
    public let inflightGETRequests = InflightTaskCoalescer<String, any Sendable>()

    private init() {}

    public var currentMutationEpoch: UInt64 {
        mutationEpoch.withLock { $0 }
    }

    public func bumpMutationEpoch() {
        mutationEpoch.withLock { $0 &+= 1 }
    }

    public func session(for baseURL: URL, allowSelfSignedLanTLS: Bool) -> URLSession {
        makeOrReuseSession(
            for: baseURL,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            lane: "api",
            maxConnections: DeviceMemoryProfile.current.apiConnectionsPerHost,
            requestTimeout: 25
        )
    }

    public func probeSession(
        for baseURL: URL,
        allowSelfSignedLanTLS: Bool,
        timeoutSeconds: TimeInterval = 3.0
    ) -> URLSession {
        let safeTimeout = timeoutSeconds.isFinite ? max(0.1, min(3600.0, timeoutSeconds)) : 4.0
        return makeOrReuseSession(
            for: baseURL,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            lane: "probe-\(Int((safeTimeout * 1000).rounded()))",
            maxConnections: 2,
            requestTimeout: safeTimeout,
            resourceTimeout: safeTimeout,
            isProbe: true
        )
    }

    public func artworkSession(for baseURL: URL, allowSelfSignedLanTLS: Bool) -> URLSession {
        makeOrReuseSession(
            for: baseURL,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            lane: "artwork",
            maxConnections: DeviceMemoryProfile.current.artworkConnectionsPerHost,
            requestTimeout: 15
        )
    }

    public func webSocketSession(for baseURL: URL, allowSelfSignedLanTLS: Bool) -> URLSession {
        makeOrReuseSession(
            for: baseURL,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            lane: "ws",
            maxConnections: 4,
            requestTimeout: 210,
            resourceTimeout: 210
        )
    }

    public func deviceEventWebSocketSession(for baseURL: URL, allowSelfSignedLanTLS: Bool) -> URLSession {
        makeOrReuseSession(
            for: baseURL,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            lane: "ws-device",
            maxConnections: 2,
            requestTimeout: 60,
            resourceTimeout: 604_800
        )
    }

    public func externalArtworkSession() -> URLSession {
        let key = "external|artwork"
        return poolState.withLock { state in
            if let existing = state.sessions[key] {
                return existing
            }
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 45
            config.httpMaximumConnectionsPerHost = DeviceMemoryProfile.current.externalArtworkConnectionsPerHost
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            #if !os(Linux)
            config.waitsForConnectivity = false
            #endif

            let created = URLSession(configuration: config)
            state.sessions[key] = created
            return created
        }
    }

    private func makeOrReuseSession(
        for baseURL: URL,
        allowSelfSignedLanTLS: Bool,
        lane: String,
        maxConnections: Int,
        requestTimeout: TimeInterval,
        resourceTimeout: TimeInterval = 90,
        isProbe: Bool = false
    ) -> URLSession {
        let scheme = baseURL.scheme?.lowercased() ?? "http"
        let effectivePort = baseURL.port ?? (scheme == "https" ? 443 : 80)
        let key = "\(lane)|\(scheme)://\(baseURL.host?.lowercased() ?? ""):\(effectivePort)|tls:\(allowSelfSignedLanTLS)"
        let (session, evicted): (URLSession, [URLSession]) = poolState.withLock { state in
            if let existing = state.sessions[key] {
                if isProbe, let idx = state.probeOrder.firstIndex(of: key) {
                    state.probeOrder.remove(at: idx)
                    state.probeOrder.append(key)
                }
                return (existing, [])
            }
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = requestTimeout
            config.timeoutIntervalForResource = resourceTimeout
            config.httpMaximumConnectionsPerHost = maxConnections
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            #if !os(Linux)
            config.waitsForConnectivity = false
            #endif

            let delegate = LanURLSessionDelegate(
                trustedHost: baseURL.host,
                allowSelfSignedTLS: allowSelfSignedLanTLS
            )
            let created = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            state.sessions[key] = created
            var evictedSessions: [URLSession] = []
            if isProbe {
                state.probeOrder.append(key)
                while state.probeOrder.count > Self.maxCachedProbeSessions {
                    let oldKey = state.probeOrder.removeFirst()
                    if let removed = state.sessions.removeValue(forKey: oldKey) {
                        evictedSessions.append(removed)
                    }
                }
            }
            return (created, evictedSessions)
        }
        for stale in evicted {
            stale.finishTasksAndInvalidate()
        }
        return session
    }

    public func invalidateAll() {
        inflightGETRequests.cancelAll()
        let old = poolState.withLock { state in
            let values = Array(state.sessions.values)
            state.sessions.removeAll()
            state.probeOrder.removeAll()
            return values
        }
        for session in old {
            session.invalidateAndCancel()
        }
    }
}
