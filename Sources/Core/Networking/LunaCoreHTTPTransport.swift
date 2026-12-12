import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization

public enum LunaCoreError: LocalizedError, Sendable {
    case invalidURL(String)
    case unauthorized
    case serverMessage(Int, String)
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let path):
            return "Ugyldig serveradresse (\(path))."
        case .unauthorized:
            return "TV-paringen er utløpt eller trukket tilbake. Par på nytt i LunaCore Web."
        case .serverMessage(_, let msg):
            return msg
        case .decodingFailed(let detail):
            return "Kunne ikke tolke svar fra LunaCore (\(detail))."
        }
    }

    public static func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }
}

private struct ServerErrorEnvelope: Decodable, Sendable {
    let error: String?
    let code: String?
}

public enum ConditionalHTTPResult<Payload: Decodable & Sendable>: Sendable {
    case notModified
    case updated(payload: Payload, etag: String?, rawPayloadData: Data)
}

public typealias HomeConditionalResult = ConditionalHTTPResult<TvHomeResponse>

private final class ClientMutationEpochBox: Sendable {
    private let epoch = Mutex<UInt64>(0)
    var value: UInt64 { epoch.withLock { $0 } }
    func bump() { epoch.withLock { $0 &+= 1 } }
}

public struct LunaCoreClient: Equatable, Sendable {
    public let baseURL: URL
    public let deviceID: String
    public let deviceToken: String?
    public let allowSelfSignedLanTLS: Bool
    public let appVersion: String
    public let osVersion: String
    public let profileScope: String

    private let session: URLSession
    private let imageSession: URLSession
    private let externalImageSession: URLSession
    private let hasInjectedSession: Bool
    private let injectedMutationEpoch: ClientMutationEpochBox?
    internal let inflightGETRequests: InflightTaskCoalescer<String, any Sendable>

    public static func == (lhs: LunaCoreClient, rhs: LunaCoreClient) -> Bool {
        lhs.baseURL == rhs.baseURL &&
            lhs.deviceID == rhs.deviceID &&
            lhs.deviceToken == rhs.deviceToken &&
            lhs.allowSelfSignedLanTLS == rhs.allowSelfSignedLanTLS &&
            lhs.appVersion == rhs.appVersion &&
            lhs.osVersion == rhs.osVersion &&
            lhs.profileScope == rhs.profileScope &&
            lhs.hasInjectedSession == rhs.hasInjectedSession &&
            lhs.session === rhs.session
    }

    private static let sharedEncoder = Mutex(JSONEncoder())

    public init(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String = SideloadSafeStorage.currentAppVersionString(),
        osVersion: String = "",
        profileScope: String = ""
    ) {
        self.baseURL = baseURL
        self.deviceID = deviceID
        self.deviceToken = deviceToken
        self.allowSelfSignedLanTLS = allowSelfSignedLanTLS
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.profileScope = profileScope
        self.hasInjectedSession = false
        self.injectedMutationEpoch = nil
        self.inflightGETRequests = LunaCoreSessionPool.shared.inflightGETRequests
        self.session = LunaCoreSessionPool.shared.session(
            for: baseURL,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS
        )
        self.imageSession = LunaCoreSessionPool.shared.artworkSession(
            for: baseURL,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS
        )
        self.externalImageSession = LunaCoreSessionPool.shared.externalArtworkSession()
    }

    public init(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String = SideloadSafeStorage.currentAppVersionString(),
        osVersion: String = "",
        profileScope: String = "",
        session: URLSession,
        imageSession: URLSession? = nil,
        externalImageSession: URLSession? = nil
    ) {
        self.baseURL = baseURL
        self.deviceID = deviceID
        self.deviceToken = deviceToken
        self.allowSelfSignedLanTLS = allowSelfSignedLanTLS
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.profileScope = profileScope
        self.hasInjectedSession = true
        self.injectedMutationEpoch = ClientMutationEpochBox()
        self.inflightGETRequests = InflightTaskCoalescer<String, any Sendable>()
        self.session = session
        self.imageSession = imageSession ?? session
        self.externalImageSession = externalImageSession ?? session
    }

    private var currentMutationEpoch: UInt64 {
        injectedMutationEpoch?.value ?? LunaCoreSessionPool.shared.currentMutationEpoch
    }

    private func bumpMutationEpoch() {
        if let injectedMutationEpoch {
            injectedMutationEpoch.bump()
        } else {
            LunaCoreSessionPool.shared.bumpMutationEpoch()
        }
    }

    // MARK: - Lock-Free JSON Coding

    internal static func decodeJSON<T: Decodable & Sendable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }

    private static func decodeJSONAsync<T: Decodable & Sendable>(_ type: T.Type, from data: Data) async throws -> T {
        if data.count < 4096 {
            return try JSONDecoder().decode(type, from: data)
        }
        return try await Task.detached(priority: .userInitiated) {
            try JSONDecoder().decode(type, from: data)
        }.value
    }

    internal static func encodeJSON<T: Encodable & Sendable>(_ value: T) throws -> Data {
        try sharedEncoder.withLock { try $0.encode(value) }
    }

    // MARK: - URL, Header & Same-Origin Helpers

    public enum ArtworkTargetWidth: Sendable {
        case preserve
        case poster2x
        case landscape2x
        case backdrop
        case hero4K

        public var targetPixels: Int {
            switch self {
            case .preserve: return 0
            case .poster2x: return 780
            case .landscape2x: return 1280
            case .backdrop: return 2560
            case .hero4K: return 3840
            }
        }

        public var tmdbSizeSegment: String {
            switch self {
            case .preserve: return ""
            case .poster2x: return "w780"
            case .landscape2x: return "w1280"
            case .backdrop: return "w1280"
            case .hero4K: return "original"
            }
        }
    }

    private static func hasHTTPOrHTTPSScheme(_ value: String) -> Bool {
        value.range(of: "http://", options: [.anchored, .caseInsensitive]) != nil
            || value.range(of: "https://", options: [.anchored, .caseInsensitive]) != nil
    }

    public func resolveArtworkURL(
        _ rawPathOrURL: String?,
        target: ArtworkTargetWidth = .preserve
    ) -> URL? {
        guard let raw = rawPathOrURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let baseResolved = Self.hasHTTPOrHTTPSScheme(raw)
            ? URL(string: raw)
            : buildAbsoluteURL(raw)
        guard let url = baseResolved, target != .preserve else {
            return baseResolved
        }
        return Self.upgradeArtworkURL(url, target: target)
    }

    public static func upgradeArtworkURL(_ url: URL, target: ArtworkTargetWidth) -> URL {
        guard target != .preserve else {
            return url
        }

        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }

        let imgPrefix = "/api/tv/v2/img/"
        if comps.path.hasPrefix(imgPrefix) {
            let suffix = comps.path.dropFirst(imgPrefix.count)
            if target == .hero4K {
                for variant in ["card/", "still/", "backdrop/"] where suffix.hasPrefix(variant) {
                    comps.path = imgPrefix + "backdrop4k/" + suffix.dropFirst(variant.count)
                    return comps.url ?? url
                }
            } else if target == .backdrop {
                for variant in ["card/", "still/", "backdrop4k/"] where suffix.hasPrefix(variant) {
                    comps.path = imgPrefix + "backdrop/" + suffix.dropFirst(variant.count)
                    return comps.url ?? url
                }
            }
            return url
        }
        var changed = false

        var segments = comps.path.components(separatedBy: "/")
        if let pIdx = segments.firstIndex(of: "p"),
           pIdx >= 1,
           segments[pIdx - 1] == "t",
           pIdx + 1 < segments.count {
            let sizeSegment = segments[pIdx + 1]
            if sizeSegment.hasPrefix("w"),
               let existingW = Int(sizeSegment.dropFirst()),
               existingW > 0,
               existingW < target.targetPixels {
                segments[pIdx + 1] = target.tmdbSizeSegment
                comps.path = segments.joined(separator: "/")
                changed = true
            }
        }

        if let queryItems = comps.queryItems, !queryItems.isEmpty {
            var updatedItems = queryItems
            var queryChanged = false
            for idx in updatedItems.indices {
                let lowerName = updatedItems[idx].name.lowercased()
                if (lowerName == "w" || lowerName == "width"),
                   let rawVal = updatedItems[idx].value,
                   let existingW = Int(rawVal),
                   existingW > 0,
                   existingW < target.targetPixels {
                    updatedItems[idx].value = String(target.targetPixels)
                    queryChanged = true
                }
            }
            if queryChanged {
                comps.queryItems = updatedItems
                changed = true
            }
        }

        return changed ? (comps.url ?? url) : url
    }

    public func buildAbsoluteURL(_ pathOrURL: String) -> URL? {
        if Self.hasHTTPOrHTTPSScheme(pathOrURL) {
            return URL(string: pathOrURL)
        }
        let cleanBase = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanRel = pathOrURL.hasPrefix("/") ? pathOrURL : "/\(pathOrURL)"
        return URL(string: "\(cleanBase)\(cleanRel)")
    }

    private func commonClientHeaders(includeAuth: Bool = true) -> [String: String] {
        var headers: [String: String] = [
            "X-Device-Id": deviceID,
            "X-Luna-Version": appVersion,
            "X-Supports-HW-AV1": DeviceHardwareCapabilities.supportsHardwareAV1 ? "1" : "0",
            "X-Physical-Memory-GB": String(DeviceHardwareCapabilities.physicalMemoryGB),
        ]
        if !osVersion.isEmpty {
            headers["X-tvOS-Version"] = osVersion
        }
        if includeAuth, let deviceToken, !deviceToken.isEmpty {
            headers["Authorization"] = "Bearer \(deviceToken)"
        }
        return headers
    }

    public func streamHTTPHeaders() -> [String: String] {
        commonClientHeaders(includeAuth: true)
    }

    public func streamHTTPHeaders(for url: URL) -> [String: String] {
        isSameOrigin(url) ? commonClientHeaders(includeAuth: true) : [:]
    }

    public func isSameOrigin(_ url: URL) -> Bool {
        guard let targetScheme = url.scheme?.lowercased(),
              (targetScheme == "http" || targetScheme == "https"),
              let targetHost = url.host?.lowercased(),
              let baseHost = baseURL.host?.lowercased(),
              targetHost == baseHost else {
            return false
        }
        let baseScheme = baseURL.scheme?.lowercased() ?? "http"
        let targetPort = url.port ?? (targetScheme == "https" ? 443 : 80)
        let basePort = baseURL.port ?? (baseScheme == "https" ? 443 : 80)
        if targetScheme == baseScheme && targetPort == basePort {
            return true
        }
        let isBaseCaddyOrigin = (baseScheme == "https" && basePort == 8920) || (baseScheme == "http" && basePort == 8090)
        let isTargetCaddyOrigin = (targetScheme == "https" && targetPort == 8920) || (targetScheme == "http" && targetPort == 8090)
        return isBaseCaddyOrigin && isTargetCaddyOrigin
    }

    public func probeReachability(timeoutSeconds: TimeInterval = 3.0) async throws -> TvBootstrapResponse {
        guard let url = buildAbsoluteURL("/api/tv/v2/bootstrap") else {
            throw LunaCoreError.invalidURL("/api/tv/v2/bootstrap")
        }
        var req = authorizedRequest(url: url, method: "GET", includeAuth: true)
        req.timeoutInterval = timeoutSeconds
        let targetSession = hasInjectedSession
            ? session
            : LunaCoreSessionPool.shared.probeSession(
                for: baseURL,
                allowSelfSignedLanTLS: allowSelfSignedLanTLS,
                timeoutSeconds: timeoutSeconds
            )
        let (data, rawResp) = try await targetSession.data(for: req)
        let status = (rawResp as? HTTPURLResponse)?.statusCode ?? 500
        try validateHTTPStatus(status, data: data)
        return try await Self.decodeJSONAsync(TvBootstrapResponse.self, from: data)
    }

    public func fetchRawImageData(from url: URL) async throws -> (Data, HTTPURLResponse?) {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("image/webp,image/*;q=0.9", forHTTPHeaderField: "Accept")
        let sameOrigin = isSameOrigin(url)
        if sameOrigin {
            req.setValue(deviceID, forHTTPHeaderField: "X-Device-Id")
            if let deviceToken, !deviceToken.isEmpty {
                req.setValue("Bearer \(deviceToken)", forHTTPHeaderField: "Authorization")
            }
        }
        let targetSession: URLSession
        if sameOrigin {
            targetSession = hasInjectedSession
                ? imageSession
                : LunaCoreSessionPool.shared.artworkSession(for: url, allowSelfSignedLanTLS: allowSelfSignedLanTLS)
        } else {
            targetSession = externalImageSession
        }
        let (data, resp) = try await targetSession.data(for: req)
        let http = resp as? HTTPURLResponse
        if let status = http?.statusCode, status >= 400 {
            throw LunaCoreError.serverMessage(status, "Bildehenting feilet (HTTP \(status))")
        }
        return (data, http)
    }

    // MARK: - Transport Primitives, GET Coalescing & Unified Error / ETag Handling

    internal func buildQueryPath(_ basePath: String, queryItems: [URLQueryItem]) -> String {
        var components = URLComponents()
        components.path = basePath
        components.queryItems = queryItems
        return components.string ?? basePath
    }

    private func authorizedRequest(url: URL, method: String, includeAuth: Bool = true) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in commonClientHeaders(includeAuth: includeAuth) {
            req.setValue(value, forHTTPHeaderField: key)
        }
        return req
    }

    internal func extractServerError(from data: Data) -> (message: String?, code: String?) {
        let env = try? Self.decodeJSON(ServerErrorEnvelope.self, from: data)
        return (env?.error, env?.code)
    }

    internal func extractServerErrorMessage(from data: Data) -> String? {
        extractServerError(from: data).message
    }

    private func validateHTTPStatus(_ status: Int, data: Data) throws {
        if status == 401 {
            throw LunaCoreError.unauthorized
        }
        if status >= 400 {
            let msg = extractServerErrorMessage(from: data) ?? "HTTP \(status)"
            throw LunaCoreError.serverMessage(status, msg)
        }
    }

    internal func executeRawGET(path: String, includeAuth: Bool = false) async throws -> (status: Int, data: Data) {
        guard let url = buildAbsoluteURL(path) else {
            throw LunaCoreError.invalidURL(path)
        }
        let req = authorizedRequest(url: url, method: "GET", includeAuth: includeAuth)
        let (data, rawResp) = try await session.data(for: req)
        let status = (rawResp as? HTTPURLResponse)?.statusCode ?? 500
        return (status, data)
    }

    internal func executeRawAuthorizedGET(
        path: String,
        accept: String,
        timeoutSeconds: TimeInterval,
        useImageSession: Bool = true
    ) async throws -> (status: Int, data: Data, http: HTTPURLResponse?) {
        guard let url = buildAbsoluteURL(path) else {
            throw LunaCoreError.invalidURL(path)
        }
        var req = authorizedRequest(url: url, method: "GET", includeAuth: true)
        req.setValue(accept, forHTTPHeaderField: "Accept")
        req.timeoutInterval = timeoutSeconds
        let targetSession: URLSession
        if useImageSession {
            targetSession = hasInjectedSession
                ? imageSession
                : LunaCoreSessionPool.shared.artworkSession(for: url, allowSelfSignedLanTLS: allowSelfSignedLanTLS)
        } else {
            targetSession = session
        }
        let (data, rawResp) = try await targetSession.data(for: req)
        let http = rawResp as? HTTPURLResponse
        let status = http?.statusCode ?? 500
        return (status, data, http)
    }

    internal func sendConditionalGET<Payload: Decodable & Sendable>(
        path: String,
        ifNoneMatch: String?
    ) async throws -> ConditionalHTTPResult<Payload> {
        guard let url = buildAbsoluteURL(path) else {
            throw LunaCoreError.invalidURL(path)
        }
        let trimmedEtag = ifNoneMatch?.trimmingCharacters(in: .whitespacesAndNewlines)
        let etagHeader = (trimmedEtag?.isEmpty == false) ? trimmedEtag : nil
        var req = authorizedRequest(url: url, method: "GET")
        if let etagHeader {
            req.setValue(etagHeader, forHTTPHeaderField: "If-None-Match")
        }

        let immutableReq = req
        let originKey = "\(baseURL.scheme?.lowercased() ?? "http")://\(baseURL.host?.lowercased() ?? ""):\(baseURL.port ?? -1)"
        let coalesceKey = "CONDGET|\(originKey)|ep:\(currentMutationEpoch)|prof:\(profileScope)|\(String(describing: Payload.self))|\(etagHeader ?? "")|\(path)"
        let outcome = try await inflightGETRequests.coalesce(key: coalesceKey) { [self] () -> any Sendable in
            let (data, rawResp) = try await self.session.data(for: immutableReq)
            let http = rawResp as? HTTPURLResponse
            let status = http?.statusCode ?? 500
            if status == 304 {
                return ConditionalHTTPResult<Payload>.notModified
            }
            try self.validateHTTPStatus(status, data: data)
            do {
                let decoded = try await Self.decodeJSONAsync(Payload.self, from: data)
                let responseEtag = http?.value(forHTTPHeaderField: "ETag")
                return ConditionalHTTPResult<Payload>.updated(
                    payload: decoded,
                    etag: responseEtag,
                    rawPayloadData: data
                )
            } catch {
                throw LunaCoreError.decodingFailed(error.localizedDescription)
            }
        }
        guard let typed = outcome.value as? ConditionalHTTPResult<Payload> else {
            throw LunaCoreError.decodingFailed("Ugyldig sammenslått svarstype")
        }
        return typed
    }

    internal func sendJSON<Response: Decodable & Sendable>(
        method: String,
        path: String,
        includeAuth: Bool = true
    ) async throws -> Response {
        guard let url = buildAbsoluteURL(path) else {
            throw LunaCoreError.invalidURL(path)
        }
        let req = authorizedRequest(url: url, method: method, includeAuth: includeAuth)
        // Strictly coalesce idempotent GET requests only; mutating verbs execute independently.
        guard method == "GET" else {
            bumpMutationEpoch()
            defer { bumpMutationEpoch() }
            return try await executeAndDecode(req).response
        }
        let originKey = "\(baseURL.scheme?.lowercased() ?? "http")://\(baseURL.host?.lowercased() ?? ""):\(baseURL.port ?? -1)"
        let coalesceKey = "GET|\(originKey)|ep:\(currentMutationEpoch)|prof:\(profileScope)|\(String(describing: Response.self))|auth:\(includeAuth)|\(path)"
        let outcome = try await inflightGETRequests.coalesce(key: coalesceKey) { [self] () -> any Sendable in
            let (_, decoded): (Int, Response) = try await self.executeAndDecode(req)
            return decoded
        }
        guard let typed = outcome.value as? Response else {
            throw LunaCoreError.decodingFailed("Ugyldig sammenslått svarstype")
        }
        return typed
    }

    internal func sendJSON<Body: Encodable & Sendable, Response: Decodable & Sendable>(
        method: String,
        path: String,
        body: Body,
        includeAuth: Bool = true
    ) async throws -> Response {
        try await sendJSONWithStatus(method: method, path: path, body: body, includeAuth: includeAuth).response
    }

    internal func sendJSONWithStatus<Body: Encodable & Sendable, Response: Decodable & Sendable>(
        method: String,
        path: String,
        body: Body,
        includeAuth: Bool = true
    ) async throws -> (httpStatus: Int, response: Response) {
        guard let url = buildAbsoluteURL(path) else {
            throw LunaCoreError.invalidURL(path)
        }
        var req = authorizedRequest(url: url, method: method, includeAuth: includeAuth)
        req.httpBody = try Self.encodeJSON(body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if method != "GET" {
            bumpMutationEpoch()
        }
        defer {
            if method != "GET" {
                bumpMutationEpoch()
            }
        }
        return try await executeAndDecode(req)
    }

    internal func sendJSONWithMappedError<Body: Encodable & Sendable, Response: Decodable & Sendable>(
        method: String,
        path: String,
        body: Body,
        includeAuth: Bool = true,
        mapError: (_ status: Int, _ code: String?, _ message: String?) -> String
    ) async throws -> Response {
        guard let url = buildAbsoluteURL(path) else {
            throw LunaCoreError.invalidURL(path)
        }
        var req = authorizedRequest(url: url, method: method, includeAuth: includeAuth)
        req.httpBody = try Self.encodeJSON(body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if method != "GET" {
            bumpMutationEpoch()
        }
        defer {
            if method != "GET" {
                bumpMutationEpoch()
            }
        }
        let (data, rawResp) = try await session.data(for: req)
        let status = (rawResp as? HTTPURLResponse)?.statusCode ?? 500
        if status == 401 {
            throw LunaCoreError.unauthorized
        }
        if status >= 400 {
            let parsed = extractServerError(from: data)
            throw LunaCoreError.serverMessage(status, mapError(status, parsed.code, parsed.message))
        }
        do {
            return try await Self.decodeJSONAsync(Response.self, from: data)
        } catch {
            throw LunaCoreError.decodingFailed(error.localizedDescription)
        }
    }

    private func executeAndDecode<Response: Decodable & Sendable>(
        _ req: URLRequest
    ) async throws -> (httpStatus: Int, response: Response) {
        let (data, rawResp) = try await session.data(for: req)
        let status = (rawResp as? HTTPURLResponse)?.statusCode ?? 500
        try validateHTTPStatus(status, data: data)
        do {
            let decoded = try await Self.decodeJSONAsync(Response.self, from: data)
            return (status, decoded)
        } catch {
            throw LunaCoreError.decodingFailed(error.localizedDescription)
        }
    }
}
