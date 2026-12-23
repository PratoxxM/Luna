import Foundation
import Observation
import LunaEngine

/// Owns playback QoS/format state, 15s heartbeat loop,
/// and `0 Hz` thresholded `DolbyVisionFallbackPolicy`.
@MainActor
@Observable
final class PlayerQoSReporter {
    var transientBannerMessage: String?
    var lastVfsTelemetry: TvVfsTelemetry?

    var playbackPhase: LunaPlaybackPhase = .idle
    var videoFormat: LunaVideoFormat = .sdr
    var dynamicRangeState: LunaDynamicRangeState = .confirmed(.sdr) {
        didSet { hasExplicitDynamicRangeState = true }
    }
    var sourceDVProfile: Int?
    var dolbyVisionConversion: LunaDolbyVisionConversion?
    var dolbyVisionFoldState: LunaDolbyVisionFoldState?
    var videoRoute: LunaVideoRoute = .none
    var audioDelivery: LunaAudioDelivery = .none
    var sourceVideoCodecName: String?
    var sourceVideoWidth: Int32 = 0
    var sourceVideoHeight: Int32 = 0
    var sourceVideoFrameRate: Double?
    var activeVideoDecoder: String?
    var activeAudioDecoder: String?
    var activeUpscale: LunaUpscaleStatus?
    var observedObjectAudioActive: Bool? = nil
    var suggestsHDR10BaseLayer: Bool = false

    @ObservationIgnored weak var host: PlayerViewModel?
    @ObservationIgnored let comfort: ComfortPreferences
    @ObservationIgnored let transport: any PlayerTransportControlling

    @ObservationIgnored var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored var subtitleDelaySyncTask: Task<Void, Never>?
    @ObservationIgnored var subtitleDelaySyncDebounceNs: UInt64 = 700_000_000
    @ObservationIgnored var transientBannerTask: Task<Void, Never>?
    @ObservationIgnored var lastObservedPhase: LunaPlaybackPhase = .idle
    @ObservationIgnored var lastReportedServerState: String?
    @ObservationIgnored var lastSyncedSubtitleDelayMs: Int?
    @ObservationIgnored var didObserveEndedSessionOnServer: Bool = false
    @ObservationIgnored private var lastAcceptedHeartbeat: (sessionId: String, at: Date)?
    @ObservationIgnored var lastTelemetrySnapshot: LunaTelemetrySnapshot?
    @ObservationIgnored private var dvFallbackPolicy = DolbyVisionFallbackPolicy()
    @ObservationIgnored private var stallCounter = PlaybackStallCounter()
    @ObservationIgnored private var hasExplicitDynamicRangeState: Bool = false

    var currentStallCount: Int {
        stallCounter.stallCount
    }

    init(
        comfort: ComfortPreferences,
        transport: any PlayerTransportControlling
    ) {
        self.comfort = comfort
        self.transport = transport
    }

    func bindHost(_ host: PlayerViewModel) {
        self.host = host
    }

    func configurePreviewStats(playbackPhase phase: LunaPlaybackPhase) {
        playbackPhase = phase
        videoFormat = .dolbyVision
        dynamicRangeState = .confirmed(.dolbyVision)
        sourceDVProfile = 7
        dolbyVisionConversion = .profile7ToProfile81
        dolbyVisionFoldState = .active
        videoRoute = .loopback
        audioDelivery = .bridged
        sourceVideoCodecName = "hevc"
        sourceVideoWidth = 3840
        sourceVideoHeight = 2160
        sourceVideoFrameRate = 23.976
        activeVideoDecoder = "VideoToolbox + FEL-fold"
        activeAudioDecoder = "TrueHD Atmos 7.1.4"
        suggestsHDR10BaseLayer = false
    }

    func resetTelemetryForSession(
        currentPhase: LunaPlaybackPhase = .idle,
        preserveLastReportedServerState: Bool = false
    ) {
        subtitleDelaySyncTask?.cancel()
        subtitleDelaySyncTask = nil
        lastSyncedSubtitleDelayMs = nil
        stallCounter.reset()
        lastObservedPhase = currentPhase
        if !preserveLastReportedServerState {
            lastReportedServerState = nil
        }
        didObserveEndedSessionOnServer = false
        lastTelemetrySnapshot = nil
        observedObjectAudioActive = nil
        resetDolbyVisionFallback()
    }

    func seedServerSubtitleDelayMs(_ serverDelayMs: Int?) {
        subtitleDelaySyncTask?.cancel()
        subtitleDelaySyncTask = nil
        lastSyncedSubtitleDelayMs = PlaybackSyncTimingPolicy.clampSubtitleDelayMs(serverDelayMs ?? 0)
    }

    func recordServerSyncedSubtitleDelayMs(_ delayMs: Int) {
        subtitleDelaySyncTask?.cancel()
        subtitleDelaySyncTask = nil
        lastSyncedSubtitleDelayMs = PlaybackSyncTimingPolicy.clampSubtitleDelayMs(delayMs)
    }

    func scheduleSubtitleDelaySyncIfNeeded() {
        subtitleDelaySyncTask?.cancel()
        subtitleDelaySyncTask = nil
        guard let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted,
              !host.sessionController.isResolving,
              !host.sessionController.isSwitchingSource,
              host.sessionController.activeClient != nil,
              let expectedSid = host.sessionController.activeSession?.sessionId else {
            return
        }
        let debounceNs = subtitleDelaySyncDebounceNs
        subtitleDelaySyncTask = Task { @MainActor [weak self] in
            if debounceNs > 0 {
                try? await Task.sleep(nanoseconds: debounceNs)
            }
            guard !Task.isCancelled,
                  let self,
                  let host = self.host,
                  !host.sessionController.isDismissing,
                  !host.sessionController.isTeardownCompleted,
                  !host.sessionController.isResolving,
                  !host.sessionController.isSwitchingSource,
                  let session = host.sessionController.activeSession,
                  session.sessionId == expectedSid else {
                return
            }
            switch self.playbackPhase {
            case .ended, .idle, .error:
                self.subtitleDelaySyncTask = nil
                return
            default:
                break
            }
            let baseline = self.effectiveServerSubtitleDelayBaseline(for: session)
            if host.trackController.subtitleDelayMs != baseline {
                await self.sendHeartbeatOnce(overrideState: nil, expectedSessionId: expectedSid)
            }
            if !Task.isCancelled {
                self.subtitleDelaySyncTask = nil
            }
        }
    }

    private func effectiveServerSubtitleDelayBaseline(for session: TvPlaybackSession) -> Int {
        lastSyncedSubtitleDelayMs
            ?? PlaybackSyncTimingPolicy.clampSubtitleDelayMs(session.subtitleDelayMs ?? 0)
    }

    func recordPlaybackPhaseTransition(
        from previousPhase: LunaPlaybackPhase,
        to nextPhase: LunaPlaybackPhase,
        isTransientTransition: Bool
    ) {
        stallCounter.recordTransition(
            from: Self.stallPhaseKind(for: previousPhase),
            to: Self.stallPhaseKind(for: nextPhase),
            suppressCounting: isTransientTransition
        )
    }

    nonisolated static func stallPhaseKind(for phase: LunaPlaybackPhase) -> PlaybackStallPhaseKind {
        switch phase {
        case .loading, .seeking:
            return .loadingOrSeeking
        case .rebuffering:
            return .rebuffering
        case .stalled:
            return .stalled
        case .idle, .playing, .paused, .ended, .error:
            return .normal
        }
    }

    func resetDolbyVisionFallback() {
        dvFallbackPolicy.reset()
        if suggestsHDR10BaseLayer {
            suggestsHDR10BaseLayer = false
        }
    }

    /// Actual mounted display dynamic range driven by `LunaPlaybackEngine`'s `$dynamicRangeState`,
    /// with fallback to `videoFormat` when tests or previews populate `videoFormat` directly without a route.
    var effectiveDynamicRangeState: LunaDynamicRangeState {
        if hasExplicitDynamicRangeState {
            return dynamicRangeState
        }
        return .confirmed(videoFormat)
    }

    var effectiveOutputVideoFormat: LunaVideoFormat {
        effectiveDynamicRangeState.videoFormat
    }

    var isProfile7FELActive: Bool {
        guard effectiveOutputVideoFormat == .dolbyVision, sourceDVProfile == 7 else {
            return false
        }
        return dolbyVisionConversion == nil
            || (dolbyVisionConversion == .profile7ToProfile81 && dolbyVisionFoldState == .active)
    }

    var canSwitchToHDR10BaseLayer: Bool {
        (suggestsHDR10BaseLayer || isProfile7FELActive) && comfort.dualLayerOverride != .forceOff
    }

    func currentNextEpisodeDynamicRange(
        outgoingSession: TvPlaybackSession?,
        forceBaseLayerOnly: Bool
    ) -> NextEpisodeDynamicRange? {
        if videoRoute != .none {
            switch effectiveOutputVideoFormat {
            case .sdr: return .sdr
            case .hdr10, .hdr10Plus: return .hdr10
            case .hlg: return .hlg
            case .dolbyVision: return .dolbyVision
            }
        }
        guard let outgoingSession else { return nil }
        return NextEpisodeDisplayContinuityPolicy.resolvedDynamicRange(
            for: outgoingSession,
            forceDolbyVisionBaseLayerOnly: forceBaseLayerOnly
        )
    }

    /// Evaluates 1 Hz engine diagnostics inside `@ObservationIgnored` storage and flips
    /// `@Observable suggestsHDR10BaseLayer` ONLY when crossing the threshold (`0 Hz` steady-state).
    func ingestDiagnosticsTelemetry(_ telemetry: LunaTelemetrySnapshot?) {
        lastTelemetrySnapshot = telemetry
        let nextObjectAudioActive = telemetry.map { $0.objectAudio != nil }
        if observedObjectAudioActive != nextObjectAudioActive {
            observedObjectAudioActive = nextObjectAudioActive
        }
        guard let telemetry else { return }
        recordDolbyVisionTelemetrySample(droppedFrameCount: telemetry.droppedFrameCount ?? 0)
    }

    func recordDolbyVisionTelemetrySample(droppedFrameCount: Int) {
        let shouldSuggest = dvFallbackPolicy.recordTelemetrySample(
            droppedFrames: droppedFrameCount,
            isProfile7FEL: isProfile7FELActive,
            isBaseLayerForced: comfort.dualLayerOverride == .forceOff
        )
        if shouldSuggest && !suggestsHDR10BaseLayer {
            suggestsHDR10BaseLayer = true
        }
    }

    // MARK: - Heartbeat, Next-Episode Prewarm & Remote Commands

    func startHeartbeatLoop() {
        heartbeatTask?.cancel()
        let interval = max(10, host?.sessionController.activeSession?.heartbeatIntervalSeconds ?? 15)
        heartbeatTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                await self.sendHeartbeatOnce(overrideState: nil)
            }
        }
    }

    @discardableResult
    func sendHeartbeatOnce(
        overrideState: String?,
        completed: Bool = false,
        expectedSessionId: String? = nil
    ) async -> Bool {
        guard !Task.isCancelled,
              let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted,
              let client = host.sessionController.activeClient,
              let session = host.sessionController.activeSession,
              expectedSessionId == nil || session.sessionId == expectedSessionId else {
            return false
        }
        let stateString: String
        if let overrideState {
            stateString = overrideState
        } else {
            switch playbackPhase {
            case .paused: stateString = "paused"
            case .ended, .idle, .error: stateString = "stopped"
            default: stateString = "playing"
            }
        }

        let pos = max(0, transport.currentTime)
        let dur = max(0, host.sessionController.effectiveDurationSeconds)
        let delayMs = host.trackController.subtitleDelayMs
        let serverBaseline = effectiveServerSubtitleDelayBaseline(for: session)
        let subtitleDelayPayload: Int? = (stateString != "stopped" && delayMs != serverBaseline) ? delayMs : nil
        let stallCount = stallCounter.stallCount
        let qosPayload: TvPlaybackQosPayload? = {
            if let snapshot = lastTelemetrySnapshot {
                return TvPlaybackQosPayload(
                    videoRoute: videoRoute.rawValue,
                    forwardBufferSeconds: snapshot.forwardBufferSeconds,
                    droppedVideoFrames: snapshot.droppedFrameCount,
                    stallCount: stallCount,
                    averageBitrateMbps: snapshot.averageBitrateMbps
                )
            }
            if stallCount > 0 {
                return TvPlaybackQosPayload(
                    videoRoute: videoRoute == .none ? nil : videoRoute.rawValue,
                    forwardBufferSeconds: nil,
                    droppedVideoFrames: nil,
                    stallCount: stallCount
                )
            }
            return nil
        }()

        do {
            let hb = try await client.sendHeartbeat(
                sessionId: session.sessionId,
                state: stateString,
                positionSeconds: pos,
                durationSeconds: dur,
                completed: completed ? true : nil,
                subtitleDelayMs: subtitleDelayPayload,
                qos: qosPayload
            )
            guard !Task.isCancelled,
                  !host.sessionController.isDismissing,
                  !host.sessionController.isTeardownCompleted,
                  host.sessionController.activeSession?.sessionId == session.sessionId,
                  expectedSessionId == nil || host.sessionController.activeSession?.sessionId == expectedSessionId else {
                return false
            }
            lastReportedServerState = stateString
            lastAcceptedHeartbeat = (session.sessionId, Date())
            if stateString != "stopped" {
                if let persisted = hb.subtitleDelayMs {
                    lastSyncedSubtitleDelayMs = PlaybackSyncTimingPolicy.clampSubtitleDelayMs(persisted)
                } else if let sent = subtitleDelayPayload {
                    lastSyncedSubtitleDelayMs = sent
                }
            }
            if let vfs = hb.vfsTelemetry, lastVfsTelemetry != vfs {
                lastVfsTelemetry = vfs
            }
            if let prewarmInfo = hb.nextEpisodePrewarm {
                host.nextEpisodePrewarmer.handleNextEpisodePrewarm(prewarmInfo, client: client)
            }
            if hb.isHandedOffStop {
                host.sessionController.markStoppedForHandoff(sessionId: session.sessionId)
                heartbeatTask?.cancel()
                heartbeatTask = nil
                if let cmd = hb.pendingCommand {
                    await host.remoteCommandHandler.handleRemoteCommand(
                        cmd,
                        expectedSessionId: session.sessionId,
                        client: client,
                        currentPosition: pos,
                        alreadyClaimed: false
                    )
                } else if let dismiss = host.remoteCommandHandler.onRemoteDismissRequested {
                    dismiss()
                } else {
                    host.sessionController.prepareForDismissal()
                }
                return false
            }
            if overrideState == nil,
               !host.sessionController.isResolving,
               !host.sessionController.isSwitchingSource,
               let cmd = hb.pendingCommand {
                await host.remoteCommandHandler.handleRemoteCommand(
                    cmd,
                    expectedSessionId: session.sessionId,
                    client: client,
                    currentPosition: pos,
                    alreadyClaimed: false
                )
            }
            return true
        } catch LunaCoreError.unauthorized {
            guard !Task.isCancelled,
                  !host.sessionController.isDismissing,
                  !host.sessionController.isTeardownCompleted else {
                return false
            }
            host.sessionController.onUnauthorized?()
            return false
        } catch let LunaCoreError.serverMessage(statusCode, _) where statusCode == 410 || statusCode == 404 {
            let wasCancelled = Task.isCancelled
            heartbeatTask?.cancel()
            heartbeatTask = nil
            guard !wasCancelled,
                  !host.sessionController.isDismissing,
                  !host.sessionController.isTeardownCompleted,
                  host.sessionController.activeSession?.sessionId == session.sessionId else {
                return false
            }
            didObserveEndedSessionOnServer = true
            let sc = host.sessionController
            let sinceAccepted = lastAcceptedHeartbeat.flatMap {
                $0.sessionId == session.sessionId ? Date().timeIntervalSince($0.at) : nil
            }
            if overrideState != "stopped",
               !completed,
               !sc.wasStoppedForHandoff,
               !sc.isResolving,
               !sc.isSwitchingSource,
               PlaybackSessionPolicy.isDeliberateSessionEnd(secondsSinceLastAcceptedHeartbeat: sinceAccepted) {
                sc.markStoppedForHandoff(sessionId: session.sessionId)
                transport.pause()
                sc.fatalError = "Avspillingen ble avsluttet fra et annet sted."
                return false
            }
            if overrideState != "stopped",
               !completed,
               !sc.wasStoppedForHandoff,
               !sc.handedOffSessionIDs.contains(session.sessionId),
               host.restoreController.isForegroundActive,
               playbackPhase == .playing,
               !sc.isResolving,
               !sc.isSwitchingSource,
               !host.restoreController.isRestoringFromBackground,
               !sc.didRenewExpiredSession {
                let resumePos = max(0, transport.currentTime)
                let candidateId = sc.activeSession?.selectedCandidate.candidateId
                sc.triggerExpiredSessionRenewal(
                    atPositionSeconds: resumePos > 0.5 ? resumePos : nil,
                    preferredCandidateId: candidateId,
                    autoplay: true
                )
            }
            return false
        } catch {
            return false
        }
    }

    func showTransientBanner(_ message: String) {
        transientBannerTask?.cancel()
        transientBannerMessage = message
        transientBannerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.transientBannerMessage = nil
        }
    }

    func cancelHeartbeatOnly() {
        heartbeatTask?.cancel(); heartbeatTask = nil
        subtitleDelaySyncTask?.cancel(); subtitleDelaySyncTask = nil
        lastReportedServerState = nil
    }

    func cancelTasks() {
        heartbeatTask?.cancel(); heartbeatTask = nil
        subtitleDelaySyncTask?.cancel(); subtitleDelaySyncTask = nil
        transientBannerTask?.cancel(); transientBannerTask = nil
    }
}
