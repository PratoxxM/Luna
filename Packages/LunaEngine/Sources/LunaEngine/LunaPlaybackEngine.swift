internal import AetherEngine
import Combine
import CoreGraphics
import Foundation

@MainActor
public final class LunaPlaybackEngine: ObservableObject {
    internal let aetherEngine: AetherEngine

    public let clock: LunaPlaybackClock
    public let diagnostics: LunaEngineDiagnostics
    public let systemCaptionRequest = PassthroughSubject<LunaSystemCaptionRequest, Never>()
    public let timelineGapSeek = PassthroughSubject<Double, Never>()

    @Published public private(set) var state: LunaPlaybackState
    @Published public private(set) var errorInfo: LunaPlaybackErrorInfo?
    @Published public private(set) var playbackPhase: LunaPlaybackPhase
    @Published public private(set) var hasFirstFrameReadyForDisplay: Bool
    @Published public private(set) var isAwaitingDisplaySwitch: Bool
    @Published public private(set) var startupProgress: LunaStartupProgress?
    @Published public private(set) var activeUpscale: LunaUpscaleStatus?
    @Published public private(set) var duration: Double

    @Published public private(set) var videoFormat: LunaVideoFormat
    @Published public private(set) var dynamicRangeState: LunaDynamicRangeState
    @Published public private(set) var sourceDVProfile: Int?
    @Published public private(set) var dolbyVisionConversion: LunaDolbyVisionConversion?
    @Published public private(set) var dolbyVisionFoldState: LunaDolbyVisionFoldState?
    @Published public private(set) var videoRoute: LunaVideoRoute
    @Published public private(set) var audioDelivery: LunaAudioDelivery
    @Published public private(set) var sourceVideoCodecName: String?
    @Published public private(set) var sourceVideoWidth: Int32
    @Published public private(set) var sourceVideoHeight: Int32
    @Published public private(set) var sourceVideoFrameRate: Double?
    @Published public private(set) var activeVideoDecoder: String?
    @Published public private(set) var activeAudioDecoder: String?

    @Published public private(set) var mediaChapters: [LunaChapterInfo]
    @Published public private(set) var audioTracks: [LunaTrackInfo]
    @Published public private(set) var activeAudioTrackIndex: Int?
    @Published public private(set) var subtitleTracks: [LunaTrackInfo]
    @Published public private(set) var activeSubtitleTrackIndex: Int?
    @Published public private(set) var nativeSubtitleSelectionState: LunaNativeSubtitleSelectionState
    @Published public private(set) var subtitleCues: [LunaSubtitleCue]
    @Published public private(set) var fontAttachments: [LunaFontAttachment]

    private var cancellables = Set<AnyCancellable>()
    private var lastLoadConfiguration: LunaLoadConfiguration = .init()

    public static var displayCapabilities: LunaDisplayCapabilities {
        AetherEngine.displayCapabilities.toLuna()
    }

    public var currentTime: Double { aetherEngine.currentTime }
    public var bufferedPosition: Double { aetherEngine.bufferedPosition }
    public var needsForegroundVideoRestore: Bool { aetherEngine.needsForegroundVideoRestore }
    public var heldPictureFrameWaitSeconds: Double { aetherEngine.heldPictureFrameWaitSeconds }
    public var softwareSubtitleDelaySeconds: Double { aetherEngine.softwareSubtitleDelaySeconds }
    public var scrubPreviewDrawsInView: Bool { aetherEngine.scrubPreviewDrawsInView }
    public var supportsCacheBackedStills: Bool { aetherEngine.supportsCacheBackedStills }
    public var maximumSubtitleAdvanceSeconds: Double { aetherEngine.maximumSubtitleAdvanceSeconds }
    public var maximumSubtitleDelaySeconds: Double { aetherEngine.maximumSubtitleDelaySeconds }
    public var ownsSoftwareNowPlaying: Bool { aetherEngine.ownsSoftwareNowPlaying }
    public var ownsVideoNowPlayingSession: Bool { aetherEngine.ownsVideoNowPlayingSession }
    public var ownsVideoNowPlayingCommands: Bool { aetherEngine.ownsVideoNowPlayingCommands }
    public var nativeAudioSessionActivationEnabled: Bool { aetherEngine.nativeAudioSessionActivationEnabled }
    public var deactivatesAudioSessionOnStop: Bool { aetherEngine.deactivatesAudioSessionOnStop }

    internal static func applyHostDefaults(to engine: AetherEngine) {
        // AE#1015 / AE#1031: Keep forward subtitle prefetch disabled so 4K MKVs never open
        // a parallel HTTP stream, while retaining 10 s of past PGS history for positive delay.
        engine.maximumSubtitleAdvanceSeconds = 0
        engine.maximumSubtitleDelaySeconds = 10
        engine.ownsSoftwareNowPlaying = true
        engine.ownsVideoNowPlayingSession = true
        engine.ownsVideoNowPlayingCommands = true
        // AE#1110: Luna mounts bare `AetherPlayerSurface` (`AVPlayerLayer`) without `AVPlayerViewController`,
        // so AetherEngine must activate `AVAudioSession` after the play gate and strictly before
        // `play()` / `AtmosOutputActivator` across loads, reloads, track switches, and interruptions.
        engine.nativeAudioSessionActivationEnabled = true
        // Luna delivers bridged/rendered PCM & object audio rather than raw E-AC-3 bitstream
        // passthrough; deactivating AVAudioSession on final stop triggers an immediate HDMI/AVR
        // link renegotiation blink when exiting an episode.
        engine.deactivatesAudioSessionOnStop = false
    }

    private static func enforceSubtitleWindow(on engine: AetherEngine) {
        engine.maximumSubtitleAdvanceSeconds = 0
        engine.maximumSubtitleDelaySeconds = 10
    }

    public convenience init() throws {
        let created = try AetherEngine()
        Self.applyHostDefaults(to: created)
        self.init(existingEngine: created)
    }

    internal init(existingEngine: AetherEngine) {
        self.aetherEngine = existingEngine
        self.clock = LunaPlaybackClock(source: existingEngine.clock)
        self.diagnostics = LunaEngineDiagnostics(source: existingEngine.diagnostics)

        self.state = existingEngine.state.toLuna()
        self.errorInfo = existingEngine.errorInfo?.toLuna()
        self.playbackPhase = existingEngine.playbackPhase.toLuna()
        self.hasFirstFrameReadyForDisplay = existingEngine.hasFirstFrameReadyForDisplay
        self.isAwaitingDisplaySwitch = existingEngine.isAwaitingDisplaySwitch
        self.startupProgress = existingEngine.startupProgress?.toLuna()
        self.activeUpscale = existingEngine.activeUpscale?.toLuna()
        self.duration = existingEngine.duration
        self.videoFormat = existingEngine.videoFormat.toLuna()
        self.dynamicRangeState = existingEngine.dynamicRangeState.toLuna()
        self.sourceDVProfile = existingEngine.sourceDVProfile
        self.dolbyVisionConversion = existingEngine.dolbyVisionConversion?.toLuna()
        self.dolbyVisionFoldState = existingEngine.dolbyVisionFoldState?.toLuna()
        self.videoRoute = existingEngine.videoRoute.toLuna()
        self.audioDelivery = existingEngine.audioDelivery.toLuna()
        self.sourceVideoCodecName = existingEngine.sourceVideoCodecName
        self.sourceVideoWidth = existingEngine.sourceVideoWidth
        self.sourceVideoHeight = existingEngine.sourceVideoHeight
        self.sourceVideoFrameRate = existingEngine.sourceVideoFrameRate
        self.activeVideoDecoder = existingEngine.activeVideoDecoder
        self.activeAudioDecoder = existingEngine.activeAudioDecoder
        self.mediaChapters = existingEngine.mediaChapters.map { $0.toLuna() }
        self.audioTracks = existingEngine.audioTracks.map { $0.toLuna() }
        self.activeAudioTrackIndex = existingEngine.activeAudioTrackIndex
        self.subtitleTracks = existingEngine.subtitleTracks.map { $0.toLuna() }
        self.activeSubtitleTrackIndex = existingEngine.activeSubtitleTrackIndex
        self.nativeSubtitleSelectionState = existingEngine.nativeSubtitleSelectionState.toLuna()
        self.subtitleCues = existingEngine.subtitleCues.map { $0.toLuna() }
        self.fontAttachments = existingEngine.fontAttachments.map { $0.toLuna() }

        bindPublishers()
    }

    private func bindEquatable<P: Publisher, T: Equatable>(
        _ publisher: P,
        to keyPath: ReferenceWritableKeyPath<LunaPlaybackEngine, T>,
        transform: @escaping (P.Output) -> T
    ) where P.Failure == Never {
        publisher
            .sink { [weak self] value in
                guard let self else { return }
                let mapped = transform(value)
                if self[keyPath: keyPath] != mapped {
                    self[keyPath: keyPath] = mapped
                }
            }
            .store(in: &cancellables)
    }

    private func bindPublishers() {
        let e = aetherEngine
        bindEquatable(e.$state, to: \.state) { $0.toLuna() }
        bindEquatable(e.$errorInfo, to: \.errorInfo) { $0?.toLuna() }
        bindEquatable(e.$playbackPhase, to: \.playbackPhase) { $0.toLuna() }
        bindEquatable(e.$hasFirstFrameReadyForDisplay, to: \.hasFirstFrameReadyForDisplay) { $0 }
        bindEquatable(e.$isAwaitingDisplaySwitch, to: \.isAwaitingDisplaySwitch) { $0 }
        bindEquatable(e.$startupProgress, to: \.startupProgress) { $0?.toLuna() }
        bindEquatable(e.$activeUpscale, to: \.activeUpscale) { $0?.toLuna() }
        bindEquatable(e.$duration, to: \.duration) { $0 }

        bindEquatable(e.$videoFormat, to: \.videoFormat) { $0.toLuna() }
        bindEquatable(e.$dynamicRangeState, to: \.dynamicRangeState) { $0.toLuna() }
        bindEquatable(e.$sourceDVProfile, to: \.sourceDVProfile) { $0 }
        bindEquatable(e.$dolbyVisionConversion, to: \.dolbyVisionConversion) { $0?.toLuna() }
        bindEquatable(e.$dolbyVisionFoldState, to: \.dolbyVisionFoldState) { $0?.toLuna() }
        bindEquatable(e.$videoRoute, to: \.videoRoute) { $0.toLuna() }
        bindEquatable(e.$audioDelivery, to: \.audioDelivery) { $0.toLuna() }
        bindEquatable(e.$sourceVideoCodecName, to: \.sourceVideoCodecName) { $0 }
        bindEquatable(e.$sourceVideoWidth, to: \.sourceVideoWidth) { $0 }
        bindEquatable(e.$sourceVideoHeight, to: \.sourceVideoHeight) { $0 }
        bindEquatable(e.$sourceVideoFrameRate, to: \.sourceVideoFrameRate) { $0 }
        bindEquatable(e.$activeVideoDecoder, to: \.activeVideoDecoder) { $0 }
        bindEquatable(e.$activeAudioDecoder, to: \.activeAudioDecoder) { $0 }

        bindEquatable(e.$mediaChapters, to: \.mediaChapters) { $0.map { $0.toLuna() } }
        bindEquatable(e.$audioTracks, to: \.audioTracks) { $0.map { $0.toLuna() } }
        bindEquatable(e.$activeAudioTrackIndex, to: \.activeAudioTrackIndex) { $0 }
        bindEquatable(e.$subtitleTracks, to: \.subtitleTracks) { $0.map { $0.toLuna() } }
        bindEquatable(e.$activeSubtitleTrackIndex, to: \.activeSubtitleTrackIndex) { $0 }
        bindEquatable(e.$nativeSubtitleSelectionState, to: \.nativeSubtitleSelectionState) { $0.toLuna() }
        bindEquatable(e.$subtitleCues, to: \.subtitleCues) { $0.map { $0.toLuna() } }
        bindEquatable(e.$fontAttachments, to: \.fontAttachments) { $0.map { $0.toLuna() } }

        e.systemCaptionRequest
            .sink { [weak self] request in
                self?.systemCaptionRequest.send(request.toLuna())
            }
            .store(in: &cancellables)

        e.timelineGapSeek
            .sink { [weak self] target in
                self?.timelineGapSeek.send(target)
            }
            .store(in: &cancellables)
    }

    public func load(
        url: URL,
        startPosition: Double? = nil,
        configuration: LunaLoadConfiguration = .init(),
        audioSourceStreamIndex: Int32? = nil,
        discTitleID: Int? = nil
    ) async throws {
        Self.enforceSubtitleWindow(on: aetherEngine)
        lastLoadConfiguration = configuration
        let options = LunaLoadOptionsBuilder.makeLoadOptions(from: configuration)
        _ = try await aetherEngine.load(
            url: url,
            startPosition: startPosition,
            options: options,
            audioSourceStreamIndex: audioSourceStreamIndex,
            discTitleID: discTitleID
        )
    }

    public func reloadAtCurrentPosition(
        applying change: (inout LunaLoadConfiguration) -> Void,
        baseConfiguration: LunaLoadConfiguration? = nil
    ) async throws {
        Self.enforceSubtitleWindow(on: aetherEngine)
        var updated = baseConfiguration ?? lastLoadConfiguration
        change(&updated)
        _ = try await aetherEngine.reloadAtCurrentPosition { options in
            LunaLoadOptionsBuilder.apply(updated, to: &options)
        }
        lastLoadConfiguration = updated
    }

    public func prepareForItemReplacement() {
        aetherEngine.prepareForItemReplacement()
    }

    @discardableResult
    public func holdOutgoingPicture(on view: LunaStillView) async -> Bool {
        await aetherEngine.holdOutgoingPicture(on: view.underlyingStillView)
    }

    public func releaseOutgoingPicture() {
        aetherEngine.releaseOutgoingPicture()
    }

    public func play() { aetherEngine.play() }
    public func pause() { aetherEngine.pause() }
    public func togglePlayPause() { aetherEngine.togglePlayPause() }
    public func seek(to seconds: Double) async { await aetherEngine.seek(to: seconds) }
    public func seek(to seconds: Double, exact: Bool) async { await aetherEngine.seek(to: seconds, exact: exact) }

    public func stop(resetDisplayCriteria: Bool = true, finalTeardown: Bool? = nil) {
        if finalTeardown == true {
            lastLoadConfiguration = .init()
        }
        aetherEngine.stop(resetDisplayCriteria: resetDisplayCriteria, finalTeardown: finalTeardown)
    }

    public func selectAudioTrack(index: Int) { aetherEngine.selectAudioTrack(index: index) }
    public func setAudioDelay(_ seconds: Double) { aetherEngine.setAudioDelay(seconds) }
    public func setAudioShaping(_ shaping: LunaAudioShaping) { aetherEngine.setAudioShaping(shaping.toAether()) }
    public func selectSubtitleTrack(index: Int) { aetherEngine.selectSubtitleTrack(index: index) }
    public func clearSubtitle() { aetherEngine.clearSubtitle() }
    public func setSoftwareSubtitleDelay(_ seconds: Double) { aetherEngine.setSoftwareSubtitleDelay(seconds) }

    public func setVideoNowPlayingInfo(_ info: [String: Any]) {
        aetherEngine.setVideoNowPlayingInfo(info)
    }

    public func setNowPlayingTrackCommands(
        next: (@MainActor () -> Void)?,
        previous: (@MainActor () -> Void)?
    ) {
        aetherEngine.setNowPlayingTrackCommands(next: next, previous: previous)
    }

    public func scrubThumbnail(atSeconds seconds: Double, maxWidth: Int = 320) async -> CGImage? {
        await aetherEngine.scrubThumbnail(atSeconds: seconds, maxWidth: maxWidth)
    }

    public func showScrubPreview(
        atSeconds seconds: Double,
        in view: LunaScrubPreviewView
    ) async -> LunaScrubPreviewPlacement? {
        await aetherEngine.showScrubPreview(atSeconds: seconds, in: view.underlyingPreviewView)?.toLuna()
    }
}
