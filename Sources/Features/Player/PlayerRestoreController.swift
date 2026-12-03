import Foundation
import Observation
import SwiftUI
import UIKit
import AetherBridge

/// Owns foreground/background video surface restore (`transport.reloadAtCurrentPosition`),
/// paused-restore native audio activation ordering, `togglePlayPause()`, and `isIdleTimerDisabled`.
@MainActor
@Observable
final class PlayerRestoreController {
    var isRestoringFromBackground: Bool = false

    @ObservationIgnored private weak var host: PlayerViewModel?
    @ObservationIgnored let comfort: ComfortPreferences
    @ObservationIgnored let transport: any PlayerTransportControlling
    @ObservationIgnored let audioActivator: any NativeAudioActivating

    @ObservationIgnored var foregroundRestoreTask: Task<Void, Never>?
    @ObservationIgnored private(set) var pausedRestoreResumeTask: Task<Void, Never>?
    @ObservationIgnored private var pausedRestoreResumeToken: UInt64 = 0
    @ObservationIgnored var isForegroundActive: Bool = true
    @ObservationIgnored var lastForegroundPlaybackWasPlaying: Bool = false
    @ObservationIgnored var userDesiredPlayingDuringRestore: Bool?
    @ObservationIgnored var needsNativeAudioActivationAfterPausedRestore: Bool = false
    @ObservationIgnored var lastBackgroundedAt: Date?
    @ObservationIgnored var isFallbackRestoreInFlight: Bool = false
    @ObservationIgnored private var foregroundRestoreGeneration: UInt64 = 0
    @ObservationIgnored private var pendingInterruptedRestoreRetry: (request: PlaybackLaunchRequest, autoplay: Bool)?

    init(
        comfort: ComfortPreferences,
        transport: any PlayerTransportControlling,
        audioActivator: any NativeAudioActivating
    ) {
        self.comfort = comfort
        self.transport = transport
        self.audioActivator = audioActivator
    }

    func bindHost(_ host: PlayerViewModel) {
        self.host = host
    }

    // MARK: - Static Predicates

    nonisolated static func isActiveTransportIntent(
        playbackPhase: PlaybackPhase,
        engineState: PlaybackState
    ) -> Bool {
        if engineState == .paused || engineState == .idle || engineState == .ended {
            return false
        }
        switch playbackPhase {
        case .playing, .seeking, .rebuffering, .stalled:
            return true
        case .loading:
            return engineState == .playing || engineState == .seeking
        case .paused, .idle, .ended, .error:
            return false
        }
    }

    nonisolated static func resolvedPostRestorePlayingIntent(
        defaultShouldPlay: Bool,
        userOverride: Bool?
    ) -> Bool {
        PlaybackSessionPolicy.resolvedPostRestorePlayingIntent(
            defaultShouldPlay: defaultShouldPlay,
            userOverride: userOverride
        )
    }

    nonisolated static func shouldActivateNativeAudioDuringRestore(
        shouldPlay: Bool,
        videoRoute: VideoRoute
    ) -> Bool {
        shouldPlay && PlayerAudioSessionCoordinator.shouldActivateNativeAudioSession(for: videoRoute)
    }

    nonisolated static func shouldAttemptForegroundVideoRestore(
        needsForegroundVideoRestore: Bool,
        hasActiveSession: Bool,
        isResolving: Bool,
        isSwitchingSource: Bool,
        isRestoringFromBackground: Bool,
        hasFatalError: Bool,
        didTeardown: Bool
    ) -> Bool {
        needsForegroundVideoRestore &&
            hasActiveSession &&
            !isResolving &&
            !isSwitchingSource &&
            !isRestoringFromBackground &&
            !hasFatalError &&
            !didTeardown
    }

    nonisolated static func shouldActivateNativeAudioBeforePlayOnResume(
        wasPlaying: Bool,
        needsNativeAudioActivationAfterPausedRestore: Bool
    ) -> Bool {
        !wasPlaying && needsNativeAudioActivationAfterPausedRestore
    }

    // MARK: - Paused-Restore Native Audio & Play/Pause

    func resetTransientTransitionState() {
        PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
        cancelPendingPausedRestoreResume()
        host?.scrubController.cancelAllSeekTasks()
        host?.sessionController.cancelFirstFrameFallbackWatchdog()
        host?.sessionController.releaseOutgoingPictureIfHeld()
        foregroundRestoreGeneration &+= 1
        pendingInterruptedRestoreRetry = nil
        foregroundRestoreTask?.cancel()
        foregroundRestoreTask = nil
        isRestoringFromBackground = false
        isFallbackRestoreInFlight = false
        lastBackgroundedAt = nil
        userDesiredPlayingDuringRestore = nil
        needsNativeAudioActivationAfterPausedRestore = false
        host?.trackController.cancelTasks()
    }

    func cancelPendingPausedRestoreResume() {
        pausedRestoreResumeToken &+= 1
        pausedRestoreResumeTask?.cancel()
        pausedRestoreResumeTask = nil
    }

    func activateNativeAudioForPendingResumeIfNeeded() async {
        guard needsNativeAudioActivationAfterPausedRestore else { return }
        await audioActivator.activateNativePlaybackIfNeeded(videoRoute: transport.videoRoute)
    }

    private func beginPausedRestoreResumeWithNativeAudioActivation() {
        guard let host else { return }
        host.scrubController.cancelPendingScrubCommit()
        cancelPendingPausedRestoreResume()
        pausedRestoreResumeToken &+= 1
        let resumeToken = pausedRestoreResumeToken
        let expectedSessionId = host.sessionController.activeSession?.sessionId

        if isForegroundActive && !transport.needsForegroundVideoRestore {
            lastForegroundPlaybackWasPlaying = true
        }

        pausedRestoreResumeTask = Task { @MainActor [weak self] in
            guard let self, let host = self.host else { return }
            await self.activateNativeAudioForPendingResumeIfNeeded()
            if self.pausedRestoreResumeToken == resumeToken {
                self.pausedRestoreResumeTask = nil
            }
            guard !Task.isCancelled,
                  self.pausedRestoreResumeToken == resumeToken,
                  !host.sessionController.isTeardownCompleted,
                  host.sessionController.fatalError == nil,
                  !host.sessionController.isResolving,
                  !host.sessionController.isSwitchingSource,
                  !self.isRestoringFromBackground,
                  !host.scrubController.isScrubbing,
                  self.isForegroundActive,
                  !self.transport.needsForegroundVideoRestore,
                  host.sessionController.activeSession?.sessionId == expectedSessionId else {
                return
            }
            self.needsNativeAudioActivationAfterPausedRestore = false
            if self.transport.state == .paused || self.transport.state == .loading {
                self.transport.play()
            }
            if self.isForegroundActive && !self.transport.needsForegroundVideoRestore {
                self.lastForegroundPlaybackWasPlaying = Self.isActiveTransportIntent(
                    playbackPhase: self.transport.playbackPhase,
                    engineState: self.transport.state
                )
            }
        }
    }

    func togglePlayPause() {
        guard let host else { return }
        if isRestoringFromBackground || isFallbackRestoreInFlight {
            let currentTarget = userDesiredPlayingDuringRestore ?? lastForegroundPlaybackWasPlaying
            let nextTarget = !currentTarget
            userDesiredPlayingDuringRestore = nextTarget
            lastForegroundPlaybackWasPlaying = nextTarget
            return
        }
        if pausedRestoreResumeTask != nil || host.scrubController.scrubCommitTask != nil {
            cancelPendingPausedRestoreResume()
            host.scrubController.cancelPendingScrubCommit()
            if isForegroundActive && !transport.needsForegroundVideoRestore {
                lastForegroundPlaybackWasPlaying = false
            }
            return
        }
        let wasPlaying = Self.isActiveTransportIntent(
            playbackPhase: transport.playbackPhase,
            engineState: transport.state
        )
        if !transport.needsForegroundVideoRestore,
           host.qosReporter.didObserveEndedSessionOnServer,
           !host.sessionController.didRenewExpiredSession,
           !host.sessionController.isResolving,
           !host.sessionController.isSwitchingSource,
           !host.sessionController.isDismissing,
           !host.sessionController.isTeardownCompleted {
            let resumePos = max(0, transport.currentTime)
            let candidateId = host.sessionController.activeSession?.selectedCandidate.candidateId
            let targetAutoplay = !wasPlaying
            if isForegroundActive {
                lastForegroundPlaybackWasPlaying = targetAutoplay
            }
            let sc = host.sessionController
            Task { @MainActor [weak sc] in
                guard let sc,
                      !sc.isDismissing,
                      !sc.isTeardownCompleted,
                      !sc.didRenewExpiredSession else {
                    return
                }
                await sc.renewExpiredSession(
                    atPositionSeconds: resumePos > 0.5 ? resumePos : nil,
                    preferredCandidateId: candidateId,
                    autoplay: targetAutoplay
                )
            }
            return
        }
        if Self.shouldActivateNativeAudioBeforePlayOnResume(
            wasPlaying: wasPlaying,
            needsNativeAudioActivationAfterPausedRestore: needsNativeAudioActivationAfterPausedRestore
        ) {
            beginPausedRestoreResumeWithNativeAudioActivation()
            return
        }
        transport.togglePlayPause()
        if isForegroundActive && !transport.needsForegroundVideoRestore {
            lastForegroundPlaybackWasPlaying = Self.isActiveTransportIntent(
                playbackPhase: transport.playbackPhase,
                engineState: transport.state
            )
        }
    }

    // MARK: - Scene Lifecycle & Foreground Restore

    func updateInitialScenePhase(_ phase: ScenePhase) {
        isForegroundActive = (phase == .active)
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        guard let host else { return }
        if phase == .active {
            isForegroundActive = true
            attemptForegroundRecoveryIfNeeded()
            if !isRestoringFromBackground {
                lastBackgroundedAt = nil
            }
            if !isRestoringFromBackground,
               host.qosReporter.heartbeatTask == nil,
               host.sessionController.activeSession != nil,
               host.sessionController.activeClient != nil,
               host.sessionController.fatalError == nil,
               !host.sessionController.isResolving,
               !host.sessionController.isSwitchingSource,
               !host.sessionController.isDismissing,
               !host.sessionController.isTeardownCompleted {
                host.qosReporter.startHeartbeatLoop()
            }
        } else if phase == .inactive || phase == .background {
            let wasRestoring = isRestoringFromBackground
            if isForegroundActive,
               !wasRestoring,
               !host.sessionController.isResolving,
               !host.sessionController.isSwitchingSource,
               !transport.needsForegroundVideoRestore {
                lastForegroundPlaybackWasPlaying = Self.isActiveTransportIntent(
                    playbackPhase: host.qosReporter.playbackPhase,
                    engineState: transport.state
                )
            }
            if phase == .background {
                lastBackgroundedAt = Date()
                cancelPendingPausedRestoreResume()
                foregroundRestoreTask?.cancel()
                foregroundRestoreTask = nil
                isRestoringFromBackground = false
                userDesiredPlayingDuringRestore = nil
                host.sessionController.stopStallWatchdog()
                host.sessionController.failoverPolicy.clearWatchdog()
                host.scrubController.cancelAllSeekTasks()
                host.scrubController.resetScrubStateOnSessionChange()
                host.qosReporter.cancelHeartbeatOnly()
            }
            isForegroundActive = false
            if phase == .background {
                updateIdleTimer(for: host.qosReporter.playbackPhase)
            }
        }
    }

    func attemptForegroundRecoveryIfNeeded() {
        guard let host, isForegroundActive else { return }
        if let retry = pendingInterruptedRestoreRetry {
            guard host.sessionController.activeSession == nil,
                  !host.sessionController.isResolving,
                  !host.sessionController.isSwitchingSource,
                  !isRestoringFromBackground,
                  host.sessionController.fatalError == nil,
                  !host.sessionController.isDismissing,
                  !host.sessionController.isTeardownCompleted else {
                if host.sessionController.activeSession != nil ||
                   host.sessionController.fatalError != nil ||
                   host.sessionController.isDismissing ||
                   host.sessionController.isTeardownCompleted {
                    pendingInterruptedRestoreRetry = nil
                }
                return
            }
            pendingInterruptedRestoreRetry = nil
            guard let client = host.sessionController.activeClient else {
                host.sessionController.fatalError = "Mangler tilkobling til LunaCore."
                return
            }
            PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
            host.sessionController.currentRequest = retry.request
            host.sessionController.isResolving = true
            host.sessionController.resolveTask?.cancel()
            host.sessionController.resolveTask = Task { @MainActor [weak host] in
                guard let host else { return }
                await host.sessionController.runResolveAndLoad(
                    request: retry.request,
                    client: client,
                    autoplay: retry.autoplay
                )
            }
            updateIdleTimer(for: host.qosReporter.playbackPhase)
            return
        }
        guard Self.shouldAttemptForegroundVideoRestore(
            needsForegroundVideoRestore: transport.needsForegroundVideoRestore,
            hasActiveSession: host.sessionController.activeSession != nil,
            isResolving: host.sessionController.isResolving,
            isSwitchingSource: host.sessionController.isSwitchingSource,
            isRestoringFromBackground: isRestoringFromBackground,
            hasFatalError: host.sessionController.fatalError != nil,
            didTeardown: host.sessionController.isTeardownCompleted
        ) else {
            return
        }

        let backgroundElapsedSeconds = lastBackgroundedAt.map { Date().timeIntervalSince($0) } ?? 0
        lastBackgroundedAt = nil

        PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
        cancelPendingPausedRestoreResume()
        host.scrubController.cancelAllSeekTasks()
        let wasPlayingBeforeBackground = lastForegroundPlaybackWasPlaying
        let savedResumePosition = max(0, transport.currentTime)
        userDesiredPlayingDuringRestore = nil
        isRestoringFromBackground = true
        host.sessionController.cancelFirstFrameFallbackWatchdog()
        host.sessionController.releaseOutgoingPictureIfHeld()
        host.sessionController.hasFirstFrameReadyForDisplay = false
        host.sessionController.firstFrameFallbackUnlocked = false
        host.sessionController.startupState.resolveStageLabel = "Gjenoppretter avspilling…"
        host.sessionController.startupState.resolvePercent = 90
        updateIdleTimer(for: host.qosReporter.playbackPhase)

        foregroundRestoreGeneration &+= 1
        let restoreGeneration = foregroundRestoreGeneration
        foregroundRestoreTask?.cancel()
        foregroundRestoreTask = Task { @MainActor [weak self] in
            await self?.performForegroundRestore(
                defaultShouldPlay: wasPlayingBeforeBackground,
                fallbackPositionSeconds: savedResumePosition,
                restoreGeneration: restoreGeneration,
                backgroundElapsedSeconds: backgroundElapsedSeconds
            )
        }
    }

    private func performForegroundRestore(
        defaultShouldPlay: Bool,
        fallbackPositionSeconds: Double,
        restoreGeneration: UInt64,
        backgroundElapsedSeconds: TimeInterval
    ) async {
        guard let host else { return }
        defer {
            if isRestoringFromBackground {
                isRestoringFromBackground = false
            }
            userDesiredPlayingDuringRestore = nil
            updateIdleTimer(for: host.qosReporter.playbackPhase)
        }

        do {
            if backgroundElapsedSeconds >= 120,
               let currentSession = host.sessionController.activeSession {
                let checkPlaying = Self.resolvedPostRestorePlayingIntent(
                    defaultShouldPlay: defaultShouldPlay,
                    userOverride: userDesiredPlayingDuringRestore
                )
                let alive = await host.qosReporter.sendHeartbeatOnce(
                    overrideState: checkPlaying ? "playing" : "paused",
                    expectedSessionId: currentSession.sessionId
                )
                guard !Task.isCancelled,
                      isForegroundActive,
                      !host.sessionController.isDismissing,
                      !host.sessionController.isTeardownCompleted else {
                    return
                }
                if !alive && host.qosReporter.didObserveEndedSessionOnServer {
                    throw LunaCoreError.serverMessage(410, "session_ended")
                }
            }
            host.trackController.isWirelessAudioRouteActive = PlayerAudioSessionCoordinator.currentOutputUsesWirelessCompensation()
            host.trackController.isBinauralAudioRouteActive = PlayerAudioSessionCoordinator.currentOutputUsesBinauralAudio()
            let currentSession = host.sessionController.activeSession
            let snapshot = PlayerEngineConfigurator.captureReloadComfortSnapshot(
                comfort: comfort,
                audioEnhancement: host.trackController.audioEnhancement,
                audioDelaySeconds: host.trackController.effectiveAudioDelaySecondsForActiveRoute(),
                binauralAudioActive: host.trackController.isBinauralAudioRouteActive,
                session: currentSession
            )
            let extSubs: [ExternalSubtitleTrack]? = if let currentSession,
                let currentClient = host.sessionController.activeClient {
                PlayerEngineConfigurator.externalSubtitleTracks(for: currentSession, client: currentClient)
            } else {
                nil
            }
            host.sessionController.cancelFirstFrameFallbackWatchdog()
            host.engine.maximumSubtitleAdvanceSeconds = 0
            host.engine.maximumSubtitleDelaySeconds = 10
            try await transport.reloadAtCurrentPosition { options in
                options.autoplay = defaultShouldPlay
                PlayerEngineConfigurator.applyRestoreDisplayAndUpscaleOptions(snapshot, session: currentSession, to: &options)
                if let extSubs { options.externalSubtitles = extSubs }
            }
            guard !Task.isCancelled, isForegroundActive, !host.sessionController.isDismissing, !host.sessionController.isTeardownCompleted else { return }
            host.trackController.syncSoftwareSubtitleDelayToTransport()

            needsNativeAudioActivationAfterPausedRestore = false
            let initialShouldPlay = Self.resolvedPostRestorePlayingIntent(
                defaultShouldPlay: defaultShouldPlay,
                userOverride: userDesiredPlayingDuringRestore
            )
            if Self.shouldActivateNativeAudioDuringRestore(
                shouldPlay: initialShouldPlay,
                videoRoute: transport.videoRoute
            ) {
                await audioActivator.activateNativePlaybackIfNeeded(videoRoute: transport.videoRoute)
                guard !Task.isCancelled, isForegroundActive, !host.sessionController.isDismissing, !host.sessionController.isTeardownCompleted else { return }
            }

            let finalShouldPlay = Self.resolvedPostRestorePlayingIntent(
                defaultShouldPlay: defaultShouldPlay,
                userOverride: userDesiredPlayingDuringRestore
            )
            if finalShouldPlay {
                if Self.shouldActivateNativeAudioDuringRestore(
                    shouldPlay: true,
                    videoRoute: transport.videoRoute
                ) && !initialShouldPlay {
                    await audioActivator.activateNativePlaybackIfNeeded(videoRoute: transport.videoRoute)
                    guard !Task.isCancelled, isForegroundActive, !host.sessionController.isDismissing, !host.sessionController.isTeardownCompleted else { return }
                }
                if transport.state != .playing {
                    transport.play()
                }
            } else {
                if transport.state != .paused {
                    transport.pause()
                }
                needsNativeAudioActivationAfterPausedRestore = PlayerAudioSessionCoordinator.shouldActivateNativeAudioSession(
                    for: transport.videoRoute
                )
            }

            lastForegroundPlaybackWasPlaying = finalShouldPlay
            isRestoringFromBackground = false
            userDesiredPlayingDuringRestore = nil
            host.sessionController.armFirstFrameFallbackWatchdog()
            updateIdleTimer(for: host.qosReporter.playbackPhase)
            if host.sessionController.activeSession != nil {
                await host.qosReporter.sendHeartbeatOnce(
                    overrideState: finalShouldPlay ? "playing" : "paused",
                    expectedSessionId: currentSession?.sessionId
                )
                guard !Task.isCancelled, isForegroundActive, !host.sessionController.isDismissing, !host.sessionController.isTeardownCompleted else { return }
                if host.sessionController.activeSession != nil,
                   !host.sessionController.isResolving,
                   !host.sessionController.isSwitchingSource {
                    host.qosReporter.startHeartbeatLoop()
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, isForegroundActive, !host.sessionController.isDismissing, !host.sessionController.isTeardownCompleted else { return }
            let capturedShouldPlay = Self.resolvedPostRestorePlayingIntent(
                defaultShouldPlay: defaultShouldPlay,
                userOverride: userDesiredPlayingDuringRestore
            )
            let baseReq = host.sessionController.currentRequest
            let fallbackItem = host.sessionController.activeSession?.item
            if let client = host.sessionController.activeClient,
               let itemId = baseReq?.itemId ?? fallbackItem?.itemId {
                isRestoringFromBackground = false
                lastForegroundPlaybackWasPlaying = capturedShouldPlay
                userDesiredPlayingDuringRestore = nil
                isFallbackRestoreInFlight = true
                defer { isFallbackRestoreInFlight = false }
                let oldSessionId = host.sessionController.activeSession?.sessionId
                let fallbackCandidateId = host.sessionController.activeSession?.selectedCandidate.id ?? baseReq?.candidateId
                if let oldTok = host.sessionController.registeredStreamToken, oldTok.count >= 8 {
                    EngineLog.unregisterSecret(oldTok)
                    host.sessionController.registeredStreamToken = nil
                }
                host.sessionController.activeSession = nil
                host.sessionController.isResolving = true
                if let oldSessionId, !oldSessionId.isEmpty {
                    PlayerResolvePipeline.stopSessionDetached(sessionId: oldSessionId, client: client)
                }
                let fallbackTime = max(fallbackPositionSeconds, max(0, transport.currentTime))
                let resumeAt = fallbackTime > 0.5 ? fallbackTime : baseReq?.startPositionSeconds
                let retryReq = PlaybackLaunchRequest(
                    itemId: itemId,
                    title: baseReq?.title ?? fallbackItem?.title ?? "",
                    seriesTitle: baseReq?.seriesTitle ?? fallbackItem?.seriesTitle,
                    season: baseReq?.season ?? fallbackItem?.season,
                    episode: baseReq?.episode ?? fallbackItem?.episode,
                    startPositionSeconds: resumeAt,
                    candidateId: fallbackCandidateId,
                    prepareToken: nil,
                    backdropUrl: baseReq?.backdropUrl ?? fallbackItem?.backdropUrl,
                    logoUrl: baseReq?.logoUrl ?? fallbackItem?.logoUrl
                )
                host.sessionController.currentRequest = retryReq
                host.sessionController.resolveTask?.cancel()
                let fallbackResolveTask = Task { @MainActor [weak host] in
                    guard let host else { return }
                    await host.sessionController.runResolveAndLoad(
                        request: retryReq,
                        client: client,
                        autoplay: capturedShouldPlay
                    )
                }
                host.sessionController.resolveTask = fallbackResolveTask
                await withTaskCancellationHandler {
                    await fallbackResolveTask.value
                } onCancel: {
                    fallbackResolveTask.cancel()
                }
                guard restoreGeneration == foregroundRestoreGeneration else { return }
                if Task.isCancelled || !isForegroundActive {
                    host.sessionController.resolveTask = nil
                    if host.sessionController.activeSession == nil,
                       host.sessionController.fatalError == nil,
                       !host.sessionController.isDismissing,
                       !host.sessionController.isTeardownCompleted {
                        host.sessionController.isResolving = false
                        pendingInterruptedRestoreRetry = (request: retryReq, autoplay: capturedShouldPlay)
                        if isForegroundActive {
                            attemptForegroundRecoveryIfNeeded()
                        }
                    }
                    return
                }
                guard !host.sessionController.isDismissing,
                      !host.sessionController.isTeardownCompleted,
                      host.sessionController.fatalError == nil else {
                    return
                }
                let finalShouldPlay = userDesiredPlayingDuringRestore ?? capturedShouldPlay
                userDesiredPlayingDuringRestore = nil
                if finalShouldPlay {
                    if needsNativeAudioActivationAfterPausedRestore {
                        beginPausedRestoreResumeWithNativeAudioActivation()
                    } else if transport.state != .playing {
                        transport.play()
                    }
                } else if transport.state != .paused {
                    transport.pause()
                }
                lastForegroundPlaybackWasPlaying = finalShouldPlay
            } else {
                isRestoringFromBackground = false
                userDesiredPlayingDuringRestore = nil
                host.sessionController.fatalError = PlayerResolvePipeline.friendlyEngineFailure(
                    error,
                    engineErrorInfo: host.engine.errorInfo
                )
            }
        }
    }

    func updateIdleTimer(for phase: PlaybackPhase) {
        guard let host,
              PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(host.sessionController.engineOwnerToken) else {
            return
        }
        guard isForegroundActive else {
            UIApplication.shared.isIdleTimerDisabled = false
            return
        }
        let isResolving = host.sessionController.isResolving
        let isScrubbing = host.scrubController.isScrubbing
        switch phase {
        case .playing, .loading, .seeking, .rebuffering, .stalled:
            UIApplication.shared.isIdleTimerDisabled = true
        case .paused, .idle, .ended, .error:
            UIApplication.shared.isIdleTimerDisabled = isResolving || isScrubbing || isRestoringFromBackground
        }
    }

    func cancelTasks() {
        foregroundRestoreGeneration &+= 1
        pendingInterruptedRestoreRetry = nil
        cancelPendingPausedRestoreResume()
        foregroundRestoreTask?.cancel()
        foregroundRestoreTask = nil
        isRestoringFromBackground = false
        isFallbackRestoreInFlight = false
        lastBackgroundedAt = nil
        userDesiredPlayingDuringRestore = nil
        needsNativeAudioActivationAfterPausedRestore = false
    }
}
