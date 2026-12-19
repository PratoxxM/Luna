import Foundation
import CoreGraphics
import Observation
import LunaEngine

/// Isolated high-frequency scrubbing state so touch-surface updates during
/// 60–120 Hz Siri Remote panning only invalidate `TimelineScrubberLeafView`,
/// while `EndsAtLeafView` observes the 10-second `bucketedFinishSeconds`.
@MainActor
@Observable
final class PlayerScrubState {
    var targetSeconds: Double = 0 {
        didSet {
            let nextBucket = PlayerTimelinePolicy.finishTimeBucket(targetSeconds)
            if nextBucket != lastFinishTimeBucket {
                lastFinishTimeBucket = nextBucket
                bucketedFinishSeconds = targetSeconds
            }
        }
    }
    private(set) var bucketedFinishSeconds: Double = 0
    @ObservationIgnored private var lastFinishTimeBucket: Int = -1
    var originSeconds: Double = 0
    var previewImage: CGImage?
}

/// Protocol abstraction for `LunaPlaybackEngine` transport, track, and reload operations so lifecycle,
/// paused-restore resume, scrub commit, source switching, and dismissal flows can be tested cleanly.
@MainActor
protocol PlayerTransportControlling: AnyObject {
    var state: LunaPlaybackState { get }
    var playbackPhase: LunaPlaybackPhase { get }
    var currentTime: Double { get }
    var needsForegroundVideoRestore: Bool { get }
    var audioTrackDescriptors: [PlaybackAudioTrackDescriptor] { get }
    var activeAudioTrackIndex: Int? { get }
    var subtitleTrackDescriptors: [SmartTrackDescriptor] { get }
    var activeSubtitleTrackIndex: Int? { get }
    var heldPictureFrameWaitSeconds: Double { get }
    func play()
    func pause()
    func togglePlayPause()
    func seek(to seconds: Double, exact: Bool) async
    func setAudioDelay(_ seconds: Double)
    func setAudioShaping(_ shaping: LunaAudioShaping)
    func setSoftwareSubtitleDelay(_ seconds: Double)
    func selectAudioTrack(index: Int)
    func selectSubtitleTrack(index: Int)
    func clearSubtitle()
    func attachStillView(_ view: LunaStillView?)
    @discardableResult func holdOutgoingPicture() async -> Bool
    func releaseOutgoingPicture()
    func prepareForItemReplacement()
    func loadStream(url: URL, startPosition: Double?, options: LunaLoadConfiguration, audioSourceStreamIndex: Int32?) async throws
    func reloadAtCurrentPosition(applying change: (inout LunaLoadConfiguration) -> Void) async throws
    func stop(resetDisplayCriteria: Bool, finalTeardown: Bool)
    func discardSessionCaches(preservePrewarmedSources: Bool)
}

extension PlayerTransportControlling {
    var audioTrackDescriptors: [PlaybackAudioTrackDescriptor] { [] }
    var activeAudioTrackIndex: Int? { nil }
    var subtitleTrackDescriptors: [SmartTrackDescriptor] { [] }
    var activeSubtitleTrackIndex: Int? { nil }
    var heldPictureFrameWaitSeconds: Double { 0 }
    func setAudioShaping(_: LunaAudioShaping) {}
    func setSoftwareSubtitleDelay(_: Double) {}
    func selectAudioTrack(index _: Int) {}
    func selectSubtitleTrack(index _: Int) {}
    func clearSubtitle() {}
    func attachStillView(_: LunaStillView?) {}
    @discardableResult func holdOutgoingPicture() async -> Bool { false }
    func releaseOutgoingPicture() {}
    func prepareForItemReplacement() {}
    func loadStream(url _: URL, startPosition _: Double?, options _: LunaLoadConfiguration, audioSourceStreamIndex _: Int32?) async throws {}
    func reloadAtCurrentPosition(applying _: (inout LunaLoadConfiguration) -> Void) async throws {}
    func discardSessionCaches(preservePrewarmedSources _: Bool) {}
}

@MainActor
final class LunaEngineTransport: PlayerTransportControlling {
    private let engine: LunaPlaybackEngine
    private weak var stillView: LunaStillView?
    private var holdGeneration: UInt64 = 0
    private var inFlightHoldCount: Int = 0
    private var isHoldingStill: Bool = false
    private var hasUnclaimedEngineHold: Bool = false

    init(engine: LunaPlaybackEngine) {
        self.engine = engine
    }

    var state: LunaPlaybackState { engine.state }
    var playbackPhase: LunaPlaybackPhase { engine.playbackPhase }
    var currentTime: Double { engine.currentTime }
    var needsForegroundVideoRestore: Bool { engine.needsForegroundVideoRestore }
    var heldPictureFrameWaitSeconds: Double { engine.heldPictureFrameWaitSeconds }
    var audioTrackDescriptors: [PlaybackAudioTrackDescriptor] {
        engine.audioTracks.map(PlaybackAudioTrackDescriptor.init(track:))
    }
    var activeAudioTrackIndex: Int? { engine.activeAudioTrackIndex }
    var subtitleTrackDescriptors: [SmartTrackDescriptor] {
        engine.subtitleTracks.map(SmartTrackDescriptor.init(track:))
    }
    var activeSubtitleTrackIndex: Int? { engine.activeSubtitleTrackIndex }

    func play() {
        engine.play()
    }

    func pause() {
        engine.pause()
    }

    func togglePlayPause() {
        engine.togglePlayPause()
    }

    func seek(to seconds: Double, exact: Bool) async {
        await engine.seek(to: seconds, exact: exact)
    }

    func setAudioDelay(_ seconds: Double) {
        engine.setAudioDelay(seconds)
    }

    func setAudioShaping(_ shaping: LunaAudioShaping) {
        engine.setAudioShaping(shaping)
    }

    func setSoftwareSubtitleDelay(_ seconds: Double) {
        engine.setSoftwareSubtitleDelay(seconds)
    }

    func selectAudioTrack(index: Int) {
        engine.selectAudioTrack(index: index)
    }

    func selectSubtitleTrack(index: Int) {
        engine.selectSubtitleTrack(index: index)
    }

    func clearSubtitle() {
        engine.clearSubtitle()
    }

    func attachStillView(_ view: LunaStillView?) {
        if stillView !== view {
            stillView?.alpha = 0
            holdGeneration &+= 1
            let hadEngineHold = isHoldingStill || hasUnclaimedEngineHold
            isHoldingStill = false
            if hadEngineHold {
                if inFlightHoldCount == 0 {
                    hasUnclaimedEngineHold = false
                    engine.releaseOutgoingPicture()
                } else {
                    hasUnclaimedEngineHold = true
                }
            }
        }
        stillView = view
        if !isHoldingStill {
            view?.alpha = 0
        }
    }

    @discardableResult
    func holdOutgoingPicture() async -> Bool {
        guard let targetView = stillView else {
            if hasUnclaimedEngineHold && !isHoldingStill && inFlightHoldCount == 0 {
                hasUnclaimedEngineHold = false
                engine.releaseOutgoingPicture()
            }
            return false
        }
        holdGeneration &+= 1
        let token = holdGeneration
        inFlightHoldCount += 1
        let held: Bool
        do {
            defer { inFlightHoldCount -= 1 }
            held = await engine.holdOutgoingPicture(on: targetView)
        }
        if held, stillView === targetView, token == holdGeneration {
            isHoldingStill = true
            hasUnclaimedEngineHold = false
            targetView.alpha = 1
            return true
        }
        if held {
            hasUnclaimedEngineHold = true
        }
        if stillView !== targetView || (!isHoldingStill && inFlightHoldCount == 0) {
            targetView.alpha = 0
        }
        if (held || hasUnclaimedEngineHold) && !isHoldingStill && inFlightHoldCount == 0 {
            hasUnclaimedEngineHold = false
            engine.releaseOutgoingPicture()
        }
        return false
    }

    func releaseOutgoingPicture() {
        holdGeneration &+= 1
        isHoldingStill = false
        hasUnclaimedEngineHold = false
        stillView?.alpha = 0
        engine.releaseOutgoingPicture()
    }

    func prepareForItemReplacement() {
        engine.prepareForItemReplacement()
    }

    func loadStream(url: URL, startPosition: Double?, options: LunaLoadConfiguration, audioSourceStreamIndex: Int32?) async throws {
        try await engine.load(
            url: url,
            startPosition: startPosition,
            configuration: options,
            audioSourceStreamIndex: audioSourceStreamIndex
        )
    }

    func reloadAtCurrentPosition(applying change: (inout LunaLoadConfiguration) -> Void) async throws {
        try await engine.reloadAtCurrentPosition(applying: change)
    }

    func stop(resetDisplayCriteria: Bool, finalTeardown: Bool) {
        engine.stop(resetDisplayCriteria: resetDisplayCriteria, finalTeardown: finalTeardown)
    }

    func discardSessionCaches(preservePrewarmedSources: Bool) {
        LunaPrewarmService.discardRetainedSessionCache()
        if !preservePrewarmedSources {
            LunaPrewarmService.discardPrewarmedSources()
        }
    }
}

extension SmartTrackDescriptor {
    init(track: LunaTrackInfo) {
        self.init(
            id: track.id,
            name: track.name,
            codec: track.codec,
            language: track.language,
            isForced: track.isForced,
            isHearingImpaired: track.isHearingImpaired,
            isCommentary: track.isCommentary,
            isExternal: track.isExternal,
            isDefault: track.isDefault
        )
    }
}
