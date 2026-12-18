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
    // MARK: - Canonical "Nordic Cinema Lounge" Palette

    /// Pure OLED black (`#000000`) — reserved exclusively for `player-curtain`.
    static let oledBlack = Color(red: 0.0, green: 0.0, blue: 0.0)
    /// Primary warm Nordic charcoal-espresso base (`#17130F`) across all app screens.
    static let espressoBase = Color(red: 23.0 / 255.0, green: 19.0 / 255.0, blue: 15.0 / 255.0)
    /// Secondary background, panel, modal, and resting control surface (`#211A14`).
    static let surfacePanel = Color(red: 33.0 / 255.0, green: 26.0 / 255.0, blue: 20.0 / 255.0)
    /// Elevated card and focused control surface (`#292119`).
    static let surfaceCard = Color(red: 41.0 / 255.0, green: 33.0 / 255.0, blue: 25.0 / 255.0)
    /// Subtle upper atmospheric panel tone (`#211A14`).
    static let walnutGlow = surfacePanel
    /// Soft champagne accent (`#D6B77A`) for focus edges, progress & active icons.
    static let champagneLight = Color(red: 214.0 / 255.0, green: 183.0 / 255.0, blue: 122.0 / 255.0)
    /// Deep champagne stop (`#B59254`) for accent gradients.
    static let champagneDeep = Color(red: 181.0 / 255.0, green: 146.0 / 255.0, blue: 84.0 / 255.0)
    /// Calibrated brushed bronze-gold light stop (`#C2A070`) for switches & highlights.
    static let ctaBronzeLight = Color(red: 194.0 / 255.0, green: 160.0 / 255.0, blue: 112.0 / 255.0)
    /// Calibrated brushed bronze-gold deep stop (`#A27E50`) for switches & highlights.
    static let ctaBronzeDeep = Color(red: 162.0 / 255.0, green: 126.0 / 255.0, blue: 80.0 / 255.0)
    /// Deep espresso ink (`#1A1109`) for high-contrast dark ink over bright surfaces.
    static let espressoInk = Color(red: 26.0 / 255.0, green: 17.0 / 255.0, blue: 9.0 / 255.0)
    /// Warm ivory primary text (`#F4EBDD`; capped at 86% opacity for body copy & HDR player).
    static let linenPrimary = Color(red: 244.0 / 255.0, green: 235.0 / 255.0, blue: 221.0 / 255.0)
    /// Warm sand (`#B8A997`) for secondary copy, metadata & resting controls.
    static let sandMuted = Color(red: 184.0 / 255.0, green: 169.0 / 255.0, blue: 151.0 / 255.0)
    /// Warm specular highlight (`#FFF4E8`) for subtle edge refraction.
    static let warmSpecular = Color(red: 255.0 / 255.0, green: 244.0 / 255.0, blue: 232.0 / 255.0)
    /// Warm copper/terracotta (`#D97757`) for destructive actions, maintenance & error indicators.
    static let terracottaAlert = Color(red: 217.0 / 255.0, green: 119.0 / 255.0, blue: 87.0 / 255.0)

    // MARK: - Nordic Cinema Lounge Gradients & Control Surfaces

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

    static let controlFocusedFill: Color = surfaceCard
    static let controlRestingFill: Color = surfacePanel
    static let controlSelectedFill: Color = surfaceCard
    static let controlFocusedBorderColor: Color = champagneLight
    static let controlFocusedBorderWidth: CGFloat = 1.5

    static let controlSelectedBorderColor: Color = champagneLight.opacity(0.32)
    static let controlSelectedBorderWidth: CGFloat = 1.0
    static let controlRestingBorderColor: Color = warmSpecular.opacity(0.11)

    static let primaryCTARestingBorderColor: Color = champagneLight.opacity(0.24)

    static let destructiveFocusedSurface = Color(red: 49.0 / 255.0, green: 34.0 / 255.0, blue: 28.0 / 255.0)
    static let destructiveFocusedBorderColor: Color = terracottaAlert
    static let destructiveRestingBorderColor: Color = terracottaAlert.opacity(0.36)
    static let modalBorderColor: Color = champagneLight.opacity(0.14)
    /// Muted warm bronze-champagne track for ON switches (`#705A38` resting / `#866C44` focused)
    /// so active switches never glare in peripheral vision on OLED.
    static let toggleOnTrackResting = Color(red: 112.0 / 255.0, green: 90.0 / 255.0, blue: 56.0 / 255.0)
    static let toggleOnTrackFocused = Color(red: 134.0 / 255.0, green: 108.0 / 255.0, blue: 68.0 / 255.0)
    static let toggleOffTrack = surfaceCard
    /// Calm `#D6B77A` @ 16% border for floating player cards (e.g. `Neste episode`).
    static let playerCardBorderColor: Color = champagneLight.opacity(0.16)

    static var topLitBorderGradient: LinearGradient {
        LinearGradient(
            colors: [warmSpecular.opacity(0.14), warmSpecular.opacity(0.03)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static let topLitBorderWidth: CGFloat = 0.8
    static let rowSeparator = linenPrimary.opacity(0.06)
    static let bodyTextPrimary = linenPrimary.opacity(0.86)
    static let hdrSafeTextPrimary = linenPrimary.opacity(0.86)
    static let bodyLineSpacing: CGFloat = 5.0
    static let techBadgeTracking: CGFloat = 0.75
    static let cinemaTagRadius: CGFloat = 6.0
    static let modalRowRadius: CGFloat = 10.0

    // MARK: - Semantic Surface & Ink Aliases

    static let canvas = espressoBase
    static let pureBlack = oledBlack
    static let surface = surfacePanel
    static let surfaceRaised = surfaceCard
    static let surfaceElevated = surfaceCard
    static let surfaceSelected = Color(red: 50.0 / 255.0, green: 40.0 / 255.0, blue: 30.0 / 255.0)
    static let cinemaGlass = surfacePanel.opacity(0.92)
    static let pillSurface = surfacePanel.opacity(0.90)
    static let badgeDarkGlass = surfaceCard.opacity(0.92)
    static let focusOuterContour = champagneLight.opacity(0.45)

    static let linen = linenPrimary
    static let moonlight = sandMuted
    /// Calibrated warm taupe (`#A69786`) harmonized with `#B8A997` (`6.5:1` on `#17130F`).
    static let muted = Color(red: 166.0 / 255.0, green: 151.0 / 255.0, blue: 134.0 / 255.0)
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
    static let posterRadius: CGFloat = 14.0
    static let cardRadius: CGFloat = 14.0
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
        isFocused ? sandMuted : sandMuted.opacity(0.82)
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
