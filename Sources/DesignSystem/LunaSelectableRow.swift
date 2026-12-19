import SwiftUI

/// Subtle `1 pt` warm ivory divider between `LunaSelectableRow` items (`linenPrimary @ 6%`).
struct LunaSelectableRowDivider: View {
    init() {}

    var body: some View {
        Rectangle()
            .fill(LunaTheme.rowSeparator)
            .frame(height: 1)
            .padding(.horizontal, LunaTokens.Layout.listRowPadX)
    }
}

/// Canonical Section 2B selectable row/grid cell used in modals, source pickers, and player popovers.
/// Focused state uses a rounded `12 pt` mahogany/espresso card (`#2C2219` -> `#1F1812`, or `#31201A` -> `#1E1410`
/// when destructive) with a directional beeswax/bronze specular rim and soft warm drop shadow — zero leading bar.
struct LunaSelectableRow: View {
    nonisolated static let usesRecessedToggleWell: Bool = true
    nonisolated static let focusedScale: CGFloat = 1.015
    nonisolated static let focusedFillOpacity: Double = 0.16
    nonisolated static let selectedUnfocusedFillOpacity: Double = 0.07

    let title: String
    let subtitle: String?
    let leadingSystemImage: String?
    let trailingText: String?
    let trailingTextProminent: Bool
    let trailingToggleState: Bool?
    let isSelected: Bool
    let isDestructive: Bool
    let showsChevron: Bool
    let compact: Bool
    let hdrSafe: Bool
    let externalIsFocused: Bool?
    let cornerRadius: CGFloat
    let usesRestingCardSurface: Bool
    let action: () -> Void

    init(
        title: String,
        subtitle: String? = nil,
        leadingSystemImage: String? = nil,
        trailingText: String? = nil,
        trailingTextProminent: Bool = false,
        trailingToggleState: Bool? = nil,
        isSelected: Bool = false,
        isDestructive: Bool = false,
        showsChevron: Bool = false,
        compact: Bool = false,
        hdrSafe: Bool = false,
        externalIsFocused: Bool? = nil,
        cornerRadius: CGFloat = LunaTheme.modalRowRadius,
        usesRestingCardSurface: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.leadingSystemImage = leadingSystemImage
        self.trailingText = trailingText
        self.trailingTextProminent = trailingTextProminent
        self.trailingToggleState = trailingToggleState
        self.isSelected = isSelected
        self.isDestructive = isDestructive
        self.showsChevron = showsChevron
        self.compact = compact
        self.hdrSafe = hdrSafe
        self.externalIsFocused = externalIsFocused
        self.cornerRadius = cornerRadius
        self.usesRestingCardSurface = usesRestingCardSurface
        self.action = action
    }

    nonisolated static func resolveBackgroundColor(
        isFocused: Bool,
        isSelected: Bool,
        isDestructive: Bool,
        usesRestingCardSurface: Bool = false
    ) -> Color {
        if isFocused {
            return isDestructive ? LunaTheme.destructiveFocusedSurface : LunaTheme.surfaceCard
        }
        if isSelected {
            if usesRestingCardSurface && !isDestructive {
                return LunaTheme.primaryCTARestingFill
            }
            return (isDestructive ? LunaTheme.terracottaAlert : LunaTheme.champagneLight)
                .opacity(selectedUnfocusedFillOpacity)
        }
        return usesRestingCardSurface ? LunaTheme.gridCellRestingFill : .clear
    }

    nonisolated static func resolveTitleColor(
        isFocused: Bool,
        isSelected: Bool,
        isDestructive: Bool,
        hdrSafe: Bool = false
    ) -> Color {
        if isDestructive { return LunaTheme.terracottaAlert }
        if hdrSafe {
            return (isFocused || isSelected) ? LunaTheme.hdrSafeTextPrimary : LunaTheme.sandMuted.opacity(0.84)
        }
        if isFocused || isSelected { return LunaTheme.linenPrimary }
        return LunaTheme.linenPrimary.opacity(0.88)
    }

    var body: some View {
        Button(action: action) {
            LunaSelectableRowContent(
                title: title,
                subtitle: subtitle,
                leadingSystemImage: leadingSystemImage,
                trailingText: trailingText,
                trailingTextProminent: trailingTextProminent,
                trailingToggleState: trailingToggleState,
                isSelected: isSelected,
                isDestructive: isDestructive,
                showsChevron: showsChevron,
                compact: compact,
                hdrSafe: hdrSafe,
                externalIsFocused: externalIsFocused
            )
        }
        .buttonStyle(
            LunaSelectableRowButtonStyle(
                isSelected: isSelected,
                isDestructive: isDestructive,
                hdrSafe: hdrSafe,
                externalIsFocused: externalIsFocused,
                cornerRadius: cornerRadius,
                usesRestingCardSurface: usesRestingCardSurface
            )
        )
        .focusEffectDisabled(true)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private struct LunaSelectableRowContent: View {
    @Environment(\.isFocused) private var envFocused

    let title: String
    let subtitle: String?
    let leadingSystemImage: String?
    let trailingText: String?
    let trailingTextProminent: Bool
    let trailingToggleState: Bool?
    let isSelected: Bool
    let isDestructive: Bool
    let showsChevron: Bool
    let compact: Bool
    let hdrSafe: Bool
    let externalIsFocused: Bool?

    private var effectiveFocused: Bool {
        externalIsFocused ?? envFocused
    }

    var body: some View {
        HStack(spacing: 16) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .font(LunaTheme.Font.listRowIcon)
                    .foregroundStyle(
                        isDestructive
                            ? LunaTheme.terracottaAlert
                            : (effectiveFocused
                                ? (hdrSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.linenPrimary)
                                : (hdrSafe ? LunaTheme.sandMuted.opacity(0.84) : LunaTheme.sandMuted))
                    )
                    .frame(width: 28, alignment: .center)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(LunaTheme.Font.cardTitle)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(LunaTheme.Font.subtitle.monospacedDigit())
                        .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let trailingToggleState {
                LunaRecessedToggleWell(isOn: trailingToggleState, isFocused: effectiveFocused, isHDRSafe: hdrSafe)
            } else {
                if let trailingText, !trailingText.isEmpty {
                    Text(trailingText)
                        .font(
                            trailingTextProminent
                                ? LunaTheme.Font.caption.weight(.semibold)
                                : LunaTheme.Font.subtitle.monospacedDigit()
                        )
                        .foregroundStyle(
                            isDestructive
                                ? LunaTheme.terracottaAlert
                                : (trailingTextProminent ? LunaTheme.champagneLight : LunaTheme.sandMuted.opacity(0.72))
                        )
                        .lineLimit(1)
                        .fixedSize()
                }

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(LunaTheme.Font.listRowIcon)
                        .foregroundStyle(isDestructive ? LunaTheme.terracottaAlert : LunaTheme.champagneLight)
                        .fixedSize()
                } else if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(LunaTheme.Font.microChevron)
                        .foregroundStyle(isDestructive ? LunaTheme.terracottaAlert : LunaTheme.sandMuted.opacity(0.65))
                        .fixedSize()
                }
            }
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, compact ? 10 : LunaTokens.Layout.listRowPadY)
        .frame(minHeight: compact ? 58 : LunaTokens.Layout.listRowMinH)
    }
}

internal struct LunaSelectableRowButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isDestructive: Bool
    let hdrSafe: Bool
    let externalIsFocused: Bool?
    let cornerRadius: CGFloat
    var usesRestingCardSurface: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        LunaSelectableRowStyledBody(
            configuration: configuration,
            isSelected: isSelected,
            isDestructive: isDestructive,
            hdrSafe: hdrSafe,
            externalIsFocused: externalIsFocused,
            cornerRadius: cornerRadius,
            usesRestingCardSurface: usesRestingCardSurface
        )
    }
}

private struct LunaSelectableRowStyledBody: View {
    @Environment(\.isFocused) private var envFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let configuration: ButtonStyle.Configuration
    let isSelected: Bool
    let isDestructive: Bool
    let hdrSafe: Bool
    let externalIsFocused: Bool?
    let cornerRadius: CGFloat
    let usesRestingCardSurface: Bool

    private var effectiveFocused: Bool {
        externalIsFocused ?? envFocused
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let glowTint = isDestructive ? LunaTheme.terracottaAlert : LunaTheme.focusUnderGlowColor
        let restingBgColor = LunaSelectableRow.resolveBackgroundColor(
            isFocused: false,
            isSelected: isSelected,
            isDestructive: isDestructive,
            usesRestingCardSurface: usesRestingCardSurface
        )
        let titleColor = LunaSelectableRow.resolveTitleColor(
            isFocused: effectiveFocused,
            isSelected: isSelected,
            isDestructive: isDestructive,
            hdrSafe: hdrSafe
        )
        let pressScale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.98 : 1.0
        let focusScale: CGFloat = (effectiveFocused && !reduceMotion) ? LunaSelectableRow.focusedScale : 1.0

        configuration.label
            .foregroundStyle(titleColor)
            .background {
                if effectiveFocused {
                    if isDestructive {
                        shape.fill(LunaTheme.destructiveFocusedGradient)
                    } else {
                        shape.fill(LunaTheme.modalRowFocusedGradient)
                    }
                } else {
                    shape.fill(restingBgColor)
                }
            }
            .overlay {
                if effectiveFocused {
                    shape
                        .strokeBorder(
                            isDestructive
                                ? LunaTheme.destructiveSpecularFocusRimGradient
                                : LunaTheme.specularFocusRimGradient,
                            lineWidth: LunaTheme.controlFocusedBorderWidth
                        )
                        .allowsHitTesting(false)
                } else if usesRestingCardSurface {
                    shape
                        .strokeBorder(
                            isSelected ? LunaTheme.selectedRestingRimGradient : LunaTheme.gridCellRestingRimGradient,
                            lineWidth: isSelected ? 0.9 : LunaTheme.topLitBorderWidth
                        )
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .shadow(
                color: effectiveFocused ? Color.black.opacity(0.54) : .clear,
                radius: 18,
                x: 0,
                y: 8
            )
            .shadow(
                color: effectiveFocused ? glowTint.opacity(0.12) : .clear,
                radius: 18,
                x: 0,
                y: 6
            )
            .scaleEffect(focusScale * pressScale)
            .focusEffectDisabled(true)
            .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: effectiveFocused)
            .animation(
                reduceMotion ? nil : .easeOut(duration: LunaTokens.Motion.pressDuration),
                value: configuration.isPressed
            )
    }
}
