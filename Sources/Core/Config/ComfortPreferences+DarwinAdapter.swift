import SwiftUI
import AetherBridge

public extension SubtitleDynamicRangeMode {
    init(videoFormat: VideoFormat) {
        switch videoFormat {
        case .sdr:
            self = .sdr
        case .hdr10, .hdr10Plus, .hlg:
            self = .hdr10
        case .dolbyVision:
            self = .dolbyVision
        }
    }

    init(dynamicRangeState: VideoDynamicRangeState) {
        self.init(videoFormat: dynamicRangeState.videoFormat)
    }
}

public extension HDRSubtitlePreset {
    /// Applies calibrated warm Lampelys paper-white RGB dimming (`1.0×` SDR, `0.88×` HDR10/HDR10+/HLG,
    /// `0.78×` Dolby Vision) while preserving full glyph opacity (`alpha = 1.0`).
    func foregroundColor(for rangeMode: SubtitleDynamicRangeMode) -> Color {
        let c = paperWhiteComponents(for: rangeMode)
        return Color(red: c.r, green: c.g, blue: c.b, opacity: 1.0)
    }

    func foregroundColor(isHDR: Bool = true) -> Color {
        foregroundColor(for: isHDR ? .hdr10 : .sdr)
    }

    /// GPU `.colorMultiply` tint for PGS/DVB bitmap cues:
    /// multiplying black outline pixels `(0, 0, 0, α)` yields `(0, 0, 0, α)` (100 % jet black),
    /// while bright white glyph fills `(1, 1, 1, α)` dim smoothly to range-calibrated paper-white.
    func bitmapMultiplyColor(for rangeMode: SubtitleDynamicRangeMode) -> Color {
        foregroundColor(for: rangeMode)
    }

    func bitmapMultiplyColor(isHDR: Bool = true) -> Color {
        bitmapMultiplyColor(for: isHDR ? .hdr10 : .sdr)
    }
}

public extension SubtitleFontSizePreset {
    var pointSize: CGFloat {
        CGFloat(pointSizeValue)
    }
}

public extension UpscaleScalerPolicy {
    var aetherScaler: UpscaleScaler {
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

public extension ComfortPreferences {
    func buildAudioShaping(
        enhancement: AudioEnhancementMode,
        binaural: Bool = false,
        effectiveSpeakerLayoutOverride: String? = nil
    ) -> AudioShaping {
        let layout = effectiveSpeakerLayoutOverride ?? effectiveSpeakerLayout
        let params = enhancement.shapingParameters(effectiveSpeakerLayout: layout)
        return AudioShaping(
            maxChannels: params.maxChannels,
            dialogueGainDB: params.dialogueGainDB,
            compressor: params.usesNightCompressor ? .night : nil,
            loudnessTargetLUFS: params.loudnessTargetLUFS,
            lfeMixDB: params.lfeMixDB,
            binaural: binaural
        )
    }
}
