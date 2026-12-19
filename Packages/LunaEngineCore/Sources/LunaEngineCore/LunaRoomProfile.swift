import Foundation

public enum LunaRoomKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case stua
    case kjellerstua
    case standard
}

public enum LunaRoomLockSelection: String, CaseIterable, Equatable, Hashable, Sendable {
    case auto
    case stua
    case kjellerstua
}

public enum LunaDualLayerPreference: String, CaseIterable, Equatable, Hashable, Sendable {
    case auto
    case forceOn
    case forceOff
}

public enum LunaSpeakerLayoutPreference: String, CaseIterable, Equatable, Hashable, Sendable {
    case auto
    case atmos512 = "5.1.2"
    case atmos714 = "7.1.4"
    case stereo = "2.0"
}

public struct LunaRoomVideoPolicy: Equatable, Hashable, Sendable {
    public var dolbyVisionHandling: LunaDolbyVisionHandling
    public var preferDualLayerDolbyVision: Bool
    public var foldsDolbyVisionFEL: Bool
    public var preferHDR10PlusOverForcedDolbyVision: Bool
    public var hdr10PlusHandling: LunaHDR10PlusHandling
    public var dualLayerRoute: LunaDualLayerRoute
    public var matchContentEnabled: Bool
    public var attemptsHDRMasterOnUnprovenPanel: Bool
    public var inverseTelecine: LunaInverseTelecineMode
    public var deinterlaceDecomb: Bool

    public init(
        dolbyVisionHandling: LunaDolbyVisionHandling,
        preferDualLayerDolbyVision: Bool,
        foldsDolbyVisionFEL: Bool,
        preferHDR10PlusOverForcedDolbyVision: Bool,
        hdr10PlusHandling: LunaHDR10PlusHandling,
        dualLayerRoute: LunaDualLayerRoute = .softwareHost,
        matchContentEnabled: Bool = true,
        attemptsHDRMasterOnUnprovenPanel: Bool = true,
        inverseTelecine: LunaInverseTelecineMode = .auto,
        deinterlaceDecomb: Bool = true
    ) {
        self.dolbyVisionHandling = dolbyVisionHandling
        self.preferDualLayerDolbyVision = preferDualLayerDolbyVision
        self.foldsDolbyVisionFEL = foldsDolbyVisionFEL
        self.preferHDR10PlusOverForcedDolbyVision = preferHDR10PlusOverForcedDolbyVision
        self.hdr10PlusHandling = hdr10PlusHandling
        self.dualLayerRoute = dualLayerRoute
        self.matchContentEnabled = matchContentEnabled
        self.attemptsHDRMasterOnUnprovenPanel = attemptsHDRMasterOnUnprovenPanel
        self.inverseTelecine = inverseTelecine
        self.deinterlaceDecomb = deinterlaceDecomb
    }
}

public struct LunaRoomAudioPolicy: Equatable, Hashable, Sendable {
    public var effectiveSpeakerLayout: String
    public var objectAudioRendering: LunaObjectAudioRendering
    public var audioShaping: LunaAudioShaping
    public var preservesAtmosWithShaping: Bool
    public var confirmAtmos: Bool

    public init(
        effectiveSpeakerLayout: String,
        objectAudioRendering: LunaObjectAudioRendering,
        audioShaping: LunaAudioShaping = .init(),
        preservesAtmosWithShaping: Bool = true,
        confirmAtmos: Bool = true
    ) {
        self.effectiveSpeakerLayout = effectiveSpeakerLayout
        self.objectAudioRendering = objectAudioRendering
        self.audioShaping = audioShaping
        self.preservesAtmosWithShaping = preservesAtmosWithShaping
        self.confirmAtmos = confirmAtmos
    }
}

public struct LunaRoomBufferPolicy: Equatable, Hashable, Sendable {
    /// 1 MiB tail-prefetch covers full MKV `Cues` tables in one round-trip even on long 4K remuxes.
    public static let defaultSourceTailPrefetchBytes: Int = 1_048_576
    public static let defaultBoundsResumedHeadFetch: Bool = true
    public static let defaultHardLimitSlackBytes: Int = 256 * 1_048_576
    public static let forwardBufferPressureThresholdBytes: UInt64 = 1_024 * 1_048_576
    public static let minimumUsableSessionCacheBytes: UInt64 = 64 * 1_048_576

    public var forwardBufferSegments: Int
    public var sessionCacheByteBudget: Int
    public var sessionCacheHardLimitBytes: Int?
    public var sessionCacheFreeReserveBytes: Int
    public var maxConcurrentSourceRequests: Int?
    public var firstByteTimeoutSeconds: TimeInterval
    public var sizeProbeTimeoutSeconds: TimeInterval
    public var sourceTailPrefetchBytes: Int
    public var boundsResumedHeadFetch: Bool
    public var progressiveSegmentDelivery: Bool
    public var retainsSessionCacheAfterStop: Bool

    public init(
        forwardBufferSegments: Int = 96,
        sessionCacheByteBudget: Int = 4 * 1_073_741_824,
        sessionCacheHardLimitBytes: Int? = 4 * 1_073_741_824,
        sessionCacheFreeReserveBytes: Int = 2 * 1_073_741_824,
        maxConcurrentSourceRequests: Int? = nil,
        firstByteTimeoutSeconds: TimeInterval = 15,
        sizeProbeTimeoutSeconds: TimeInterval = 25,
        sourceTailPrefetchBytes: Int = LunaRoomBufferPolicy.defaultSourceTailPrefetchBytes,
        boundsResumedHeadFetch: Bool = LunaRoomBufferPolicy.defaultBoundsResumedHeadFetch,
        progressiveSegmentDelivery: Bool = true,
        retainsSessionCacheAfterStop: Bool = false
    ) {
        self.forwardBufferSegments = forwardBufferSegments
        self.sessionCacheByteBudget = sessionCacheByteBudget
        self.sessionCacheHardLimitBytes = sessionCacheHardLimitBytes
        self.sessionCacheFreeReserveBytes = sessionCacheFreeReserveBytes
        self.maxConcurrentSourceRequests = maxConcurrentSourceRequests
        self.firstByteTimeoutSeconds = firstByteTimeoutSeconds
        self.sizeProbeTimeoutSeconds = sizeProbeTimeoutSeconds
        self.sourceTailPrefetchBytes = sourceTailPrefetchBytes
        self.boundsResumedHeadFetch = boundsResumedHeadFetch
        self.progressiveSegmentDelivery = progressiveSegmentDelivery
        self.retainsSessionCacheAfterStop = retainsSessionCacheAfterStop
    }
}

public struct LunaRoomProfile: Equatable, Hashable, Sendable {
    public let kind: LunaRoomKind
    public let displayName: String
    public let hardwareProfileID: String
    public let videoPolicy: LunaRoomVideoPolicy
    public let audioPolicy: LunaRoomAudioPolicy
    public let bufferPolicy: LunaRoomBufferPolicy
    public let subtitleCurve: LunaSubtitleLuminanceCurve

    public init(
        kind: LunaRoomKind,
        displayName: String,
        hardwareProfileID: String,
        videoPolicy: LunaRoomVideoPolicy,
        audioPolicy: LunaRoomAudioPolicy,
        bufferPolicy: LunaRoomBufferPolicy,
        subtitleCurve: LunaSubtitleLuminanceCurve
    ) {
        self.kind = kind
        self.displayName = displayName
        self.hardwareProfileID = hardwareProfileID
        self.videoPolicy = videoPolicy
        self.audioPolicy = audioPolicy
        self.bufferPolicy = bufferPolicy
        self.subtitleCurve = subtitleCurve
    }

    public static let stua = LunaRoomProfile(
        kind: .stua,
        displayName: "Stua",
        hardwareProfileID: "hdr10-512",
        videoPolicy: LunaRoomVideoPolicy(
            dolbyVisionHandling: .baseLayerOnly,
            preferDualLayerDolbyVision: false,
            foldsDolbyVisionFEL: false,
            preferHDR10PlusOverForcedDolbyVision: true,
            hdr10PlusHandling: .keep
        ),
        audioPolicy: LunaRoomAudioPolicy(
            effectiveSpeakerLayout: "5.1.2",
            objectAudioRendering: .render(.l512),
            audioShaping: .init(),
            preservesAtmosWithShaping: true,
            confirmAtmos: true
        ),
        bufferPolicy: LunaRoomBufferPolicy(),
        subtitleCurve: .stua
    )

    public static let kjellerstua = LunaRoomProfile(
        kind: .kjellerstua,
        displayName: "Kjellerstua",
        hardwareProfileID: "dv-fel-714",
        videoPolicy: LunaRoomVideoPolicy(
            dolbyVisionHandling: .automatic,
            preferDualLayerDolbyVision: true,
            foldsDolbyVisionFEL: true,
            preferHDR10PlusOverForcedDolbyVision: false,
            hdr10PlusHandling: .keep
        ),
        audioPolicy: LunaRoomAudioPolicy(
            effectiveSpeakerLayout: "7.1.4",
            objectAudioRendering: .render(.l714),
            audioShaping: .init(),
            preservesAtmosWithShaping: true,
            confirmAtmos: true
        ),
        bufferPolicy: LunaRoomBufferPolicy(),
        subtitleCurve: .kjellerstua
    )

    public static let standard = LunaRoomProfile(
        kind: .standard,
        displayName: "Standard",
        hardwareProfileID: "standard",
        videoPolicy: LunaRoomVideoPolicy(
            dolbyVisionHandling: .automatic,
            preferDualLayerDolbyVision: false,
            foldsDolbyVisionFEL: false,
            preferHDR10PlusOverForcedDolbyVision: false,
            hdr10PlusHandling: .keep
        ),
        audioPolicy: LunaRoomAudioPolicy(
            effectiveSpeakerLayout: "7.1.4",
            objectAudioRendering: .render(.l714),
            audioShaping: .init(),
            preservesAtmosWithShaping: true,
            confirmAtmos: true
        ),
        bufferPolicy: LunaRoomBufferPolicy(),
        subtitleCurve: .standard
    )

    public func apply(to config: inout LunaLoadConfiguration) {
        applyVideoAndAudio(to: &config)
        config.forwardBufferSegments = bufferPolicy.forwardBufferSegments
        config.sessionCacheByteBudget = bufferPolicy.sessionCacheByteBudget
        config.sessionCacheHardLimitBytes = bufferPolicy.sessionCacheHardLimitBytes
        config.sessionCacheFreeReserveBytes = bufferPolicy.sessionCacheFreeReserveBytes
        config.maxConcurrentSourceRequests = bufferPolicy.maxConcurrentSourceRequests
        config.sourceOpenPolicy = LunaSourceOpenPolicy(
            firstByteTimeout: bufferPolicy.firstByteTimeoutSeconds,
            sizeProbeTimeout: bufferPolicy.sizeProbeTimeoutSeconds
        )
        config.progressiveSegmentDelivery = bufferPolicy.progressiveSegmentDelivery
        config.retainsSessionCacheAfterStop = bufferPolicy.retainsSessionCacheAfterStop
        config.sourceTailPrefetchBytes = bufferPolicy.sourceTailPrefetchBytes
        config.boundsResumedHeadFetch = bufferPolicy.boundsResumedHeadFetch
    }

    /// Reapplies room video, audio, and 7.83.0 buffer levers on live reloads without
    /// clobbering `httpHeaders` or expanding previously sampled session cache budgets.
    public func applyReloadPolicies(to config: inout LunaLoadConfiguration) {
        applyVideoAndAudio(to: &config)
        config.sourceTailPrefetchBytes = bufferPolicy.sourceTailPrefetchBytes
        config.boundsResumedHeadFetch = bufferPolicy.boundsResumedHeadFetch
        let freshBudget = bufferPolicy.sessionCacheByteBudget
        config.sessionCacheByteBudget = config.sessionCacheByteBudget.map { min($0, freshBudget) } ?? freshBudget
        if config.sessionCacheByteBudget == 0 {
            config.sessionCacheHardLimitBytes = nil
        } else if let freshHard = bufferPolicy.sessionCacheHardLimitBytes {
            config.sessionCacheHardLimitBytes = config.sessionCacheHardLimitBytes.map { min($0, freshHard) } ?? freshHard
        }
        let freshSegments = bufferPolicy.forwardBufferSegments
        config.forwardBufferSegments = config.forwardBufferSegments.map { min($0, freshSegments) } ?? freshSegments
    }

    private func applyVideoAndAudio(to config: inout LunaLoadConfiguration) {
        config.dolbyVisionHandling = videoPolicy.dolbyVisionHandling
        config.preferDualLayerDolbyVision = videoPolicy.preferDualLayerDolbyVision
        config.foldsDolbyVisionFEL = videoPolicy.foldsDolbyVisionFEL
        config.preferHDR10PlusOverForcedDolbyVision = videoPolicy.preferHDR10PlusOverForcedDolbyVision
        config.hdr10PlusHandling = videoPolicy.hdr10PlusHandling
        config.dualLayerRoute = videoPolicy.dualLayerRoute
        config.deinterlaceDecomb = videoPolicy.deinterlaceDecomb
        config.objectAudioRendering = audioPolicy.objectAudioRendering
        config.audioShaping = audioPolicy.audioShaping
        config.confirmAtmos = audioPolicy.confirmAtmos
    }
}

public struct LunaRoomProfileInput: Equatable, Sendable {
    public var roomLock: LunaRoomLockSelection
    public var dualLayerPreference: LunaDualLayerPreference
    public var speakerLayoutPreference: LunaSpeakerLayoutPreference
    public var manualSpeakerLayoutOverride: String?
    public var displayCapabilities: LunaDisplayCapabilities?
    public var supportsAtmosAudio: Bool?
    public var maxAudioChannels: Int?
    public var sessionRoomName: String
    public var sessionHardwareProfile: String
    public var serverObjectAudioMode: String?
    public var serverObjectAudioLayout: String?
    public var serverPreferDualLayerDolbyVision: Bool
    public var serverFoldsDolbyVisionFEL: Bool
    public var serverDolbyVisionHandling: LunaDolbyVisionHandling
    public var allowsDualLayerDolbyVision: Bool
    public var allowsForcedDualLayerDolbyVision: Bool
    public var baseAudioShaping: LunaAudioShaping
    public var isBinauralRouteActive: Bool
    public var isFastLocalTier: Bool
    public var isSameOrigin: Bool
    public var serverMaxConcurrentSourceRequests: Int?
    public var availableMemoryBytes: UInt64
    public var maxSessionCacheByteBudget: Int
    public var sessionCacheFreeReserveBytes: Int
    public var sessionCacheMemoryReserveBytes: Int
    public var retainsSessionCacheAfterStop: Bool
    public var sourceTailPrefetchBytes: Int
    public var boundsResumedHeadFetch: Bool

    public init(
        roomLock: LunaRoomLockSelection = .auto,
        dualLayerPreference: LunaDualLayerPreference = .auto,
        speakerLayoutPreference: LunaSpeakerLayoutPreference = .auto,
        manualSpeakerLayoutOverride: String? = nil,
        displayCapabilities: LunaDisplayCapabilities? = nil,
        supportsAtmosAudio: Bool? = nil,
        maxAudioChannels: Int? = nil,
        sessionRoomName: String = "",
        sessionHardwareProfile: String = "",
        serverObjectAudioMode: String? = nil,
        serverObjectAudioLayout: String? = nil,
        serverPreferDualLayerDolbyVision: Bool = false,
        serverFoldsDolbyVisionFEL: Bool = true,
        serverDolbyVisionHandling: LunaDolbyVisionHandling = .automatic,
        allowsDualLayerDolbyVision: Bool = false,
        allowsForcedDualLayerDolbyVision: Bool = false,
        baseAudioShaping: LunaAudioShaping = .init(),
        isBinauralRouteActive: Bool = false,
        isFastLocalTier: Bool = true,
        isSameOrigin: Bool = true,
        serverMaxConcurrentSourceRequests: Int? = nil,
        availableMemoryBytes: UInt64 = 6 * 1_073_741_824,
        maxSessionCacheByteBudget: Int = 4 * 1_073_741_824,
        sessionCacheFreeReserveBytes: Int = 2 * 1_073_741_824,
        sessionCacheMemoryReserveBytes: Int = 1_024 * 1_048_576,
        retainsSessionCacheAfterStop: Bool = false,
        sourceTailPrefetchBytes: Int = LunaRoomBufferPolicy.defaultSourceTailPrefetchBytes,
        boundsResumedHeadFetch: Bool = LunaRoomBufferPolicy.defaultBoundsResumedHeadFetch
    ) {
        self.roomLock = roomLock
        self.dualLayerPreference = dualLayerPreference
        self.speakerLayoutPreference = speakerLayoutPreference
        self.manualSpeakerLayoutOverride = manualSpeakerLayoutOverride
        self.displayCapabilities = displayCapabilities
        self.supportsAtmosAudio = supportsAtmosAudio
        self.maxAudioChannels = maxAudioChannels
        self.sessionRoomName = sessionRoomName
        self.sessionHardwareProfile = sessionHardwareProfile
        self.serverObjectAudioMode = serverObjectAudioMode
        self.serverObjectAudioLayout = serverObjectAudioLayout
        self.serverPreferDualLayerDolbyVision = serverPreferDualLayerDolbyVision
        self.serverFoldsDolbyVisionFEL = serverFoldsDolbyVisionFEL
        self.serverDolbyVisionHandling = serverDolbyVisionHandling
        self.allowsDualLayerDolbyVision = allowsDualLayerDolbyVision
        self.allowsForcedDualLayerDolbyVision = allowsForcedDualLayerDolbyVision
        self.baseAudioShaping = baseAudioShaping
        self.isBinauralRouteActive = isBinauralRouteActive
        self.isFastLocalTier = isFastLocalTier
        self.isSameOrigin = isSameOrigin
        self.serverMaxConcurrentSourceRequests = serverMaxConcurrentSourceRequests
        self.availableMemoryBytes = availableMemoryBytes
        self.maxSessionCacheByteBudget = maxSessionCacheByteBudget
        self.sessionCacheFreeReserveBytes = sessionCacheFreeReserveBytes
        self.sessionCacheMemoryReserveBytes = sessionCacheMemoryReserveBytes
        self.retainsSessionCacheAfterStop = retainsSessionCacheAfterStop
        self.sourceTailPrefetchBytes = sourceTailPrefetchBytes
        self.boundsResumedHeadFetch = boundsResumedHeadFetch
    }
}

public enum LunaRoomProfileResolver: Sendable {
    public static func resolve(_ input: LunaRoomProfileInput) -> LunaRoomProfile {
        let baseProfile = resolveDisplayProfile(
            roomLock: input.roomLock,
            displayCapabilities: input.displayCapabilities,
            sessionRoomName: input.sessionRoomName,
            sessionHardwareProfile: input.sessionHardwareProfile
        )
        let videoPolicy = resolveVideoPolicy(base: baseProfile, input: input)
        let audioPolicy = resolveAudioPolicy(base: baseProfile, input: input)
        let bufferPolicy = resolveBufferPolicy(input: input)

        return LunaRoomProfile(
            kind: baseProfile.kind,
            displayName: baseProfile.displayName,
            hardwareProfileID: baseProfile.hardwareProfileID,
            videoPolicy: videoPolicy,
            audioPolicy: audioPolicy,
            bufferPolicy: bufferPolicy,
            subtitleCurve: baseProfile.subtitleCurve
        )
    }

    public static func resolveDisplayProfile(
        roomLock: LunaRoomLockSelection,
        displayCapabilities: LunaDisplayCapabilities?,
        sessionRoomName: String = "",
        sessionHardwareProfile: String = ""
    ) -> LunaRoomProfile {
        switch roomLock {
        case .stua:
            return .stua
        case .kjellerstua:
            return .kjellerstua
        case .auto:
            if let caps = displayCapabilities {
                if caps.supportsDolbyVision {
                    return .kjellerstua
                }
                let hasHDRWithoutDV = !caps.supportsDolbyVision
                    && (caps.supportsHDR || caps.supportsHDR10 || caps.supportsHLG)
                if hasHDRWithoutDV {
                    return .stua
                }
            }
            // Guard against transient tvOS background capability revocation when all HDMI booleans flip false.
            return fallbackProfile(
                sessionRoomName: sessionRoomName,
                sessionHardwareProfile: sessionHardwareProfile
            )
        }
    }

    private static func fallbackProfile(
        sessionRoomName: String,
        sessionHardwareProfile: String
    ) -> LunaRoomProfile {
        let profileNorm = sessionHardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if profileNorm == "hdr10-512" || profileNorm.contains("512") || profileNorm.contains("living") {
            return .stua
        }
        if profileNorm == "dv-fel-714" || profileNorm.contains("714") || profileNorm.contains("cinema") {
            return .kjellerstua
        }

        let roomNorm = sessionRoomName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if roomNorm.contains("stua") && !roomNorm.contains("kjeller") {
            return .stua
        }
        if roomNorm.contains("kjeller") {
            return .kjellerstua
        }
        return .standard
    }

    private static func resolveVideoPolicy(
        base: LunaRoomProfile,
        input: LunaRoomProfileInput
    ) -> LunaRoomVideoPolicy {
        var policy = base.videoPolicy
        let sessionProfile = input.sessionHardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        let overridesSessionToKjellerstua = (input.roomLock == .kjellerstua)
            || (input.roomLock == .auto
                && base.kind == .kjellerstua
                && sessionProfile != LunaRoomProfile.kjellerstua.hardwareProfileID)
        let panelBlocksDolbyVision = (base.videoPolicy.dolbyVisionHandling == .baseLayerOnly)

        if panelBlocksDolbyVision {
            policy.preferDualLayerDolbyVision = false
            policy.foldsDolbyVisionFEL = false
            policy.dolbyVisionHandling = .baseLayerOnly
            policy.hdr10PlusHandling = .keep
            return policy
        }

        switch input.dualLayerPreference {
        case .auto:
            policy.preferDualLayerDolbyVision =
                (overridesSessionToKjellerstua || input.serverPreferDualLayerDolbyVision)
                && input.allowsDualLayerDolbyVision
            policy.foldsDolbyVisionFEL =
                (overridesSessionToKjellerstua || input.serverFoldsDolbyVisionFEL)
                && input.allowsDualLayerDolbyVision
            policy.dolbyVisionHandling = (!overridesSessionToKjellerstua
                && input.serverDolbyVisionHandling != .automatic)
                ? input.serverDolbyVisionHandling
                : .automatic
            policy.hdr10PlusHandling = .keep
        case .forceOn:
            policy.preferDualLayerDolbyVision = input.allowsForcedDualLayerDolbyVision
            policy.foldsDolbyVisionFEL = input.allowsForcedDualLayerDolbyVision
            policy.dolbyVisionHandling = .automatic
            policy.hdr10PlusHandling = .keep
        case .forceOff:
            policy.preferDualLayerDolbyVision = false
            policy.foldsDolbyVisionFEL = false
            // Keep DV Profile 8.1 / Profile 5 playing in Dolby Vision when falling back from P7 FEL.
            policy.dolbyVisionHandling = .baseLayerOnlyForProfile7
            policy.hdr10PlusHandling = policy.preferHDR10PlusOverForcedDolbyVision ? .keep : .strip
        }
        return policy
    }

    private static func resolveAudioPolicy(
        base: LunaRoomProfile,
        input: LunaRoomProfileInput
    ) -> LunaRoomAudioPolicy {
        let effectiveLayout = resolveEffectiveSpeakerLayout(base: base, input: input)
        let rendering = resolveObjectAudioRendering(
            effectiveLayout: effectiveLayout,
            input: input
        )
        let isStereo = (effectiveLayout == "2.0")
        var shaping = input.baseAudioShaping
        if isStereo {
            shaping.maxChannels = 2
            shaping.binaural = false
            if shaping.lfeMixDB == nil {
                shaping.lfeMixDB = -6.0
            }
        } else {
            shaping.maxChannels = nil
            shaping.binaural = input.isBinauralRouteActive
        }

        return LunaRoomAudioPolicy(
            effectiveSpeakerLayout: effectiveLayout,
            objectAudioRendering: rendering,
            audioShaping: shaping,
            preservesAtmosWithShaping: !isStereo,
            confirmAtmos: true
        )
    }

    private static func resolveEffectiveSpeakerLayout(
        base: LunaRoomProfile,
        input: LunaRoomProfileInput
    ) -> String {
        switch input.speakerLayoutPreference {
        case .atmos512:
            return "5.1.2"
        case .atmos714:
            return "7.1.4"
        case .stereo:
            return "2.0"
        case .auto:
            break
        }

        if let manual = input.manualSpeakerLayoutOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !manual.isEmpty {
            return manual
        }

        switch input.roomLock {
        case .stua:
            return "5.1.2"
        case .kjellerstua:
            return "7.1.4"
        case .auto:
            break
        }

        let cfgLayout = (input.serverObjectAudioLayout ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cfgMode = (input.serverObjectAudioMode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasLiveAudioCap = input.supportsAtmosAudio != nil || (input.maxAudioChannels ?? 0) > 0
        if input.supportsAtmosAudio == false {
            return "2.0"
        }
        if let maxCh = input.maxAudioChannels, maxCh > 0, maxCh <= 6 {
            return "5.1.2"
        }
        if !hasLiveAudioCap && (cfgLayout == "2.0" || cfgMode == "off") {
            return "2.0"
        }

        let sessionProfile = input.sessionHardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasLive8ChAtmos = input.supportsAtmosAudio != false && (input.maxAudioChannels ?? 0) > 6
        let isBaseStale = (cfgLayout == "2.0" || cfgMode == "off")
        let isStale512 = hasLive8ChAtmos
            && cfgLayout == "5.1.2"
            && base.kind == .kjellerstua

        if input.displayCapabilities != nil {
            if !sessionProfile.isEmpty && base.hardwareProfileID != sessionProfile && base.kind != .standard {
                return base.audioPolicy.effectiveSpeakerLayout
            }
            return (isBaseStale || isStale512 || cfgLayout.isEmpty)
                ? base.audioPolicy.effectiveSpeakerLayout
                : cfgLayout
        }
        if !isBaseStale && !isStale512 && !cfgLayout.isEmpty {
            return cfgLayout
        }
        return base.audioPolicy.effectiveSpeakerLayout
    }

    private static func resolveObjectAudioRendering(
        effectiveLayout: String,
        input: LunaRoomProfileInput
    ) -> LunaObjectAudioRendering {
        if input.speakerLayoutPreference == .stereo || effectiveLayout == "2.0" {
            return .off
        }
        let targetLayout = mapSpeakerLayout(effectiveLayout)
        let cfgMode = (input.serverObjectAudioMode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch cfgMode {
        case "off" where input.speakerLayoutPreference == .auto && input.roomLock == .auto && effectiveLayout.isEmpty:
            return .off
        case "apac":
            return .apac(targetLayout)
        case "lpcm":
            return .lpcm(targetLayout)
        default:
            return .render(targetLayout)
        }
    }

    private static func resolveBufferPolicy(input: LunaRoomProfileInput) -> LunaRoomBufferPolicy {
        let forwardSegments = input.availableMemoryBytes >= LunaRoomBufferPolicy.forwardBufferPressureThresholdBytes
            ? 96
            : 48
        let reserve = UInt64(max(0, input.sessionCacheMemoryReserveBytes))
        let maxBudget = UInt64(max(0, input.maxSessionCacheByteBudget))
        let budget: Int = {
            guard input.availableMemoryBytes > reserve else { return 0 }
            let headroom = input.availableMemoryBytes - reserve
            guard headroom >= LunaRoomBufferPolicy.minimumUsableSessionCacheBytes else { return 0 }
            let bounded = min(maxBudget, headroom)
            return Int(min(bounded, UInt64(Int.max)))
        }()
        let hardLimit: Int? = {
            guard budget > 0 else { return nil }
            let clamped = min(
                Int64(min(maxBudget, UInt64(Int64.max))),
                Int64(budget) + Int64(LunaRoomBufferPolicy.defaultHardLimitSlackBytes)
            )
            return Int(clamping: clamped)
        }()
        let maxConcurrent: Int = {
            if let configured = input.serverMaxConcurrentSourceRequests, configured <= 1 {
                return max(1, configured)
            }
            let base = input.serverMaxConcurrentSourceRequests ?? 2
            if input.isFastLocalTier {
                return max(base, 8)
            }
            if input.isSameOrigin {
                return max(base, 4)
            }
            return base
        }()

        return LunaRoomBufferPolicy(
            forwardBufferSegments: forwardSegments,
            sessionCacheByteBudget: budget,
            sessionCacheHardLimitBytes: hardLimit,
            sessionCacheFreeReserveBytes: input.sessionCacheFreeReserveBytes,
            maxConcurrentSourceRequests: maxConcurrent,
            firstByteTimeoutSeconds: input.isFastLocalTier ? 15 : 28,
            sizeProbeTimeoutSeconds: input.isFastLocalTier ? 25 : 45,
            sourceTailPrefetchBytes: max(65_536, input.sourceTailPrefetchBytes),
            boundsResumedHeadFetch: input.boundsResumedHeadFetch,
            progressiveSegmentDelivery: true,
            retainsSessionCacheAfterStop: input.retainsSessionCacheAfterStop
        )
    }

    private static func mapSpeakerLayout(_ raw: String) -> LunaSpatialSpeakerLayout {
        switch raw {
        case "5.1.2": return .l512
        case "5.1.4": return .l514
        case "7.1.2": return .l712
        case "9.1.6": return .l916
        default: return .l714
        }
    }
}
