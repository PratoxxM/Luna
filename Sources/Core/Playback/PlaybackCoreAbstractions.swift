import Foundation

/// Deterministic HDMI display-switch curtain gate evaluator.
///
/// Enforces Luna's cinema curtain invariant:
/// - Keep `ResolvingCurtainView` opaque until `hasFirstFrameReadyForDisplay && !isAwaitingDisplaySwitch`
/// - Force-unlock after `defaultFallbackTimeoutSeconds` (5.0 s) so a missed HDMI EDID notification never hangs black
public enum PlaybackCurtainWatchdog: Sendable {
    public static let defaultFallbackTimeoutSeconds: Double = 5.0
    public static let sourceSwitchFallbackTimeoutSeconds: Double = 2.5
    public static let heldStillFallbackTimeoutSeconds: Double = 1.8

    public static func effectiveFallbackTimeoutSeconds(
        isHoldingOutgoingPicture: Bool,
        heldPictureFrameWaitSeconds: Double,
        isSwitchingSource: Bool = false
    ) -> Double {
        let baseTimeout = isSwitchingSource ? sourceSwitchFallbackTimeoutSeconds : defaultFallbackTimeoutSeconds
        guard isHoldingOutgoingPicture,
              heldPictureFrameWaitSeconds.isFinite,
              heldPictureFrameWaitSeconds > 0 else {
            return baseTimeout
        }
        return min(baseTimeout, heldPictureFrameWaitSeconds)
    }

    public static func isPictureReadyForReveal(
        hasFatalError: Bool,
        isSwitchingSource: Bool,
        isResolving: Bool,
        isRestoringFromBackground: Bool,
        needsForegroundVideoRestore: Bool,
        firstFrameFallbackUnlocked: Bool,
        hasFirstFrameReadyForDisplay: Bool,
        isAwaitingDisplaySwitch: Bool,
        isReplacingSourceItem: Bool = false,
        isHoldingOutgoingPicture: Bool = false
    ) -> Bool {
        if hasFatalError {
            return false
        }
        if isRestoringFromBackground || needsForegroundVideoRestore {
            return false
        }
        if isHoldingOutgoingPicture {
            return true
        }
        if isSwitchingSource && !isReplacingSourceItem {
            return true
        }
        if isResolving {
            return false
        }
        if firstFrameFallbackUnlocked {
            return true
        }
        return hasFirstFrameReadyForDisplay && !isAwaitingDisplaySwitch
    }
}

/// Flicker-free `0-RTT` warm-start curtain presentation policy (`180 ms` pure-black grace).
///
/// - When launching a warm/prepared session (`prepareToken != nil` or `preparedSession != nil`)
///   without an active HDMI display-mode switch, holds pure `#000000` for up to `180 ms`:
///   if the first video frame is ready within `180 ms`, playback opens straight into video with
///   zero curtain flash; otherwise `ResolvingCurtainView` fades in smoothly (`0.22 s`).
/// - Cold starts and active HDMI mode switches (`isAwaitingDisplaySwitch == true`) present
///   `ResolvingCurtainView` immediately from `0 ms`.
public enum PlaybackCurtainPresentationPolicy: Sendable {
    public static let warmStartGraceNanoseconds: UInt64 = 180_000_000
    public static let curtainFadeInDurationSeconds: Double = 0.22
    public static let curtainEntranceFadeDurationSeconds: Double = 0.28
    public static let curtainExitFadeDurationSeconds: Double = 0.45
    public static let showsTechnicalSourcePill: Bool = false

    public static func statusLineText(
        resolveStageLabel: String,
        isResolving: Bool,
        isSwitchingSource: Bool,
        hasFirstFrameReadyForDisplay: Bool,
        isAwaitingDisplaySwitch: Bool,
        isRestoringFromBackground: Bool
    ) -> String {
        if isRestoringFromBackground {
            return isAwaitingDisplaySwitch ? "Tilpasser skjermen…" : "Gjenoppretter avspilling…"
        }
        if isSwitchingSource {
            let stage = resolveStageLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            return stage.isEmpty ? "Bytter utgave…" : stage
        }
        if !isResolving {
            if !hasFirstFrameReadyForDisplay { return "Klargjør første bilde…" }
            if isAwaitingDisplaySwitch { return "Tilpasser skjermen…" }
            return "Starter avspilling…"
        }
        let stage = resolveStageLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return stage.isEmpty ? "Klargjør avspilling…" : stage
    }

    public static func hasWarmPreparedSession(
        prepareToken: String?,
        hasPreparedSession: Bool
    ) -> Bool {
        if hasPreparedSession {
            return true
        }
        guard let trimmed = prepareToken?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !trimmed.isEmpty
    }

    public static func shouldHoldSilentBlackGrace(
        hasWarmPreparedSession: Bool,
        isAwaitingDisplaySwitch: Bool,
        isRestoringFromBackground: Bool = false,
        isSwitchingSource: Bool = false,
        graceElapsed: Bool
    ) -> Bool {
        guard hasWarmPreparedSession,
              !isAwaitingDisplaySwitch,
              !isRestoringFromBackground,
              !isSwitchingSource,
              !graceElapsed else {
            return false
        }
        return true
    }

    public static func shouldShowCurtainContent(
        hasWarmPreparedSession: Bool,
        isAwaitingDisplaySwitch: Bool,
        isRestoringFromBackground: Bool = false,
        isSwitchingSource: Bool = false,
        graceElapsed: Bool
    ) -> Bool {
        !shouldHoldSilentBlackGrace(
            hasWarmPreparedSession: hasWarmPreparedSession,
            isAwaitingDisplaySwitch: isAwaitingDisplaySwitch,
            isRestoringFromBackground: isRestoringFromBackground,
            isSwitchingSource: isSwitchingSource,
            graceElapsed: graceElapsed
        )
    }
}

public enum PlaybackErrorCategory: String, CaseIterable, Sendable, Equatable {
    case sourceOpenFailed
    case sourceRefused
    case sourceCertificateRejected
    case sourceFabricatesRanges
    case noPlayableTrackWithinBudget
    case vodSourceFailed
    case sourceRateLimited
    case audioBridgeProducedNoOutput
    case storageExhausted
    case dolbyVisionRequiresHardware
    case unknown
}

public enum PlaybackErrorGuidancePolicy: Sendable {
    public static func userMessage(
        category: PlaybackErrorCategory,
        underlyingCode: Int? = nil,
        ffmpegErrorCode: Int? = nil,
        rawMessage: String
    ) -> String {
        switch category {
        case .sourceOpenFailed:
            if underlyingCode == 401 {
                return "Strømmen utløp eller ble avvist (HTTP 401). Prøv igjen eller velg en annen utgave."
            }
            if underlyingCode == 403 {
                return "Ingen tilgang til videostrømmen (HTTP 403). Prøv igjen."
            }
            if underlyingCode == 404 {
                return "Fant ikke videostrømmen på serveren (HTTP 404). Prøv en annen utgave."
            }
            if let underlyingCode, underlyingCode != 0 {
                return "Kunne ikke åpne videostrømmen (kode \(underlyingCode)). Prøv igjen eller velg en annen utgave."
            }
            if let ffmpegErrorCode, ffmpegErrorCode != 0 {
                return "Kunne ikke åpne videostrømmen (kode \(ffmpegErrorCode)). Prøv igjen eller velg en annen utgave."
            }
            return "Kunne ikke åpne videostrømmen. Prøv igjen eller velg en annen utgave."
        case .sourceRefused:
            if underlyingCode == 401 {
                return "Strømmen utløp eller ble avvist (HTTP 401). Prøv igjen eller velg en annen utgave."
            }
            if underlyingCode == 403 {
                return "Ingen tilgang til videostrømmen (HTTP 403). Prøv igjen."
            }
            return "Videokilden avviste tilkoblingen. Prøv igjen eller velg en annen utgave."
        case .sourceCertificateRejected:
            return "TLS-sertifikatet for videostrømmen ble avvist. Sjekk sertifikatvalget under Innstillinger."
        case .sourceFabricatesRanges:
            return "Videokilden støtter ikke pålitelig spoling/byte-ranges. Prøv en annen utgave."
        case .noPlayableTrackWithinBudget:
            return "Ingen spillbart video- eller lydspor ble funnet innenfor strømmebudsjettet. Velg en annen utgave."
        case .vodSourceFailed:
            return "Videostrømmen fra serveren feilet under avspilling. Prøv igjen eller velg en annen utgave."
        case .sourceRateLimited:
            return "Videokilden begrenser forespørsler midlertidig (rate-limit). Vent litt eller velg en annen utgave."
        case .audioBridgeProducedNoOutput:
            return "Lydmotoren ga ingen lydutgang for dette sporet. Prøv et annet lydspor eller bytt høyttaleroppsett."
        case .storageExhausted:
            return "Lite ledig lagringsplass på Apple TV for videobuffer. Tøm hurtigbuffer i Innstillinger eller prøv en mindre utgave."
        case .dolbyVisionRequiresHardware:
            return "Denne Dolby Vision-strømmen krever maskinvaredekoding som ikke støttes på denne Apple TV-en. Velg en annen utgave."
        case .unknown:
            return LunaCopy.friendlyEngineErrorMessage(rawMessage)
        }
    }
}

public struct ActiveUpscaleSummaryInfo: Sendable, Equatable {
    public let sourceWidth: Int
    public let sourceHeight: Int
    public let targetWidth: Int
    public let targetHeight: Int
    public let scaler: UpscaleScalerPolicy
    public let mlScale: Double?
    public let isDegraded: Bool
    public let usesEWA: Bool

    public init(
        sourceWidth: Int,
        sourceHeight: Int,
        targetWidth: Int,
        targetHeight: Int,
        scaler: UpscaleScalerPolicy,
        mlScale: Double? = nil,
        isDegraded: Bool = false,
        usesEWA: Bool = false
    ) {
        self.sourceWidth = sourceWidth
        self.sourceHeight = sourceHeight
        self.targetWidth = targetWidth
        self.targetHeight = targetHeight
        self.scaler = scaler
        self.mlScale = mlScale
        self.isDegraded = isDegraded
        self.usesEWA = usesEWA
    }
}

public enum UpscaleSummaryFormatter: Sendable {
    public static func summary(
        activeUpscale: ActiveUpscaleSummaryInfo?,
        disabledReason: String?,
        lowResUpscaleMode: LowResUpscaleMode,
        upscalesFullHDVideo: Bool,
        isSDR: Bool,
        sourceVideoWidth: Int,
        sourceVideoHeight: Int
    ) -> String {
        let trimmedReason = disabledReason?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeReason = (trimmedReason?.isEmpty == false) ? trimmedReason : nil

        if let up = activeUpscale, activeReason == nil {
            let stageLabel: String
            switch up.scaler {
            case .lineArt:
                stageLabel = "Anime4K 2×"
            case .lanczos:
                stageLabel = up.usesEWA ? "EWA Lanczos" : "Lanczos-3"
            case .automatic:
                let lanczosLabel = up.usesEWA ? "EWA Lanczos" : "Lanczos-3"
                if let ml = up.mlScale, ml.isFinite, ml > 1.01 {
                    let factor: String
                    if ml == ml.rounded(), let intScale = Int(exactly: ml) {
                        factor = "\(intScale)×"
                    } else {
                        factor = "\(LunaCopy.formatDecimal(ml, decimals: 1))×"
                    }
                    stageLabel = up.isDegraded ? lanczosLabel : "ANE \(factor) + \(lanczosLabel)"
                } else {
                    stageLabel = lanczosLabel
                }
            }
            return "\(up.sourceWidth)×\(up.sourceHeight) → \(up.targetWidth)×\(up.targetHeight) (\(stageLabel))"
        }

        if lowResUpscaleMode == .off && !upscalesFullHDVideo {
            return "Nativ (Av)"
        }
        if let activeReason {
            return "Nativ (\(activeReason))"
        }
        if !isSDR {
            return "Nativ (HDR-fallback)"
        }
        if sourceVideoHeight >= 1440 || sourceVideoWidth >= 2560 {
            return "Nativ (4K-kilde)"
        }

        let isFullHD = sourceVideoHeight >= 1080 || sourceVideoWidth >= 1920
        let isSub1080p = (sourceVideoWidth > 0 || sourceVideoHeight > 0) && !isFullHD
        switch lowResUpscaleMode {
        case .animeLineArt:
            return "Nativ (Venter på ≤ 1080p SDR)"
        case .auto:
            if upscalesFullHDVideo {
                return "Nativ (Venter på ≤ 1080p SDR)"
            }
            return isFullHD ? "Nativ (1080p-oppskalering av)" : "Nativ (Venter på < 1080p SDR)"
        case .off:
            return isSub1080p ? "Nativ (< 1080p-oppskalering av)" : "Nativ (Venter på 1080p SDR)"
        }
    }
}

public enum PlaybackPrewarmBudgetPolicy: Sendable {
    public static func isFastLocalTier(source: String?, tier: String?) -> Bool {
        let sourceLower = (source ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if sourceLower.contains("easynews") {
            return false
        }
        let trimmedTier = tier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTierOrSource = (trimmedTier?.isEmpty == false ? trimmedTier : nil) ?? source ?? ""
        let tierLower = effectiveTierOrSource
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if tierLower.isEmpty {
            return true
        }
        return tierLower == "ssd" || tierLower == "nvme" || tierLower == "local"
    }

    public static func nextEpisodeByteBudget(
        source: String?,
        tier: String?,
        memoryProfile: DeviceMemoryProfile = DeviceMemoryProfile.current,
        availableMemoryBytes: UInt64 = DeviceHardwareCapabilities.availableMemoryBytes()
    ) -> Int {
        memoryProfile.prewarmByteBudget(
            availableMemoryBytes: availableMemoryBytes,
            isFastLocalTier: isFastLocalTier(source: source, tier: tier)
        )
    }
}

public enum AudioBinauralStatus: String, Equatable, Sendable {
    case inactive
    case active
    case suppressedByStereo
}

/// Pure-Swift resolution of headphone binaural spatialization vs explicit/auto Stereo 2.0.
public enum AudioBinauralPolicy: Sendable {
    public static func resolveStatus(
        isBinauralRouteActive: Bool,
        effectiveSpeakerLayout: String
    ) -> AudioBinauralStatus {
        guard isBinauralRouteActive else { return .inactive }
        if effectiveSpeakerLayout.trimmingCharacters(in: .whitespacesAndNewlines) == "2.0" {
            return .suppressedByStereo
        }
        return .active
    }

    public static func effectiveBinauralFlag(
        isBinauralRouteActive: Bool,
        effectiveSpeakerLayout: String
    ) -> Bool {
        resolveStatus(
            isBinauralRouteActive: isBinauralRouteActive,
            effectiveSpeakerLayout: effectiveSpeakerLayout
        ) == .active
    }

    public static func quickPanelNotice(for status: AudioBinauralStatus) -> String? {
        switch status {
        case .inactive:
            return nil
        case .active:
            return "Hodetelefoner · Binaural romlyd aktiv"
        case .suppressedByStereo:
            return "Hodetelefoner · Binaural av (Stereo 2.0 valgt)"
        }
    }
}

/// Pure-Swift `NerdHUDView` audio chain line formatter (mirroring `UpscaleSummaryFormatter`).
public enum AudioChainSummaryFormatter: Sendable {
    public static func summary(
        speakerLayoutOverride: SpeakerLayoutOverrideMode,
        sessionRoomAutoLayout: String,
        audioFormatBadge: String,
        audioDecoderLabel: String,
        audioEnhancement: AudioEnhancementMode,
        audioDelayDisplay: String?,
        binauralStatus: AudioBinauralStatus
    ) -> String {
        let setup: String = {
            switch speakerLayoutOverride {
            case .auto: return "Auto \(sessionRoomAutoLayout)"
            case .atmos512: return "5.1.2"
            case .atmos714: return "7.1.4"
            case .stereo: return "Stereo 2.0"
            }
        }()
        let formatPart: String = {
            if audioFormatBadge == setup || (audioFormatBadge == "Stereo 2.0" && setup == "Stereo 2.0") {
                return setup
            }
            if speakerLayoutOverride == .auto,
               audioFormatBadge.hasPrefix(sessionRoomAutoLayout) {
                return "Auto \(audioFormatBadge)"
            }
            if audioFormatBadge.hasPrefix(setup) {
                return audioFormatBadge
            }
            return "\(setup) · \(audioFormatBadge)"
        }()
        let binauralPart: String = {
            switch binauralStatus {
            case .inactive: return ""
            case .active: return " · Binaural"
            case .suppressedByStereo: return " · Binaural av (2.0)"
            }
        }()
        let modePart = audioEnhancement == .reference ? "" : " · \(audioEnhancement.displayTitle)"
        let delayPart = (audioDelayDisplay?.isEmpty == false) ? " · \(audioDelayDisplay!)" : ""
        return "\(formatPart) (\(audioDecoderLabel))\(binauralPart)\(modePart)\(delayPart)"
    }
}

/// Pure-Swift live `AVAudioSession` output route summary for `NerdHUDView`, surfacing
/// active output ports (e.g. `HDMI` vs `HDMI + AirPlay`), channel counts, and system rendering mode.
public enum AudioRouteDiagnosticFormatter: Sendable {
    public static func summary(
        portLabels: [String],
        outputChannels: Int,
        maxChannels: Int,
        renderingModeLabel: String?,
        isMultichannelReady: Bool
    ) -> String? {
        var uniquePorts: [String] = []
        for raw in portLabels {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !uniquePorts.contains(trimmed) {
                uniquePorts.append(trimmed)
            }
        }
        guard !uniquePorts.isEmpty else { return nil }
        var parts: [String] = [uniquePorts.joined(separator: " + ")]
        let cleanOut = max(0, outputChannels)
        let cleanMax = max(0, maxChannels)
        if cleanOut > 0 && cleanMax > cleanOut {
            parts.append("\(cleanOut)/\(cleanMax) ch")
        } else if max(cleanOut, cleanMax) > 0 {
            parts.append("\(max(cleanOut, cleanMax)) ch")
        }
        if !isMultichannelReady {
            parts.append("ikke flerkanal")
        } else if let mode = renderingModeLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !mode.isEmpty {
            parts.append(mode)
        }
        return parts.joined(separator: " · ")
    }
}

public enum PlaybackStallPhaseKind: Equatable, Sendable {
    case normal
    case loadingOrSeeking
    case rebuffering
    case stalled
}

/// Per-session playback stall episode counter deduplicating `.rebuffering` -> `.stalled`
/// and suppressing expected startup/seek/resolve/switch/restore transitions.
public struct PlaybackStallCounter: Equatable, Sendable {
    public private(set) var stallCount: Int = 0
    private var isStallEpisodeActive: Bool = false
    private var isLoadingOrSeekingRebuffer: Bool = false

    public init() {}

    public mutating func reset() {
        stallCount = 0
        isStallEpisodeActive = false
        isLoadingOrSeekingRebuffer = false
    }

    public mutating func recordTransition(
        from previous: PlaybackStallPhaseKind,
        to next: PlaybackStallPhaseKind,
        suppressCounting: Bool
    ) {
        if suppressCounting {
            switch next {
            case .normal, .loadingOrSeeking:
                isStallEpisodeActive = false
                isLoadingOrSeekingRebuffer = false
            case .stalled:
                isLoadingOrSeekingRebuffer = false
            case .rebuffering:
                break
            }
            return
        }

        switch next {
        case .stalled:
            isLoadingOrSeekingRebuffer = false
            if !isStallEpisodeActive {
                stallCount += 1
                isStallEpisodeActive = true
            }
        case .rebuffering:
            if previous == .loadingOrSeeking || isLoadingOrSeekingRebuffer {
                isLoadingOrSeekingRebuffer = true
            } else if !isStallEpisodeActive {
                stallCount += 1
                isStallEpisodeActive = true
            }
        case .normal, .loadingOrSeeking:
            isStallEpisodeActive = false
            isLoadingOrSeekingRebuffer = false
        }
    }
}
