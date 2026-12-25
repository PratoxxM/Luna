internal import AetherEngine
import CoreGraphics
import Foundation

internal extension DisplayCapabilities {
    func toLuna() -> LunaDisplayCapabilities {
        LunaDisplayCapabilities(
            supportsHDR: supportsHDR,
            supportsDolbyVision: supportsDolbyVision,
            supportsHDR10: supportsHDR10,
            supportsHLG: supportsHLG
        )
    }
}

internal extension PlaybackState {
    func toLuna() -> LunaPlaybackState {
        switch self {
        case .idle: return .idle
        case .loading: return .loading
        case .playing: return .playing
        case .paused: return .paused
        case .seeking: return .seeking
        case .ended: return .ended
        case .error(let message): return .error(message)
        }
    }
}

internal extension PlaybackPhase {
    func toLuna() -> LunaPlaybackPhase {
        switch self {
        case .idle: return .idle
        case .loading: return .loading
        case .playing: return .playing
        case .paused: return .paused
        case .seeking: return .seeking
        case .rebuffering: return .rebuffering
        case .stalled(let reconnecting): return .stalled(reconnecting: reconnecting)
        case .ended: return .ended
        case .error(let message): return .error(message)
        }
    }
}

internal extension VideoFormat {
    func toLuna() -> LunaVideoFormat {
        switch self {
        case .sdr: return .sdr
        case .hdr10: return .hdr10
        case .hdr10Plus: return .hdr10Plus
        case .dolbyVision: return .dolbyVision
        case .hlg: return .hlg
        }
    }
}

internal extension VideoDynamicRangeState {
    func toLuna() -> LunaDynamicRangeState {
        switch self {
        case .confirmed(let format): return .confirmed(format.toLuna())
        case .unconfirmedSent(let format): return .unconfirmedSent(format.toLuna())
        }
    }
}

internal extension DolbyVisionConversion {
    func toLuna() -> LunaDolbyVisionConversion {
        switch self {
        case .profile7ToProfile81: return .profile7ToProfile81
        }
    }
}

internal extension DolbyVisionFoldState {
    func toLuna() -> LunaDolbyVisionFoldState {
        switch self {
        case .notBuilt: return .notBuilt
        case .notApplicable: return .notApplicable
        case .off: return .off
        case .active: return .active
        case .paused: return .paused
        case .failed: return .failed
        }
    }
}

internal extension VideoRoute {
    func toLuna() -> LunaVideoRoute {
        switch self {
        case .none: return .none
        case .loopback: return .loopback
        case .remoteBypass: return .remoteBypass
        case .software: return .software
        case .audio: return .audio
        }
    }
}

internal extension AudioDelivery {
    func toLuna() -> LunaAudioDelivery {
        switch self {
        case .none: return .none
        case .noAudioInSource: return .noAudioInSource
        case .streamCopy: return .streamCopy
        case .bridged: return .bridged
        case .decoded: return .decoded
        case .droppedNoPipeline: return .droppedNoPipeline
        case .playerManaged: return .playerManaged
        }
    }
}

internal extension PlaybackErrorKind {
    func toLuna() -> LunaPlaybackErrorKind {
        switch self {
        case .sourceOpenFailed: return .sourceOpenFailed
        case .sourceRefused: return .sourceRefused
        case .sourceCertificateRejected: return .sourceCertificateRejected
        case .sourceFabricatesRanges: return .sourceFabricatesRanges
        case .noPlayableTrackWithinBudget: return .noPlayableTrackWithinBudget
        case .vodSourceFailed: return .vodSourceFailed
        case .softwarePipelineFailed: return .softwarePipelineFailed
        case .sourceRateLimited: return .sourceRateLimited
        case .audioBridgeProducedNoOutput: return .audioBridgeProducedNoOutput
        case .storageExhausted: return .storageExhausted
        case .dolbyVisionRequiresHardware: return .dolbyVisionRequiresHardware
        default: return .unknown
        }
    }
}

internal extension PlaybackErrorInfo {
    func toLuna() -> LunaPlaybackErrorInfo {
        LunaPlaybackErrorInfo(
            kind: kind.toLuna(),
            underlyingCode: underlyingCode,
            ffmpegErrorCode: ffmpegErrorCode,
            message: message
        )
    }
}

internal extension StartupProgress {
    func toLuna() -> LunaStartupProgress {
        LunaStartupProgress(fraction: fraction, isComplete: isComplete)
    }
}

internal extension UpscaleScaler {
    func toLuna() -> LunaUpscaleScaler {
        switch self {
        case .automatic: return .automatic
        case .lineArt: return .lineArt
        case .lanczos: return .lanczos
        }
    }
}

internal extension LunaUpscaleScaler {
    func toAether() -> UpscaleScaler {
        switch self {
        case .automatic: return .automatic
        case .lineArt: return .lineArt
        case .lanczos: return .lanczos
        }
    }
}

internal extension UpscaleStatus {
    func toLuna() -> LunaUpscaleStatus {
        func roundedInt(_ value: CGFloat) -> Int {
            let d = Double(value)
            guard d.isFinite else { return 0 }
            return Int(exactly: d.rounded()) ?? 0
        }
        return LunaUpscaleStatus(
            sourceWidth: roundedInt(sourceSize.width),
            sourceHeight: roundedInt(sourceSize.height),
            targetWidth: roundedInt(targetSize.width),
            targetHeight: roundedInt(targetSize.height),
            mlScale: mlScale.map(Double.init),
            disabledReason: disabledReason,
            isDegraded: degraded,
            scaler: scaler.toLuna(),
            usesEWA: ewaLanczos != nil
        )
    }
}

internal extension SpatialSpeakerLayout {
    func toLuna() -> LunaSpatialSpeakerLayout {
        switch self {
        case .l512: return .l512
        case .l514: return .l514
        case .l712: return .l712
        case .l714: return .l714
        case .l916: return .l916
        }
    }
}

internal extension LunaSpatialSpeakerLayout {
    func toAether() -> SpatialSpeakerLayout {
        switch self {
        case .l512: return .l512
        case .l514: return .l514
        case .l712: return .l712
        case .l714: return .l714
        case .l916: return .l916
        }
    }
}

internal extension ObjectAudioActivity {
    func toLuna() -> LunaObjectAudioActivity {
        LunaObjectAudioActivity(
            layout: layout.toLuna(),
            objects: objects,
            activeObjects: activeObjects,
            elevatedObjects: elevatedObjects
        )
    }
}

internal extension LiveTelemetry {
    func toLuna() -> LunaTelemetrySnapshot {
        LunaTelemetrySnapshot(
            observedFps: observedFps,
            droppedFrameCount: droppedFrameCount,
            instantBitrateMbps: instantBitrateMbps,
            averageBitrateMbps: averageBitrateMbps,
            networkThroughputMbps: networkThroughputMbps,
            forwardBufferSeconds: forwardBufferSeconds,
            readerWindowAheadBytes: readerWindowAheadBytes.map(Int64.init),
            rssMb: rssMb,
            objectAudio: objectAudio?.toLuna()
        )
    }
}

internal extension SessionCacheStatus {
    func toLuna() -> LunaSessionCacheSnapshot {
        guard self != .inactive else {
            return .inactive
        }
        return LunaSessionCacheSnapshot(
            isActive: true,
            currentForwardBytes: Int64(clamping: currentForwardBytes)
        )
    }
}

internal extension TrackInfo {
    func toLuna() -> LunaTrackInfo {
        LunaTrackInfo(
            id: id,
            name: name,
            codec: codec,
            profile: profile,
            language: language,
            channelLayout: channelLayout,
            channels: channels,
            isAtmos: isAtmos,
            isDTSX: isDTSX,
            isForced: isForced,
            isHearingImpaired: isHearingImpaired,
            isCommentary: isCommentary,
            isExternal: isExternal,
            isDefault: isDefault,
            isNativelyRenderedSubtitle: isNativelyRenderedSubtitle
        )
    }
}

internal extension ChapterInfo {
    func toLuna() -> LunaChapterInfo {
        LunaChapterInfo(
            id: id,
            name: name,
            startSeconds: startSeconds,
            durationSeconds: durationSeconds
        )
    }
}

internal extension FontAttachment {
    func toLuna() -> LunaFontAttachment {
        LunaFontAttachment(filename: filename, mimeType: mimeType, data: data)
    }
}

internal extension NativeSubtitleSelectionState {
    func toLuna() -> LunaNativeSubtitleSelectionState {
        switch self {
        case .idle: return .idle
        case .preparing(let ordinal): return .preparing(ordinal: ordinal)
        case .selected(let ordinal): return .selected(ordinal: ordinal)
        case .refused(let ordinal): return .refused(ordinal: ordinal)
        }
    }
}

internal extension SystemCaptionRequest {
    func toLuna() -> LunaSystemCaptionRequest {
        LunaSystemCaptionRequest(language: language, trackID: trackID)
    }
}

internal extension SourcePrewarmReport {
    func toLuna() -> LunaPrewarmReport {
        LunaPrewarmReport(
            retainedBytes: retainedBytes,
            contentLength: contentLength,
            declined: declined
        )
    }
}

internal extension ScrubPreviewPlacement {
    func toLuna() -> LunaScrubPreviewPlacement {
        LunaScrubPreviewPlacement(actualSeconds: actualSeconds, validRange: validRange)
    }
}

internal extension LunaAudioShaping {
    func toAether() -> AudioShaping {
        AudioShaping(
            maxChannels: maxChannels,
            dialogueGainDB: dialogueGainDB,
            compressor: compressor == .night ? .night : nil,
            loudnessTargetLUFS: loudnessTargetLUFS,
            lfeMixDB: lfeMixDB,
            binaural: binaural
        )
    }
}

internal extension AudioShapingState {
    func toLuna() -> LunaAudioShapingState {
        switch self {
        case .off: return .off
        case .applied: return .applied
        case .unavailable: return .unavailable
        }
    }
}

internal extension NowPlayingRemoteCommand {
    func toLuna() -> LunaNowPlayingRemoteCommand {
        switch self {
        case .play: return .play
        case .pause: return .pause
        case .togglePlayPause: return .togglePlayPause
        case .skip(let seconds):
            return seconds >= 0 ? .skipForward(seconds: seconds) : .skipBackward(seconds: abs(seconds))
        case .changePosition(let target): return .seek(toSeconds: target)
        case .nextTrack: return .nextTrack
        case .previousTrack: return .previousTrack
        @unknown default: return .other
        }
    }
}
