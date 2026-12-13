import SwiftUI

/// Calm scrim capsule or completion mark placed in the top-left corner of card artwork.
/// At most one `LunaArtBadge` may appear on any card, always without borders.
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
        self.iconColor = LunaTheme.linen
    }

    private init(systemImage: String, iconColor: Color) {
        self.label = nil
        self.systemImage = systemImage
        self.dotColor = nil
        self.iconColor = iconColor
    }

    static func watchedCheckmark() -> LunaArtBadge {
        LunaArtBadge(systemImage: "checkmark", iconColor: LunaTheme.linen)
    }

    var body: some View {
        if label == nil, let systemImage {
            Image(systemName: systemImage)
                .font(LunaTheme.Font.badge.weight(.semibold))
                .foregroundStyle(iconColor)
                .frame(width: 32, height: 32)
                .background(LunaTokens.Surface.badgeScrim, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(LunaTokens.Edge.badgeOutline, lineWidth: 1.0)
                )
                .shadow(color: LunaTheme.pureBlack.opacity(0.45), radius: 4, x: 0, y: 1)
        } else if let label {
            let badgeShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            HStack(spacing: 7) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 8, height: 8)
                }
                Text(label)
                    .font(LunaTheme.Font.badge)
                    .foregroundStyle(LunaTheme.linen)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(LunaTheme.badgeDarkGlass, in: badgeShape)
            .overlay(
                badgeShape
                    .strokeBorder(LunaTheme.warmBorderStrong, lineWidth: 1.0)
            )
            .shadow(color: LunaTheme.pureBlack.opacity(0.40), radius: 3, x: 0, y: 1)
        }
    }
}

/// Top-right compact dark glass storage pill (`[NVMe]` or `[Arkiv]`) that never clashes
/// with the warm amber focus border around selected cards.
struct LunaStorageCornerBadge: View {
    let availability: TvAvailabilityInfo

    var body: some View {
        let style = LunaTierDotView.resolveIndicatorStyle(for: availability)
        if style != .none {
            let label = style == .archive ? LunaCopy.storageCompactArchiveLabel : LunaCopy.storageCompactNvmeLabel
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

            Text(label)
                .font(LunaTheme.Font.badge.weight(.semibold))
                .foregroundStyle(LunaTheme.linen)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(LunaTheme.badgeDarkGlass, in: shape)
                .overlay(
                    shape
                        .strokeBorder(LunaTheme.warmBorderStrong, lineWidth: 1.0)
                )
                .accessibilityLabel(availability.resolvedBenefitLabel)
        }
    }
}

/// Top-right warm amber pill (`[Ny ep.]`) shown on series with a newly aired episode.
struct LunaNewEpisodeCornerBadge: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Text("Ny ep.")
            .font(LunaTheme.Font.badge.weight(.semibold))
            .foregroundStyle(LunaTokens.Text.onAccent)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(LunaTheme.amber, in: shape)
    }
}

/// Calm metadata row rendering warm amber/gold `★` alongside `.monospacedDigit()` year/tech prefix & score.
struct LunaCardMetaTextView: View {
    let leadingMetaPrefix: String?
    let year: Int?
    let rating: Double?
    let fallbackTypeLabel: String?
    let textColor: Color
    let font: SwiftUI.Font

    init(
        leadingMetaPrefix: String? = nil,
        year: Int?,
        rating: Double?,
        fallbackTypeLabel: String? = nil,
        isFocused: Bool,
        font: SwiftUI.Font = LunaTheme.Font.caption
    ) {
        self.leadingMetaPrefix = leadingMetaPrefix
        self.year = year
        self.rating = rating
        self.fallbackTypeLabel = fallbackTypeLabel
        self.textColor = LunaTheme.cardSubtitleColor(isFocused: isFocused)
        self.font = font
    }

    init(
        leadingMetaPrefix: String? = nil,
        year: Int?,
        rating: Double?,
        fallbackTypeLabel: String? = nil,
        textColor: Color,
        font: SwiftUI.Font = LunaTheme.Font.subtitle
    ) {
        self.leadingMetaPrefix = leadingMetaPrefix
        self.year = year
        self.rating = rating
        self.fallbackTypeLabel = fallbackTypeLabel
        self.textColor = textColor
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
                    .foregroundStyle(LunaTheme.amber)
                Text(" \(LunaCopy.formatDecimal(rating, decimals: 1))")
                    .foregroundStyle(textColor)
            }
            if !hasPrefix && !hasRating, let fallbackTypeLabel, !fallbackTypeLabel.isEmpty {
                Text(fallbackTypeLabel)
                    .foregroundStyle(textColor)
            }
        }
        .font(font.monospacedDigit())
        .lineLimit(1)
        .truncationMode(.tail)
    }
}

/// Shared `6 pt` Lampelys playback progress capsule (`2% < pct < 95%`) across poster, backdrop & episode cards.
struct LunaCardProgressBar: View {
    let percent: Double
    let trackWidth: CGFloat

    init(percent: Double?, trackWidth: CGFloat) {
        self.percent = min(100.0, max(0.0, percent ?? 0))
        self.trackWidth = max(0, trackWidth)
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
                Capsule().fill(LunaTokens.Edge.progressTrack)
                Capsule()
                    .fill(LunaTheme.amber)
                    .frame(width: Self.filledWidth(percent: percent, trackWidth: trackWidth))
            }
            .frame(width: trackWidth, height: 6)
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

/// Canonical `56×56 pt` circular icon button using the unified `.control` focus style
/// (bronze fill on focus, borderless at rest when unselected).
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
            return LunaTokens.Text.onAccent
        }
        return isSelected ? LunaTheme.amber : LunaTheme.moonlight
    }

    nonisolated static func resolveBorderColor(
        isFocused: Bool,
        isSelected: Bool
    ) -> Color {
        if isFocused {
            return .clear
        }
        return isSelected ? LunaTheme.amber.opacity(0.68) : .clear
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
            .background(
                ZStack {
                    if effectiveFocused {
                        Circle().fill(LunaTheme.playFocusGradient)
                    } else if isSelected {
                        Circle()
                            .fill(LunaTheme.surfaceRaised)
                            .overlay(Circle().fill(LunaTheme.amber.opacity(0.20)))
                    } else {
                        Circle().fill(LunaTheme.surfaceRaised)
                    }
                }
                .transaction { $0.animation = nil }
            )
            .overlay(
                Circle()
                    .strokeBorder(
                        LunaIconButton.resolveBorderColor(
                            isFocused: effectiveFocused,
                            isSelected: isSelected
                        ),
                        lineWidth: (!effectiveFocused && isSelected) ? 1.5 : LunaTokens.Layout.hairlineWidth
                    )
                    .transaction { $0.animation = nil }
            )
            .lunaFocusSurface(.control, isFocused: effectiveFocused, cornerRadius: LunaTokens.Radius.pill)
    }
}
