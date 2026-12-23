import Foundation
import LunaEngineCore

/// What a player should do when the engine reports end of stream.
public enum PlaybackEndAction: Equatable, Sendable {
    /// Not a real end (a load, switch, restore or recovery is in charge), so leave playback alone.
    case stay
    /// «Etter episoden»: save the episode as finished and close.
    case completeForSleepTimer
    case playNext
    case close
}

public enum PlaybackEndPolicy: Sendable {
    public static func resolve(
        isTransitionInFlight: Bool,
        isRestoringFromBackground: Bool,
        endedPrematurely: Bool,
        sleepsAfterEpisode: Bool,
        autoPlayEnabled: Bool,
        hasNextEpisode: Bool
    ) -> PlaybackEndAction {
        guard !isTransitionInFlight, !isRestoringFromBackground, !endedPrematurely else { return .stay }
        if sleepsAfterEpisode { return .completeForSleepTimer }
        return autoPlayEnabled && hasNextEpisode ? .playNext : .close
    }
}

/// When a touch device should keep its screen from locking during playback.
public enum ScreenAwakePolicy: Sendable {
    public static func shouldKeepAwake(
        phase: LunaPlaybackPhase,
        isForegroundActive: Bool,
        isResolving: Bool,
        isScrubbing: Bool,
        isPictureInPictureActive: Bool
    ) -> Bool {
        guard isForegroundActive, !isPictureInPictureActive else { return false }
        switch phase {
        case .playing, .loading, .seeking, .rebuffering, .stalled:
            return true
        case .paused, .idle, .ended, .error:
            return isResolving || isScrubbing
        }
    }
}

/// Whether playback still needs its server connection (heartbeats and remote commands) when the
/// app is not in front.
public enum BackgroundPlaybackPolicy: Sendable {
    public static func needsServerLink(phase: LunaPlaybackPhase, isPictureInPictureActive: Bool) -> Bool {
        if isPictureInPictureActive { return true }
        switch phase {
        case .playing, .loading, .seeking, .rebuffering, .stalled:
            return true
        case .paused, .idle, .ended, .error:
            return false
        }
    }
}
