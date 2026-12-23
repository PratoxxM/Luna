import Foundation

/// Guards automatic episode changes. The next-episode card may appear early, but playback only
/// moves on by itself close to the real end of the file, as measured by the engine.
public enum NextEpisodeAutoAdvancePolicy: Sendable {
    /// Countdown lead while inside a credits chapter that nothing but credits follows.
    public static let creditsCountdownLeadSeconds: Double = 45
    /// Countdown lead without such a chapter: the 10 s countdown ends just before the file does.
    public static let unmarkedCountdownLeadSeconds: Double = 12
    /// An end of stream with more than this left is an interrupted stream, not a finished episode.
    public static let prematureEndToleranceSeconds: Double = 30
    private static let minFollowingChapterSeconds: Double = 3

    public static func isCountdownAllowed(
        currentTime: Double,
        engineDurationSeconds: Double,
        chapters: [PlaybackChapter]
    ) -> Bool {
        guard engineDurationSeconds.isFinite, engineDurationSeconds > 0,
              currentTime.isFinite, currentTime >= 0 else {
            return false
        }
        let remaining = engineDurationSeconds - currentTime
        guard remaining >= -5 else { return false }
        if remaining <= unmarkedCountdownLeadSeconds {
            return true
        }
        guard remaining <= creditsCountdownLeadSeconds,
              chapters.contains(where: {
                  $0.kind == .credits && currentTime >= $0.startSeconds && currentTime < $0.endSeconds
              }) else {
            return false
        }
        return !chapters.contains {
            $0.kind != .credits
                && $0.startSeconds > currentTime
                && min($0.endSeconds, engineDurationSeconds) - $0.startSeconds >= minFollowingChapterSeconds
        }
    }

    /// `engineDurationSeconds` is the decoded file duration; `declaredDurationSeconds` only fills in
    /// when the engine never published one.
    public static func isPrematureEnd(
        lastPositionSeconds: Double,
        engineDurationSeconds: Double,
        declaredDurationSeconds: Double? = nil
    ) -> Bool {
        let duration = SeriesFlowEligibility.authoritativeStreamDurationSeconds(
            engineDurationSeconds: engineDurationSeconds,
            declaredStreamDurationSeconds: declaredDurationSeconds
        )
        guard duration > 0, lastPositionSeconds.isFinite else { return false }
        return duration - max(0, lastPositionSeconds) > prematureEndToleranceSeconds
    }
}
