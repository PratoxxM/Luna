import SwiftUI

/// Calm Tier 2 smoked scrim pill placed on card artwork (zero `.ultraThinMaterial`, zero flat gray borders).
struct LunaArtBadge: View {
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
            LunaSmokedBadge(
                text: label,
                dotColor: dotColor,
                textColor: LunaTheme.linenPrimary,
                cornerRadius: 8,
                horizontalPadding: 12,
                verticalPadding: 5,
                tracking: 0
            )
            .shadow(color: Color.black.opacity(0.40), radius: 3, x: 0, y: 1)
        }
    }
}

/// Top-right Tier 2 smoked glass storage pill (`[NVMe]`, `[Arkiv]`, or `[✓ · Arkiv]` on compact shelves) with `.tracking(0.5)`.
struct LunaStorageCornerBadge: View {
    let availability: TvAvailabilityInfo
    var showsWatchedPrefix: Bool = false

    var body: some View {
        let style = LunaTierDotView.resolveIndicatorStyle(for: availability)
        if style != .none {
            let baseLabel = style == .archive ? LunaCopy.storageCompactArchiveLabel : LunaCopy.storageCompactNvmeLabel
            let label = showsWatchedPrefix ? "✓ · \(baseLabel)" : baseLabel

            LunaSmokedBadge(
                text: label,
                textColor: LunaTheme.linenPrimary,
                cornerRadius: 8,
                horizontalPadding: 10,
                verticalPadding: 4,
                tracking: LunaTheme.techBadgeTracking
            )
            .accessibilityLabel(availability.resolvedBenefitLabel)
        }
    }
}

/// Top-right smoked glass pill (`[● Ny ep.]`) with golden dot — never a solid yellow brick.
struct LunaNewEpisodeCornerBadge: View {
    var body: some View {
        LunaSmokedBadge(
            text: "Ny ep.",
            dotColor: LunaTheme.champagneLight,
            textColor: LunaTheme.linenPrimary,
            cornerRadius: 8,
            horizontalPadding: 10,
            verticalPadding: 4,
            tracking: 0
        )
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

/// Shared thin `champagneLight` playback progress capsule (`2% < pct < 95%`) across poster, backdrop & episode cards.
struct LunaCardProgressBar: View {
    let percent: Double
    let trackWidth: CGFloat
    let height: CGFloat

    init(percent: Double?, trackWidth: CGFloat, height: CGFloat = 5) {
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
                Capsule().fill(LunaTheme.warmSpecular.opacity(0.20))
                Capsule()
                    .fill(LunaTheme.champagneLight)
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

/// Canonical `56×56 pt` circular icon button with frameless smoked glass at rest,
/// `champagneLight @ 18%` when active unfocused, and `champagneGradient` + two-layer focus lift when focused.
struct LunaIconButton: View {
    let systemImage: String
    let isSelected: Bool
    let accessibilityLabel: String
    let action: () -> Void

    @FocusState private var isDirectFocused: Bool

    init(
        systemImage: String,
        isSelected: Bool = false,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    nonisolated static func resolveIconForeground(
        isFocused: Bool,
        isSelected: Bool
    ) -> Color {
        if isFocused {
            return LunaTheme.linenPrimary
        }
        return isSelected ? LunaTheme.champagneLight : LunaTheme.sandMuted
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
                externalFocus: isDirectFocused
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
    let externalFocus: Bool

    private var effectiveFocused: Bool {
        envFocused || externalFocus
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(LunaTheme.Font.tabIcon)
            .foregroundStyle(
                LunaIconButton.resolveIconForeground(
                    isFocused: effectiveFocused,
                    isSelected: isSelected
                )
            )
            .transaction { $0.animation = nil }
            .frame(width: LunaTokens.Layout.iconButton, height: LunaTokens.Layout.iconButton)
            .background {
                if effectiveFocused {
                    ZStack {
                        Circle().fill(LunaTheme.espressoBase.opacity(LunaTheme.controlFocusedBaseOpacity))
                        Circle().fill(LunaTheme.champagneDeep.opacity(LunaTheme.controlFocusedTintOpacity))
                        Circle().fill(LunaTheme.warmSpecular.opacity(LunaTheme.controlFocusedSpecularOpacity))
                    }
                } else if isSelected {
                    ZStack {
                        Circle().fill(LunaTheme.espressoBase.opacity(LunaTheme.controlSelectedBaseOpacity))
                        Circle().fill(LunaTheme.champagneDeep.opacity(LunaTheme.controlSelectedTintOpacity))
                    }
                } else {
                    ZStack {
                        Circle().fill(LunaTheme.espressoBase.opacity(LunaSmokedBadge.defaultBaseOpacity))
                        Circle().fill(LunaTheme.warmSpecular.opacity(LunaSmokedBadge.defaultSpecularOpacity))
                    }
                }
            }
            .overlay {
                if effectiveFocused {
                    Circle()
                        .strokeBorder(LunaTheme.controlFocusedBorderColor, lineWidth: LunaTheme.controlFocusedBorderWidth)
                        .allowsHitTesting(false)
                } else if isSelected {
                    Circle()
                        .strokeBorder(LunaTheme.controlSelectedBorderColor, lineWidth: LunaTheme.topLitBorderWidth)
                        .allowsHitTesting(false)
                } else {
                    Circle()
                        .strokeBorder(LunaTheme.topLitBorderGradient, lineWidth: LunaTheme.topLitBorderWidth)
                        .allowsHitTesting(false)
                }
            }
            .lunaFocusSurface(.control, isFocused: effectiveFocused, cornerRadius: LunaTokens.Radius.pill)
    }
}
