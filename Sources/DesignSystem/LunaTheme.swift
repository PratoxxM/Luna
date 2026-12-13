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
        case .cinema: return Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 22.0 / 255.0)
        case .living: return Color(red: 22.0 / 255.0, green: 22.0 / 255.0, blue: 21.0 / 255.0)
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
    /// Deep neutral-warm obsidian canvas (`#0E0E0D`) — zero slate-blue cast and zero brown fog.
    static let canvas = Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 13.0 / 255.0)
    /// Pure black (`#000000`) reserved for OLED video surface & startup curtain.
    static let pureBlack = LunaTokens.Surface.pureBlack
    /// Charcoal obsidian surface (`#1A1A19`) for cards, panels, and grouped blocks.
    static let surface = Color(red: 26.0 / 255.0, green: 26.0 / 255.0, blue: 25.0 / 255.0)
    /// Elevated charcoal (`#222221`) for resting secondary buttons & grouped Settings rows.
    static let surfaceRaised = Color(red: 34.0 / 255.0, green: 34.0 / 255.0, blue: 33.0 / 255.0)
    /// Highlighted charcoal (`#302F2D`) for focused/selected list rows & controls.
    static let surfaceSelected = Color(red: 48.0 / 255.0, green: 47.0 / 255.0, blue: 45.0 / 255.0)
    /// Elevated neutral-warm charcoal (`#2A2928`) for active controls, wide settings, drawer, and source-picker rows.
    static let surfaceElevated = Color(red: 42.0 / 255.0, green: 41.0 / 255.0, blue: 40.0 / 255.0)
    /// HDR/Dolby Vision-safe deep charcoal glass (`#181817` @ 95%) — avoids cold tvOS system blur 203-nit washout.
    static let cinemaGlass = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0).opacity(0.95)
    /// Framed dark charcoal pill surface (`#1E1E1D` @ 92%) for resting secondary action pills & HUD buttons.
    static let pillSurface = Color(red: 30.0 / 255.0, green: 30.0 / 255.0, blue: 29.0 / 255.0).opacity(0.92)
    /// Dark artwork scrim glass (`#121211` @ 88%) for poster corner pills & metadata badges.
    static let badgeDarkGlass = Color(red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 17.0 / 255.0).opacity(0.88)
    /// Crisp outer ring highlight reserved for focused always-amber `.primary` CTA & active segmented tabs.
    static let focusOuterContour = LunaTokens.Text.primary.opacity(0.92)

    /// Warm linen (`#F5F0E8`) for crisp, non-glaring primary titles & headings.
    static let linen = LunaTokens.Text.primary
    /// Warm parchment (`#C8BFB6`) for secondary labels and resting button copy.
    static let moonlight = LunaTokens.Text.secondary
    /// Daylight-calibrated warm taupe (`#A0968C`) — readable in bright rooms (Frame Pro) while gentle in dark OLED rooms.
    static let muted = LunaTokens.Text.muted
    /// Non-glaring warm-white cinema pause timeline fill (`#DDD6CC`).
    static let pauseWarmLine = LunaTokens.Text.pauseLine

    /// Muted antique bronze-brass (`#C48C3A`) — primary accent reserved for Siri Remote focus & «Spill av» (`6.78:1` vs `#0A0908`).
    static let amber = LunaTokens.Accent.primary
    /// Deeper warm bronze (`#9E6E27`) for subtle primary gradient depth.
    static let amberDeep = LunaTokens.Accent.deep
    /// Calm sage-emerald (`#5EBF8E`) reserved for healthy status, NVMe badges & Sett checkmarks.
    static let emerald = LunaTokens.Status.ok
    static let statusOk = LunaTokens.Status.ok
    /// Dedicated warm ochre warning (`#E0A84B`) — distinct from focus bronze so warnings never reuse focus gold.
    static let warn = LunaTokens.Status.warn
    /// Warm terracotta (`#D96B52`) reserved for destructive/error actions & alerts.
    static let coral = LunaTokens.Status.danger
    static let danger = LunaTokens.Status.danger

    /// Storage tier colors shared across iPhone & tvOS.
    static let tierNvme = LunaTokens.Tier.nvme
    static let tierArchive = LunaTokens.Tier.archive

    /// Warm cream border tokens (`#FFF4E6`) used at 10–18% opacity for 1 pt matte hairlines.
    static let warmBorderSubtle = LunaTokens.Edge.top1
    static let warmBorder = LunaTokens.Edge.top2
    static let warmBorderStrong = LunaTokens.Edge.top3

    /// Calm antique bronze Siri Remote focus border & highlight tokens.
    static let focusGoldBorder = LunaTokens.Accent.line
    /// Subtle warm bronze highlight reserved for focused `PrimaryPlayButton` («Spill av»).
    static let playFocusTop = LunaTokens.Accent.playFocusTop

    static let horizontalGutter: CGFloat = LunaTokens.Layout.gutter
    static let posterRadius: CGFloat = LunaTokens.Radius.poster
    static let cardRadius: CGFloat = LunaTokens.Radius.card
    static let posterGridColumns: [GridItem] = Array(
        repeating: GridItem(.fixed(LunaTokens.Layout.gridPosterW), spacing: LunaTokens.Layout.gridCardGap, alignment: .topLeading),
        count: 6
    )

    static var playFocusGradient: LinearGradient {
        LinearGradient(
            colors: [playFocusTop, amber, amberDeep],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var primaryAmberGradient: LinearGradient {
        LinearGradient(
            colors: [amber, amberDeep],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func topLightEdgeGradient(
        topColor: Color = LunaTokens.Edge.top2,
        sideColor: Color = .clear
    ) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: topColor, location: 0.0),
                .init(color: topColor.opacity(0.32), location: 0.14),
                .init(color: sideColor, location: 0.42),
                .init(color: sideColor, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func cardTitleColor() -> Color {
        linen
    }

    static func cardSubtitleColor(isFocused: Bool) -> Color {
        isFocused ? moonlight : muted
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
    /// True 1 pt overhead lamp highlight along the top edge (`Edge.top2` fading downward),
    /// giving OLED surfaces physical depth without cold black drop shadows.
    func lunaTopLightEdge(
        cornerRadius: CGFloat = LunaTokens.Radius.card,
        topColor: Color = LunaTokens.Edge.top2,
        sideColor: Color = .clear,
        lineWidth: CGFloat = 1.0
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
