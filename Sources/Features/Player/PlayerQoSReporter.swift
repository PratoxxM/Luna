import Foundation
import Observation
import AetherBridge

/// Owns playback QoS/format state, 15s heartbeat loop, next-episode prewarm handoff,
/// remote command toasts, and `0 Hz` thresholded `DolbyVisionFallbackPolicy`.
@MainActor
@Observable
final class PlayerQoSReporter {
    var transientBannerMessage: String?
    var remoteCommandToastMessage: String?
    var lastVfsTelemetry: TvVfsTelemetry?

    var playbackPhase: PlaybackPhase = .idle
    var videoFormat: VideoFormat = .sdr
    var dynamicRangeState: VideoDynamicRangeState = .confirmed(.sdr) {
        didSet { hasExplicitDynamicRangeState = true }
    }
    var sourceDVProfile: Int?
    var dolbyVisionConversion: DolbyVisionConversion?
    var dolbyVisionFoldState: DolbyVisionFoldState?
    var videoRoute: VideoRoute = .none
    var audioDelivery: AudioDelivery = .none
    var sourceVideoCodecName: String?
    var sourceVideoWidth: Int32 = 0
    var sourceVideoHeight: Int32 = 0
    var sourceVideoFrameRate: Double?
    var activeVideoDecoder: String?
    var activeAudioDecoder: String?
    var activeUpscale: UpscaleStatus?
    var suggestsHDR10BaseLayer: Bool = false

    @ObservationIgnored weak var host: PlayerViewModel?
    @ObservationIgnored let comfort: ComfortPreferences
    @ObservationIgnored let transport: any PlayerTransportControlling

    @ObservationIgnored var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored var subtitleDelaySyncTask: Task<Void, Never>?
    @ObservationIgnored var subtitleDelaySyncDebounceNs: UInt64 = 700_000_000
    @ObservationIgnored var transientBannerTask: Task<Void, Never>?
    @ObservationIgnored var remoteCommandToastTask: Task<Void, Never>?
    @ObservationIgnored var nextEpisodePrewarmTask: Task<Void, Never>?
    @ObservationIgnored var prewarmedNextEpisodeURL: URL?
    @ObservationIgnored var prewarmedNextEpisodeItemId: String?
    @ObservationIgnored var prewarmedNextEpisodeSessionId: String?
    @ObservationIgnored var prewarmedNextEpisodeStreamToken: String?
    @ObservationIgnored var prewarmedNextEpisodeSession: TvPlaybackSession?
    @ObservationIgnored var prewarmedNextEpisodeSecretRegistered: Bool = false
    @ObservationIgnored var lastObservedPhase: PlaybackPhase = .idle
    @ObservationIgnored var lastReportedServerState: String?
    @ObservationIgnored var lastSyncedSubtitleDelayMs: Int?
    @ObservationIgnored var didObserveEndedSessionOnServer: Bool = false
    @ObservationIgnored var lastTelemetrySnapshot: LiveTelemetry?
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

    func configurePreviewStats(playbackPhase phase: PlaybackPhase) {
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
        currentPhase: PlaybackPhase = .idle,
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
            ?? PlaybackSyncTimingPolicy.clampSubtitleDelayMs(session.subtitleDelayMs ?? session.tracks?.subtitleDelayMs ?? 0)
    }

    func recordPlaybackPhaseTransition(
        from previousPhase: PlaybackPhase,
        to nextPhase: PlaybackPhase,
        isTransientTransition: Bool
    ) {
        stallCounter.recordTransition(
            from: Self.stallPhaseKind(for: previousPhase),
            to: Self.stallPhaseKind(for: nextPhase),
            suppressCounting: isTransientTransition
        )
    }

    nonisolated static func stallPhaseKind(for phase: PlaybackPhase) -> PlaybackStallPhaseKind {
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

    /// Actual mounted display dynamic range driven by AetherEngine's `$dynamicRangeState` (7.80.0+),
    /// with fallback to `videoFormat` when tests or previews populate `videoFormat` directly without a route.
    var effectiveDynamicRangeState: VideoDynamicRangeState {
        if hasExplicitDynamicRangeState {
            return dynamicRangeState
        }
        return .confirmed(videoFormat)
    }

    var effectiveOutputVideoFormat: VideoFormat {
        effectiveDynamicRangeState.videoFormat
    }

    var isProfile7FELActive: Bool {
        effectiveOutputVideoFormat == .dolbyVision && sourceDVProfile == 7 && dolbyVisionConversion == nil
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

    nonisolated static func nextEpisodePrewarmBudget(
        prewarmInfo: TvNextEpisodePrewarmInfo,
        fallbackCandidate: TvCandidateInfo?,
        availableMemoryBytes: UInt64 = DeviceHardwareCapabilities.availableMemoryBytes()
    ) -> Int {
        let effectiveSource = prewarmInfo.source
            ?? prewarmInfo.playbackSession?.selectedCandidate.source
            ?? fallbackCandidate?.source
        let effectiveTier = prewarmInfo.tier
            ?? prewarmInfo.playbackSession?.selectedCandidate.tier
            ?? fallbackCandidate?.tier
        return PlaybackPrewarmBudgetPolicy.nextEpisodeByteBudget(
            source: effectiveSource,
            tier: effectiveTier,
            availableMemoryBytes: availableMemoryBytes
        )
    }

    /// Evaluates 1 Hz engine diagnostics inside `@ObservationIgnored` storage and flips
    /// `@Observable suggestsHDR10BaseLayer` ONLY when crossing the threshold (`0 Hz` steady-state).
    func ingestDiagnosticsTelemetry(_ telemetry: LiveTelemetry?) {
        lastTelemetrySnapshot = telemetry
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
                    stallCount: stallCount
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
                handleNextEpisodePrewarm(prewarmInfo, client: client)
            }
            if overrideState == nil,
               !host.sessionController.isResolving,
               !host.sessionController.isSwitchingSource,
               let cmd = hb.pendingCommand {
                await handleHeartbeatPendingCommand(cmd, client: client, currentPosition: pos)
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
            if overrideState != "stopped",
               !completed,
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

    func handleNextEpisodePrewarm(_ prewarmInfo: TvNextEpisodePrewarmInfo, client: LunaCoreClient) {
        guard !Task.isCancelled,
              let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted else {
            return
        }
        if let fallbackNext = prewarmInfo.nextEpisode,
           let cur = host.sessionController.activeSession,
           cur.nextEpisode == nil {
            host.sessionController.activeSession = TvPlaybackSession(
                sessionId: cur.sessionId, streamToken: cur.streamToken, roomName: cur.roomName,
                hardwareProfile: cur.hardwareProfile, item: cur.item, selectedCandidate: cur.selectedCandidate,
                stream: cur.stream, tracks: cur.tracks, chapters: cur.chapters,
                subtitleDelayMs: cur.subtitleDelayMs, aetherConfig: cur.aetherConfig,
                heartbeatIntervalSeconds: cur.heartbeatIntervalSeconds, nextEpisode: fallbackNext
            )
        }
        let resolvedSessionId = prewarmInfo.sessionId ?? prewarmInfo.playbackSession?.sessionId
        let resolvedItemId = prewarmInfo.itemId
            ?? prewarmInfo.playbackSession?.item.itemId
            ?? prewarmInfo.nextEpisode?.itemId
            ?? host.sessionController.activeSession?.nextEpisode?.itemId
        if resolvedSessionId != nil || prewarmInfo.playbackSession != nil || (prewarmInfo.canClientPrewarmBytes == true && prewarmInfo.streamUrl != nil) {
            if let sid = resolvedSessionId {
                let previousSid = prewarmedNextEpisodeSessionId ?? prewarmedNextEpisodeSession?.sessionId
                if let previousSid, !previousSid.isEmpty, previousSid != sid {
                    PlayerResolvePipeline.stopSessionDetached(sessionId: previousSid, client: client)
                    prewarmedNextEpisodeSession = nil
                    let incomingToken = prewarmInfo.streamToken ?? prewarmInfo.playbackSession?.streamToken
                    if incomingToken == nil,
                       let oldTok = prewarmedNextEpisodeStreamToken,
                       oldTok.count >= 8,
                       prewarmedNextEpisodeSecretRegistered {
                        EngineLog.unregisterSecret(oldTok)
                        prewarmedNextEpisodeStreamToken = nil
                        prewarmedNextEpisodeSecretRegistered = false
                    }
                }
                prewarmedNextEpisodeSessionId = sid
            }
            if let resolvedItemId {
                prewarmedNextEpisodeItemId = resolvedItemId
            }
            if let session = prewarmInfo.playbackSession {
                prewarmedNextEpisodeSession = session
            }
            if let tok = prewarmInfo.streamToken ?? prewarmInfo.playbackSession?.streamToken, tok.count >= 8 {
                if prewarmedNextEpisodeStreamToken != tok || !prewarmedNextEpisodeSecretRegistered {
                    if let oldTok = prewarmedNextEpisodeStreamToken, oldTok.count >= 8, oldTok != tok, prewarmedNextEpisodeSecretRegistered {
                        EngineLog.unregisterSecret(oldTok)
                    }
                    _ = EngineLog.registerSecret(tok)
                    prewarmedNextEpisodeStreamToken = tok
                    prewarmedNextEpisodeSecretRegistered = true
                }
            }
        }
        if prewarmInfo.canClientPrewarmBytes == true,
           let relPath = prewarmInfo.streamUrl ?? prewarmInfo.playbackSession?.stream.url,
           let streamURL = client.buildAbsoluteURL(relPath),
           prewarmedNextEpisodeURL != streamURL {
            prewarmedNextEpisodeURL = streamURL
            let prewarmBudget = Self.nextEpisodePrewarmBudget(
                prewarmInfo: prewarmInfo,
                fallbackCandidate: host.sessionController.activeSession?.selectedCandidate
            )
            if prewarmBudget > 0 {
                let headers = client.streamHTTPHeaders(for: streamURL)
                nextEpisodePrewarmTask?.cancel()
                nextEpisodePrewarmTask = Task.detached(priority: .utility) {
                    guard !Task.isCancelled else { return }
                    if !AetherEngine.isPrewarmed(url: streamURL) {
                        _ = await AetherEngine.prewarm(url: streamURL, httpHeaders: headers, byteBudget: prewarmBudget)
                    }
                }
            }
        }
    }

    func handleHeartbeatPendingCommand(_ cmd: TvPendingCommand, client: LunaCoreClient?, currentPosition: Double) async {
        guard let host, !host.sessionController.isDismissing, !host.sessionController.isTeardownCompleted else { return }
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
            if !liveTracks.isEmpty { host.trackController.subtitleTracks = liveTracks }
            if let match = SmartTrackRuleEngine.selectBestSubtitleTrack(
                forLanguage: cmd.language,
                in: host.trackController.subtitleTracks
            ) {
                host.trackController.selectSubtitleManually(match.id)
                showRemoteCommandToast("Undertekst slått på fra iPhone")
            } else {
                showRemoteCommandToast("Ingen undertekster tilgjengelig")
            }
        default: break
        }
    }

    func consumePrewarmForNextEpisode(
        itemId: String,
        client: LunaCoreClient? = nil
    ) -> (matchedSessionId: String?, streamToken: String?, preparedSession: TvPlaybackSession?, secretRegistered: Bool) {
        let isMatch = prewarmedNextEpisodeItemId == itemId
        let existingSid = prewarmedNextEpisodeSessionId ?? prewarmedNextEpisodeSession?.sessionId
        let matched = isMatch ? existingSid : nil
        let prepared = isMatch ? prewarmedNextEpisodeSession : nil
        let token = prewarmedNextEpisodeStreamToken
        let secretRegistered = isMatch && prewarmedNextEpisodeSecretRegistered && (token?.count ?? 0) >= 8
        if !isMatch {
            if let existingSid, !existingSid.isEmpty,
               let stopClient = client ?? host?.sessionController.activeClient {
                PlayerResolvePipeline.stopSessionDetached(sessionId: existingSid, client: stopClient)
            }
            if prewarmedNextEpisodeSecretRegistered, let token, token.count >= 8 {
                EngineLog.unregisterSecret(token)
            }
        }
        nextEpisodePrewarmTask?.cancel(); nextEpisodePrewarmTask = nil
        prewarmedNextEpisodeURL = nil
        prewarmedNextEpisodeItemId = nil
        prewarmedNextEpisodeSessionId = nil
        prewarmedNextEpisodeStreamToken = nil
        prewarmedNextEpisodeSession = nil
        prewarmedNextEpisodeSecretRegistered = false
        return (matched, isMatch ? token : nil, prepared, secretRegistered)
    }

    func unregisterPrewarmSecretOnTeardown() {
        nextEpisodePrewarmTask?.cancel()
        nextEpisodePrewarmTask = nil
        if let nextTok = prewarmedNextEpisodeStreamToken, nextTok.count >= 8 {
            EngineLog.unregisterSecret(nextTok)
        }
        prewarmedNextEpisodeStreamToken = nil
        prewarmedNextEpisodeSecretRegistered = false
        prewarmedNextEpisodeURL = nil
        prewarmedNextEpisodeItemId = nil
        prewarmedNextEpisodeSessionId = nil
        prewarmedNextEpisodeSession = nil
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
        remoteCommandToastTask?.cancel(); remoteCommandToastTask = nil
        remoteCommandToastMessage = nil
        nextEpisodePrewarmTask?.cancel(); nextEpisodePrewarmTask = nil
    }
}
