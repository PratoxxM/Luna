internal import AetherEngine
import AVFoundation
import Combine
import CoreGraphics
import Foundation

@MainActor
@propertyWrapper
public final class LunaEngineState<Value: Equatable> {
    private let subject: CurrentValueSubject<Value, Never>
    public private(set) var wrappedValue: Value
    public let projectedValue: AnyPublisher<Value, Never>

    public init(wrappedValue: Value) {
        self.wrappedValue = wrappedValue
        self.subject = CurrentValueSubject(wrappedValue)
        self.projectedValue = subject.eraseToAnyPublisher()
    }

    internal func update(_ newValue: Value) {
        guard wrappedValue != newValue else { return }
        wrappedValue = newValue
        subject.send(newValue)
    }
}

@MainActor
public final class LunaPlaybackEngine: ObservableObject {
    internal let aetherEngine: AetherEngine

    public let clock: LunaPlaybackClock
    public let diagnostics: LunaEngineDiagnostics
    public let systemCaptionRequest = PassthroughSubject<LunaSystemCaptionRequest, Never>()

    @LunaEngineState public var state: LunaPlaybackState
    @LunaEngineState public var errorInfo: LunaPlaybackErrorInfo?
    @LunaEngineState public var playbackPhase: LunaPlaybackPhase
    @LunaEngineState public var hasFirstFrameReadyForDisplay: Bool
    @LunaEngineState public var isAwaitingDisplaySwitch: Bool
    @LunaEngineState public var startupProgress: LunaStartupProgress?
    @LunaEngineState public var activeUpscale: LunaUpscaleStatus?
    @LunaEngineState public var duration: Double

    @LunaEngineState public var videoFormat: LunaVideoFormat
    /// What the file carries, known before the first picture. `videoFormat` is what the screen shows.
    @LunaEngineState public var sourceVideoFormat: LunaVideoFormat
    @LunaEngineState public var dynamicRangeState: LunaDynamicRangeState
    @LunaEngineState public var sourceDVProfile: Int?
    @LunaEngineState public var dolbyVisionConversion: LunaDolbyVisionConversion?
    @LunaEngineState public var dolbyVisionFoldState: LunaDolbyVisionFoldState?
    @LunaEngineState public var videoRoute: LunaVideoRoute
    @LunaEngineState public var audioDelivery: LunaAudioDelivery
    @LunaEngineState public var sourceVideoCodecName: String?
    @LunaEngineState public var sourceVideoWidth: Int32
    @LunaEngineState public var sourceVideoHeight: Int32
    @LunaEngineState public var sourceVideoFrameRate: Double?
    @LunaEngineState public var activeVideoDecoder: String?
    @LunaEngineState public var activeAudioDecoder: String?

    @LunaEngineState public var mediaChapters: [LunaChapterInfo]
    @LunaEngineState public var audioTracks: [LunaTrackInfo]
    @LunaEngineState public var activeAudioTrackIndex: Int?
    @LunaEngineState public var subtitleTracks: [LunaTrackInfo]
    @LunaEngineState public var activeSubtitleTrackIndex: Int?
    @LunaEngineState public var nativeSubtitleSelectionState: LunaNativeSubtitleSelectionState
    @LunaEngineState public var subtitleCues: [LunaSubtitleCue]
    @LunaEngineState public var fontAttachments: [LunaFontAttachment]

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
    public var backgroundPlaybackEnabled: Bool {
        get { aetherEngine.backgroundPlaybackEnabled }
        set { aetherEngine.backgroundPlaybackEnabled = newValue }
    }
    public var backgroundTeardownGraceSeconds: Double {
        get { aetherEngine.backgroundTeardownGraceSeconds }
        set { aetherEngine.backgroundTeardownGraceSeconds = newValue }
    }
    public var pictureInPictureActive: Bool {
        get { aetherEngine.pictureInPictureActive }
        set { aetherEngine.pictureInPictureActive = newValue }
    }
    public var isAspectFillEnabled: Bool {
        get { aetherEngine.videoGravity == .resizeAspectFill }
        set { aetherEngine.videoGravity = newValue ? .resizeAspectFill : .resizeAspect }
    }
    public var audioShapingState: LunaAudioShapingState { aetherEngine.audioShapingState.toLuna() }
    public var remoteSkipInterval: Double {
        get { aetherEngine.remoteSkipInterval }
        set { aetherEngine.remoteSkipInterval = newValue }
    }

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
        #if os(iOS)
        // On iOS, release audio session on final stop so headphones/background apps resume cleanly.
        engine.deactivatesAudioSessionOnStop = true
        engine.backgroundPlaybackEnabled = true
        engine.backgroundTeardownGraceSeconds = 20
        #else
        // Luna delivers bridged/rendered PCM & object audio rather than raw E-AC-3 bitstream
        // passthrough; deactivating AVAudioSession on final stop triggers an immediate HDMI/AVR
        // link renegotiation blink when exiting an episode.
        engine.deactivatesAudioSessionOnStop = false
        #endif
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

        _state = LunaEngineState(wrappedValue: existingEngine.state.toLuna())
        _errorInfo = LunaEngineState(wrappedValue: existingEngine.errorInfo?.toLuna())
        _playbackPhase = LunaEngineState(wrappedValue: existingEngine.playbackPhase.toLuna())
        _hasFirstFrameReadyForDisplay = LunaEngineState(wrappedValue: existingEngine.hasFirstFrameReadyForDisplay)
        _isAwaitingDisplaySwitch = LunaEngineState(wrappedValue: existingEngine.isAwaitingDisplaySwitch)
        _startupProgress = LunaEngineState(wrappedValue: existingEngine.startupProgress?.toLuna())
        _activeUpscale = LunaEngineState(wrappedValue: existingEngine.activeUpscale?.toLuna())
        _duration = LunaEngineState(wrappedValue: existingEngine.duration)
        _videoFormat = LunaEngineState(wrappedValue: existingEngine.videoFormat.toLuna())
        _sourceVideoFormat = LunaEngineState(wrappedValue: existingEngine.sourceVideoFormat.toLuna())
        _dynamicRangeState = LunaEngineState(wrappedValue: existingEngine.dynamicRangeState.toLuna())
        _sourceDVProfile = LunaEngineState(wrappedValue: existingEngine.sourceDVProfile)
        _dolbyVisionConversion = LunaEngineState(wrappedValue: existingEngine.dolbyVisionConversion?.toLuna())
        _dolbyVisionFoldState = LunaEngineState(wrappedValue: existingEngine.dolbyVisionFoldState?.toLuna())
        _videoRoute = LunaEngineState(wrappedValue: existingEngine.videoRoute.toLuna())
        _audioDelivery = LunaEngineState(wrappedValue: existingEngine.audioDelivery.toLuna())
        _sourceVideoCodecName = LunaEngineState(wrappedValue: existingEngine.sourceVideoCodecName)
        _sourceVideoWidth = LunaEngineState(wrappedValue: existingEngine.sourceVideoWidth)
        _sourceVideoHeight = LunaEngineState(wrappedValue: existingEngine.sourceVideoHeight)
        _sourceVideoFrameRate = LunaEngineState(wrappedValue: existingEngine.sourceVideoFrameRate)
        _activeVideoDecoder = LunaEngineState(wrappedValue: existingEngine.activeVideoDecoder)
        _activeAudioDecoder = LunaEngineState(wrappedValue: existingEngine.activeAudioDecoder)
        _mediaChapters = LunaEngineState(wrappedValue: existingEngine.mediaChapters.map { $0.toLuna() })
        _audioTracks = LunaEngineState(wrappedValue: existingEngine.audioTracks.map { $0.toLuna() })
        _activeAudioTrackIndex = LunaEngineState(wrappedValue: existingEngine.activeAudioTrackIndex)
        _subtitleTracks = LunaEngineState(wrappedValue: existingEngine.subtitleTracks.map { $0.toLuna() })
        _activeSubtitleTrackIndex = LunaEngineState(wrappedValue: existingEngine.activeSubtitleTrackIndex)
        _nativeSubtitleSelectionState = LunaEngineState(wrappedValue: existingEngine.nativeSubtitleSelectionState.toLuna())
        _subtitleCues = LunaEngineState(wrappedValue: existingEngine.subtitleCues.map { $0.toLuna() })
        _fontAttachments = LunaEngineState(wrappedValue: existingEngine.fontAttachments.map { $0.toLuna() })

        bindPublishers()
    }

    private func bind<P: Publisher, T: Equatable>(
        _ publisher: P,
        to storage: LunaEngineState<T>,
        transform: @escaping (P.Output) -> T
    ) where P.Failure == Never {
        publisher
            .sink { [weak storage] value in
                storage?.update(transform(value))
            }
            .store(in: &cancellables)
    }

    private func bindPublishers() {
        let e = aetherEngine
        bind(e.$state, to: _state) { $0.toLuna() }
        bind(e.$errorInfo, to: _errorInfo) { $0?.toLuna() }
        bind(e.$playbackPhase, to: _playbackPhase) { $0.toLuna() }
        bind(e.$hasFirstFrameReadyForDisplay, to: _hasFirstFrameReadyForDisplay) { $0 }
        bind(e.$isAwaitingDisplaySwitch, to: _isAwaitingDisplaySwitch) { $0 }
        bind(e.$startupProgress, to: _startupProgress) { $0?.toLuna() }
        bind(e.$activeUpscale, to: _activeUpscale) { $0?.toLuna() }
        bind(e.$duration, to: _duration) { $0 }

        bind(e.$videoFormat, to: _videoFormat) { $0.toLuna() }
        bind(e.$sourceVideoFormat, to: _sourceVideoFormat) { $0.toLuna() }
        bind(e.$dynamicRangeState, to: _dynamicRangeState) { $0.toLuna() }
        bind(e.$sourceDVProfile, to: _sourceDVProfile) { $0 }
        bind(e.$dolbyVisionConversion, to: _dolbyVisionConversion) { $0?.toLuna() }
        bind(e.$dolbyVisionFoldState, to: _dolbyVisionFoldState) { $0?.toLuna() }
        bind(e.$videoRoute, to: _videoRoute) { $0.toLuna() }
        bind(e.$audioDelivery, to: _audioDelivery) { $0.toLuna() }
        bind(e.$sourceVideoCodecName, to: _sourceVideoCodecName) { $0 }
        bind(e.$sourceVideoWidth, to: _sourceVideoWidth) { $0 }
        bind(e.$sourceVideoHeight, to: _sourceVideoHeight) { $0 }
        bind(e.$sourceVideoFrameRate, to: _sourceVideoFrameRate) { $0 }
        bind(e.$activeVideoDecoder, to: _activeVideoDecoder) { $0 }
        bind(e.$activeAudioDecoder, to: _activeAudioDecoder) { $0 }

        bind(e.$mediaChapters, to: _mediaChapters) { $0.map { $0.toLuna() } }
        bind(e.$audioTracks, to: _audioTracks) { $0.map { $0.toLuna() } }
        bind(e.$activeAudioTrackIndex, to: _activeAudioTrackIndex) { $0 }
        bind(e.$subtitleTracks, to: _subtitleTracks) { $0.map { $0.toLuna() } }
        bind(e.$activeSubtitleTrackIndex, to: _activeSubtitleTrackIndex) { $0 }
        bind(e.$nativeSubtitleSelectionState, to: _nativeSubtitleSelectionState) { $0.toLuna() }
        bind(e.$subtitleCues, to: _subtitleCues) { $0.map { $0.toLuna() } }
        bind(e.$fontAttachments, to: _fontAttachments) { $0.map { $0.toLuna() } }

        e.systemCaptionRequest
            .sink { [weak self] request in
                self?.systemCaptionRequest.send(request.toLuna())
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
        let options = LunaLoadOptionsBuilder.makeLoadOptions(from: configuration)
        _ = try await aetherEngine.load(
            url: url,
            startPosition: startPosition,
            options: options,
            audioSourceStreamIndex: audioSourceStreamIndex,
            discTitleID: discTitleID
        )
        lastLoadConfiguration = configuration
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
        if finalTeardown == true {
            _subtitleCues.update([])
            _fontAttachments.update([])
        }
    }

    public func selectAudioTrack(index: Int) { aetherEngine.selectAudioTrack(index: index) }
    public func setAudioDelay(_ seconds: Double) {
        lastLoadConfiguration.audioDelaySeconds = seconds
        aetherEngine.setAudioDelay(seconds)
    }
    public func setAudioShaping(_ shaping: LunaAudioShaping) {
        lastLoadConfiguration.audioShaping = shaping
        aetherEngine.setAudioShaping(shaping.toAether())
    }
    public func selectSubtitleTrack(index: Int) { aetherEngine.selectSubtitleTrack(index: index) }
    public func clearSubtitle() { aetherEngine.clearSubtitle() }
    public func setNativeSubtitleRendering(_ active: Bool) { aetherEngine.setNativeSubtitleRendering(active) }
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

    public func setNowPlayingCommandObserver(
        _ observer: (@MainActor (LunaNowPlayingRemoteCommand) -> Bool)?
    ) {
        if let observer {
            aetherEngine.nowPlayingCommandInterceptor = { command in
                observer(command.toLuna())
            }
        } else {
            aetherEngine.nowPlayingCommandInterceptor = nil
        }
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
