import SwiftUI

/// Calm Tier 2 smoked scrim pill placed on card artwork (zero `.ultraThinMaterial`, zero flat gray borders).
struct LunaArtBadge: View {
    nonisolated static let badgeCornerRadius: CGFloat = 9
    nonisolated static let badgeHorizontalPadding: CGFloat = 14
    nonisolated static let badgeVerticalPadding: CGFloat = 6
    nonisolated static let badgeMinWidth: CGFloat = 92

    let label: String?
    let systemImage: String?
    let dotColor: Color?
    let iconColor: Color

    init(
        label: String,
        dotColor: Color? = nil
    ) {
        self.label = label
        self.systemImage = nil
        self.dotColor = dotColor
        self.iconColor = LunaTheme.linenPrimary
    }

    private init(systemImage: String, iconColor: Color) {
        self.label = nil
        self.systemImage = systemImage
        self.dotColor = nil
        self.iconColor = iconColor
    }

    static func watchedCheckmark() -> LunaArtBadge {
        LunaArtBadge(systemImage: "checkmark", iconColor: LunaTheme.champagneLight)
    }

    var body: some View {
        if label == nil, let systemImage {
            Image(systemName: systemImage)
                .font(LunaTheme.Font.badge.weight(.semibold))
                .foregroundStyle(iconColor)
                .frame(width: 32, height: 32)
                .lunaSmokedSurface(isCapsule: true)
                .shadow(color: Color.black.opacity(0.45), radius: 4, x: 0, y: 1)
        } else if let label {
            let badgeShape = RoundedRectangle(cornerRadius: Self.badgeCornerRadius, style: .continuous)
            HStack(spacing: 6) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                }
                Text(label)
                    .font(LunaTheme.Font.badge.weight(.medium))
                    .tracking(0.25)
                    .foregroundStyle(LunaTheme.linenPrimary.opacity(0.92))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, Self.badgeHorizontalPadding)
            .padding(.vertical, Self.badgeVerticalPadding)
            .frame(minWidth: Self.badgeMinWidth)
            .background {
                ZStack {
                    badgeShape.fill(Color(red: 32.0 / 255.0, green: 25.0 / 255.0, blue: 19.0 / 255.0).opacity(0.76))
                    badgeShape.fill(
                        LinearGradient(
                            colors: [LunaTheme.warmSpecular.opacity(0.08), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .overlay {
                badgeShape
                    .strokeBorder(
                        LunaTheme.topLightEdgeGradient(
                            topColor: LunaTheme.specularRimTop.opacity(0.32),
                            sideColor: LunaTheme.warmSpecular.opacity(0.05)
                        ),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.black.opacity(0.28), radius: 8, x: 0, y: 3)
        }
    }
}

/// Top-right frameless smoked-glass `Ny ep.` badge without leading bullet dot.
struct LunaNewEpisodeCornerBadge: View {
    nonisolated static let labelText: String = "Ny ep."
    nonisolated static let showsLeadingDot: Bool = false

    var body: some View {
        LunaArtBadge(label: Self.labelText)
    }
}

/// Calm metadata row rendering `★` alongside `.monospacedDigit()` year/tech prefix, score & muted watched mark.
struct LunaCardMetaTextView: View {
    let leadingMetaPrefix: String?
    let year: Int?
    let rating: Double?
    let fallbackTypeLabel: String?
    let showsWatchedCheckmark: Bool
    let textColor: Color
    let starColor: Color
    let watchedCheckmarkColor: Color
    let font: SwiftUI.Font

    init(
        leadingMetaPrefix: String? = nil,
        year: Int?,
        rating: Double?,
        fallbackTypeLabel: String? = nil,
        showsWatchedCheckmark: Bool = false,
        isFocused: Bool,
        font: SwiftUI.Font = LunaTheme.Font.caption
    ) {
        self.leadingMetaPrefix = leadingMetaPrefix
        self.year = year
        self.rating = rating
        self.fallbackTypeLabel = fallbackTypeLabel
        self.showsWatchedCheckmark = showsWatchedCheckmark
        self.textColor = LunaTheme.cardSubtitleColor(isFocused: isFocused)
        self.starColor = isFocused ? LunaTheme.champagneLight : LunaTheme.sandMuted
        self.watchedCheckmarkColor = LunaTheme.champagneLight.opacity(isFocused ? 0.95 : 0.72)
        self.font = font
    }

    init(
        leadingMetaPrefix: String? = nil,
        year: Int?,
        rating: Double?,
        fallbackTypeLabel: String? = nil,
        showsWatchedCheckmark: Bool = false,
        textColor: Color,
        starColor: Color = LunaTheme.sandMuted,
        watchedCheckmarkColor: Color = LunaTheme.champagneLight.opacity(0.72),
        font: SwiftUI.Font = LunaTheme.Font.subtitle
    ) {
        self.leadingMetaPrefix = leadingMetaPrefix
        self.year = year
        self.rating = rating
        self.fallbackTypeLabel = fallbackTypeLabel
        self.showsWatchedCheckmark = showsWatchedCheckmark
        self.textColor = textColor
        self.starColor = starColor
        self.watchedCheckmarkColor = watchedCheckmarkColor
        self.font = font
    }

    var body: some View {
        let prefixText: String? = {
            if let cleaned = leadingMetaPrefix?.trimmingCharacters(in: .whitespacesAndNewlines),
               !cleaned.isEmpty {
                return cleaned
            }
            return year.map(String.init)
        }()
        let hasPrefix = prefixText != nil
        let hasRating = (rating ?? 0) > 0
        let hasFallback = !hasPrefix && !hasRating && !(fallbackTypeLabel?.isEmpty ?? true)
        HStack(spacing: 0) {
            if let prefixText {
                Text(prefixText)
                    .foregroundStyle(textColor)
            }
            if hasPrefix && hasRating {
                Text("\u{00A0}· ")
                    .foregroundStyle(textColor)
            }
            if let rating, rating > 0 {
                Text("★")
                    .foregroundStyle(starColor)
                Text(" \(LunaCopy.formatDecimal(rating, decimals: 1))")
                    .foregroundStyle(textColor)
            }
            if hasFallback, let fallbackTypeLabel {
                Text(fallbackTypeLabel)
                    .foregroundStyle(textColor)
            }
            if showsWatchedCheckmark {
                if hasPrefix || hasRating || hasFallback {
                    Text("\u{00A0}· ")
                        .foregroundStyle(textColor)
                }
                Text("✓")
                    .foregroundStyle(watchedCheckmarkColor)
            }
        }
        .font(font.monospacedDigit())
        .lineLimit(1)
        .truncationMode(.tail)
    }
}

/// Shared thin muted beeswax/bronze (`#B59867`) playback progress capsule (`2% < pct < 95%`) across poster, backdrop & episode cards.
struct LunaCardProgressBar: View {
    nonisolated static let fillColor: Color = LunaTheme.progressBronze

    let percent: Double
    let trackWidth: CGFloat
    let height: CGFloat

    init(percent: Double?, trackWidth: CGFloat, height: CGFloat = 4.5) {
        self.percent = min(100.0, max(0.0, percent ?? 0))
        self.trackWidth = max(0, trackWidth)
        self.height = max(2, height)
    }

    var isVisible: Bool {
        percent > 2 && percent < 95
    }

    nonisolated static func filledWidth(percent: Double?, trackWidth: CGFloat) -> CGFloat {
        let clampedPercent = min(100.0, max(0.0, percent ?? 0))
        let clampedTrack = max(0, trackWidth)
        return clampedTrack * CGFloat(clampedPercent / 100.0)
    }

    var body: some View {
        if isVisible {
            ZStack(alignment: .leading) {
                Capsule().fill(LunaTheme.warmSpecular.opacity(0.18))
                Capsule()
                    .fill(Self.fillColor)
                    .frame(width: Self.filledWidth(percent: percent, trackWidth: trackWidth))
            }
            .frame(width: trackWidth, height: height)
        }
    }
}

/// Subtle `8 pt` storage tier indicator placed ahead of card/detail metadata text (never over artwork).
struct LunaTierDotView: View {
    enum TierIndicatorStyle: Equatable, Sendable {
        case nvme
        case archive
        case split
        case none
    }

    let availability: TvAvailabilityInfo

    init(availability: TvAvailabilityInfo) {
        self.availability = availability
    }

    nonisolated static func resolveIndicatorStyle(for availability: TvAvailabilityInfo) -> TierIndicatorStyle {
        if availability.isLocalSplit { return .split }
        if availability.isLocalNvme { return .nvme }
        if availability.isLocalArchive { return .archive }
        return .none
    }

    var body: some View {
        switch Self.resolveIndicatorStyle(for: availability) {
        case .nvme:
            Circle()
                .fill(LunaTheme.tierNvme)
                .frame(width: 8, height: 8)
                .accessibilityLabel(availability.resolvedBenefitLabel)
        case .archive:
            Circle()
                .strokeBorder(LunaTheme.tierArchive, lineWidth: 1.5)
                .frame(width: 8, height: 8)
                .accessibilityLabel(availability.resolvedBenefitLabel)
        case .split:
            Circle()
                .fill(LunaTheme.tierNvme)
                .overlay(
                    Circle()
                        .strokeBorder(LunaTheme.tierArchive, lineWidth: 1.5)
                )
                .frame(width: 8, height: 8)
                .accessibilityLabel(availability.resolvedBenefitLabel)
        case .none:
            EmptyView()
        }
    }
}

/// Canonical `56×56 pt` circular icon button:
/// - Unfocused: `#211A14` surface + `#B8A997` icon (or `#292119` + `#D6B77A` when selected)
/// - Focused: `#292119` surface + `1.5 pt` `#D6B77A` border + `#F4EBDD` icon + two-layer focus lift.
struct LunaIconButton: View {
    let systemImage: String
    let isSelected: Bool
    let selectedIconColor: Color?
    let externalIsFocused: Bool?
    let diameter: CGFloat
    let accessibilityLabel: String
    let action: () -> Void

    @FocusState private var isDirectFocused: Bool

    init(
        systemImage: String,
        isSelected: Bool = false,
        selectedIconColor: Color? = nil,
        externalIsFocused: Bool? = nil,
        diameter: CGFloat = LunaTokens.Layout.iconButton,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.selectedIconColor = selectedIconColor
        self.externalIsFocused = externalIsFocused
        self.diameter = diameter
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    nonisolated static func resolveIconForeground(
        isFocused: Bool,
        isSelected: Bool,
        selectedColor: Color? = nil
    ) -> Color {
        if isFocused {
            return LunaTheme.linenPrimary
        }
        return isSelected ? (selectedColor ?? LunaTheme.primaryRestingIconColor) : LunaTheme.sandMuted
    }

    nonisolated static func resolvedSymbolWeight(for systemImage: String) -> SwiftUI.Font.Weight {
        switch systemImage {
        case "checkmark", "plus", "ellipsis", "arrow.counterclockwise":
            return .semibold
        default:
            return .medium
        }
    }

    nonisolated static func resolveBorderColor(
        isFocused: Bool,
        isSelected: Bool
    ) -> Color {
        .clear
    }

    var body: some View {
        Button(action: action) {
            LunaIconButtonLabel(
                systemImage: systemImage,
                isSelected: isSelected,
                selectedIconColor: selectedIconColor,
                diameter: diameter,
                externalFocus: externalIsFocused ?? isDirectFocused
            )
        }
        .lunaChromelessButton(Circle())
        .focused($isDirectFocused)
        .focusEffectDisabled(true)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct LunaIconButtonLabel: View {
    @Environment(\.isFocused) private var envFocused

    let systemImage: String
    let isSelected: Bool
    let selectedIconColor: Color?
    let diameter: CGFloat
    let externalFocus: Bool

    private var effectiveFocused: Bool {
        envFocused || externalFocus
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(LunaTheme.Font.tabIcon.weight(LunaIconButton.resolvedSymbolWeight(for: systemImage)))
            .foregroundStyle(
                LunaIconButton.resolveIconForeground(
                    isFocused: effectiveFocused,
                    isSelected: isSelected,
                    selectedColor: selectedIconColor
                )
            )
            .transaction { $0.animation = nil }
            .frame(width: diameter, height: diameter)
            .background {
                if effectiveFocused {
                    Circle().fill(LunaTheme.controlFocusedGradient)
                } else if isSelected {
                    Circle().fill(LunaTheme.primaryCTARestingFill)
                } else {
                    Circle().fill(LunaTheme.surfacePanel)
                }
            }
            .overlay {
                if effectiveFocused {
                    Circle()
                        .strokeBorder(LunaTheme.specularFocusRimGradient, lineWidth: LunaTheme.controlFocusedBorderWidth)
                        .allowsHitTesting(false)
                } else if isSelected {
                    Circle()
                        .strokeBorder(LunaTheme.selectedRestingRimGradient, lineWidth: 1.0)
                        .allowsHitTesting(false)
                } else {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: LunaTheme.warmSpecular.opacity(0.16), location: 0.0),
                                    .init(color: LunaTheme.warmSpecular.opacity(0.06), location: 0.55),
                                    .init(color: LunaTheme.warmSpecular.opacity(0.03), location: 1.0),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                        .allowsHitTesting(false)
                }
            }
            .lunaFocusSurface(.control, isFocused: effectiveFocused, cornerRadius: LunaTokens.Radius.pill)
    }
}
