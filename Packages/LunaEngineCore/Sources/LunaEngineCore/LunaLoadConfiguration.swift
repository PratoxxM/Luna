import Foundation

public enum LunaAudioCompressor: String, Equatable, Hashable, Sendable {
    case night
}

public struct LunaAudioShaping: Equatable, Hashable, Sendable {
    public var maxChannels: Int?
    public var dialogueGainDB: Double
    public var compressor: LunaAudioCompressor?
    public var loudnessTargetLUFS: Double?
    public var lfeMixDB: Double?
    public var binaural: Bool

    public init(
        maxChannels: Int? = nil,
        dialogueGainDB: Double = 0,
        compressor: LunaAudioCompressor? = nil,
        loudnessTargetLUFS: Double? = nil,
        lfeMixDB: Double? = nil,
        binaural: Bool = false
    ) {
        self.maxChannels = maxChannels
        self.dialogueGainDB = dialogueGainDB
        self.compressor = compressor
        self.loudnessTargetLUFS = loudnessTargetLUFS
        self.lfeMixDB = lfeMixDB
        self.binaural = binaural
    }
}

public enum LunaAudioBridgeMode: String, Equatable, Sendable {
    case surroundCompat
    case lossless
}

public enum LunaObjectAudioRendering: Equatable, Hashable, Sendable {
    case off
    case render(LunaSpatialSpeakerLayout)
    case apac(LunaSpatialSpeakerLayout)
    case lpcm(LunaSpatialSpeakerLayout)
}

public enum LunaDolbyVisionHandling: String, Equatable, Sendable {
    case automatic
    case baseLayerOnly
    case baseLayerOnlyForProfile7
}

public enum LunaDualLayerRoute: String, Equatable, Sendable {
    case softwareHost
    case avPlayerOutput
}

public enum LunaHDR10PlusHandling: String, CaseIterable, Equatable, Sendable {
    case keep
    case strip
}

public enum LunaUntaggedVideoColor: String, Equatable, Sendable {
    case standard
    case hdr10
    case hlg
}

public enum LunaInverseTelecineMode: String, Equatable, Sendable {
    case off
    case auto
}

public enum LunaEWALanczosFilter: String, CaseIterable, Hashable, Sendable {
    case ewaLanczos
    case ewaLanczosSharp
    case ewaLanczos4Sharpest
}

public struct LunaEWALanczosSettings: Hashable, Sendable {
    public var filter: LunaEWALanczosFilter
    public var antiringing: Float?
    public var sigmoid: Bool

    public init(
        filter: LunaEWALanczosFilter = .ewaLanczos,
        antiringing: Float? = nil,
        sigmoid: Bool = false
    ) {
        self.filter = filter
        self.antiringing = antiringing
        self.sigmoid = sigmoid
    }
}

public struct LunaSourceOpenPolicy: Equatable, Sendable {
    public let firstByteTimeout: TimeInterval
    public let sizeProbeTimeout: TimeInterval

    public init(firstByteTimeout: TimeInterval = 15, sizeProbeTimeout: TimeInterval = 25) {
        self.firstByteTimeout = firstByteTimeout
        self.sizeProbeTimeout = sizeProbeTimeout
    }
}

public struct LunaExternalSubtitleTrack: Equatable, Sendable {
    public let url: URL
    public let name: String?
    public let language: String?
    public let isForced: Bool
    public let isHearingImpaired: Bool
    public let isDefault: Bool
    public let httpHeaders: [String: String]?
    public let formatHint: String?
    public let sourceStreamIndex: Int32?

    public init(
        url: URL,
        name: String? = nil,
        language: String? = nil,
        isForced: Bool = false,
        isHearingImpaired: Bool = false,
        isDefault: Bool = false,
        httpHeaders: [String: String]? = nil,
        formatHint: String? = nil,
        sourceStreamIndex: Int32? = nil
    ) {
        self.url = url
        self.name = name
        self.language = language
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.isDefault = isDefault
        self.httpHeaders = httpHeaders
        self.formatHint = formatHint
        self.sourceStreamIndex = sourceStreamIndex
    }
}

public struct LunaPrewarmReport: Equatable, Sendable {
    public let retainedBytes: Int
    public let contentLength: Int64?
    public let declined: String?

    public var isWarm: Bool {
        retainedBytes > 0 && declined == nil
    }

    public init(retainedBytes: Int, contentLength: Int64? = nil, declined: String? = nil) {
        self.retainedBytes = retainedBytes
        self.contentLength = contentLength
        self.declined = declined
    }
}

public struct LunaScrubPreviewPlacement: Equatable, Sendable {
    public let actualSeconds: Double
    public let validRange: Range<Double>

    public init(actualSeconds: Double, validRange: Range<Double>) {
        self.actualSeconds = actualSeconds
        self.validRange = validRange
    }
}

public struct LunaLoadConfiguration: Equatable, Sendable {
    public var autoplay: Bool = true
    public var httpHeaders: [String: String] = [:]
    public var preferDualLayerDolbyVision: Bool = false
    public var foldsDolbyVisionFEL: Bool = false
    public var dolbyVisionHandling: LunaDolbyVisionHandling = .automatic
    public var dualLayerRoute: LunaDualLayerRoute = .softwareHost
    public var matchContentEnabled: Bool = true
    public var attemptsHDRMasterOnUnprovenPanel: Bool = false
    public var panelPresentsDolbyVision: Bool = false
    public var panelIsInHDRMode: Bool = false
    public var audioBridgeMode: LunaAudioBridgeMode = .surroundCompat
    public var audioDelaySeconds: Double = 0
    public var audioShaping: LunaAudioShaping = .init()
    public var objectAudioRendering: LunaObjectAudioRendering = .off
    public var preferredAudioLanguages: [String] = []
    public var preferredSubtitleLanguages: [String] = []
    public var skipsContainerAttachments: Bool = false
    public var readsContainerAttachmentsAtOpen: Bool = false
    public var generatesBackgroundScrubPreviews: Bool = false
    public var serveIFramePlaylist: Bool = false
    public var confirmAtmos: Bool = false
    public var maxConcurrentSourceRequests: Int?
    public var declaredDurationSeconds: Double?
    public var sharesSourceBytes: Bool = false
    public var untaggedVideoColor: LunaUntaggedVideoColor = .standard
    public var inverseTelecine: LunaInverseTelecineMode = .off
    public var upscalesLowResolutionVideo: Bool = false
    public var upscaleScaler: LunaUpscaleScaler = .automatic
    public var upscalesFullHDVideo: Bool = false
    public var ewaLanczos: LunaEWALanczosSettings?
    public var deinterlaceDecomb: Bool = false
    public var hdr10PlusHandling: LunaHDR10PlusHandling = .keep
    public var sourceOpenPolicy: LunaSourceOpenPolicy = .init()
    public var forwardBufferSegments: Int?
    public var sessionCacheByteBudget: Int?
    public var sessionCacheHardLimitBytes: Int?
    public var sessionCacheFreeReserveBytes: Int = 0
    public var progressiveSegmentDelivery: Bool = true
    public var externalSubtitles: [LunaExternalSubtitleTrack] = []
    public var retainsSessionCacheAfterStop: Bool = false
    public var preferHDR10PlusOverForcedDolbyVision: Bool = false
    public var recognizesBitmapSubtitleText: Bool = false
    public var sourceTailPrefetchBytes: Int?
    public var boundsResumedHeadFetch: Bool = false

    public init() {}
}
