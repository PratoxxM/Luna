import Foundation
import Observation

/// What is about to be sent to a TV, captured after local playback has paused.
public struct TVHandoffSubject: Equatable, Sendable {
    public let itemId: String
    public let sessionId: String?
    public let mediaType: String?
    public let tmdbId: Int?
    public let imdbId: String?
    public let tvdbId: Int?
    public let season: Int?
    public let episode: Int?
    public let title: String?
    public let seriesTitle: String?
    public let positionSeconds: Double
    public let durationSeconds: Double

    public init(
        itemId: String,
        sessionId: String? = nil,
        mediaType: String? = nil,
        tmdbId: Int? = nil,
        imdbId: String? = nil,
        tvdbId: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        title: String? = nil,
        seriesTitle: String? = nil,
        positionSeconds: Double,
        durationSeconds: Double = 0
    ) {
        self.itemId = itemId
        self.sessionId = sessionId
        self.mediaType = mediaType
        self.tmdbId = tmdbId
        self.imdbId = imdbId
        self.tvdbId = tvdbId
        self.season = season
        self.episode = episode
        self.title = title
        self.seriesTitle = seriesTitle
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
    }

    /// Sessions for local files only exist on this device and mean nothing to the server.
    public var serverSessionId: String? {
        guard let sessionId, !sessionId.isEmpty, !sessionId.hasPrefix("offline:") else { return nil }
        return sessionId
    }

    func request(targetDeviceId: String) -> TvPlaybackHandoffRequest {
        TvPlaybackHandoffRequest(
            targetDeviceId: targetDeviceId,
            sessionId: serverSessionId,
            itemId: itemId,
            mediaType: mediaType,
            tmdbId: tmdbId,
            imdbId: imdbId,
            tvdbId: tvdbId,
            season: season,
            episode: episode,
            title: title,
            seriesTitle: seriesTitle,
            positionSeconds: positionSeconds.isFinite ? max(0, positionSeconds) : 0,
            durationSeconds: durationSeconds.isFinite && durationSeconds > 0 ? durationSeconds : nil
        )
    }
}

public enum TVHandoffState: Equatable, Sendable {
    case choosing
    case sending(TvHandoffTarget)
    /// Local playback stays paused until the user retries or continues here.
    case failed(String)
    case finished(String)
}

/// State for «Fortsett på TV»: which TVs exist, the transfer itself and its outcome.
@MainActor
@Observable
public final class TVHandoffController {
    public private(set) var targets: [TvHandoffTarget] = []
    public private(set) var state: TVHandoffState = .choosing
    /// Set when the server gave no answer, as opposed to answering that no TV is paired.
    public private(set) var didFailToLoadTargets = false

    @ObservationIgnored private let transport: @MainActor () -> (any TVHandoffTransport)?
    @ObservationIgnored private let prepare: @MainActor () -> TVHandoffSubject?
    @ObservationIgnored private let onHandedOff: @MainActor (TVHandoffSubject, String) -> Void

    public var isAvailable: Bool { !targets.isEmpty }

    /// `prepare` pauses local playback and saves progress before anything is sent.
    public init(
        transport: @escaping @MainActor () -> (any TVHandoffTransport)?,
        prepare: @escaping @MainActor () -> TVHandoffSubject?,
        onHandedOff: @escaping @MainActor (TVHandoffSubject, String) -> Void = { _, _ in }
    ) {
        self.transport = transport
        self.prepare = prepare
        self.onHandedOff = onHandedOff
    }

    public func refreshTargets() async {
        guard let transport = transport() else {
            targets = []
            didFailToLoadTargets = true
            return
        }
        do {
            targets = try await transport.fetchHandoffTargets()
            didFailToLoadTargets = false
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch {
            // Known TVs stay in the list; without any, the button stays hidden.
            didFailToLoadTargets = true
        }
    }

    public func reset() {
        if case .sending = state { return }
        state = .choosing
    }

    public func send(to target: TvHandoffTarget) async {
        if case .sending = state { return }
        state = .sending(target)
        guard let transport = transport(), let subject = prepare() else {
            state = .failed("Får ikke kontakt med LunaCore.")
            return
        }
        do {
            let response = try await transport.handoffPlayback(subject.request(targetDeviceId: target.deviceId))
            guard response.ok, response.handedOff != false else {
                state = .failed(response.message ?? "Kunne ikke flytte avspillingen til \(target.displayName).")
                return
            }
            let room = response.targetRoomName ?? target.displayName
            let message = response.mode == "prepared"
                ? "Klart i \(room) når TV-en slås på"
                : "Fortsetter i \(room)"
            state = .finished(message)
            onHandedOff(subject, message)
        } catch {
            state = .failed(LunaCopy.friendlyErrorMessage(error))
        }
    }
}
