import SwiftUI

/// Subtle room calibration character (`C6+`) modulating only static menu glow and card lamp tint,
/// never touching full-screen HDR/Dolby Vision video surfaces.
enum LunaRoomAtmosphere: String, CaseIterable, Equatable, Sendable {
    case cinema
    case living
    case neutral

    nonisolated static func resolve(
        atmosphere: String?,
        hardwareProfile: String,
        roomName: String
    ) -> LunaRoomAtmosphere {
        let explicit = (atmosphere ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if explicit == "living" || explicit == "stua" { return .living }
        if explicit == "cinema" || explicit == "kjellerstua" { return .cinema }
        if explicit == "neutral" { return .neutral }

        let prof = hardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if prof == "hdr10-512" {
            return .living
        }
        if prof == "dv-fel-714" {
            return .cinema
        }

        let room = roomName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if room == "neutral" || room == "unassigned" { return .neutral }
        if room.contains("stua") && !room.contains("kjeller") { return .living }
        if room.contains("kjeller") || room.contains("kino") { return .cinema }
        return .neutral
    }

    var lampColor: Color {
        switch self {
        case .cinema: return LunaTokens.Room.cinemaLamp
        case .living: return LunaTokens.Room.livingLamp
        case .neutral: return LunaTheme.amber
        }
    }

    var lampStrength: Double {
        switch self {
        case .cinema: return LunaTokens.Room.cinemaLampStrength
        case .living: return LunaTokens.Room.livingLampStrength
        case .neutral: return LunaTokens.Glow.lampStrength
        }
    }

    var ambientOpacity: Double {
        switch self {
        case .cinema: return LunaTokens.Room.cinemaAmbientOpacity
        case .living: return LunaTokens.Room.livingAmbientOpacity
        case .neutral: return (LunaTokens.Room.cinemaAmbientOpacity + LunaTokens.Room.livingAmbientOpacity) * 0.5
        }
    }

    var tintColor: Color {
        switch self {
        case .cinema: return LunaTheme.walnutGlow
        case .living: return Color(red: 34.0 / 255.0, green: 24.0 / 255.0, blue: 18.0 / 255.0)
        case .neutral: return LunaTheme.surface
        }
    }
}

private struct LunaRoomAtmosphereKey: EnvironmentKey {
    static let defaultValue: LunaRoomAtmosphere = .cinema
}

extension EnvironmentValues {
    var lunaRoomAtmosphere: LunaRoomAtmosphere {
        get { self[LunaRoomAtmosphereKey.self] }
        set { self[LunaRoomAtmosphereKey.self] = newValue }
    }
}

enum LunaTheme {
    // MARK: - Canonical "Warm Boutique Cinema" Palette

    /// Pure OLED black (`#000000`) — reserved exclusively for `player-curtain`.
    static let oledBlack = Color(red: 0.0, green: 0.0, blue: 0.0)
    /// Primary warm espresso base (`#0F0B09`) across all app screens.
    static let espressoBase = Color(red: 15.0 / 255.0, green: 11.0 / 255.0, blue: 9.0 / 255.0)
    /// Warm radial room glow (`#261911`) in background canvas & onboarding backdrop.
    static let walnutGlow = Color(red: 38.0 / 255.0, green: 25.0 / 255.0, blue: 17.0 / 255.0)
    /// Brushed champagne light stop (`#E8CFA6`) for primary accents, active stars & focus lift.
    static let champagneLight = Color(red: 232.0 / 255.0, green: 207.0 / 255.0, blue: 166.0 / 255.0)
    /// Brushed bronze/champagne deep stop (`#C69E68`) for primary accent gradients.
    static let champagneDeep = Color(red: 198.0 / 255.0, green: 158.0 / 255.0, blue: 104.0 / 255.0)
    /// Calibrated brushed bronze-gold light stop (`#C2A070`) for focused primary CTAs.
    static let ctaBronzeLight = Color(red: 194.0 / 255.0, green: 160.0 / 255.0, blue: 112.0 / 255.0)
    /// Calibrated brushed bronze-gold deep stop (`#A27E50`) for focused primary CTAs.
    static let ctaBronzeDeep = Color(red: 162.0 / 255.0, green: 126.0 / 255.0, blue: 80.0 / 255.0)
    /// Deep espresso ink (`#1A1109`) for text & icons over primary champagne buttons.
    static let espressoInk = Color(red: 26.0 / 255.0, green: 17.0 / 255.0, blue: 9.0 / 255.0)
    /// Warm linen primary text (`#F4EFEA`; capped at 85–86% opacity for body copy & HDR player).
    static let linenPrimary = Color(red: 244.0 / 255.0, green: 239.0 / 255.0, blue: 234.0 / 255.0)
    /// Muted warm sand (`#CFC3B8`) for secondary copy, metadata & resting controls.
    static let sandMuted = Color(red: 207.0 / 255.0, green: 195.0 / 255.0, blue: 184.0 / 255.0)
    /// Warm specular highlight (`#FFF4E8`) for top-lit glass surfaces & edge refraction.
    static let warmSpecular = Color(red: 255.0 / 255.0, green: 244.0 / 255.0, blue: 232.0 / 255.0)
    /// Warm copper/terracotta (`#D97757`) for destructive actions, maintenance & error indicators.
    static let terracottaAlert = Color(red: 217.0 / 255.0, green: 119.0 / 255.0, blue: 87.0 / 255.0)

    // MARK: - Warm Boutique Cinema Gradients & Typography Constants

    static var champagneGradient: LinearGradient {
        LinearGradient(
            colors: [champagneLight, champagneDeep],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var primaryCTAFocusedGradient: LinearGradient {
        LinearGradient(
            colors: [ctaBronzeLight, ctaBronzeDeep],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - Calibrated Dark Bronze-Glass Control Surfaces

    static let controlFocusedBaseOpacity: Double = 0.88
    static let controlFocusedTintOpacity: Double = 0.32
    static let controlFocusedSpecularOpacity: Double = 0.06
    static let controlFocusedBorderColor: Color = champagneLight.opacity(0.62)
    static let controlFocusedBorderWidth: CGFloat = 1.25

    static let controlSelectedBaseOpacity: Double = 0.84
    static let controlSelectedTintOpacity: Double = 0.20
    static let controlSelectedBorderColor: Color = champagneLight.opacity(0.28)

    static let primaryCTARestingBaseOpacity: Double = 0.86
    static let primaryCTARestingTintOpacity: Double = 0.24
    static let primaryCTARestingBorderColor: Color = champagneLight.opacity(0.40)

    static let destructiveFocusedTintOpacity: Double = 0.34
    static let destructiveFocusedBorderColor: Color = terracottaAlert.opacity(0.75)
    static let destructiveRestingTintOpacity: Double = 0.16
    static let destructiveRestingBorderColor: Color = terracottaAlert.opacity(0.32)

    static var topLitBorderGradient: LinearGradient {
        LinearGradient(
            colors: [warmSpecular.opacity(0.15), warmSpecular.opacity(0.02)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static let topLitBorderWidth: CGFloat = 0.8
    static let rowSeparator = warmSpecular.opacity(0.045)
    static let bodyTextPrimary = linenPrimary.opacity(0.86)
    static let hdrSafeTextPrimary = linenPrimary.opacity(0.86)
    static let bodyLineSpacing: CGFloat = 5.0
    static let techBadgeTracking: CGFloat = 0.5

    // MARK: - Semantic Surface & Ink Aliases

    static let canvas = espressoBase
    static let pureBlack = oledBlack
    static let surface = Color(red: 25.0 / 255.0, green: 19.0 / 255.0, blue: 15.0 / 255.0)
    static let surfaceRaised = Color(red: 34.0 / 255.0, green: 25.0 / 255.0, blue: 20.0 / 255.0)
    static let surfaceElevated = Color(red: 43.0 / 255.0, green: 32.0 / 255.0, blue: 25.0 / 255.0)
    static let surfaceSelected = Color(red: 52.0 / 255.0, green: 38.0 / 255.0, blue: 30.0 / 255.0)
    static let cinemaGlass = espressoBase.opacity(0.90)
    static let pillSurface = espressoBase.opacity(0.78)
    static let badgeDarkGlass = espressoBase.opacity(0.78)
    static let focusOuterContour = champagneLight.opacity(0.45)

    static let linen = linenPrimary
    static let moonlight = sandMuted
    /// Calibrated warm taupe (`#A4998F`) for subtle resting metadata (~70% luminance on `#0F0B09`).
    static let muted = Color(red: 164.0 / 255.0, green: 153.0 / 255.0, blue: 143.0 / 255.0)
    static let pauseWarmLine = linenPrimary.opacity(0.86)

    static let amber = champagneLight
    static let amberDeep = champagneDeep
    static let emerald = LunaTokens.Status.ok
    static let statusOk = LunaTokens.Status.ok
    static let warn = LunaTokens.Status.warn
    static let coral = terracottaAlert
    static let danger = terracottaAlert

    /// Storage tier colors shared across iPhone & tvOS.
    static let tierNvme = LunaTokens.Tier.nvme
    static let tierArchive = sandMuted

    static let warmBorderSubtle = warmSpecular.opacity(0.045)
    static let warmBorder = warmSpecular.opacity(0.09)
    static let warmBorderStrong = warmSpecular.opacity(0.15)

    static let playFocusTop = champagneLight

    /// Unified 80 pt side margin across all tvOS screens (action-safe & clipping-free).
    static let horizontalGutter: CGFloat = 80.0
    static let posterRadius: CGFloat = LunaTokens.Radius.poster
    static let cardRadius: CGFloat = LunaTokens.Radius.card
    static let posterGridColumns: [GridItem] = Array(
        repeating: GridItem(.fixed(LunaTokens.Layout.gridPosterW), spacing: LunaTokens.Layout.gridCardGap, alignment: .topLeading),
        count: 6
    )

    static var playFocusGradient: LinearGradient {
        primaryCTAFocusedGradient
    }

    static var primaryAmberGradient: LinearGradient {
        primaryCTAFocusedGradient
    }

    static func topLightEdgeGradient(
        topColor: Color = LunaTheme.warmSpecular.opacity(0.15),
        sideColor: Color = LunaTheme.warmSpecular.opacity(0.02)
    ) -> LinearGradient {
        LinearGradient(
            colors: [topColor, sideColor],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func cardSubtitleColor(isFocused: Bool) -> Color {
        isFocused ? sandMuted : muted
    }

    static func color(fromHex rawHex: String?) -> Color? {
        guard var cleaned = rawHex?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cleaned.isEmpty else {
            return nil
        }
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let rgb = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

extension View {
    /// Subtle `0.8 pt` top-lit specular border (`warmSpecular` 15% top -> 2% bottom).
    func lunaTopLightEdge(
        cornerRadius: CGFloat = LunaTokens.Radius.card,
        topColor: Color = LunaTheme.warmSpecular.opacity(0.15),
        sideColor: Color = LunaTheme.warmSpecular.opacity(0.02),
        lineWidth: CGFloat = LunaTheme.topLitBorderWidth
    ) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LunaTheme.topLightEdgeGradient(topColor: topColor, sideColor: sideColor),
                    lineWidth: lineWidth
                )
                .allowsHitTesting(false)
        )
    }
}
