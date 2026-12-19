import Foundation

public enum LunaSubtitlePreset: String, CaseIterable, Equatable, Hashable, Sendable {
    case white100 = "white_100"
    case warm75 = "warm_75"
    case warm60 = "warm_60"
    case soft50 = "soft_50"

    /// Warm Lampelys base RGB multipliers (strictly below `1.0`, zero `#FFFFFF` glare).
    public var baseRGB: LunaRGBColor {
        switch self {
        case .white100:
            return LunaRGBColor(r: 245.0 / 255.0, g: 240.0 / 255.0, b: 232.0 / 255.0)
        case .warm75:
            return LunaRGBColor(r: 0.76, g: 0.72, b: 0.65)
        case .warm60:
            return LunaRGBColor(r: 0.62, g: 0.58, b: 0.52)
        case .soft50:
            return LunaRGBColor(r: 0.50, g: 0.47, b: 0.42)
        }
    }
}

public struct LunaRGBColor: Equatable, Hashable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = min(1.0, max(0.0, r))
        self.g = min(1.0, max(0.0, g))
        self.b = min(1.0, max(0.0, b))
    }

    public var relativeLuminance: Double {
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    public var maxChannel: Double {
        max(r, max(g, b))
    }
}

public struct LunaSubtitleOutlineMetrics: Equatable, Hashable, Sendable {
    public let strokeWidthPercent: Double
    public let strokeAlpha: Double
    public let shadowAlpha: Double
    public let shadowBlurRadius: Double
    public let shadowOffsetY: Double

    public init(
        strokeWidthPercent: Double,
        strokeAlpha: Double,
        shadowAlpha: Double,
        shadowBlurRadius: Double,
        shadowOffsetY: Double
    ) {
        self.strokeWidthPercent = strokeWidthPercent
        self.strokeAlpha = strokeAlpha
        self.shadowAlpha = shadowAlpha
        self.shadowBlurRadius = shadowBlurRadius
        self.shadowOffsetY = shadowOffsetY
    }
}

public struct LunaSubtitleLuminanceCurve: Equatable, Hashable, Sendable {
    public let sdrScale: Double
    public let hdr10Scale: Double
    public let hdr10PlusScale: Double
    public let hlgScale: Double
    public let dolbyVisionScale: Double
    public let richTextMaxChannelCeiling: Double
    public let richTextWarmTint: Double
    public let pgsLuminanceFloor: Double
    public let pgsChromaPreservation: Double
    public let outlineContrastBoost: Double

    public init(
        sdrScale: Double,
        hdr10Scale: Double,
        hdr10PlusScale: Double,
        hlgScale: Double,
        dolbyVisionScale: Double,
        richTextMaxChannelCeiling: Double,
        richTextWarmTint: Double,
        pgsLuminanceFloor: Double,
        pgsChromaPreservation: Double,
        outlineContrastBoost: Double
    ) {
        self.sdrScale = sdrScale
        self.hdr10Scale = hdr10Scale
        self.hdr10PlusScale = hdr10PlusScale
        self.hlgScale = hlgScale
        self.dolbyVisionScale = dolbyVisionScale
        self.richTextMaxChannelCeiling = richTextMaxChannelCeiling
        self.richTextWarmTint = richTextWarmTint
        self.pgsLuminanceFloor = pgsLuminanceFloor
        self.pgsChromaPreservation = pgsChromaPreservation
        self.outlineContrastBoost = outlineContrastBoost
    }

    /// Brighter living-room curve calibrated for HDR10+ / Stua.
    public static let stua = LunaSubtitleLuminanceCurve(
        sdrScale: 1.00,
        hdr10Scale: 0.91,
        hdr10PlusScale: 0.91,
        hlgScale: 0.92,
        dolbyVisionScale: 0.84,
        richTextMaxChannelCeiling: 0.95,
        richTextWarmTint: 0.28,
        pgsLuminanceFloor: 0.48,
        pgsChromaPreservation: 0.60,
        outlineContrastBoost: 1.04
    )

    /// Darkened cinema curve calibrated for Dolby Vision P7 FEL / Kjellerstua.
    public static let kjellerstua = LunaSubtitleLuminanceCurve(
        sdrScale: 0.96,
        hdr10Scale: 0.84,
        hdr10PlusScale: 0.84,
        hlgScale: 0.86,
        dolbyVisionScale: 0.74,
        richTextMaxChannelCeiling: 0.88,
        richTextWarmTint: 0.35,
        pgsLuminanceFloor: 0.42,
        pgsChromaPreservation: 0.65,
        outlineContrastBoost: 0.96
    )

    /// Default balanced curve matching baseline `1.00 / 0.88 / 0.78` paper-white multipliers.
    public static let standard = LunaSubtitleLuminanceCurve(
        sdrScale: 1.00,
        hdr10Scale: 0.88,
        hdr10PlusScale: 0.88,
        hlgScale: 0.88,
        dolbyVisionScale: 0.78,
        richTextMaxChannelCeiling: 0.92,
        richTextWarmTint: 0.30,
        pgsLuminanceFloor: 0.45,
        pgsChromaPreservation: 0.60,
        outlineContrastBoost: 1.00
    )

    public func scale(for format: LunaVideoFormat) -> Double {
        switch format {
        case .sdr:
            return sdrScale
        case .hdr10:
            return hdr10Scale
        case .hdr10Plus:
            return hdr10PlusScale
        case .hlg:
            return hlgScale
        case .dolbyVision:
            return dolbyVisionScale
        }
    }
}

public struct LunaSubtitleLuminanceSpec: Equatable, Hashable, Sendable {
    public let textFill: LunaRGBColor
    public let bitmapMultiply: LunaRGBColor
    public let outline: LunaSubtitleOutlineMetrics
    public let roomKind: LunaRoomKind
    public let videoFormat: LunaVideoFormat
    public let isDynamicRangeConfirmed: Bool
    public let preset: LunaSubtitlePreset
    public let curve: LunaSubtitleLuminanceCurve

    public init(
        textFill: LunaRGBColor,
        bitmapMultiply: LunaRGBColor,
        outline: LunaSubtitleOutlineMetrics,
        roomKind: LunaRoomKind,
        videoFormat: LunaVideoFormat,
        isDynamicRangeConfirmed: Bool,
        preset: LunaSubtitlePreset,
        curve: LunaSubtitleLuminanceCurve
    ) {
        self.textFill = textFill
        self.bitmapMultiply = bitmapMultiply
        self.outline = outline
        self.roomKind = roomKind
        self.videoFormat = videoFormat
        self.isDynamicRangeConfirmed = isDynamicRangeConfirmed
        self.preset = preset
        self.curve = curve
    }

    /// Clamps rich-text subtitle colors (ASS/SSA/TTML) to the active room and dynamic-range ceiling,
    /// preserving saturated cue hues (e.g. yellow/cyan) while gently warming neutral whites.
    public func richTextColor(for source: LunaSubtitleColor?) -> LunaRGBColor {
        guard let source else { return textFill }
        let sr = Double(source.r) / 255.0
        let sg = Double(source.g) / 255.0
        let sb = Double(source.b) / 255.0
        let peak = max(sr, max(sg, sb))
        if peak <= 0.0001 {
            return LunaRGBColor(r: 0, g: 0, b: 0)
        }
        let minChannel = min(sr, min(sg, sb))
        let saturation = (peak - minChannel) / peak

        let fillPeak = max(textFill.maxChannel, 0.01)
        let warmUnitR = textFill.r / fillPeak
        let warmUnitG = textFill.g / fillPeak
        let warmUnitB = textFill.b / fillPeak

        let unitR = sr / peak
        let unitG = sg / peak
        let unitB = sb / peak

        // Neutral colors (`saturation == 0`) adopt full Lampelys warmth; saturated hues stay faithful.
        let tintWeight = saturation < 0.001
            ? 1.0
            : min(1.0, max(0.0, curve.richTextWarmTint * (1.0 - saturation)))
        let blendedR = unitR + (warmUnitR - unitR) * tintWeight
        let blendedG = unitG + (warmUnitG - unitG) * tintWeight
        let blendedB = unitB + (warmUnitB - unitB) * tintWeight

        let blendedPeak = max(blendedR, max(blendedG, blendedB))
        let ceiling = min(curve.richTextMaxChannelCeiling, max(textFill.r, 0.01))
        let desiredPeak = min(peak * textFill.r, ceiling)
        let scale = blendedPeak > 0.0001 ? (desiredPeak / blendedPeak) : 0.0

        return LunaRGBColor(
            r: blendedR * scale,
            g: blendedG * scale,
            b: blendedB * scale
        )
    }
}

public enum LunaSubtitleLuminancePolicy: Sendable {
    public static func resolve(
        dynamicRange: LunaDynamicRangeState,
        roomProfile: LunaRoomProfile = .standard,
        preset: LunaSubtitlePreset
    ) -> LunaSubtitleLuminanceSpec {
        let curve = roomProfile.subtitleCurve
        let format = dynamicRange.videoFormat
        let scale = curve.scale(for: format)
        let base = preset.baseRGB

        let textFill = LunaRGBColor(
            r: min(0.99, base.r * scale),
            g: min(0.99, base.g * scale),
            b: min(0.99, base.b * scale)
        )

        let bitmapMultiply = resolveBitmapMultiply(textFill: textFill, curve: curve)
        let outline = resolveOutline(textFill: textFill, curve: curve)

        return LunaSubtitleLuminanceSpec(
            textFill: textFill,
            bitmapMultiply: bitmapMultiply,
            outline: outline,
            roomKind: roomProfile.kind,
            videoFormat: format,
            isDynamicRangeConfirmed: dynamicRange.isConfirmed,
            preset: preset,
            curve: curve
        )
    }

    private static func resolveBitmapMultiply(
        textFill: LunaRGBColor,
        curve: LunaSubtitleLuminanceCurve
    ) -> LunaRGBColor {
        let fillLuma = textFill.relativeLuminance
        let floorLuma = curve.pgsLuminanceFloor
        let liftFactor: Double = {
            guard fillLuma > 0.0001, fillLuma < floorLuma else { return 1.0 }
            let raw = floorLuma / fillLuma
            let maxSafe = 0.99 / max(textFill.maxChannel, 0.01)
            return min(raw, maxSafe)
        }()

        let liftedR = textFill.r * liftFactor
        let liftedG = textFill.g * liftFactor
        let liftedB = textFill.b * liftFactor

        // Gently equalize G/B toward R so `.colorMultiply` preserves yellow/colored PGS chroma
        // without muddying hue, while keeping jet-black `(0, 0, 0)` outlines untouched.
        let chromaLift = min(0.25, max(0.0, curve.pgsChromaPreservation * 0.25))
        let multR = min(0.99, liftedR)
        let multG = min(multR, liftedG + (multR - liftedG) * chromaLift)
        let multB = min(multG, liftedB + (multR - liftedB) * chromaLift)

        return LunaRGBColor(r: multR, g: multG, b: multB)
    }

    private static func resolveOutline(
        textFill: LunaRGBColor,
        curve: LunaSubtitleLuminanceCurve
    ) -> LunaSubtitleOutlineMetrics {
        let normalizedLuma = min(1.0, max(0.35, textFill.relativeLuminance / 0.95))
        let boost = curve.outlineContrastBoost
        return LunaSubtitleOutlineMetrics(
            strokeWidthPercent: (2.2 + (1.4 * normalizedLuma)) * boost,
            strokeAlpha: min(0.92, (0.32 + (0.36 * normalizedLuma)) * boost),
            shadowAlpha: min(0.95, (0.68 + (0.16 * normalizedLuma)) * boost),
            shadowBlurRadius: 4.0,
            shadowOffsetY: 1.5
        )
    }
}
