import Foundation

/// Identifies which bottom-right series continuity overlay is currently visible on screen
/// so `SubtitleOverlayLayout` and 1-click Siri Remote focus transitions stay deterministic.
public enum ActiveSeriesOverlayKind: String, CaseIterable, Equatable, Sendable {
    case none
    case skipPrompt
    case nextEpisodeCard

    public static func resolve(
        showNextEpisodeCard: Bool,
        hasActivePostCreditsSkip: Bool,
        isResting: Bool
    ) -> ActiveSeriesOverlayKind {
        guard !isResting else { return .none }
        if showNextEpisodeCard {
            return .nextEpisodeCard
        }
        if hasActivePostCreditsSkip {
            return .skipPrompt
        }
        return .none
    }
}

public enum SeriesPromptControl: String, Hashable, Equatable, Sendable {
    case restartFromBeginning
    case skipToPostCredits
    case playNext
    case dismissNext
}

public enum SeriesPromptMoveDirection: Equatable, Sendable {
    case up
    case down
    case left
    case right
}

public enum SeriesPromptMoveOutcome: Equatable, Sendable {
    case focusControl(SeriesPromptControl)
    case silentReturnToCanvas(dismissResumeBanner: Bool)
    case focusQuickActions(dismissResumeBanner: Bool)
    case seekRelativeAndReturnToCanvas(seconds: Double, dismissResumeBanner: Bool)
    case noOp
}

/// Pure, platform-independent navigation, 1-click auto-focus, and `10 s` countdown rules
/// for `SeriesFlowOverlays` (tested natively on both Linux `LunaCore` and tvOS).
public enum SeriesFlowPolicy: Sendable {
    public static let nextEpisodeCountdownStartSeconds: Int = 10

    /// Deterministic Siri Remote directional matrix for all controls in `SeriesFlowOverlays`.
    public static func resolveMove(
        from control: SeriesPromptControl,
        direction: SeriesPromptMoveDirection,
        hasActiveResumeBanner: Bool = false,
        skipStepSeconds: Double = 10
    ) -> SeriesPromptMoveOutcome {
        let step = (skipStepSeconds.isFinite && skipStepSeconds > 0) ? skipStepSeconds : 10
        switch control {
        case .playNext:
            switch direction {
            case .right:
                return .focusControl(.dismissNext)
            case .left:
                return .seekRelativeAndReturnToCanvas(seconds: -step, dismissResumeBanner: false)
            case .up:
                return .silentReturnToCanvas(dismissResumeBanner: false)
            case .down:
                return .focusQuickActions(dismissResumeBanner: false)
            }

        case .dismissNext:
            switch direction {
            case .left:
                return .focusControl(.playNext)
            case .right:
                return .noOp
            case .up:
                return .silentReturnToCanvas(dismissResumeBanner: false)
            case .down:
                return .focusQuickActions(dismissResumeBanner: false)
            }

        case .skipToPostCredits:
            switch direction {
            case .left:
                return .seekRelativeAndReturnToCanvas(seconds: -step, dismissResumeBanner: hasActiveResumeBanner)
            case .right:
                return .seekRelativeAndReturnToCanvas(seconds: step, dismissResumeBanner: hasActiveResumeBanner)
            case .up:
                return .silentReturnToCanvas(dismissResumeBanner: false)
            case .down:
                return .focusQuickActions(dismissResumeBanner: hasActiveResumeBanner)
            }

        case .restartFromBeginning:
            switch direction {
            case .up:
                return .noOp
            case .down:
                return .silentReturnToCanvas(dismissResumeBanner: false)
            case .left:
                return .seekRelativeAndReturnToCanvas(seconds: -step, dismissResumeBanner: true)
            case .right:
                return .seekRelativeAndReturnToCanvas(seconds: step, dismissResumeBanner: true)
            }
        }
    }

    /// Evaluates whether a newly revealed bottom-right series card should automatically claim
    /// Siri Remote focus for 1-click Center activation.
    ///
    /// Note: The top `Start på nytt` resume banner is intentionally excluded so clicking Center
    /// immediately after resuming pauses video rather than rewinding to `00:00`.
    public static func autoFocusTargetOnOverlayTransition(
        previousKind: ActiveSeriesOverlayKind,
        newKind: ActiveSeriesOverlayKind,
        isPlaying: Bool,
        isBottomBarVisible: Bool,
        isResting: Bool,
        isQuickPanelOpen: Bool,
        isQuickActionsModeActive: Bool,
        isScrubbing: Bool
    ) -> SeriesPromptControl? {
        guard newKind != .none,
              newKind != previousKind,
              isPlaying,
              !isBottomBarVisible,
              !isResting,
              !isQuickPanelOpen,
              !isQuickActionsModeActive,
              !isScrubbing else {
            return nil
        }
        switch newKind {
        case .skipPrompt:
            return .skipToPostCredits
        case .nextEpisodeCard:
            return .playNext
        case .none:
            return nil
        }
    }

    fileprivate static func shouldFreezeCountdown(
        isPlaying: Bool,
        isQuickPanelOpen: Bool,
        isScrubbing: Bool,
        isQuickActionsModeActive: Bool
    ) -> Bool {
        !isPlaying || isQuickPanelOpen || isScrubbing || isQuickActionsModeActive
    }

    public static func primaryNextButtonTitle(
        autoPlayEnabled: Bool,
        remainingSeconds: Int?
    ) -> String {
        if autoPlayEnabled, let secs = remainingSeconds, secs > 0 {
            return "Spill nå · \(secs) s"
        }
        return "Spill nå"
    }

    public static func nextEpisodeCountdownFillProgress(
        autoPlayEnabled: Bool,
        remainingSeconds: Int?,
        totalSeconds: Int = nextEpisodeCountdownStartSeconds
    ) -> Double {
        guard autoPlayEnabled, let remainingSeconds, totalSeconds > 0 else {
            return 0
        }
        let clampedRemaining = max(0, min(totalSeconds, remainingSeconds))
        return Double(totalSeconds - clampedRemaining) / Double(totalSeconds)
    }

    /// Ensures EOF (`playbackPhase == .ended`) respects an explicit `Skjul` or `Menu` dismissal
    /// of the `Neste episode` card for the active session, closing cleanly instead of forcing a jump.
    public static func shouldAutoPlayNextEpisodeOnEnded(
        autoPlayEnabled: Bool,
        hasNextEpisode: Bool,
        activeSessionID: String?,
        dismissedNextForSessionID: String?
    ) -> Bool {
        guard autoPlayEnabled, hasNextEpisode else { return false }
        if let sid = activeSessionID, !sid.isEmpty, dismissedNextForSessionID == sid {
            return false
        }
        return true
    }
}

/// Isolated `10 → 0 s` countdown state machine for `Neste episode`.
public struct NextEpisodeCountdownState: Equatable, Sendable {
    public private(set) var remainingSeconds: Int?
    public private(set) var didTriggerAutoAdvance: Bool = false
    public private(set) var isCancelledForSession: Bool = false

    public init(
        remainingSeconds: Int? = nil,
        didTriggerAutoAdvance: Bool = false,
        isCancelledForSession: Bool = false
    ) {
        self.remainingSeconds = remainingSeconds
        self.didTriggerAutoAdvance = didTriggerAutoAdvance
        self.isCancelledForSession = isCancelledForSession
    }

    public mutating func beginIfNeeded(
        autoPlayEnabled: Bool,
        startSeconds: Int = SeriesFlowPolicy.nextEpisodeCountdownStartSeconds
    ) {
        guard autoPlayEnabled, !isCancelledForSession, !didTriggerAutoAdvance else {
            if !autoPlayEnabled {
                remainingSeconds = nil
            }
            return
        }
        if remainingSeconds == nil {
            remainingSeconds = max(1, startSeconds)
        }
    }

    public mutating func hideWithoutCancellingSession() {
        remainingSeconds = nil
    }

    public mutating func cancelForSession() {
        remainingSeconds = nil
        isCancelledForSession = true
    }

    public mutating func resetForNewSession() {
        remainingSeconds = nil
        didTriggerAutoAdvance = false
        isCancelledForSession = false
    }

    /// Advances the countdown by 1 second unless frozen or cancelled.
    /// Returns `true` **at most once** when the countdown reaches `0` and should trigger `playNextEpisode`.
    public mutating func tickOneSecond(
        autoPlayEnabled: Bool,
        isPlaying: Bool,
        isQuickPanelOpen: Bool,
        isScrubbing: Bool,
        isQuickActionsModeActive: Bool,
        isSwitchingSource: Bool
    ) -> Bool {
        guard autoPlayEnabled, !isCancelledForSession, !didTriggerAutoAdvance else {
            if !autoPlayEnabled {
                remainingSeconds = nil
            }
            return false
        }
        guard !SeriesFlowPolicy.shouldFreezeCountdown(
            isPlaying: isPlaying,
            isQuickPanelOpen: isQuickPanelOpen,
            isScrubbing: isScrubbing,
            isQuickActionsModeActive: isQuickActionsModeActive
        ), !isSwitchingSource else {
            return false
        }
        guard let current = remainingSeconds else {
            return false
        }
        let next = current - 1
        if next <= 0 {
            remainingSeconds = 0
            didTriggerAutoAdvance = true
            return true
        }
        remainingSeconds = next
        return false
    }
}

public enum NextEpisodeDynamicRange: String, Equatable, Sendable {
    case sdr
    case hdr10
    case hlg
    case dolbyVision
}

/// Pure HDMI display-mode continuity rule for 0-RTT episode transitions (`±0.05 fps`
/// and matching dynamic range bypasses redundant display-switch curtain waiting).
public enum NextEpisodeDisplayContinuityPolicy: Sendable {
    private static let maxFrameRateDeltaFPS: Double = 0.05
    private static let frameRateComparisonEpsilonFPS: Double = 1e-6

    public static func dynamicRange(
        videoRangeType: String?,
        dvProfile: Int?,
        hdr10Plus: Bool? = nil,
        dolbyVisionBaseLayerOnly: Bool = false
    ) -> NextEpisodeDynamicRange? {
        let raw = (videoRangeType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if dvProfile != nil || raw.contains("dv") || raw.contains("dolby") || raw.contains("dovi") {
            if dolbyVisionBaseLayerOnly && dvProfile != 5 {
                return .hdr10
            }
            return .dolbyVision
        }
        if hdr10Plus == true || raw.contains("hdr10") || raw.contains("pq") || raw == "hdr" {
            return .hdr10
        }
        if raw.contains("hlg") {
            return .hlg
        }
        if raw == "sdr" {
            return .sdr
        }
        return nil
    }

    public static func resolvedDynamicRange(
        for session: TvPlaybackSession,
        forceDolbyVisionBaseLayerOnly: Bool = false
    ) -> NextEpisodeDynamicRange? {
        let baseLayerOnly = forceDolbyVisionBaseLayerOnly
            || session.aetherConfig.dolbyVisionHandling == "baseLayerOnly"
            || session.hardwareProfile == HardwareProfilePreset.hdr10512.rawValue
        if let video = session.tracks?.video,
           let fromTrack = dynamicRange(
               videoRangeType: video.videoRangeType,
               dvProfile: video.dvProfile,
               hdr10Plus: video.hdr10Plus,
               dolbyVisionBaseLayerOnly: baseLayerOnly
           ) {
            return fromTrack
        }
        return dynamicRange(
            videoRangeType: session.selectedCandidate.videoRangeType,
            dvProfile: session.selectedCandidate.dvProfile,
            hdr10Plus: nil,
            dolbyVisionBaseLayerOnly: baseLayerOnly
        )
    }

    public static func shouldPreserveDisplayMode(
        outgoingDynamicRange: NextEpisodeDynamicRange?,
        outgoingFrameRate: Double?,
        incomingSession: TvPlaybackSession,
        forceDolbyVisionBaseLayerOnly: Bool = false
    ) -> Bool {
        guard let outRange = outgoingDynamicRange,
              let outFps = outgoingFrameRate,
              outFps.isFinite, outFps > 0,
              let inRange = resolvedDynamicRange(
                  for: incomingSession,
                  forceDolbyVisionBaseLayerOnly: forceDolbyVisionBaseLayerOnly
              ),
              let inFps = incomingSession.tracks?.video?.frameRate,
              inFps.isFinite, inFps > 0 else {
            return false
        }
        return outRange == inRange && abs(outFps - inFps) <= maxFrameRateDeltaFPS + frameRateComparisonEpsilonFPS
    }

    /// Continuity check for switching editions within the same movie/episode on A19/HDMI 2.1:
    /// when `resetDisplayCriteria: false` preserved the panel mode and both editions share the same
    /// effective dynamic range (and matching frame rate when probed), skip redundant display-switch holds.
    public static func shouldPreserveDisplayModeForSourceSwitch(
        outgoingDynamicRange: NextEpisodeDynamicRange?,
        outgoingFrameRate: Double?,
        incomingSession: TvPlaybackSession,
        forceDolbyVisionBaseLayerOnly: Bool = false
    ) -> Bool {
        guard let outRange = outgoingDynamicRange,
              let inRange = resolvedDynamicRange(
                  for: incomingSession,
                  forceDolbyVisionBaseLayerOnly: forceDolbyVisionBaseLayerOnly
              ),
              outRange == inRange else {
            return false
        }
        if let outFps = outgoingFrameRate, outFps.isFinite, outFps > 0,
           let inFps = incomingSession.tracks?.video?.frameRate, inFps.isFinite, inFps > 0 {
            return abs(outFps - inFps) <= maxFrameRateDeltaFPS + frameRateComparisonEpsilonFPS
        }
        return true
    }
}
