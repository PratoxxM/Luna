# AetherEngine (`7.86.0`) — Extracted Host API Reference

Canonical signature reference extracted directly from `Luna`'s `Packages/LunaEngine` (wrapping `AetherEngine` via `internal import AetherEngine`) and `Sources/` integration. Use these exact signatures when modifying playback, subtitle, audio, or prewarm logic on Linux without local Xcode autocompletion.

---

## 1. SwiftPM Package & Trait Pinning (`Packages/LunaEngine`)

```swift
// Packages/LunaEngine/Package.swift (swift-tools-version: 6.2)
.package(
    url: "https://github.com/superuser404notfound/AetherEngine.git",
    exact: "7.86.0",
    traits: [
        "TrueHDObjectAudio",
        "DTSXObjectAudio",
        "DualLayerDolbyVision",
        "DolbyVisionFelCurves",
        "DolbyVisionStillReshaping",
    ]
)

// Packages/LunaEngine/Sources/LunaEngine/LunaEngineInfo.swift
@_exported import LunaEngineCore
internal import AetherEngine

public enum LunaEngineInfo {
    public static let pinnedAetherEngineVersion = "7.86.0"
}
```

---

## 2. `AetherEngine` Singleton Lifecycle, Properties & Methods

`Luna` owns a single `@MainActor` `AetherEngine` instance across the app lifetime (`Sources/App/LunaApp.swift`).

```swift
@MainActor
public final class AetherEngine: ObservableObject {
    public nonisolated static let version: String // "7.86.0"
    public init() throws

    // Static Prewarm & Display Capabilities
    public static var displayCapabilities: DisplayCapabilities { get }
    @discardableResult
    public nonisolated static func prewarmDualLayerDolbyVision() async -> Bool
    public nonisolated static func isPrewarmed(url: URL) -> Bool
    @discardableResult
    public nonisolated static func prewarm(
        url: URL,
        httpHeaders: [String: String] = [:],
        byteBudget: Int? = nil,
        startPosition: Double? = nil,        // 7.86.0: also warms the resume position (not used by Luna yet)
        vodSegmentDuration: Double? = nil
    ) async -> SourcePrewarmReport
    public nonisolated static func discardPrewarmedSources()
    public nonisolated static func discardRetainedSessionCache()
    public nonisolated static var retainedSessionCacheBytes: Int { get }

    // Subtitle Window, Audio Session & Now Playing Configuration
    public var maximumSubtitleAdvanceSeconds: Double // Set to 0 to prevent 2nd parallel 4K HTTP stream
    public var maximumSubtitleDelaySeconds: Double   // Set to 10 for positive subtitle delay history
    public var heldPictureFrameWaitSeconds: Double
    public var nativeAudioSessionActivationEnabled: Bool // default false; opt-in for bare AVPlayerLayer hosts
    public var ownsSoftwareNowPlaying: Bool
    public var ownsVideoNowPlayingSession: Bool
    public var ownsVideoNowPlayingCommands: Bool
    public var deactivatesAudioSessionOnStop: Bool   // false in Luna to avoid AVR HDMI blink on exit

    // Published Transport, Format & Track State
    @Published public private(set) var state: PlaybackState
    @Published public internal(set) var errorInfo: PlaybackErrorInfo?
    @Published public private(set) var playbackPhase: PlaybackPhase
    @Published public private(set) var hasFirstFrameReadyForDisplay: Bool
    @Published public private(set) var isAwaitingDisplaySwitch: Bool
    @Published public private(set) var startupProgress: StartupProgress?
    @Published public private(set) var activeUpscale: UpscaleStatus?
    @Published public internal(set) var upscalerHoldsSoftwarePath: Bool // 7.86.0: only the upscaler keeps the title off the native path
    @Published public internal(set) var sourceVideoFormat: VideoFormat  // the file's own format; set before display criteria are written, `.sdr` after stop
    @Published public private(set) var duration: Double
    public var currentTime: Double { get }
    public var bufferedPosition: Double { get }
    public var needsForegroundVideoRestore: Bool { get }

    @Published public private(set) var videoFormat: VideoFormat
    @Published public private(set) var dynamicRangeState: VideoDynamicRangeState
    @Published public private(set) var sourceDVProfile: Int?
    @Published public private(set) var dolbyVisionConversion: DolbyVisionConversion?
    @Published public private(set) var dolbyVisionFoldState: DolbyVisionFoldState?
    @Published public private(set) var videoRoute: VideoRoute
    @Published public private(set) var audioDelivery: AudioDelivery
    @Published public private(set) var sourceVideoCodecName: String?
    @Published public private(set) var sourceVideoWidth: Int32
    @Published public private(set) var sourceVideoHeight: Int32
    @Published public private(set) var sourceVideoFrameRate: Double?
    @Published public private(set) var activeVideoDecoder: String?
    @Published public private(set) var activeAudioDecoder: String?

    @Published public private(set) var mediaChapters: [ChapterInfo]
    @Published public private(set) var audioTracks: [TrackInfo]
    @Published public private(set) var activeAudioTrackIndex: Int?
    @Published public private(set) var subtitleTracks: [TrackInfo]
    @Published public private(set) var activeSubtitleTrackIndex: Int?
    @Published public internal(set) var nativeSubtitleSelectionState: NativeSubtitleSelectionState
    @Published public private(set) var subtitleCues: [SubtitleCue]
    @Published public private(set) var fontAttachments: [FontAttachment]
    @Published public private(set) var attachmentReadState: AttachmentReadState // 7.80.0: .notApplicable | .pending | .finished(fonts:bytes:) | .failed
    public var softwareSubtitleDelaySeconds: Double { get }
    public var fillPictureArea: CGRect? { get }

    // Isolated High-Frequency Sub-Objects (Observe ONLY in Leaf Views!)
    public let clock: PlaybackClock
    public let diagnostics: EngineDiagnostics
    public let systemCaptionRequest: PassthroughSubject<SystemCaptionRequest, Never>
    public let timelineGapSeek: PassthroughSubject<Double, Never>

    // Scrub Preview Capabilities & Generation
    public var scrubPreviewDrawsInView: Bool { get }
    public var supportsCacheBackedStills: Bool { get }
    public func scrubThumbnail(atSeconds seconds: Double, maxWidth: Int = 320) async -> CGImage?
    public func showScrubPreview(atSeconds seconds: Double, in view: AetherScrubPreviewView) async -> ScrubPreviewPlacement?
    public func setFillPictureArea(_ rect: CGRect?, scaling: PictureScaling = .cover, animated: Bool = false)

    // Load, Reload, Held Outgoing Picture & Transport Controls
    @discardableResult
    public func load(
        url: URL,
        startPosition: Double? = nil,
        options: LoadOptions = .init(),
        audioSourceStreamIndex: Int32? = nil,
        discTitleID: Int? = nil
    ) async throws -> SourceProbe?
    @discardableResult
    public func reloadAtCurrentPosition(
        applying change: (inout LoadOptions) -> Void
    ) async throws -> SessionOptionCorrectionOutcome
    public func prepareForItemReplacement()
    @discardableResult
    public func holdOutgoingPicture(on view: AetherStillView) async -> Bool
    public func releaseOutgoingPicture()
    public func play()
    public func pause()
    public func togglePlayPause()
    public func seek(to seconds: Double) async
    public func seek(to seconds: Double, exact: Bool) async
    public func stop(resetDisplayCriteria: Bool = true, finalTeardown: Bool? = nil)

    // Live Track, Delay & Audio Shaping Controls
    public func selectAudioTrack(index: Int)
    public func setAudioDelay(_ seconds: Double)
    public func setAudioShaping(_ shaping: AudioShaping)
    public func selectSubtitleTrack(index: Int)
    public func clearSubtitle()
    public func setSoftwareSubtitleDelay(_ seconds: Double)

    // Now Playing System Controls
    public func setVideoNowPlayingInfo(_ info: [String: Any])
    public func setNowPlayingTrackCommands(next: (@MainActor () -> Void)?, previous: (@MainActor () -> Void)?)
}
```

---

## 3. Leaf Clock & Telemetry Publishers (`clock` & `diagnostics`)

```swift
@MainActor
public final class PlaybackClock: ObservableObject {
    @Published public internal(set) var currentTime: Double       // Observed in PlayerBottomBarView leaf views
    @Published public internal(set) var sourceTime: Double        // Observed in SubtitleOverlayView
    @Published public internal(set) var bufferedPosition: Double  // Observed in TimelineScrubberLeafView
}

@MainActor
public final class EngineDiagnostics: ObservableObject {
    @Published public internal(set) var liveTelemetry: LiveTelemetry?       // 1 Hz — NerdHUDView only
    @Published public internal(set) var sessionCacheStatus: SessionCacheStatus
}

public struct StartupProgress: Sendable, Equatable {
    public let generation: UInt64
    public let checkpoint: StartupCheckpoint
    public var completed: Int { get }
    public var total: Int { get }
    public var fraction: Double { get }
    public var stage: StartupStage { get }
    public var isComplete: Bool { get }
}

public enum UpscaleScaler: Sendable, Hashable {
    case automatic, lineArt, lanczos
}

public struct UpscaleStatus: Sendable, Equatable {
    public let sourceSize: CGSize
    public let mlScale: Float?
    public let targetSize: CGSize
    public let disabledReason: String?
    public let degraded: Bool
    public let scaler: UpscaleScaler
    public let ewaLanczos: EWALanczosSettings? // nil for separable Lanczos-3, non-Lanczos, or after EWA fallback
}

public struct SystemCaptionRequest: Equatable, Sendable {
    public let language: String?
    public let trackID: Int?
    public init(language: String?, trackID: Int? = nil)
}

public struct DisplayCapabilities: Sendable, Equatable {
    public let supportsHDR: Bool
    public let supportsDolbyVision: Bool
    public let supportsHDR10: Bool
    public let supportsHLG: Bool
    public init(supportsHDR: Bool, supportsDolbyVision: Bool, supportsHDR10: Bool, supportsHLG: Bool)
}

public struct LiveTelemetry: Sendable {
    public let observedFps: Double?
    public let droppedFrameCount: Int?
    public let instantBitrateMbps: Double?
    public let averageBitrateMbps: Double?
    public let networkThroughputMbps: Double?
    public let forwardBufferSeconds: Double?
    public let readerWindowAheadBytes: Int?
    public let rssMb: Int
    public let objectAudio: ObjectAudioActivity?
    // Note: full memberwise init takes 24 parameters in fixed declaration order; prefer test helpers over constructing directly.
}

public struct ObjectAudioActivity: Equatable, Sendable {
    public let layout: SpatialSpeakerLayout
    public let objects: Int
    public let activeObjects: Int
    public let elevatedObjects: Int
    public let heightChannels: Int
}

public struct SessionCacheStatus: Sendable, Equatable {
    public static let inactive: SessionCacheStatus
    public let currentForwardBytes: Int
    // Note: full memberwise init takes 22 parameters (17 non-defaulted); use `.inactive` or test formatting helpers directly.
}

public struct SourcePrewarmReport: Sendable, Equatable {
    public let retainedBytes: Int
    public let contentLength: Int64?
    public let declined: String?
    public var isWarm: Bool { get }
}

public struct ScrubPreviewPlacement: Sendable, Equatable {
    public let actualSeconds: Double
    public let validRange: Range<Double>
}

public struct PlaybackErrorKind: RawRepresentable, Sendable, Equatable, Hashable, Codable {
    public let rawValue: String
    public static let sourceOpenFailed: PlaybackErrorKind
    public static let sourceRefused: PlaybackErrorKind
    public static let sourceCertificateRejected: PlaybackErrorKind
    public static let sourceFabricatesRanges: PlaybackErrorKind
    public static let noPlayableTrackWithinBudget: PlaybackErrorKind
    public static let vodSourceFailed: PlaybackErrorKind
    public static let sourceRateLimited: PlaybackErrorKind
    public static let audioBridgeProducedNoOutput: PlaybackErrorKind
    public static let storageExhausted: PlaybackErrorKind
    public static let dolbyVisionRequiresHardware: PlaybackErrorKind
}

public enum AetherEngineError: Error, Sendable {
    case timelineOriginNeedsRemoteHLS
    case timelineOriginRelayUnavailable
}

public struct SeekEvent: Equatable, Sendable {
    public enum Rejection: Equatable, Sendable {
        case beforeTimelineOrigin
    }
}

public enum NativeSubtitleSelectionState: Equatable, Sendable {
    case idle
    case preparing(ordinal: Int?)
    case selected(ordinal: Int?)
    case refused(ordinal: Int?)

    public var ordinal: Int? { get }
    public var emptySelectionMeansOff: Bool { get }
}

public struct PlaybackErrorInfo: Sendable, Equatable {
    public let kind: PlaybackErrorKind
    public let underlyingDomain: String?
    public let underlyingCode: Int?
    public let hlsDiagnosticReason: HLSIngestDiagnosticReason?
    public let ffmpegErrorCode: Int?
    public let message: String
}
```

---

## 4. `LoadOptions`, Audio Shaping & Enums

```swift
public struct LoadOptions: Sendable {
    public init()
    public var autoplay: Bool
    public var httpHeaders: [String: String]
    public var preferDualLayerDolbyVision: Bool
    public var foldsDolbyVisionFEL: Bool
    public var dolbyVisionHandling: DolbyVisionHandling       // .automatic | .baseLayerOnly | .baseLayerOnlyForProfile7
    public var dualLayerRoute: DualLayerRoute                 // .softwareHost | .avPlayerOutput
    public var matchContentEnabled: Bool
    public var displayCriteriaOwner: DisplayCriteriaOwner     // .engine
    public var attemptsHDRMasterOnUnprovenPanel: Bool
    public var panelPresentsDolbyVision: Bool
    public var panelIsInHDRMode: Bool
    public var audioBridgeMode: AudioBridgeMode               // .surroundCompat | .lossless
    public var audioBitstreamPassthroughCodecs: Set<BitstreamCodec> // 7.85.0: default [] (replaces deprecated audioBitstreamPassthrough/Lossless; kept [] in Luna)
    public var audioBitstreamDTSHDHighBitRate: Bool           // 7.85.0: default false (kept false in Luna for Sonos Arc Ultra)
    public var upscaleYieldsToAtmos: Bool                     // 7.86.0: default false (unused; Luna renders object audio)
    public var audioBitstreamDecodesDTSX: Bool                // 7.86.0: default false (unused, no bitstream output)
    public var audioBitstreamMediaClock: Bool                 // 7.86.0: needs trait `BitstreamMediaClock` (undocumented Apple API): keep OFF
    public var sharesSourceBytes: Bool                        // 7.85.0: default false (Luna follows aetherConfig.sharesSourceBytes)
    public var audioDelaySeconds: Double
    public var audioShaping: AudioShaping
    public var objectAudioRendering: ObjectAudioRendering     // .off | .render(SpatialSpeakerLayout) | .apac(...) | .lpcm(...)
    public var preferredAudioLanguages: [String]
    public var preferredSubtitleLanguages: [String]
    public var skipsContainerAttachments: Bool
    public var readsContainerAttachmentsAtOpen: Bool        // default false (defers Matroska attachments after first frame)
    public var generatesBackgroundScrubPreviews: Bool
    public var serveIFramePlaylist: Bool
    public var confirmAtmos: Bool
    public var maxConcurrentSourceRequests: Int?
    public var declaredDurationSeconds: Double?
    public var untaggedVideoColor: UntaggedVideoColor         // .standard | .hdr10 | .hlg
    public var inverseTelecine: InverseTelecineMode           // .off | .auto
    public var upscalesLowResolutionVideo: Bool
    public var upscaleScaler: UpscaleScaler                   // .automatic | .lineArt | .lanczos
    public var upscalesFullHDVideo: Bool                      // default false; uses UpscaleScaler.lanczos on 1080p SDR
    public var ewaLanczos: EWALanczosSettings?                // 7.82.0: radial EWA Lanczos for 720p/1080p -> 4K
    public var deinterlaceDecomb: Bool                        // 7.80.0: bwdecomb_videotoolbox on A14+ GPU
    public var hdr10PlusHandling: HDR10PlusHandling           // 7.82.0: .keep | .strip
    public var sourceOpenPolicy: SourceOpenPolicy             // HTTP VOD firstByteTimeout / sizeProbeTimeout
    public var forwardBufferSegments: Int?
    public var sessionCacheByteBudget: Int?
    public var sessionCacheHardLimitBytes: Int?
    public var sessionCacheFreeReserveBytes: Int
    public var progressiveSegmentDelivery: Bool // default true since 7.76.0 (AE#1129)
    public var externalSubtitles: [ExternalSubtitleTrack]
    public var retainsSessionCacheAfterStop: Bool
    public var liveJoinsAtPlaylistStart: Bool
    public var preferHDR10PlusOverForcedDolbyVision: Bool
    public var recognizesBitmapSubtitleText: Bool             // default false; Vision OCR -> SubtitleImage.recognizedText
    public var nativeRemoteHLSReadinessBudgetSeconds: Double? // nil keeps 45 s default
    public var timelineOrigin: Double?                        // kept nil in Luna (VOD; remote HLS only)
    public var vodSegmentDuration: Double?                    // 7.83.0: nil (default); 1...4 s keyframe-indexed VOD
    public var vodStartsPromptly: Bool                        // 7.83.0: default false (kept off until physical A/B test)
    public var sourceTailPrefetchBytes: Int?                  // 7.83.0+: 4 MiB (4_194_304) via LunaRoomBufferPolicy (nil=64 KB)
    public var boundsResumedHeadFetch: Bool                   // 7.83.0: true via LunaRoomBufferPolicy (4 MB vs 32 MB on resume)
    public var declaredPictureArea: CGRect?                   // 7.83.0: SDR clean aperture (`clap`) for AVKit zoom
}

public struct ExternalSubtitleTrack: Sendable {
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
    )
}

public struct AudioShaping: Equatable, Sendable, Hashable {
    public var maxChannels: Int?
    public var dialogueGainDB: Double
    public var compressor: Compressor?
    public var loudnessTargetLUFS: Double?
    public var lfeMixDB: Double?
    public var binaural: Bool // renders >2ch (or rendered object-audio bed when alone) via AUSpatialMixer
    public init(
        maxChannels: Int? = nil,
        dialogueGainDB: Double = 0,
        compressor: Compressor? = nil, // .night | nil
        loudnessTargetLUFS: Double? = nil,
        lfeMixDB: Double? = nil,
        binaural: Bool = false
    )
}

public enum SpatialSpeakerLayout: String, Sendable {
    case l512 = "5.1.2"
    case l514 = "5.1.4"
    case l712 = "7.1.2"
    case l714 = "7.1.4"
    case l916 = "9.1.6"
}

public enum PlaybackState: Equatable, Sendable {
    case idle, loading, playing, paused, seeking, ended, error(String)
}

public enum PlaybackPhase: Equatable, Sendable {
    case idle, loading, playing, paused, seeking, rebuffering, stalled(reconnecting: Bool), ended
    case error(String)
}

public enum VideoFormat: Equatable, Sendable {
    case sdr, hdr10, hdr10Plus, dolbyVision, hlg
}

public enum VideoDynamicRangeState: Equatable, Sendable {
    case confirmed(VideoFormat)
    case unconfirmedSent(VideoFormat)
    public var videoFormat: VideoFormat { get }
}

public enum DolbyVisionConversion: Equatable, Sendable {
    case profile7ToProfile81
}

public enum DolbyVisionFoldState: Equatable, Sendable {
    case notBuilt, notApplicable, off(OffReason), active, paused(PauseReason), failed
}

public struct SourceOpenPolicy: Sendable, Equatable {
    public let firstByteTimeout: TimeInterval
    public let sizeProbeTimeout: TimeInterval
    public init(firstByteTimeout: TimeInterval = 15, sizeProbeTimeout: TimeInterval = 25)
}

public struct EWALanczosSettings: Sendable, Hashable {
    public enum Filter: String, Sendable, Hashable, CaseIterable { case ewaLanczos, ewaLanczosSharp, ewaLanczos4Sharpest }
    public init(filter: Filter = .ewaLanczos, antiringing: Float? = nil, sigmoid: Bool = false)
}

public enum HDR10PlusHandling: String, Sendable, Equatable, CaseIterable { case keep, strip }
public enum PictureScaling: String, Sendable, Hashable { case cover, fit }

public enum AttachmentReadState: Equatable, Sendable {
    case notApplicable, pending, finished(fonts: Int, bytes: Int), failed
}

public enum VideoRoute: String, Equatable, Sendable {
    case none, loopback, remoteBypass, software, audio
}

public enum AudioDelivery: String, Equatable, Sendable {
    case none, noAudioInSource, streamCopy, bridged, decoded, droppedNoPipeline, playerManaged
}
```

---

## 5. Tracks, Chapters, Subtitle Cues, Views & Security Utilities

```swift
public struct TrackInfo: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public let codec: String
    public let profile: String?
    public let language: String?
    public let channelLayout: String?
    public let channels: Int
    public let isAtmos: Bool
    public let isDTSX: Bool
    public let isForced: Bool
    public let isHearingImpaired: Bool
    public let isCommentary: Bool
    public let isExternal: Bool
    public let isDefault: Bool
    public let isNativelyRenderedSubtitle: Bool
    public let assHeader: String? // header-only in 7.76.0; Dialogue: lines lifted into cues (AE#1127)
}

public struct ChapterInfo: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public let startSeconds: Double
    public let durationSeconds: Double
}

public struct FontAttachment: Sendable, Equatable {
    public let filename: String
    public let mimeType: String
    public let data: Data
}

public struct SubtitleCue: Identifiable, Sendable, Equatable {
    public let id: Int
    public let startTime: Double
    public let endTime: Double
    public let body: Body // .text(String) | .image(SubtitleImage) | .richText([SubtitleTextRun])
    public let placement: SubtitleTextPlacement?
    public var recognizedText: SubtitleRecognizedText? { get }
    public var text: String? { get }
    public var isForced: Bool { get }
}

public struct SubtitleImage: @unchecked Sendable {
    public let cgImage: CGImage
    public let position: CGRect
    public let canvasSize: CGSize
    public let isForced: Bool
    public let recognizedText: SubtitleRecognizedText?
}

public struct SubtitleRecognizedText: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public let text: String
        public let confidence: Float
        public let boundingBox: CGRect
    }
    public enum Level: Sendable, Equatable { case accurate, fast }
    public let lines: [Line]
    public let language: String?
    public let level: Level
    public var text: String? { get }
}

public struct SubtitleTextPlacement: Sendable, Equatable {
    public let alignment: Int?     // ASS numpad 1...9
    public let position: CGPoint?  // Normalized 0...1
}

public struct SubtitleColor: Sendable, Equatable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8
}

public struct SubtitleTextRun: Sendable, Equatable {
    public let text: String
    public let color: SubtitleColor?
    public let isBold: Bool
    public let isItalic: Bool
    public let isUnderlined: Bool
    public let isStruckThrough: Bool
    public let fontName: String?
    public let fontSize: Int?
    public var isStyled: Bool { get }
}

// SwiftUI & UIKit Render Surfaces
public struct AetherPlayerSurface: UIViewRepresentable {
    public init(engine: AetherEngine)
}

@MainActor
public final class AetherScrubPreviewView: UIView {
    public var videoGravity: AVLayerVideoGravity
    public func clear()
}

@MainActor
public final class AetherStillView: UIView {
    public var videoGravity: AVLayerVideoGravity
}

// Still Extraction, Picture Area Detection & Aspect-Fill Framing (7.77.0+)
public enum StillOutcome: @unchecked Sendable {
    case image(CGImage)
    case yielded
    case unavailable
}

public enum StillSource: Sendable {
    public static func stillOutcome(at: Double, maxWidth: Int) async -> StillOutcome // via FrameExtractor
}

public enum FrameExtractor {
    public func thumbnailOutcome(at seconds: Double, maxWidth: Int = 320) async -> StillOutcome
}

public struct PictureArea: Equatable, Sendable { public let rect: CGRect }
public struct PictureAreaReading: Equatable, Sendable { public let area: PictureArea }
public struct PictureAreaDetector: Sendable { public init() }
public actor PictureAreaScanner {}
public enum PictureFillGeometry {
    public static func cropRect(for pictureArea: CGRect, containerSize: CGSize) -> CGRect
}

// Secret Redaction & LAN TLS Trust Hooks
public enum EngineLog {
    @discardableResult public static func registerSecret(_ secret: String) -> Bool
    public static func unregisterSecret(_ secret: String)
}

public enum EngineTLS {
    public static var serverTrustEvaluator: (@Sendable (URLProtectionSpace) -> Bool)?
}
```

---

## 6. Luna Host Abstractions (`Sources/Shared/Player/` & `Sources/Core/Playback/`)

- **tvOS Player Transport Seam (`Sources/Shared/Player/PlayerTransportProtocol.swift`)**:
  - `@MainActor protocol PlayerTransportControlling: AnyObject` (implemented by `@MainActor final class LunaEngineTransport`):
    - **Properties (9)**:
      - `var state: LunaPlaybackState { get }`
      - `var playbackPhase: LunaPlaybackPhase { get }`
      - `var currentTime: Double { get }`
      - `var needsForegroundVideoRestore: Bool { get }`
      - `var audioTrackDescriptors: [PlaybackAudioTrackDescriptor] { get }`
      - `var activeAudioTrackIndex: Int? { get }`
      - `var subtitleTrackDescriptors: [SmartTrackDescriptor] { get }`
      - `var activeSubtitleTrackIndex: Int? { get }`
      - `var heldPictureFrameWaitSeconds: Double { get }`
    - **Methods (18)**:
      - `func play()`
      - `func pause()`
      - `func togglePlayPause()`
      - `func seek(to seconds: Double, exact: Bool) async`
      - `func setAudioDelay(_ seconds: Double)`
      - `func setAudioShaping(_ shaping: LunaAudioShaping)`
      - `func setSoftwareSubtitleDelay(_ seconds: Double)`
      - `func selectAudioTrack(index: Int)`
      - `func selectSubtitleTrack(index: Int)`
      - `func clearSubtitle()`
      - `func attachStillView(_ view: LunaStillView?)`
      - `@discardableResult func holdOutgoingPicture() async -> Bool`
      - `func releaseOutgoingPicture()`
      - `func prepareForItemReplacement()`
      - `func loadStream(url: URL, startPosition: Double?, options: LunaLoadConfiguration, audioSourceStreamIndex: Int32?) async throws`
      - `func reloadAtCurrentPosition(applying change: (inout LunaLoadConfiguration) -> Void) async throws`
      - `func stop(resetDisplayCriteria: Bool, finalTeardown: Bool)`
      - `func discardSessionCaches(preservePrewarmedSources: Bool)`
- **Linux-Testable Core Seam (`Sources/Core/Playback/`)**:
  - `PlaybackCurtainWatchdog` (`5.0 s` fallback timeout) and `PlaybackCurtainPresentationPolicy` (`180 ms` `0-RTT` silent black grace) in `PlaybackCoreAbstractions.swift`; `PlaybackFailoverPolicy` (`10 s` stalled / `14 s` rebuffering, max `2` automatic attempts); `PlaybackTrickplayPolicy` (with `BackgroundScrubPreviewPolicy`); `SubtitleOverlayLayout` (with `SubtitleCueIndex`); `PlaybackStopReceipt`, `PlaybackTrackIntent`, `PlayerTimelinePolicy`, and `SeriesFlowPolicy`.
  - `RemoteScrubMath` handles paused-only clickpad pan scrubbing (`20 pt` breakaway, `0 pt` reversal deadzone, `1.35` axis lock, EMA velocity `α = 0.35`, 3-zone duration-adaptive curve, and `>= 280 ms` ring-hold progressive speeds). Note: Siri Remote capacitive circular outer-ring jog events are private to `AVPlayerViewController` (`UISwipeGestureRecognizer` / `AVPlayerBehavior` internals) and have no public UIKit/tvOS API for custom player hosts.

---

## 7. `7.77.0`–`7.86.0` Host Rules (`AE#422`, `AE#800`, `AE#1117`, `AE#1141`–`AE#1144`, `AE#1227`–`AE#1314`, `Sodalite#118/#276`)

- **`AE#1144` / `PlaybackErrorKind.dolbyVisionRequiresHardware`**: Pure single-layer Dolby Vision that neither hardware nor the software host can show (`7.86.0` plays HEVC 5/7/8.1/8.4 and AV1 10.0/10.4 there) fails with `.dolbyVisionRequiresHardware`; `Luna` treats it as recoverable mid-stream (`"dolby_vision_requires_hardware"`) and fails over to a room-compatible source.
- **`AE#1141`–`AE#1143` (`nativeSubtitleSelectionState` / `timelineOrigin` / `timelineGapSeek`)**: Keep `LoadOptions.timelineOrigin = nil` for VOD; observe `nativeSubtitleSelectionState` for async native track selection; `timelineGapSeek` signals discontinuity jumps on remote HLS timelines.
- **`AE#1117` / `Sodalite#256` (`StillOutcome` / `PictureArea*` / `setFillPictureArea`)**: `FrameExtractor.thumbnailOutcome(at:maxWidth:)` distinguishes `.yielded` (under decode pressure) from `.unavailable`; `PictureFillGeometry` & `setFillPictureArea(_:scaling:animated:)` support non-destructive crop framing.
- **`AE#1227` (`$dynamicRangeState` & `$dolbyVisionFoldState`, `7.80.0`+)**: Observe `$dynamicRangeState` for actual mounted HDMI output (`.confirmed(format)` / `.unconfirmedSent(format)`) in HUD/badges and `SubtitleOverlayView`, paired with `$sourceDVProfile`, `$dolbyVisionConversion`, and `$dolbyVisionFoldState`.
- **Upscaling (`AE#800`, `Sodalite#118`)**: SD uses VideoToolbox ML + Lanczos-3; 720p/1080p use EWA Lanczos (`sigmoid: true` in Luna), with `UpscaleStatus.ewaLanczos != nil` when EWA is active. H.264/HEVC sessions moved to software only for upscaling still decode in hardware.
- **Audio**: `AudioShaping` preserves Atmos heights when `maxChannels == nil && !binaural`. Bitstream output stays off: `audioBitstreamPassthroughCodecs = []`, `audioBitstreamDTSHDHighBitRate = false`, and never enable the `BitstreamMediaClock` trait.
- **Buffers (`LunaRoomBufferPolicy`)**: `sourceTailPrefetchBytes = 4 MiB`, `boundsResumedHeadFetch = true`, `maxConcurrentSourceRequests = 2` on VFS (`8` on local NVMe), `skipsContainerAttachments = true` on unprobed cold VFS. `sharesSourceBytes` follows `aetherConfig` (default `false`). `vodStartsPromptly` stays `false` pending A/B verification.
- **Status codes**: `PlaybackErrorInfo.underlyingCode` carries the HTTP status when an open is refused and for 401/403 during playback, but not for 404, 5xx or network loss during playback. Software-route read failures arrive as `.softwarePipelineFailed` with only a message.
- **Early end of stream**: the clock keeps the real position; the engine never jumps to `duration`.
- **`7.86.0` Picture in Picture (`AE#1334`)**: a host-built `AVPictureInPictureController` owns `pictureInPictureActive` across loads and must clear it itself (`LunaPiPBridge` does on failed start, did-stop and `teardown()`). `PictureInPictureSession` keeps one window open across items; not adopted.
