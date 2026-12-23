import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A paired TV that playback can be sent to.
public struct TvHandoffTarget: Codable, Identifiable, Equatable, Sendable {
    public let deviceId: String
    public let roomName: String
    public let online: Bool
    public let playing: Bool

    public var id: String { deviceId }

    public init(deviceId: String, roomName: String, online: Bool, playing: Bool) {
        self.deviceId = deviceId
        self.roomName = roomName
        self.online = online
        self.playing = playing
    }

    public var displayName: String {
        roomName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Apple TV" : roomName
    }

    public var statusLabel: String {
        if playing { return "Spiller nå" }
        return online ? "Klar" : "Avslått · starter når TV-en våkner"
    }
}

/// `sessionId` is left out for downloaded files; the server then needs `itemId` and the position.
public struct TvPlaybackHandoffRequest: Encodable, Equatable, Sendable {
    public let targetDeviceId: String
    public let sessionId: String?
    public let itemId: String
    public let mediaType: String?
    public let tmdbId: Int?
    public let imdbId: String?
    public let tvdbId: Int?
    public let season: Int?
    public let episode: Int?
    public let title: String?
    public let seriesTitle: String?
    public let positionSeconds: Double
    public let durationSeconds: Double?
}

public struct TvPlaybackHandoffResponse: Decodable, Equatable, Sendable {
    public let ok: Bool
    public let handedOff: Bool?
    /// `started`, or `prepared` when the TV is off and starts once it wakes.
    public let mode: String?
    public let targetRoomName: String?
    public let message: String?
    public let reason: String?

    public init(
        ok: Bool,
        handedOff: Bool? = nil,
        mode: String? = nil,
        targetRoomName: String? = nil,
        message: String? = nil,
        reason: String? = nil
    ) {
        self.ok = ok
        self.handedOff = handedOff
        self.mode = mode
        self.targetRoomName = targetRoomName
        self.message = message
        self.reason = reason
    }
}

public protocol TVHandoffTransport: Sendable {
    func fetchHandoffTargets() async throws -> [TvHandoffTarget]
    func handoffPlayback(_ request: TvPlaybackHandoffRequest) async throws -> TvPlaybackHandoffResponse
}

extension LunaCoreClient: TVHandoffTransport {
    /// The server resolves a source for the TV before it answers.
    static let handoffTimeoutSeconds: TimeInterval = 60

    public func fetchHandoffTargets() async throws -> [TvHandoffTarget] {
        struct TargetsResponse: Decodable, Sendable {
            let targets: [TvHandoffTarget]
        }
        let response: TargetsResponse = try await sendJSON(method: "GET", path: "/api/tv/v2/playback/targets")
        return response.targets
    }

    public func handoffPlayback(_ request: TvPlaybackHandoffRequest) async throws -> TvPlaybackHandoffResponse {
        let result: (httpStatus: Int, response: TvPlaybackHandoffResponse) = try await sendJSONWithStatus(
            method: "POST",
            path: "/api/tv/v2/playback/handoff",
            body: request,
            timeoutSeconds: Self.handoffTimeoutSeconds
        )
        return result.response
    }
}
