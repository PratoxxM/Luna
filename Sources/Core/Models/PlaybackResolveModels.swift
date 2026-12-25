import Foundation

public struct TvPrepareResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let prepareToken: String?
    public let playbackSession: TvPlaybackSession?

    public init(ok: Bool, prepareToken: String? = nil, playbackSession: TvPlaybackSession? = nil) {
        self.ok = ok; self.prepareToken = prepareToken; self.playbackSession = playbackSession
    }
}

public struct TvResolveStartResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let resolveId: String
    public let wsPath: String?
    public let playbackSession: TvPlaybackSession?
    public let error: String?

    public init(ok: Bool, resolveId: String, wsPath: String? = nil, playbackSession: TvPlaybackSession? = nil, error: String? = nil) {
        self.ok = ok; self.resolveId = resolveId; self.wsPath = wsPath; self.playbackSession = playbackSession; self.error = error
    }
}

public struct TvResolveSocketEvent: Codable, Equatable, Sendable {
    public let type: String
    public let resolveId: String?
    public let stage: String?
    public let percent: Int?
    public let candidateCount: Int?
    public let winnerHeadline: String?
    public let message: String?
    public let error: String?
    public let code: String?
    public let retryable: Bool?
    /// `cancelled` on `resolve.failed`: a newer request, or the viewer, replaced this one.
    public let status: String?
    public let playbackSession: TvPlaybackSession?

    public init(type: String, resolveId: String? = nil, stage: String? = nil, percent: Int? = nil, candidateCount: Int? = nil, winnerHeadline: String? = nil, message: String? = nil, error: String? = nil, code: String? = nil, retryable: Bool? = nil, status: String? = nil, playbackSession: TvPlaybackSession? = nil) {
        self.type = type; self.resolveId = resolveId; self.stage = stage; self.percent = percent
        self.candidateCount = candidateCount; self.winnerHeadline = winnerHeadline
        self.message = message; self.error = error; self.code = code; self.retryable = retryable; self.status = status
        self.playbackSession = playbackSession
    }
}
