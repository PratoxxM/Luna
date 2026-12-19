import SwiftUI

/// Replaces `.buttonStyle(.plain)` across Luna so tvOS 18–26+ never injects a bright
/// white rectangular system platter behind custom pill buttons.
private struct LunaChromelessButtonStyle: ButtonStyle {
    init() {}

    func makeBody(configuration: Configuration) -> some View {
        LunaChromelessButtonBody(configuration: configuration)
    }
}

private struct LunaChromelessButtonBody: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let configuration: ButtonStyle.Configuration

    var body: some View {
        configuration.label
            .scaleEffect((configuration.isPressed && !reduceMotion) ? 0.96 : 1.0)
            .focusEffectDisabled(true)
            .animation(
                reduceMotion ? nil : .easeOut(duration: LunaTokens.Motion.pressDuration),
                value: configuration.isPressed
            )
    }
}

/// Shared primary CTA button style (`▶ Spill av`, `▶ Fortsett`, `↻ Ny kode`):
/// - Unfocused: calm `#251C15` surface, subtle top-lit rim, warm ivory label (`#E8DECE`), zero glow.
/// - Focused: vertical mahogany/espresso gradient (`#2E2319` -> `#1D1610`), directional beeswax/bronze specular rim (`1.25 pt`), `#F4EBDD` ivory label & soft focus lift (`1.045×`).
struct LunaPrimaryCTAButtonStyle: ButtonStyle {
    let minWidth: CGFloat?
    let minHeight: CGFloat
    let horizontalPadding: CGFloat

    init(
        minWidth: CGFloat? = nil,
        minHeight: CGFloat = LunaTokens.Layout.controlH,
        horizontalPadding: CGFloat = 24
    ) {
        self.minWidth = minWidth
        self.minHeight = minHeight
        self.horizontalPadding = horizontalPadding
    }

    func makeBody(configuration: Configuration) -> some View {
        LunaPrimaryCTAButtonBody(
            configuration: configuration,
            minWidth: minWidth,
            minHeight: minHeight,
            horizontalPadding: horizontalPadding
        )
    }
}

private struct LunaPrimaryCTAButtonBody: View {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let configuration: ButtonStyle.Configuration
    let minWidth: CGFloat?
    let minHeight: CGFloat
    let horizontalPadding: CGFloat

    var body: some View {
        let pressScale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0
        configuration.label
            .font(LunaTheme.Font.primaryPlayLabel.monospacedDigit())
            .foregroundStyle(isFocused ? LunaTheme.linenPrimary : LunaTheme.primaryRestingLabelColor)
            .padding(.horizontal, horizontalPadding)
            .frame(minWidth: minWidth, minHeight: minHeight)
            .background {
                if isFocused {
                    Capsule().fill(LunaTheme.primaryCTAFocusedMahoganyGradient)
                } else {
                    Capsule().fill(LunaTheme.primaryCTARestingFill)
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        isFocused ? LunaTheme.primaryCTAFocusedRimGradient : LunaTheme.primaryRestingRimGradient,
                        lineWidth: isFocused ? LunaTheme.primaryCTAFocusedBorderWidth : 1.0
                    )
                    .allowsHitTesting(false)
            }
            .contentShape(Capsule())
            .scaleEffect(pressScale)
            .lunaTwoLayerFocusLift(
                isFocused: isFocused,
                scale: LunaFocusStyle.controlScale,
                glowColor: LunaTheme.cardFocusHaloColor,
                glowOpacity: LunaFocusStyle.primaryCTAGlowOpacity,
                glowBlur: LunaFocusStyle.primaryCTAGlowBlur
            )
            .focusEffectDisabled(true)
            .animation(
                reduceMotion ? nil : .easeOut(duration: LunaTokens.Motion.pressDuration),
                value: configuration.isPressed
            )
    }
}

/// Shared filter/toggle/segment pill button style:
/// - Unselected unfocused: `#211A14` surface + `#B8A997` text + subtle border
/// - Selected unfocused: `#292119` surface + `#D6B77A` text + `1.0 pt` `#D6B77A` @ 32% border
/// - Focused: `#292119` surface + `1.5 pt` `#D6B77A` border + `#F4EBDD` text + two-layer focus lift (`1.045×`)
/// - Destructive: dark `#31221C` focused / `#211A14` resting surface + `terracottaAlert` edge/glow
struct LunaFilterPillButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isDestructive: Bool
    let horizontalPadding: CGFloat
    let minHeight: CGFloat

    init(
        isSelected: Bool = false,
        isDestructive: Bool = false,
        horizontalPadding: CGFloat = 20,
        minHeight: CGFloat = LunaTokens.Layout.compactControlH
    ) {
        self.isSelected = isSelected
        self.isDestructive = isDestructive
        self.horizontalPadding = horizontalPadding
        self.minHeight = minHeight
    }

    func makeBody(configuration: Configuration) -> some View {
        LunaFilterPillButtonBody(
            configuration: configuration,
            isSelected: isSelected,
            isDestructive: isDestructive,
            horizontalPadding: horizontalPadding,
            minHeight: minHeight
        )
    }
}

private struct LunaFilterPillButtonBody: View {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let configuration: ButtonStyle.Configuration
    let isSelected: Bool
    let isDestructive: Bool
    let horizontalPadding: CGFloat
    let minHeight: CGFloat

    private var foreground: Color {
        if isDestructive { return isFocused ? LunaTheme.linenPrimary : LunaTheme.terracottaAlert }
        if isFocused { return LunaTheme.linenPrimary }
        return isSelected ? LunaTheme.champagneLight : LunaTheme.sandMuted
    }

    var body: some View {
        let pressScale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0
        configuration.label
            .foregroundStyle(foreground)
            .padding(.horizontal, horizontalPadding)
            .frame(minHeight: minHeight)
            .background {
                if isDestructive {
                    if isFocused {
                        Capsule().fill(LunaTheme.destructiveFocusedGradient)
                    } else {
                        Capsule().fill(LunaTheme.secondaryRestingFill)
                    }
                } else if isFocused {
                    Capsule().fill(LunaTheme.controlFocusedGradient)
                } else if isSelected {
                    Capsule().fill(LunaTheme.primaryCTARestingFill)
                } else {
                    Capsule().fill(LunaTheme.secondaryRestingFill)
                }
            }
            .overlay {
                if isDestructive {
                    if isFocused {
                        Capsule()
                            .strokeBorder(
                                LunaTheme.destructiveSpecularFocusRimGradient,
                                lineWidth: LunaTheme.controlFocusedBorderWidth
                            )
                            .allowsHitTesting(false)
                    } else {
                        Capsule()
                            .strokeBorder(LunaTheme.destructiveRestingBorderColor, lineWidth: 1.0)
                            .allowsHitTesting(false)
                    }
                } else if isFocused {
                    Capsule()
                        .strokeBorder(LunaTheme.specularFocusRimGradient, lineWidth: LunaTheme.controlFocusedBorderWidth)
                        .allowsHitTesting(false)
                } else if isSelected {
                    Capsule()
                        .strokeBorder(LunaTheme.selectedRestingRimGradient, lineWidth: 1.0)
                        .allowsHitTesting(false)
                } else {
                    Capsule()
                        .strokeBorder(LunaTheme.controlRestingRimGradient, lineWidth: LunaTheme.topLitBorderWidth)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Capsule())
            .scaleEffect(pressScale)
            .lunaTwoLayerFocusLift(
                isFocused: isFocused,
                scale: LunaFocusStyle.controlScale,
                isDestructive: isDestructive
            )
            .focusEffectDisabled(true)
            .animation(
                reduceMotion ? nil : .easeOut(duration: LunaTokens.Motion.pressDuration),
                value: configuration.isPressed
            )
    }
}

enum LunaButtonProminence: Sendable {
    case primary
    case glassPill
    case subtleChip
}

enum LunaButtonAccent: Sendable {
    case amber
    case coral
}

extension View {
    func lunaChromelessButton<S: Shape>(_ shape: S) -> some View {
        self
            .buttonStyle(LunaChromelessButtonStyle())
            .contentShape(shape)
            .focusEffectDisabled(true)
    }
}

enum LunaButtonSize: Sendable {
    case regular
    case compact
}

struct LunaPillButton: View {
    let title: String
    let systemImage: String?
    let badgeText: String?
    let showsTrailingDot: Bool
    let isSelected: Bool
    let emphasizedSelection: Bool
    let prominence: LunaButtonProminence
    let accent: LunaButtonAccent
    let size: LunaButtonSize
    let minWidth: CGFloat?
    let leadingDotColor: Color?
    let trailingSystemImage: String?
    let hdrSafe: Bool
    let action: () -> Void

    @FocusState private var isDirectFocused: Bool

    init(
        _ title: String,
        systemImage: String? = nil,
        badgeText: String? = nil,
        showsTrailingDot: Bool = false,
        isSelected: Bool = false,
        emphasizedSelection: Bool = false,
        prominence: LunaButtonProminence = .glassPill,
        accent: LunaButtonAccent = .amber,
        size: LunaButtonSize = .regular,
        minWidth: CGFloat? = nil,
        leadingDotColor: Color? = nil,
        trailingSystemImage: String? = nil,
        hdrSafe: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.badgeText = badgeText
        self.showsTrailingDot = showsTrailingDot
        self.isSelected = isSelected
        self.emphasizedSelection = emphasizedSelection
        self.prominence = prominence
        self.accent = accent
        self.size = size
        self.minWidth = minWidth
        self.leadingDotColor = leadingDotColor
        self.trailingSystemImage = trailingSystemImage
        self.hdrSafe = hdrSafe
        self.action = action
    }

    private nonisolated static func resolveContentForeground(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent,
        hdrSafe: Bool = false
    ) -> Color {
        let focusedInk = hdrSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.linenPrimary
        if accent == .coral && prominence != .primary {
            return isFocused ? focusedInk : LunaTheme.terracottaAlert
        }
        if prominence == .primary {
            return isFocused ? focusedInk : LunaTheme.champagneLight
        }
        if isFocused {
            return focusedInk
        }
        if isSelected || (emphasizedSelection && isSelected) {
            return hdrSafe ? LunaTheme.primaryRestingIconColor : LunaTheme.champagneLight
        }
        return LunaTheme.sandMuted
    }

    nonisolated static func resolveIconForeground(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool = false,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent,
        hdrSafe: Bool = false
    ) -> Color {
        if prominence == .primary && !isFocused {
            return LunaTheme.primaryRestingIconColor
        }
        return resolveContentForeground(
            isFocused: isFocused,
            isSelected: isSelected,
            emphasizedSelection: emphasizedSelection,
            prominence: prominence,
            accent: accent,
            hdrSafe: hdrSafe
        )
    }

    nonisolated static func resolveLabelForeground(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool = false,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent,
        hdrSafe: Bool = false
    ) -> Color {
        if prominence == .primary && !isFocused {
            return hdrSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.primaryRestingLabelColor
        }
        return resolveContentForeground(
            isFocused: isFocused,
            isSelected: isSelected,
            emphasizedSelection: emphasizedSelection,
            prominence: prominence,
            accent: accent,
            hdrSafe: hdrSafe
        )
    }

    nonisolated static func resolveBorderColor(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool = false,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent
    ) -> Color {
        // Flat borders removed across Section 2; top-lit gradient handles resting glass edges.
        .clear
    }

    nonisolated static func showsFocusedOuterRing(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool = false,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent = .amber
    ) -> Bool {
        // White tvOS focus rings are strictly forbidden (Section 3.1).
        false
    }

    nonisolated static func resolveRestingFill(
        isSelected: Bool,
        emphasizedSelection: Bool,
        prominence: LunaButtonProminence
    ) -> Color {
        if isSelected && emphasizedSelection && prominence != .primary {
            return LunaTheme.emphasizedSelectedPillFill
        }
        if prominence == .primary || isSelected {
            return LunaTheme.primaryCTARestingFill
        }
        return LunaTheme.secondaryRestingFill
    }

    nonisolated static func resolveTrailingDotColor(
        isFocused: Bool,
        prominence: LunaButtonProminence = .glassPill,
        accent: LunaButtonAccent = .amber,
        hdrSafe: Bool = false
    ) -> Color {
        let focusedInk = hdrSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.linenPrimary
        if accent == .coral && prominence != .primary {
            return isFocused ? focusedInk : LunaTheme.terracottaAlert
        }
        if prominence == .primary {
            return isFocused ? focusedInk : LunaTheme.champagneLight
        }
        return isFocused ? LunaTheme.champagneLight : LunaTheme.sandMuted
    }

    var body: some View {
        Button(action: action) {
            LunaPillLabel(
                title: title,
                systemImage: systemImage,
                badgeText: badgeText,
                showsTrailingDot: showsTrailingDot,
                leadingDotColor: leadingDotColor,
                trailingSystemImage: trailingSystemImage,
                isSelected: isSelected,
                emphasizedSelection: emphasizedSelection,
                prominence: prominence,
                accent: accent,
                size: size,
                minWidth: minWidth,
                hdrSafe: hdrSafe,
                externalFocus: isDirectFocused
            )
        }
        .lunaChromelessButton(Capsule())
        .focused($isDirectFocused)
        .focusEffectDisabled(true)
    }
}

private struct LunaPillLabel: View {
    @Environment(\.isFocused) private var isFocused

    let title: String
    let systemImage: String?
    let badgeText: String?
    let showsTrailingDot: Bool
    let leadingDotColor: Color?
    let trailingSystemImage: String?
    let isSelected: Bool
    let emphasizedSelection: Bool
    let prominence: LunaButtonProminence
    let accent: LunaButtonAccent
    let size: LunaButtonSize
    let minWidth: CGFloat?
    let hdrSafe: Bool
    let externalFocus: Bool

    private var effectiveFocused: Bool {
        isFocused || externalFocus
    }

    private var isDestructive: Bool {
        accent == .coral && prominence != .primary
    }

    private var focusedInkColor: Color {
        hdrSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.linenPrimary
    }

    var body: some View {
        let isCompact = size == .compact
        let minHeight = isCompact ? LunaTokens.Layout.compactControlH : LunaTokens.Layout.controlH

        HStack(spacing: isCompact ? 8 : 10) {
            if let leadingDotColor {
                Circle()
                    .fill(
                        isDestructive
                            ? (effectiveFocused ? focusedInkColor : LunaTheme.terracottaAlert)
                            : leadingDotColor
                    )
                    .frame(width: 8, height: 8)
            }
            if let systemImage {
                Image(systemName: systemImage)
                    .font(iconFont(isCompact: isCompact))
                    .foregroundStyle(iconForegroundColor)
            }
            if !title.isEmpty {
                Text(title)
                    .font(labelFont(isCompact: isCompact))
                    .foregroundStyle(labelForegroundColor)
                    .lineLimit(1)
            }
            if let badgeText, !badgeText.isEmpty {
                Text(badgeText)
                    .font(LunaTheme.Font.badge.monospacedDigit())
                    .foregroundStyle(badgeForegroundColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(badgeBackground))
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .id("badge-\(badgeText)")
            }
            if showsTrailingDot {
                Circle()
                    .fill(
                        LunaPillButton.resolveTrailingDotColor(
                            isFocused: effectiveFocused,
                            prominence: prominence,
                            accent: accent,
                            hdrSafe: hdrSafe
                        )
                    )
                    .frame(width: 8, height: 8)
            }
            if let trailingSystemImage {
                Image(systemName: trailingSystemImage)
                    .font(iconFont(isCompact: isCompact))
                    .foregroundStyle(iconForegroundColor)
            }
        }
        .transaction { $0.animation = nil }
        .padding(.horizontal, title.isEmpty ? (isCompact ? 14 : 16) : (isCompact ? 18 : 24))
        .frame(minWidth: minWidth, minHeight: minHeight, maxHeight: minHeight)
        .background(backgroundView)
        .overlay {
            borderOverlay
                .allowsHitTesting(false)
                .transaction { $0.animation = nil }
        }
        .lunaFocusSurface(
            .control,
            isFocused: effectiveFocused,
            cornerRadius: LunaTokens.Radius.pill,
            accentColor: isDestructive ? LunaTheme.terracottaAlert : LunaTheme.champagneLight,
            prominentGlow: prominence == .primary && !isDestructive
        )
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if isDestructive {
            if effectiveFocused {
                Capsule()
                    .strokeBorder(
                        LunaTheme.destructiveSpecularFocusRimGradient,
                        lineWidth: LunaTheme.controlFocusedBorderWidth
                    )
            } else {
                Capsule()
                    .strokeBorder(LunaTheme.destructiveRestingBorderColor, lineWidth: 1.0)
            }
        } else if effectiveFocused {
            if prominence == .primary {
                Capsule()
                    .strokeBorder(LunaTheme.primaryCTAFocusedRimGradient, lineWidth: LunaTheme.primaryCTAFocusedBorderWidth)
            } else {
                Capsule()
                    .strokeBorder(LunaTheme.specularFocusRimGradient, lineWidth: LunaTheme.controlFocusedBorderWidth)
            }
        } else if prominence == .primary {
            Capsule()
                .strokeBorder(LunaTheme.primaryRestingRimGradient, lineWidth: 1.0)
        } else if isSelected && emphasizedSelection {
            Capsule()
                .strokeBorder(LunaTheme.emphasizedSelectedRimGradient, lineWidth: 1.35)
        } else if isSelected {
            Capsule()
                .strokeBorder(LunaTheme.selectedRestingRimGradient, lineWidth: 1.0)
        } else {
            Capsule()
                .strokeBorder(LunaTheme.controlRestingRimGradient, lineWidth: LunaTheme.topLitBorderWidth)
        }
    }

    private func iconFont(isCompact: Bool) -> SwiftUI.Font {
        if prominence == .primary && !isCompact {
            return LunaTheme.Font.primaryPlayIcon
        }
        return LunaTheme.Font.pillIcon
    }

    private func labelFont(isCompact: Bool) -> SwiftUI.Font {
        if prominence == .primary {
            let base = isCompact ? LunaTheme.Font.pillLabel.weight(.semibold) : LunaTheme.Font.primaryPlayLabel
            return base.monospacedDigit()
        }
        let base = isCompact ? LunaTheme.Font.compactPillLabel : LunaTheme.Font.pillLabel
        return base.monospacedDigit()
    }

    private var iconForegroundColor: Color {
        LunaPillButton.resolveIconForeground(
            isFocused: effectiveFocused,
            isSelected: isSelected,
            emphasizedSelection: emphasizedSelection,
            prominence: prominence,
            accent: accent,
            hdrSafe: hdrSafe
        )
    }

    private var labelForegroundColor: Color {
        LunaPillButton.resolveLabelForeground(
            isFocused: effectiveFocused,
            isSelected: isSelected,
            emphasizedSelection: emphasizedSelection,
            prominence: prominence,
            accent: accent,
            hdrSafe: hdrSafe
        )
    }

    private var badgeForegroundColor: Color {
        if isDestructive {
            return effectiveFocused ? focusedInkColor : LunaTheme.terracottaAlert
        }
        if prominence == .primary {
            return effectiveFocused ? focusedInkColor : LunaTheme.champagneLight
        }
        if effectiveFocused {
            return focusedInkColor
        }
        if isSelected {
            return LunaTheme.champagneLight
        }
        return LunaTheme.sandMuted
    }

    private var backgroundView: some View {
        Group {
            if isDestructive {
                if effectiveFocused {
                    Capsule().fill(LunaTheme.destructiveFocusedGradient)
                } else {
                    Capsule().fill(LunaTheme.secondaryRestingFill)
                }
            } else if effectiveFocused {
                if prominence == .primary {
                    Capsule().fill(LunaTheme.primaryCTAFocusedMahoganyGradient)
                } else {
                    Capsule().fill(LunaTheme.controlFocusedGradient)
                }
            } else {
                Capsule().fill(
                    LunaPillButton.resolveRestingFill(
                        isSelected: isSelected,
                        emphasizedSelection: emphasizedSelection,
                        prominence: prominence
                    )
                )
            }
        }
        .transaction { $0.animation = nil }
    }

    private var badgeBackground: Color {
        if isDestructive {
            return LunaTheme.terracottaAlert.opacity(effectiveFocused ? 0.24 : 0.14)
        }
        if prominence == .primary {
            return effectiveFocused ? LunaTheme.surfacePanel : LunaTheme.surfaceCard
        }
        if effectiveFocused || isSelected {
            return LunaTheme.surfacePanel
        }
        return LunaTheme.surfaceCard
    }
}
