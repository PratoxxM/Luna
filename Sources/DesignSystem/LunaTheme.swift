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

    // MARK: - Directional Lampelys & Tactile Surface Tokens

    /// Top-lit muted beeswax/champagne specular rim (`#C2A36E`).
    static let specularRimTop = Color(red: 194.0 / 255.0, green: 163.0 / 255.0, blue: 110.0 / 255.0)
    /// Patinated mid-bronze rim stop (`#7A603E`).
    static let specularRimMid = Color(red: 122.0 / 255.0, green: 96.0 / 255.0, blue: 62.0 / 255.0)
    /// Deep dark-bronze lower rim stop (`#3D2F1F`).
    static let specularRimBottom = Color(red: 61.0 / 255.0, green: 47.0 / 255.0, blue: 31.0 / 255.0)

    /// Focused control vertical mahogany/espresso gradient stops (`#2E2319` -> `#1D1610`).
    static let controlFocusedTop = Color(red: 46.0 / 255.0, green: 35.0 / 255.0, blue: 25.0 / 255.0)
    static let controlFocusedBottom = Color(red: 29.0 / 255.0, green: 22.0 / 255.0, blue: 16.0 / 255.0)
    /// Focused destructive control stops (`#31201A` -> `#1E1410`).
    static let destructiveFocusedTop = Color(red: 49.0 / 255.0, green: 32.0 / 255.0, blue: 26.0 / 255.0)
    static let destructiveFocusedBottom = Color(red: 30.0 / 255.0, green: 20.0 / 255.0, blue: 16.0 / 255.0)
    /// Focused modal row stops (`#2C2219` -> `#1F1812`).
    static let modalRowFocusedTop = Color(red: 44.0 / 255.0, green: 34.0 / 255.0, blue: 25.0 / 255.0)
    static let modalRowFocusedBottom = Color(red: 31.0 / 255.0, green: 24.0 / 255.0, blue: 18.0 / 255.0)

    /// Resting primary CTA fill (`#251C15`), muted gold icon (`#C8AC78`) & warm ivory label (`#E8DECE`).
    static let primaryCTARestingFill = Color(red: 37.0 / 255.0, green: 28.0 / 255.0, blue: 21.0 / 255.0)
    static let primaryRestingIconColor = Color(red: 200.0 / 255.0, green: 172.0 / 255.0, blue: 120.0 / 255.0)
    static let primaryRestingLabelColor = Color(red: 232.0 / 255.0, green: 222.0 / 255.0, blue: 206.0 / 255.0)
    /// Resting active fill for Settings sidebar & utility top-bar buttons (`#241C15`).
    static let sidebarSelectedRestingFill = Color(red: 36.0 / 255.0, green: 28.0 / 255.0, blue: 21.0 / 255.0)
    /// Calibrated resting title ink for poster, backdrop & episode cards (`#CFC3B4`).
    static let restingCardTitleColor = Color(red: 207.0 / 255.0, green: 195.0 / 255.0, blue: 180.0 / 255.0)
    /// Warm champagne triangle fill (`#EADBC3`) for the focused `Fortsett` card play badge.
    static let continuePlayTriangleColor = Color(red: 234.0 / 255.0, green: 219.0 / 255.0, blue: 195.0 / 255.0)
    /// Emphasized active-menu pill surface (`#36291C`) for open player drawers.
    static let emphasizedSelectedPillFill = Color(red: 54.0 / 255.0, green: 41.0 / 255.0, blue: 28.0 / 255.0)
    /// Card focus double-edge tokens: inner espresso separator (`#0D0A07`), bolder specular bronze rim & warm halo.
    static let cardFocusInnerSeparator = Color(red: 13.0 / 255.0, green: 10.0 / 255.0, blue: 7.0 / 255.0)
    static let cardSpecularRimTop = Color(red: 222.0 / 255.0, green: 192.0 / 255.0, blue: 136.0 / 255.0)
    static let cardSpecularRimMid = Color(red: 140.0 / 255.0, green: 110.0 / 255.0, blue: 70.0 / 255.0)
    static let cardSpecularRimBottom = Color(red: 74.0 / 255.0, green: 57.0 / 255.0, blue: 37.0 / 255.0)
    static let cardFocusHaloColor = Color(red: 200.0 / 255.0, green: 168.0 / 255.0, blue: 112.0 / 255.0)
    /// Authoritative focused primary CTA mahogany stops (`#3A2B1E` -> `#201710`) & rim (`#DFC28C` -> `#7A5E3C`).
    static let primaryCTAFocusedTop = Color(red: 58.0 / 255.0, green: 43.0 / 255.0, blue: 30.0 / 255.0)
    static let primaryCTAFocusedBottom = Color(red: 32.0 / 255.0, green: 23.0 / 255.0, blue: 16.0 / 255.0)
    static let primaryCTARimTop = Color(red: 223.0 / 255.0, green: 194.0 / 255.0, blue: 140.0 / 255.0)
    static let primaryCTARimBottom = Color(red: 122.0 / 255.0, green: 94.0 / 255.0, blue: 60.0 / 255.0)
    static let primaryCTAFocusedBorderWidth: CGFloat = 1.75
    /// Quiet resting secondary control fill (`#1C1611`) and recessed grid cell fill (`#1A140F`).
    static let secondaryRestingFill = Color(red: 28.0 / 255.0, green: 22.0 / 255.0, blue: 17.0 / 255.0)
    static let gridCellRestingFill = Color(red: 26.0 / 255.0, green: 20.0 / 255.0, blue: 15.0 / 255.0)
    /// Top bar focused pill top stop (`#281F17`) & resting active thread (`#B89B6A`).
    static let tabFocusedTop = Color(red: 40.0 / 255.0, green: 31.0 / 255.0, blue: 23.0 / 255.0)
    static let tabActiveThread = Color(red: 184.0 / 255.0, green: 155.0 / 255.0, blue: 106.0 / 255.0)
    /// Calibrated muted beeswax/bronze progress bar fill (`#B59867`).
    static let progressBronze = Color(red: 181.0 / 255.0, green: 152.0 / 255.0, blue: 103.0 / 255.0)
    /// Soft warm bronze under-glow tint beneath focused surfaces.
    static let focusUnderGlowColor = Color(red: 168.0 / 255.0, green: 132.0 / 255.0, blue: 82.0 / 255.0)

    /// Recessed dark capsule rail fill (`#14100C`) for segmented controls and sync steppers.
    static let segmentedWellFill = Color(red: 20.0 / 255.0, green: 16.0 / 255.0, blue: 12.0 / 255.0)
    /// Selected-unfocused pill/sidebar fill (`#261D15`) resting quietly with zero glow.
    static let segmentSelectedFill = Color(red: 38.0 / 255.0, green: 29.0 / 255.0, blue: 21.0 / 255.0)
    /// Pairing plaque vertical mahogany/espresso gradient stops (`#211A14` -> `#18130E`).
    static let pairingTileTop = Color(red: 33.0 / 255.0, green: 26.0 / 255.0, blue: 20.0 / 255.0)
    static let pairingTileBottom = Color(red: 24.0 / 255.0, green: 19.0 / 255.0, blue: 14.0 / 255.0)
    /// Muted champagne numeral ink (`#D2B47E`) inside onboarding pairing plaques.
    static let pairingDigitChampagne = Color(red: 210.0 / 255.0, green: 180.0 / 255.0, blue: 126.0 / 255.0)

    /// Subtle recessed inner bevel for capsule segmented/stepper rails.
    static var segmentedWellRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color.black.opacity(0.42), location: 0.0),
                .init(color: warmSpecular.opacity(0.08), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Razor-thin warm top reflection for Settings group cards.
    static var settingsGroupRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: warmSpecular.opacity(0.16), location: 0.0),
                .init(color: specularRimMid.opacity(0.09), location: 0.38),
                .init(color: warmSpecular.opacity(0.025), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Calm top-lit bronze specular edge for HDR-safe player overlays and floating cards.
    static var playerOverlayRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: specularRimTop.opacity(0.24), location: 0.0),
                .init(color: specularRimMid.opacity(0.11), location: 0.45),
                .init(color: warmSpecular.opacity(0.03), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Jewel-like top-lit bronze rim for onboarding pairing plaques.
    static var pairingTileRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: specularRimTop.opacity(0.46), location: 0.0),
                .init(color: specularRimMid.opacity(0.18), location: 0.48),
                .init(color: specularRimBottom.opacity(0.08), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var specularFocusRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: specularRimTop.opacity(0.78), location: 0.0),
                .init(color: specularRimMid.opacity(0.38), location: 0.48),
                .init(color: specularRimBottom.opacity(0.22), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var cardSpecularFocusRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: cardSpecularRimTop.opacity(0.90), location: 0.0),
                .init(color: cardSpecularRimMid.opacity(0.68), location: 0.48),
                .init(color: cardSpecularRimBottom.opacity(0.52), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var primaryCTAFocusedMahoganyGradient: LinearGradient {
        LinearGradient(
            colors: [primaryCTAFocusedTop, primaryCTAFocusedBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var primaryCTAFocusedRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: primaryCTARimTop.opacity(0.92), location: 0.0),
                .init(color: Color(red: 174.0 / 255.0, green: 140.0 / 255.0, blue: 92.0 / 255.0).opacity(0.68), location: 0.50),
                .init(color: primaryCTARimBottom.opacity(0.56), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var destructiveSpecularFocusRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: terracottaAlert.opacity(0.72), location: 0.0),
                .init(color: Color(red: 150.0 / 255.0, green: 74.0 / 255.0, blue: 52.0 / 255.0).opacity(0.36), location: 0.48),
                .init(color: Color(red: 72.0 / 255.0, green: 36.0 / 255.0, blue: 26.0 / 255.0).opacity(0.22), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var primaryRestingRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: primaryRestingIconColor.opacity(0.28), location: 0.0),
                .init(color: specularRimMid.opacity(0.11), location: 0.50),
                .init(color: specularRimBottom.opacity(0.06), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var selectedRestingRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: specularRimTop.opacity(0.36), location: 0.0),
                .init(color: specularRimMid.opacity(0.16), location: 0.52),
                .init(color: specularRimBottom.opacity(0.10), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var emphasizedSelectedRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: specularRimTop.opacity(0.68), location: 0.0),
                .init(color: specularRimMid.opacity(0.46), location: 0.52),
                .init(color: specularRimBottom.opacity(0.32), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var controlRestingRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: warmSpecular.opacity(0.13), location: 0.0),
                .init(color: warmSpecular.opacity(0.04), location: 0.55),
                .init(color: warmSpecular.opacity(0.02), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var gridCellRestingRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: warmSpecular.opacity(0.09), location: 0.0),
                .init(color: warmSpecular.opacity(0.025), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var modalShellRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: warmSpecular.opacity(0.16), location: 0.0),
                .init(color: specularRimMid.opacity(0.10), location: 0.45),
                .init(color: warmSpecular.opacity(0.03), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var controlFocusedGradient: LinearGradient {
        LinearGradient(
            colors: [controlFocusedTop, controlFocusedBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var destructiveFocusedGradient: LinearGradient {
        LinearGradient(
            colors: [destructiveFocusedTop, destructiveFocusedBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var modalRowFocusedGradient: LinearGradient {
        LinearGradient(
            colors: [modalRowFocusedTop, modalRowFocusedBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var tabFocusedPillGradient: LinearGradient {
        LinearGradient(
            colors: [tabFocusedTop, controlFocusedBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static let controlFocusedFill: Color = surfaceCard
    static let controlRestingFill: Color = secondaryRestingFill
    static let controlSelectedFill: Color = surfaceCard
    static let controlFocusedBorderColor: Color = specularRimTop.opacity(0.78)
    static let controlFocusedBorderWidth: CGFloat = 1.25

    static let controlSelectedBorderColor: Color = champagneLight.opacity(0.32)
    static let controlSelectedBorderWidth: CGFloat = 1.0
    static let controlRestingBorderColor: Color = warmSpecular.opacity(0.11)

    static let primaryCTARestingBorderColor: Color = champagneLight.opacity(0.24)

    static let destructiveFocusedSurface: Color = destructiveFocusedTop
    static let destructiveFocusedBorderColor: Color = terracottaAlert.opacity(0.72)
    static let destructiveRestingBorderColor: Color = terracottaAlert.opacity(0.36)
    static let modalBorderColor: Color = champagneLight.opacity(0.14)
    /// Deep patinated antique-bronze track for ON switches (`#6E5638` resting / `#7D6240` focused)
    /// paired with a soft warm ivory thumb (`#E6DACA` / HDR-safe ivory) so active switches never glare on OLED.
    static let toggleOnTrackResting = Color(red: 110.0 / 255.0, green: 86.0 / 255.0, blue: 56.0 / 255.0)
    static let toggleOnTrackFocused = Color(red: 125.0 / 255.0, green: 98.0 / 255.0, blue: 64.0 / 255.0)
    static let toggleOnThumbResting = Color(red: 230.0 / 255.0, green: 218.0 / 255.0, blue: 202.0 / 255.0)
    static let toggleOnThumbHDRSafe = Color(red: 214.0 / 255.0, green: 202.0 / 255.0, blue: 186.0 / 255.0)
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
    static let modalRowRadius: CGFloat = 12.0
    static let settingsSidebarRowRadius: CGFloat = 13.0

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
