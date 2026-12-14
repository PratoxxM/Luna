import SwiftUI

/// Replaces `.buttonStyle(.plain)` across Luna so tvOS 18–26+ never injects a bright
/// white rectangular system platter behind custom pill buttons.
private struct LunaChromelessButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {}

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect((configuration.isPressed && !reduceMotion) ? 0.96 : 1.0)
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
        if isFocused {
            if accent == .coral && prominence != .primary {
                return LunaTheme.coral
            }
            return LunaTokens.Text.onAccent
        }
        switch prominence {
        case .primary:
            return LunaTokens.Text.onAccent
        case .glassPill, .subtleChip:
            if accent == .coral { return LunaTheme.coral }
            if emphasizedSelection && isSelected {
                return LunaTokens.Text.onAccent
            }
            if isSelected {
                return LunaTheme.amber
            }
            return LunaTheme.moonlight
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
        if isFocused {
            if accent == .coral && prominence != .primary {
                return LunaTheme.coral.opacity(LunaFocusStyle.borderOpacity)
            }
            return .clear
        }
        switch prominence {
        case .primary:
            return .clear
        case .glassPill:
            if accent == .coral {
                return LunaTokens.Status.dangerBorder
            }
            if emphasizedSelection && isSelected {
                return .clear
            }
            return isSelected ? LunaTheme.amber.opacity(0.75) : LunaTheme.warmBorderStrong
        case .subtleChip:
            return isSelected ? LunaTheme.amber.opacity(0.65) : .clear
        }
    }

    nonisolated static func showsFocusedOuterRing(
        isFocused: Bool,
        isSelected: Bool,
        emphasizedSelection: Bool = false,
        prominence: LunaButtonProminence,
        accent: LunaButtonAccent = .amber
    ) -> Bool {
        guard isFocused, accent != .coral else { return false }
        return prominence == .primary || (emphasizedSelection && isSelected)
    }

    nonisolated static func resolveTrailingDotColor(
        isFocused: Bool,
        prominence: LunaButtonProminence = .glassPill,
        accent: LunaButtonAccent = .amber
    ) -> Color {
        if isFocused {
            if accent == .coral && prominence != .primary {
                return LunaTheme.coral
            }
            return LunaTokens.Text.onAccent
        }
        switch accent {
        case .coral:
            return LunaTheme.coral
        case .amber:
            return LunaTheme.moonlight
        }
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

    private var isDestructiveFocus: Bool {
        effectiveFocused && accent == .coral && prominence != .primary
    }

    var body: some View {
        let isCompact = size == .compact
        let minHeight = isCompact ? LunaTokens.Layout.compactControlH : LunaTokens.Layout.controlH

        HStack(spacing: isCompact ? 8 : 10) {
            if let leadingDotColor {
                Circle()
                    .fill(
                        effectiveFocused
                            ? (isDestructiveFocus ? LunaTheme.coral : LunaTokens.Text.onAccent)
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
        .overlay(
            Group {
                if !isDestructiveFocus {
                    Capsule()
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                        .transaction { $0.animation = nil }
                }
                if LunaPillButton.showsFocusedOuterRing(
                    isFocused: effectiveFocused,
                    isSelected: isSelected,
                    emphasizedSelection: emphasizedSelection,
                    prominence: prominence,
                    accent: accent
                ) {
                    Capsule()
                        .stroke(LunaTheme.focusOuterContour, lineWidth: LunaFocusStyle.borderWidth)
                        .padding(-3.5)
                        .transaction { $0.animation = nil }
                }
            }
        )
        .lunaFocusSurface(
            .control,
            isFocused: effectiveFocused,
            cornerRadius: LunaTokens.Radius.pill,
            accentColor: isDestructiveFocus ? LunaTheme.coral : LunaTheme.amber
        )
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
        if isDestructiveFocus {
            return LunaTheme.coral
        }
        if effectiveFocused || prominence == .primary || (emphasizedSelection && isSelected) {
            return LunaTokens.Text.onAccent
        }
        if isSelected {
            return LunaTheme.linen
        }
        return LunaTheme.muted
    }

    private var backgroundView: some View {
        ZStack {
            if effectiveFocused {
                if isDestructiveFocus {
                    Capsule()
                        .fill(LunaTheme.surfaceElevated)
                        .overlay(Capsule().fill(LunaTokens.Status.dangerBg))
                } else {
                    Capsule()
                        .fill(LunaTheme.playFocusGradient)
                }
            } else {
                switch prominence {
                case .primary:
                    Capsule()
                        .fill(LunaTheme.primaryAmberGradient)
                case .glassPill:
                    if emphasizedSelection && isSelected && accent != .coral {
                        Capsule()
                            .fill(LunaTheme.amber)
                    } else {
                        Capsule()
                            .fill(isSelected ? LunaTheme.surfaceSelected : LunaTheme.pillSurface)
                    }
                case .subtleChip:
                    Capsule()
                        .fill(isSelected ? LunaTheme.surfaceSelected : Color.clear)
                }
            }
        }
        .transaction { $0.animation = nil }
    }

    private var borderColor: Color {
        LunaPillButton.resolveBorderColor(
            isFocused: effectiveFocused,
            isSelected: isSelected,
            emphasizedSelection: emphasizedSelection,
            prominence: prominence,
            accent: accent
        )
    }

    private var borderWidth: CGFloat {
        if !effectiveFocused && isSelected && !emphasizedSelection && prominence == .glassPill && accent != .coral {
            return 1.5
        }
        return 1.0
    }

    private var badgeBackground: Color {
        if (effectiveFocused && !isDestructiveFocus) || prominence == .primary || (emphasizedSelection && isSelected) {
            return LunaTokens.Text.onAccent.opacity(0.16)
        }
        if effectiveFocused || isSelected {
            return LunaTheme.warmBorder
        }
        return LunaTheme.warmBorderSubtle
    }
}
