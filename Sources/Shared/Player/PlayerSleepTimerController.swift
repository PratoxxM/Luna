import Foundation
import Observation

/// Sleep timer for the player: ticks the pure `SleepTimerStateMachine`, pauses and saves progress
/// when a timed choice runs out, and holds back automatic episode changes for «Etter episoden».
@MainActor
@Observable
final class PlayerSleepTimerController {
    private(set) var stateMachine = SleepTimerStateMachine()
    private(set) var remainingBadgeText: String?

    @ObservationIgnored weak var host: PlayerViewModel?
    /// Lets a host save its own progress after a timed expiry has paused playback.
    @ObservationIgnored var onTimedExpiration: (@MainActor () -> Void)?
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    var selection: SleepTimerOption { stateMachine.selection }
    var isActive: Bool { stateMachine.isActive }
    var suppressesAutoPlayNextEpisode: Bool { stateMachine.suppressesAutoPlayNextEpisode }

    func select(_ option: SleepTimerOption, now: Date = Date()) {
        cancelTasks()
        stateMachine.select(option, now: now)
        remainingBadgeText = stateMachine.formattedRemainingBadge(at: now)
        guard option.durationSeconds != nil else { return }
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.evaluateTick()
            }
        }
    }

    func evaluateTick(now: Date = Date()) {
        // A load in progress would start playing again, so expiry waits until it has mounted.
        guard let host, !host.isItemTransitionInFlight else { return }
        guard stateMachine.evaluateTick(now: now) == .pauseAndFlushProgress else {
            remainingBadgeText = stateMachine.formattedRemainingBadge(at: now)
            return
        }
        reset()
        host.restoreController.lastForegroundPlaybackWasPlaying = false
        host.transport.pause()
        host.qosReporter.showTransientBanner("Sovetimer · satt på pause")
        onTimedExpiration?()
        Task { @MainActor [weak host] in
            await host?.qosReporter.sendHeartbeatOnce(overrideState: "paused")
        }
    }

    /// `true` when «Etter episoden» was chosen: the player should close instead of continuing.
    func consumeEpisodeEnd() -> Bool {
        guard stateMachine.evaluatePlaybackEnded() == .completeEpisodeAndDismiss else { return false }
        reset()
        return true
    }

    func cancelTasks() {
        tickTask?.cancel()
        tickTask = nil
    }

    private func reset() {
        cancelTasks()
        stateMachine.cancel()
        remainingBadgeText = nil
    }
}
