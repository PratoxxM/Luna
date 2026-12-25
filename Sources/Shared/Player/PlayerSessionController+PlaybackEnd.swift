import Foundation
import LunaEngine

extension PlayerSessionController {
    var didPlaybackEndNaturally: Bool {
        host?.qosReporter.playbackPhase == .ended && !didPlaybackEndPrematurely
    }

    func recordObservedPosition(_ seconds: Double) {
        guard seconds.isFinite, seconds > 0,
              host?.qosReporter.playbackPhase != .ended,
              !isReplacingSourceItem,
              let sessionId = activeSession?.sessionId else { return }
        lastObservedPosition = (sessionId, seconds)
    }

    /// For «Prøv igjen». The engine clock is back at zero once it has stopped, so use the last
    /// position seen in this launch.
    func retryRequest(fallback: PlaybackLaunchRequest?) -> PlaybackLaunchRequest? {
        (currentRequest ?? fallback)?.retrying(fromObservedPosition: lastObservedPosition?.seconds)
    }

    /// An end of stream well before the end of the file is a dropped stream: resume it (same source
    /// first, then failover) instead of marking the episode watched and moving on.
    func recoverFromPrematureEnd() -> Bool {
        guard let host, let session = activeSession, activeClient != nil,
              !host.restoreController.isRestoringFromBackground,
              !isResolving, !isSwitchingSource, !isReplacingSourceItem,
              !isDismissing, !didTeardown else { return false }
        let observed = lastObservedPosition.flatMap { $0.sessionId == session.sessionId ? $0.seconds : nil }
        // A seek straight to the end can finish before the clock reports the new position.
        let position = max(observed ?? transport.currentTime, host.scrubController.activeSeekTargetSeconds ?? 0)
        guard NextEpisodeAutoAdvancePolicy.isPrematureEnd(
            lastPositionSeconds: position,
            engineDurationSeconds: host.trackController.durationSeconds,
            declaredDurationSeconds: session.stream.declaredDurationSeconds
        ) else { return false }

        didPlaybackEndPrematurely = true
        let message = "Strømmen ble avbrutt før slutt."
        if failoverPolicy.canAttemptAutomaticFailover {
            triggerAutomaticFailover(
                reason: PlaybackFailoverPolicy.prematureEndReason,
                fallbackErrorMessage: message,
                overrideFrozenPosition: position
            )
        } else {
            host.qosReporter.cancelHeartbeatOnly()
            fatalError = message
            Task { @MainActor [weak self] in
                await self?.host?.qosReporter.sendHeartbeatOnce(overrideState: "stopped")
            }
        }
        return true
    }
}
