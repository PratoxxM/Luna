import Foundation

public enum SleepTimerOption: String, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case off
    case minutes15
    case minutes30
    case minutes45
    case minutes60
    case afterEpisode

    public var id: String { rawValue }

    public var durationSeconds: TimeInterval? {
        switch self {
        case .off, .afterEpisode:
            return nil
        case .minutes15:
            return 15 * 60
        case .minutes30:
            return 30 * 60
        case .minutes45:
            return 45 * 60
        case .minutes60:
            return 60 * 60
        }
    }

    public var isActive: Bool {
        self != .off
    }

    public var displayTitle: String {
        switch self {
        case .off:
            return "Av"
        case .minutes15:
            return "15 min"
        case .minutes30:
            return "30 min"
        case .minutes45:
            return "45 min"
        case .minutes60:
            return "60 min"
        case .afterEpisode:
            return "Etter episoden"
        }
    }

    public var shortLabel: String {
        switch self {
        case .off:
            return "Av"
        case .minutes15:
            return "15 m"
        case .minutes30:
            return "30 m"
        case .minutes45:
            return "45 m"
        case .minutes60:
            return "60 m"
        case .afterEpisode:
            return "Etter ep."
        }
    }
}

public enum SleepTimerExpirationAction: Equatable, Sendable {
    case none
    case pauseAndFlushProgress
    case completeEpisodeAndDismiss
}

public struct SleepTimerStateMachine: Equatable, Sendable {
    public private(set) var selection: SleepTimerOption = .off
    public private(set) var deadline: Date? = nil
    public private(set) var hasExpired: Bool = false

    public init() {}

    public var isActive: Bool {
        selection != .off && !hasExpired
    }

    public var suppressesAutoPlayNextEpisode: Bool {
        selection == .afterEpisode && !hasExpired
    }

    public mutating func select(_ option: SleepTimerOption, now: Date = Date()) {
        selection = option
        hasExpired = false
        if let duration = option.durationSeconds {
            deadline = now.addingTimeInterval(duration)
        } else {
            deadline = nil
        }
    }

    public mutating func cancel() {
        selection = .off
        deadline = nil
        hasExpired = false
    }

    public func remainingSeconds(at now: Date) -> TimeInterval? {
        guard isActive, let deadline else { return nil }
        return max(0, deadline.timeIntervalSince(now))
    }

    public func formattedRemainingBadge(at now: Date) -> String? {
        guard isActive else { return nil }
        if selection == .afterEpisode {
            return "Etter episoden"
        }
        guard let remaining = remainingSeconds(at: now) else { return nil }
        let total = max(0, Int(remaining.rounded(.up)))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    public mutating func evaluateTick(now: Date) -> SleepTimerExpirationAction {
        guard isActive, let deadline else { return .none }
        guard now >= deadline else { return .none }
        hasExpired = true
        self.deadline = nil
        return .pauseAndFlushProgress
    }

    public mutating func evaluatePlaybackEnded() -> SleepTimerExpirationAction {
        guard isActive, selection == .afterEpisode else { return .none }
        hasExpired = true
        deadline = nil
        return .completeEpisodeAndDismiss
    }
}
