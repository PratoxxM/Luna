import SwiftUI
import LunaEngine

extension SubtitleDynamicRangeMode {
    init(videoFormat: LunaVideoFormat) {
        switch videoFormat {
        case .sdr:
            self = .sdr
        case .hdr10, .hdr10Plus, .hlg:
            self = .hdr10
        case .dolbyVision:
            self = .dolbyVision
        }
    }

    init(dynamicRangeState: LunaDynamicRangeState) {
        self.init(videoFormat: dynamicRangeState.videoFormat)
    }
}

extension HDRSubtitlePreset {
    /// Applies calibrated warm Lampelys paper-white RGB dimming via `LunaSubtitleLuminancePolicy`
    /// while preserving full glyph opacity (`alpha = 1.0`).
    func foregroundColor(
        for rangeMode: SubtitleDynamicRangeMode,
        roomProfile: LunaRoomProfile = .standard
    ) -> Color {
        LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: rangeMode.lunaDynamicRangeState,
            roomProfile: roomProfile,
            preset: lunaPreset
        ).fillColor
    }

    /// GPU `.colorMultiply` tint for PGS/DVB bitmap cues:
    /// jet-black outline pixels `(0, 0, 0, α)` remain jet black while white fills dim warmly
    /// and legacy dimmed Blu-ray PGS tracks stay above the room's luminance floor.
    func bitmapMultiplyColor(
        for rangeMode: SubtitleDynamicRangeMode,
        roomProfile: LunaRoomProfile = .standard
    ) -> Color {
        LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: rangeMode.lunaDynamicRangeState,
            roomProfile: roomProfile,
            preset: lunaPreset
        ).bitmapMultiplyColor
    }
}

extension SubtitleFontSizePreset {
    var pointSize: CGFloat {
        CGFloat(pointSizeValue)
    }
}

extension UpscaleScalerPolicy {
    var lunaScaler: LunaUpscaleScaler {
        switch self {
        case .automatic:
            return .automatic
        case .lineArt:
            return .lineArt
        case .lanczos:
            return .lanczos
        }
    }
}

extension ComfortPreferences {
    func buildAudioShaping(
        enhancement: AudioEnhancementMode,
        binaural: Bool = false,
        effectiveSpeakerLayoutOverride: String? = nil
    ) -> LunaAudioShaping {
        let layout = effectiveSpeakerLayoutOverride ?? effectiveSpeakerLayout
        let params = enhancement.shapingParameters(effectiveSpeakerLayout: layout)
        return LunaAudioShaping(
            maxChannels: params.maxChannels,
            dialogueGainDB: params.dialogueGainDB,
            compressor: params.usesNightCompressor ? .night : nil,
            loudnessTargetLUFS: params.loudnessTargetLUFS,
            lfeMixDB: params.lfeMixDB,
            binaural: binaural
        )
    }
}
