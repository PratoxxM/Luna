import Foundation

public struct LunaDisplayCapabilities: Sendable, Equatable {
    public let supportsHDR: Bool
    public let supportsDolbyVision: Bool
    public let supportsHDR10: Bool
    public let supportsHLG: Bool

    public static let sdrOnly = LunaDisplayCapabilities(
        supportsHDR: false,
        supportsDolbyVision: false,
        supportsHDR10: false,
        supportsHLG: false
    )

    public init(
        supportsHDR: Bool,
        supportsDolbyVision: Bool,
        supportsHDR10: Bool,
        supportsHLG: Bool
    ) {
        self.supportsHDR = supportsHDR
        self.supportsDolbyVision = supportsDolbyVision
        self.supportsHDR10 = supportsHDR10
        self.supportsHLG = supportsHLG
    }
}

public enum LunaPlaybackState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case seeking
    case ended
    case error(String)
}

public enum LunaPlaybackPhase: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case seeking
    case rebuffering
    case stalled(reconnecting: Bool)
    case ended
    case error(String)
}

public enum LunaVideoFormat: String, CaseIterable, Equatable, Sendable {
    case sdr
    case hdr10
    case hdr10Plus
    case dolbyVision
    case hlg
}

public enum LunaDynamicRangeState: Equatable, Sendable {
    case confirmed(LunaVideoFormat)
    case unconfirmedSent(LunaVideoFormat)

    public var videoFormat: LunaVideoFormat {
        switch self {
        case .confirmed(let format), .unconfirmedSent(let format):
            return format
        }
    }

    public var isConfirmed: Bool {
        if case .confirmed = self {
            return true
        }
        return false
    }
}

public enum LunaDolbyVisionConversion: Equatable, Sendable {
    case profile7ToProfile81
}

public enum LunaDolbyVisionFoldState: Equatable, Sendable {
    case notBuilt
    case notApplicable
    case off
    case active
    case paused
    case failed
}

public enum LunaVideoRoute: String, Equatable, Sendable {
    case none
    case loopback
    case remoteBypass
    case software
    case audio
}

public enum LunaAudioDelivery: String, Equatable, Sendable {
    case none
    case noAudioInSource
    case streamCopy
    case bridged
    case decoded
    case droppedNoPipeline
    case playerManaged
}

public enum LunaPlaybackErrorKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case sourceOpenFailed
    case sourceRefused
    case sourceCertificateRejected
    case sourceFabricatesRanges
    case noPlayableTrackWithinBudget
    case vodSourceFailed
    case softwarePipelineFailed
    case sourceRateLimited
    case audioBridgeProducedNoOutput
    case storageExhausted
    case dolbyVisionRequiresHardware
    case unknown
}

public struct LunaPlaybackErrorInfo: Sendable, Equatable {
    public let kind: LunaPlaybackErrorKind
    public let underlyingCode: Int?
    public let ffmpegErrorCode: Int?
    public let message: String

    public init(
        kind: LunaPlaybackErrorKind,
        underlyingCode: Int? = nil,
        ffmpegErrorCode: Int? = nil,
        message: String
    ) {
        self.kind = kind
        self.underlyingCode = underlyingCode
        self.ffmpegErrorCode = ffmpegErrorCode
        self.message = message
    }
}

public struct LunaStartupProgress: Sendable, Equatable {
    public let fraction: Double
    public let isComplete: Bool

    public init(fraction: Double, isComplete: Bool) {
        self.fraction = fraction
        self.isComplete = isComplete
    }
}

public enum LunaUpscaleScaler: String, CaseIterable, Hashable, Sendable {
    case automatic
    case lineArt
    case lanczos
}

public struct LunaUpscaleStatus: Sendable, Equatable {
    public let sourceWidth: Int
    public let sourceHeight: Int
    public let targetWidth: Int
    public let targetHeight: Int
    public let mlScale: Double?
    public let disabledReason: String?
    public let isDegraded: Bool
    public let scaler: LunaUpscaleScaler
    public let usesEWA: Bool

    public init(
        sourceWidth: Int,
        sourceHeight: Int,
        targetWidth: Int,
        targetHeight: Int,
        mlScale: Double? = nil,
        disabledReason: String? = nil,
        isDegraded: Bool = false,
        scaler: LunaUpscaleScaler = .automatic,
        usesEWA: Bool = false
    ) {
        self.sourceWidth = sourceWidth
        self.sourceHeight = sourceHeight
        self.targetWidth = targetWidth
        self.targetHeight = targetHeight
        self.mlScale = mlScale
        self.disabledReason = disabledReason
        self.isDegraded = isDegraded
        self.scaler = scaler
        self.usesEWA = usesEWA
    }
}

public enum LunaSpatialSpeakerLayout: String, CaseIterable, Equatable, Hashable, Sendable {
    case l512 = "5.1.2"
    case l514 = "5.1.4"
    case l712 = "7.1.2"
    case l714 = "7.1.4"
    case l916 = "9.1.6"
}

public struct LunaObjectAudioActivity: Equatable, Sendable {
    public let layout: LunaSpatialSpeakerLayout
    public let objects: Int
    public let activeObjects: Int
    public let elevatedObjects: Int

    public init(
        layout: LunaSpatialSpeakerLayout,
        objects: Int,
        activeObjects: Int,
        elevatedObjects: Int
    ) {
        self.layout = layout
        self.objects = objects
        self.activeObjects = activeObjects
        self.elevatedObjects = elevatedObjects
    }
}

public struct LunaTelemetrySnapshot: Equatable, Sendable {
    public let observedFps: Double?
    public let droppedFrameCount: Int?
    public let instantBitrateMbps: Double?
    public let averageBitrateMbps: Double?
    public let networkThroughputMbps: Double?
    public let forwardBufferSeconds: Double?
    public let readerWindowAheadBytes: Int64?
    public let rssMb: Int
    public let objectAudio: LunaObjectAudioActivity?

    public init(
        observedFps: Double? = nil,
        droppedFrameCount: Int? = nil,
        instantBitrateMbps: Double? = nil,
        averageBitrateMbps: Double? = nil,
        networkThroughputMbps: Double? = nil,
        forwardBufferSeconds: Double? = nil,
        readerWindowAheadBytes: Int64? = nil,
        rssMb: Int = 0,
        objectAudio: LunaObjectAudioActivity? = nil
    ) {
        self.observedFps = observedFps
        self.droppedFrameCount = droppedFrameCount
        self.instantBitrateMbps = instantBitrateMbps
        self.averageBitrateMbps = averageBitrateMbps
        self.networkThroughputMbps = networkThroughputMbps
        self.forwardBufferSeconds = forwardBufferSeconds
        self.readerWindowAheadBytes = readerWindowAheadBytes
        self.rssMb = rssMb
        self.objectAudio = objectAudio
    }
}

public struct LunaSessionCacheSnapshot: Equatable, Sendable {
    public static let inactive = LunaSessionCacheSnapshot(
        isActive: false,
        currentForwardBytes: 0
    )

    public let isActive: Bool
    public let currentForwardBytes: Int64

    public init(isActive: Bool, currentForwardBytes: Int64) {
        self.isActive = isActive
        self.currentForwardBytes = currentForwardBytes
    }
}

public enum LunaAudioShapingState: String, CaseIterable, Equatable, Sendable {
    case off
    case applied
    case unavailable
}

public enum LunaNowPlayingRemoteCommand: Equatable, Sendable {
    case play
    case pause
    case togglePlayPause
    case skipForward(seconds: Double)
    case skipBackward(seconds: Double)
    case seek(toSeconds: Double)
    case nextTrack
    case previousTrack
    case stop
    case other
}
