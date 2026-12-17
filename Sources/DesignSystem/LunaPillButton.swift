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
/// brushed champagne gradient + `espressoInk` foreground + two-layer focus lift (`1.05×`),
/// reading `@Environment(\.isFocused)` inside a private inner view with `.focusEffectDisabled(true)`.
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
            .foregroundStyle(LunaTheme.espressoInk)
            .padding(.horizontal, horizontalPadding)
            .frame(minWidth: minWidth, minHeight: minHeight)
            .background(Capsule().fill(LunaTheme.champagneGradient))
            .contentShape(Capsule())
            .scaleEffect(pressScale)
            .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
            .focusEffectDisabled(true)
            .animation(
                reduceMotion ? nil : .easeOut(duration: LunaTokens.Motion.pressDuration),
                value: configuration.isPressed
            )
    }
}

/// Shared filter/toggle/segment pill button style:
/// - Unselected unfocused: lightweight smoked glass (`lunaSmokedSurface`)
/// - Selected unfocused: calm `champagneLight @ 18%` capsule + `champagneLight` foreground
/// - Focused: brushed `champagneGradient` + `espressoInk` + two-layer focus lift (`1.05×`)
/// - Destructive: frameless `terracottaAlert @ 16%` + `terracottaAlert` text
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
        if isDestructive { return isFocused ? LunaTheme.espressoInk : LunaTheme.terracottaAlert }
        if isFocused { return LunaTheme.espressoInk }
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
                    Capsule()
                        .fill(LunaTheme.terracottaAlert.opacity(isFocused ? 1.0 : 0.16))
                } else if isFocused {
                    Capsule().fill(LunaTheme.champagneGradient)
                } else if isSelected {
                    Capsule().fill(LunaTheme.champagneLight.opacity(0.18))
                } else {
                    ZStack {
                        Capsule().fill(LunaTheme.espressoBase.opacity(LunaSmokedBadge.defaultBaseOpacity))
                        Capsule().fill(LunaTheme.warmSpecular.opacity(LunaSmokedBadge.defaultSpecularOpacity))
                    }
                }
            }
            .overlay {
                if !isFocused && !isSelected && !isDestructive {
                    Capsule()
                        .strokeBorder(LunaTheme.topLitBorderGradient, lineWidth: LunaTheme.topLitBorderWidth)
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
        self.action = action
    }

    private nonisolated static func resolveContentForeground(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent
    ) -> Color {
        if accent == .coral && prominence != .primary {
            return isFocused ? LunaTheme.espressoInk : LunaTheme.terracottaAlert
        }
        if isFocused || prominence == .primary {
            return LunaTheme.espressoInk
        }
        switch prominence {
        case .primary:
            return LunaTheme.espressoInk
        case .glassPill, .subtleChip:
            if isSelected || (emphasizedSelection && isSelected) {
                return LunaTheme.champagneLight
            }
            return LunaTheme.sandMuted
        }
    }

    nonisolated static func resolveIconForeground(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool = false,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent
    ) -> Color {
        resolveContentForeground(
            isFocused: isFocused,
            isSelected: isSelected,
            emphasizedSelection: emphasizedSelection,
            prominence: prominence,
            accent: accent
        )
    }

    nonisolated static func resolveLabelForeground(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool = false,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent
    ) -> Color {
        resolveContentForeground(
            isFocused: isFocused,
            isSelected: isSelected,
            emphasizedSelection: emphasizedSelection,
            prominence: prominence,
            accent: accent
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

    nonisolated static func resolveTrailingDotColor(
        isFocused: Bool,
        prominence: LunaButtonProminence = .glassPill,
        accent: LunaButtonAccent = .amber
    ) -> Color {
        if accent == .coral && prominence != .primary {
            return isFocused ? LunaTheme.espressoInk : LunaTheme.terracottaAlert
        }
        if isFocused || prominence == .primary {
            return LunaTheme.espressoInk
        }
        return LunaTheme.sandMuted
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
    let externalFocus: Bool

    private var effectiveFocused: Bool {
        isFocused || externalFocus
    }

    private var isDestructive: Bool {
        accent == .coral && prominence != .primary
    }

    var body: some View {
        let isCompact = size == .compact
        let minHeight = isCompact ? LunaTokens.Layout.compactControlH : LunaTokens.Layout.controlH

        HStack(spacing: isCompact ? 8 : 10) {
            if let leadingDotColor {
                Circle()
                    .fill(
                        isDestructive
                            ? (effectiveFocused ? LunaTheme.espressoInk : LunaTheme.terracottaAlert)
                            : (effectiveFocused ? LunaTheme.espressoInk : leadingDotColor)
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
                            accent: accent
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
        .frame(minWidth: minWidth, minHeight: minHeight)
        .background(backgroundView)
        .overlay {
            if showsTopLitEdge {
                Capsule()
                    .strokeBorder(
                        LunaTheme.topLitBorderGradient,
                        lineWidth: LunaTheme.topLitBorderWidth
                    )
                    .allowsHitTesting(false)
                    .transaction { $0.animation = nil }
            }
        }
        .lunaFocusSurface(
            .control,
            isFocused: effectiveFocused,
            cornerRadius: LunaTokens.Radius.pill,
            accentColor: isDestructive ? LunaTheme.terracottaAlert : LunaTheme.champagneLight
        )
    }

    private var showsTopLitEdge: Bool {
        if effectiveFocused || isDestructive || isSelected || prominence == .primary {
            return false
        }
        return prominence == .glassPill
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
            accent: accent
        )
    }

    private var labelForegroundColor: Color {
        LunaPillButton.resolveLabelForeground(
            isFocused: effectiveFocused,
            isSelected: isSelected,
            emphasizedSelection: emphasizedSelection,
            prominence: prominence,
            accent: accent
        )
    }

    private var badgeForegroundColor: Color {
        if isDestructive {
            return effectiveFocused ? LunaTheme.espressoInk : LunaTheme.terracottaAlert
        }
        if effectiveFocused || prominence == .primary {
            return LunaTheme.espressoInk
        }
        if isSelected {
            return LunaTheme.champagneLight
        }
        return LunaTheme.muted
    }

    private var backgroundView: some View {
        ZStack {
            if isDestructive {
                Capsule()
                    .fill(LunaTheme.terracottaAlert.opacity(effectiveFocused ? 1.0 : 0.16))
            } else if effectiveFocused || prominence == .primary {
                Capsule()
                    .fill(LunaTheme.champagneGradient)
            } else if isSelected {
                Capsule()
                    .fill(LunaTheme.champagneLight.opacity(0.18))
            } else {
                switch prominence {
                case .primary:
                    Capsule().fill(LunaTheme.champagneGradient)
                case .glassPill:
                    ZStack {
                        Capsule().fill(LunaTheme.espressoBase.opacity(LunaSmokedBadge.defaultBaseOpacity))
                        Capsule().fill(LunaTheme.warmSpecular.opacity(LunaSmokedBadge.defaultSpecularOpacity))
                    }
                case .subtleChip:
                    Capsule().fill(LunaTheme.warmSpecular.opacity(0.05))
                }
            }
        }
        .transaction { $0.animation = nil }
    }

    private var badgeBackground: Color {
        if isDestructive {
            return effectiveFocused ? LunaTheme.espressoInk.opacity(0.16) : LunaTheme.terracottaAlert.opacity(0.16)
        }
        if effectiveFocused || prominence == .primary {
            return LunaTheme.espressoInk.opacity(0.16)
        }
        if isSelected {
            return LunaTheme.champagneLight.opacity(0.18)
        }
        return LunaTheme.warmSpecular.opacity(0.07)
    }
}
