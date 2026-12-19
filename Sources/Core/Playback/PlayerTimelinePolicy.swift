import Foundation

/// Deterministic Siri Remote `Menu` (`onExitCommand`) step ladder for the tvOS player shell.
public enum PlayerExitAction: Equatable, Sendable {
    case closeQuickPanel
    case cancelScrubbing
    case dismissSeriesPrompt
    case releaseQuickActionsFocus(hideBottomBar: Bool)
    case hideBottomBar
    case closePlayer
}

/// Pure, Linux-testable clock bucketing, Norwegian 24-hour finish-time formatting,
/// and `Menu` / `onExitCommand` resolution shared between `LunaCore` and `Luna`.
public enum PlayerTimelinePolicy: Sendable {
    private static let gregorianCalendar = Calendar(identifier: .gregorian)
    private static let utcGregorianCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    private static func clampedBucket(_ scaled: Double) -> Int {
        guard scaled.isFinite else { return Int.max }
        let floored = scaled.rounded(.down)
        guard floored >= 0 else { return -1 }
        return Int(exactly: floored) ?? Int.max
    }

    private static func twoDigit(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    /// `0.5 s` buckets (`2 Hz` max while playing, `0 Hz` when paused) so `10 Hz` engine clock
    /// ticks never trigger unnecessary SwiftUI layout passes on the timeline or chapter label.
    public static func timeBucket(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds >= 0 else { return -1 }
        return clampedBucket(seconds * 2.0)
    }

    /// `2.0 s` buckets (`0.5 Hz` max) for the subtle background forward-buffer bar.
    public static func bufferBucket(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds >= 0 else { return -1 }
        return clampedBucket(seconds / 2.0)
    }

    /// `10.0 s` buckets (`0.1 Hz` max) for the wall-clock finish-time label (`Slutter HH:mm`).
    public static func finishTimeBucket(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds >= 0 else { return -1 }
        return clampedBucket(seconds / 10.0)
    }

    /// Clamps seek targets safely to `[0, max(0, durationSeconds - 0.5)]` when duration is known.
    public static func clampedSeekTarget(_ rawSeconds: Double, durationSeconds: Double) -> Double {
        let nonNegative = rawSeconds.isFinite ? max(0, rawSeconds) : 0
        guard durationSeconds.isFinite, durationSeconds > 0 else { return nonNegative }
        return min(nonNegative, max(0, durationSeconds - 0.5))
    }

    /// Formats playback timestamps as `MM:SS` or `H:MM:SS` (`--:--` for invalid/negative values).
    public static func formatSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0,
              let total = Int(exactly: seconds.rounded(.down)) else { return "--:--" }
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return "\(h):\(twoDigit(m)):\(twoDigit(s))"
        }
        return "\(twoDigit(m)):\(twoDigit(s))"
    }

    /// Formats a signed scrub offset using Unicode minus (`+1:05`, `−0:30`, `+1:02:03`).
    public static func formatSignedDelta(_ delta: Double) -> String {
        let sign = delta >= 0 ? "+" : "\u{2212}"
        guard delta.isFinite,
              let absTotal = Int(exactly: abs(delta).rounded()) else {
            return "\(sign)--:--"
        }
        let h = absTotal / 3600
        let m = (absTotal % 3600) / 60
        let s = absTotal % 60
        if h > 0 {
            return "\(sign)\(h):\(twoDigit(m)):\(twoDigit(s))"
        }
        return "\(sign)\(m):\(twoDigit(s))"
    }

    /// Formats a wall-clock completion label (`Slutter HH:mm`) from a remaining duration without
    /// allocating a fresh Gregorian calendar for common UTC/autoupdating lookups.
    public static func formatFinishTimeText(
        remainingSeconds: Double,
        now: Date = Date(),
        timeZone: TimeZone? = nil,
        calendar: Calendar? = nil
    ) -> String? {
        guard remainingSeconds.isFinite else { return nil }
        let finishDate = now.addingTimeInterval(max(0, remainingSeconds))
        let resolvedCalendar: Calendar
        if let calendar {
            resolvedCalendar = calendar
        } else if let timeZone {
            if timeZone.secondsFromGMT(for: finishDate) == 0 && timeZone.identifier == utcGregorianCalendar.timeZone.identifier {
                resolvedCalendar = utcGregorianCalendar
            } else {
                var cal = gregorianCalendar
                cal.timeZone = timeZone
                resolvedCalendar = cal
            }
        } else {
            resolvedCalendar = .autoupdatingCurrent
        }
        let components = resolvedCalendar.dateComponents([.hour, .minute], from: finishDate)
        guard let hour = components.hour, let minute = components.minute,
              (0...23).contains(hour), (0...59).contains(minute) else {
            return nil
        }
        return "Slutter \(twoDigit(hour)):\(twoDigit(minute))"
    }

    /// Formats the wall-clock completion label as `Slutter HH:mm` (explicit 24-hour colon
    /// format independent of host locale) whenever `durationSeconds > 30`.
    public static func formatFinishTimeText(
        currentSeconds: Double,
        durationSeconds: Double,
        now: Date = Date(),
        calendar: Calendar = .autoupdatingCurrent
    ) -> String? {
        guard durationSeconds.isFinite, durationSeconds > 30 else { return nil }
        let clampedCurrent = currentSeconds.isFinite ? max(0, currentSeconds) : 0
        return formatFinishTimeText(
            remainingSeconds: max(0, durationSeconds - clampedCurrent),
            now: now,
            calendar: calendar
        )
    }

    /// Evaluates the 6-step `Menu` / `onExitCommand` state machine in strict priority order:
    /// 1. Open quick-panel popover -> close popover and return focus to its bottom pill.
    /// 2. Active touch or ring-hold scrubbing -> cancel scrub back to `originSeconds`.
    /// 3. Visible series continuity prompt -> dismiss prompt and return focus to canvas.
    /// 4. Focused bottom quick-actions strip -> release focus to canvas (hiding bar if playing, keeping bar in pause).
    /// 5. Visible bottom OSD while playing -> hide bottom OSD without exiting playback.
    /// 6. Otherwise (hidden OSD in play, resting canvas focus in pause, curtain, or fatal error) -> close player.
    public static func resolveExitAction(
        hasActiveQuickPanel: Bool,
        isScrubbing: Bool,
        hasSeriesPrompt: Bool,
        isHUDResting: Bool,
        isQuickActionsModeActive: Bool,
        showBottomBar: Bool,
        isPlaying: Bool
    ) -> PlayerExitAction {
        if hasActiveQuickPanel {
            return .closeQuickPanel
        }
        if isScrubbing {
            return .cancelScrubbing
        }
        if hasSeriesPrompt && !isHUDResting {
            return .dismissSeriesPrompt
        }
        if isQuickActionsModeActive {
            return .releaseQuickActionsFocus(hideBottomBar: isPlaying)
        }
        if showBottomBar && isPlaying {
            return .hideBottomBar
        }
        return .closePlayer
    }
}
