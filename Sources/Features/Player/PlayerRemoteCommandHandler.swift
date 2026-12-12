import Foundation
import Observation
import AetherBridge

/// Executes deduplicated remote playback commands delivered over WS `playback.command`
/// or the 15s HTTP heartbeat fallback, and manages remote-action status toasts.
@MainActor
@Observable
final class PlayerRemoteCommandHandler {
    var remoteCommandToastMessage: String?

    @ObservationIgnored weak var host: PlayerViewModel?
    @ObservationIgnored let transport: any PlayerTransportControlling
    @ObservationIgnored var remoteCommandToastTask: Task<Void, Never>?
    @ObservationIgnored var shouldExecuteCommand: (@MainActor (String?) -> Bool)?
    @ObservationIgnored var onRemoteDismissRequested: (@MainActor () -> Void)?
    @ObservationIgnored private var localDeduplicator = DeviceCommandDeduplicator()

    init(transport: any PlayerTransportControlling) {
        self.transport = transport
    }

    func bindHost(_ host: PlayerViewModel) {
        self.host = host
    }

    func resetDeduplicator() {
        localDeduplicator.reset()
    }

    func handleRemoteCommand(
        _ cmd: TvPendingCommand,
        expectedSessionId: String? = nil,
        client: LunaCoreClient?,
        currentPosition: Double,
        alreadyClaimed: Bool = false
    ) async {
        guard let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted else {
            return
        }
        let cleanExpectedSid = expectedSessionId?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleanExpectedSid, !cleanExpectedSid.isEmpty {
            let activeSid = host.sessionController.activeSession?.sessionId
            let pendingSid = host.sessionController.pendingHandedOverSessionId
            let matchesActive = (activeSid == cleanExpectedSid)
            let matchesPendingHandoff = (cmd.type == "stop_for_handoff" && activeSid == nil && pendingSid == cleanExpectedSid)
            guard matchesActive || matchesPendingHandoff else {
                return
            }
        }
        if !alreadyClaimed {
            let canExecute = shouldExecuteCommand?(cmd.commandId) ?? localDeduplicator.claim(commandId: cmd.commandId)
            guard canExecute else {
                return
            }
        }

        switch cmd.type {
        case "reload_switched_stream":
            guard let switchedSession = cmd.playbackSession, let client else { return }
            guard !PlayerSessionController.isAlreadyMountedSwitchedSession(
                activeSession: host.sessionController.activeSession,
                incomingSession: switchedSession
            ) else {
                return
            }
            showRemoteCommandToast("Byttet utgave fra iPhone")
            host.sessionController.triggerServerSwitchedSession(
                switchedSession,
                client: client,
                fallbackPosition: currentPosition
            )
        case "next_episode":
            guard let next = host.sessionController.activeSession?.nextEpisode else { return }
            showRemoteCommandToast("Neste episode fra iPhone")
            host.sessionController.playNextEpisode(next)
        case "subtitles_on":
            let liveTracks = host.sessionController.engine.subtitleTracks
            if !liveTracks.isEmpty {
                host.trackController.subtitleTracks = liveTracks
            }
            if let selectedId = SmartTrackRuleEngine.selectBestSubtitleID(
                forLanguage: cmd.language,
                in: host.trackController.effectiveSubtitleDescriptors()
            ) {
                host.trackController.selectSubtitleManually(selectedId)
                showRemoteCommandToast("Undertekst slått på fra iPhone")
            } else {
                showRemoteCommandToast("Ingen undertekster tilgjengelig")
            }
        case "pause":
            applyRemotePause(host: host)
        case "play":
            applyRemotePlay(host: host)
        case "stop_for_handoff":
            let roomLabel = cmd.targetRoomName?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let roomLabel, !roomLabel.isEmpty {
                showRemoteCommandToast("Flyttet til \(roomLabel)")
            } else {
                showRemoteCommandToast("Flyttet til annet rom")
            }
            if let onRemoteDismissRequested {
                onRemoteDismissRequested()
            } else {
                host.sessionController.prepareForDismissal()
            }
        default:
            break
        }
    }

    private func applyRemotePause(host: PlayerViewModel) {
        if host.restoreController.isRestoringFromBackground || host.restoreController.isFallbackRestoreInFlight {
            host.restoreController.userDesiredPlayingDuringRestore = false
            host.restoreController.lastForegroundPlaybackWasPlaying = false
            showRemoteCommandToast("Satt på pause fra iPhone")
            return
        }
        if host.scrubController.scrubCommitTask != nil {
            host.scrubController.cancelPendingScrubCommit()
        }
        if transport.state != .paused {
            transport.pause()
        }
        host.restoreController.lastForegroundPlaybackWasPlaying = false
        showRemoteCommandToast("Satt på pause fra iPhone")
    }

    private func applyRemotePlay(host: PlayerViewModel) {
        if host.restoreController.isRestoringFromBackground || host.restoreController.isFallbackRestoreInFlight {
            host.restoreController.userDesiredPlayingDuringRestore = true
            host.restoreController.lastForegroundPlaybackWasPlaying = true
            showRemoteCommandToast("Avspilling startet fra iPhone")
            return
        }
        let sc = host.sessionController
        if !transport.needsForegroundVideoRestore,
           host.qosReporter.didObserveEndedSessionOnServer,
           !sc.didRenewExpiredSession,
           !sc.isResolving,
           !sc.isSwitchingSource,
           !sc.isDismissing,
           !sc.isTeardownCompleted {
            let resumePos = max(0, transport.currentTime)
            let candidateId = sc.activeSession?.selectedCandidate.candidateId
            host.restoreController.lastForegroundPlaybackWasPlaying = true
            sc.triggerExpiredSessionRenewal(
                atPositionSeconds: resumePos > 0.5 ? resumePos : nil,
                preferredCandidateId: candidateId,
                autoplay: true
            )
            showRemoteCommandToast("Avspilling startet fra iPhone")
            return
        }
        if transport.state != .playing {
            transport.play()
        }
        host.restoreController.lastForegroundPlaybackWasPlaying = true
        showRemoteCommandToast("Avspilling startet fra iPhone")
    }

    func showRemoteCommandToast(_ message: String) {
        remoteCommandToastTask?.cancel()
        remoteCommandToastMessage = message
        remoteCommandToastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled, let self else { return }
            self.remoteCommandToastMessage = nil
        }
    }

    func cancelTasks() {
        remoteCommandToastTask?.cancel()
        remoteCommandToastTask = nil
        remoteCommandToastMessage = nil
    }
}
