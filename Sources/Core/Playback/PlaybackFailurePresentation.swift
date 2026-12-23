import Foundation

/// How a failed playback start is presented. A temporary failure gets a calm view with a manual
/// retry; nothing here retries on its own.
public enum PlaybackFailureKind: Equatable, Sendable {
    case generic
    case temporarilyUnavailable

    public init(error: any Error) {
        if case LunaCoreError.serverMessage(503, _) = error {
            self = .temporarilyUnavailable
        } else {
            self = .generic
        }
    }

    /// `nil` keeps the player's own title.
    public var title: String? {
        self == .temporarilyUnavailable ? "Midlertidig utilgjengelig" : nil
    }

    /// HTTP status that a `resolve.failed` event stands for.
    public static func status(forResolveFailure event: TvResolveSocketEvent) -> Int {
        event.retryable == true || event.code == "source_unavailable" ? 503 : 502
    }
}
