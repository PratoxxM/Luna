import Foundation

/// How a failed playback start is presented. A temporary failure gets a calm view with a manual
/// retry; nothing here retries on its own.
public enum PlaybackFailureKind: Equatable, Sendable {
    case generic
    case temporarilyUnavailable
    /// The server dropped the request because another one replaced it.
    case cancelled

    /// `499 Client Closed Request`, used for a resolve that was cancelled rather than failed.
    public static let cancelledStatus = 499

    public init(error: any Error) {
        switch error {
        case LunaCoreError.serverMessage(503, _): self = .temporarilyUnavailable
        case LunaCoreError.serverMessage(Self.cancelledStatus, _): self = .cancelled
        default: self = .generic
        }
    }

    /// `nil` keeps the player's own title.
    public var title: String? {
        switch self {
        case .generic: return nil
        case .temporarilyUnavailable: return "Midlertidig utilgjengelig"
        case .cancelled: return "Avspillingen ble avbrutt"
        }
    }

    /// HTTP status that a `resolve.failed` event stands for.
    public static func status(forResolveFailure event: TvResolveSocketEvent) -> Int {
        if event.status == "cancelled" { return cancelledStatus }
        return event.retryable == true || event.code == "source_unavailable" ? 503 : 502
    }

    public static func error(forResolveFailure event: TvResolveSocketEvent) -> LunaCoreError {
        let status = status(forResolveFailure: event)
        let message = status == cancelledStatus
            ? "Klargjøringen ble avbrutt eller erstattet av en ny. Prøv igjen for å starte på nytt."
            : event.error ?? "Kunne ikke klargjøre strøm."
        return .serverMessage(status, message)
    }

    /// A definite answer about the resolve itself, so polling for another one is pointless.
    public static func isFinalResolveStatus(_ status: Int) -> Bool {
        [cancelledStatus, 502, 503].contains(status)
    }
}

extension PlaybackLaunchRequest {
    /// The same title and edition again, from where the viewer actually was. Prepared sessions and
    /// tokens belong to the failed attempt and are left behind.
    public func retrying(fromObservedPosition observedSeconds: Double?) -> PlaybackLaunchRequest {
        let observed = observedSeconds.flatMap { $0.isFinite && $0 > 0.5 ? $0 : nil }
        return PlaybackLaunchRequest(
            itemId: itemId,
            title: title,
            seriesTitle: seriesTitle,
            season: season,
            episode: episode,
            startPositionSeconds: observed ?? startPositionSeconds,
            candidateId: candidateId,
            backdropUrl: backdropUrl,
            logoUrl: logoUrl
        )
    }
}
