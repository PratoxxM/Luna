import Foundation

public enum LunaRoomKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case stua
    case kjellerstua
    case standard
    case mobileHeadphone
    case mobileSpeaker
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
    public var deinterlaceDecomb: Bool

    public init(
        dolbyVisionHandling: LunaDolbyVisionHandling,
        preferDualLayerDolbyVision: Bool,
        foldsDolbyVisionFEL: Bool,
        preferHDR10PlusOverForcedDolbyVision: Bool,
        hdr10PlusHandling: LunaHDR10PlusHandling,
        dualLayerRoute: LunaDualLayerRoute = .softwareHost,
        deinterlaceDecomb: Bool = true
    ) {
        self.dolbyVisionHandling = dolbyVisionHandling
        self.preferDualLayerDolbyVision = preferDualLayerDolbyVision
        self.foldsDolbyVisionFEL = foldsDolbyVisionFEL
        self.preferHDR10PlusOverForcedDolbyVision = preferHDR10PlusOverForcedDolbyVision
        self.hdr10PlusHandling = hdr10PlusHandling
        self.dualLayerRoute = dualLayerRoute
        self.deinterlaceDecomb = deinterlaceDecomb
    }
}

public struct LunaRoomAudioPolicy: Equatable, Hashable, Sendable {
    public var effectiveSpeakerLayout: String
    public var objectAudioRendering: LunaObjectAudioRendering
    public var audioShaping: LunaAudioShaping
    public var confirmAtmos: Bool

    public init(
        effectiveSpeakerLayout: String,
        objectAudioRendering: LunaObjectAudioRendering,
        audioShaping: LunaAudioShaping = .init(),
        confirmAtmos: Bool = true
    ) {
        self.effectiveSpeakerLayout = effectiveSpeakerLayout
        self.objectAudioRendering = objectAudioRendering
        self.audioShaping = audioShaping
        self.confirmAtmos = confirmAtmos
    }
}

public struct LunaRoomBufferPolicy: Equatable, Hashable, Sendable {
    /// 4 MiB tail-prefetch covers large MKV `Cues` tables (e.g. 4K remuxes) in one round-trip.
    public static let defaultSourceTailPrefetchBytes: Int = 4_194_304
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
            confirmAtmos: true
        ),
        bufferPolicy: LunaRoomBufferPolicy(),
        subtitleCurve: .standard
    )

    public static let mobileHeadphone = LunaRoomProfile(
        kind: .mobileHeadphone,
        displayName: "OLED · Binaural",
        hardwareProfileID: "mobile-oled-binaural",
        videoPolicy: LunaRoomVideoPolicy(
            dolbyVisionHandling: .baseLayerOnlyForProfile7,
            preferDualLayerDolbyVision: false,
            foldsDolbyVisionFEL: false,
            preferHDR10PlusOverForcedDolbyVision: false,
            hdr10PlusHandling: .strip
        ),
        audioPolicy: LunaRoomAudioPolicy(
            effectiveSpeakerLayout: "7.1.4",
            objectAudioRendering: .render(.l714),
            audioShaping: LunaAudioShaping(binaural: true),
            confirmAtmos: false
        ),
        bufferPolicy: LunaRoomBufferPolicy(),
        subtitleCurve: .standard
    )

    public static let mobileSpeaker = LunaRoomProfile(
        kind: .mobileSpeaker,
        displayName: "OLED · Høyttaler",
        hardwareProfileID: "mobile-oled-binaural",
        videoPolicy: LunaRoomVideoPolicy(
            dolbyVisionHandling: .baseLayerOnlyForProfile7,
            preferDualLayerDolbyVision: false,
            foldsDolbyVisionFEL: false,
            preferHDR10PlusOverForcedDolbyVision: false,
            hdr10PlusHandling: .strip
        ),
        audioPolicy: LunaRoomAudioPolicy(
            effectiveSpeakerLayout: "2.0",
            objectAudioRendering: .off,
            audioShaping: LunaAudioShaping(maxChannels: 2, lfeMixDB: -6.0, binaural: false),
            confirmAtmos: false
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
    public var serverPreferDualLayerDolbyVision: Bool?
    public var serverFoldsDolbyVisionFEL: Bool?
    public var serverDolbyVisionHandling: LunaDolbyVisionHandling?
    public var serverPreferHDR10PlusOverForcedDolbyVision: Bool?
    public var serverHDR10PlusHandling: LunaHDR10PlusHandling?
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
        serverPreferDualLayerDolbyVision: Bool? = nil,
        serverFoldsDolbyVisionFEL: Bool? = nil,
        serverDolbyVisionHandling: LunaDolbyVisionHandling? = nil,
        serverPreferHDR10PlusOverForcedDolbyVision: Bool? = nil,
        serverHDR10PlusHandling: LunaHDR10PlusHandling? = nil,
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
        self.serverPreferHDR10PlusOverForcedDolbyVision = serverPreferHDR10PlusOverForcedDolbyVision
        self.serverHDR10PlusHandling = serverHDR10PlusHandling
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
