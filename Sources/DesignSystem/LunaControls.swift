import SwiftUI

// MARK: - Segmented Control

struct LunaSegmentedOption<Value: Hashable & Sendable>: Identifiable, Sendable {
    let value: Value
    let title: String

    var id: Value { value }

    init(_ value: Value, title: String) {
        self.value = value
        self.title = title
    }
}

enum LunaSegmentedControlState: Equatable, Sendable {
    case selectedFocused
    case selectedUnfocused
    case unselectedFocused
    case unselectedUnfocused

    nonisolated static func resolve(isSelected: Bool, isFocused: Bool) -> LunaSegmentedControlState {
        switch (isSelected, isFocused) {
        case (true, true): return .selectedFocused
        case (true, false): return .selectedUnfocused
        case (false, true): return .unselectedFocused
        case (false, false): return .unselectedUnfocused
        }
    }

    var textColor: Color {
        switch self {
        case .selectedFocused, .selectedUnfocused:
            return LunaTokens.Text.onAccent
        case .unselectedFocused:
            return LunaTheme.linen
        case .unselectedUnfocused:
            return LunaTheme.moonlight
        }
    }

    var borderColor: Color {
        switch self {
        case .selectedFocused:
            return LunaTheme.focusOuterContour
        case .unselectedFocused:
            return LunaTheme.amber
        case .selectedUnfocused, .unselectedUnfocused:
            return .clear
        }
    }
}

/// Horizontal tvOS segmented control inside a shared rounded dark frame.
/// Active selection renders in warm amber with dark text, while an unselected focused segment
/// displays a raised charcoal surface + crisp `2.5 pt` amber focus border for Left/Right navigation.
struct LunaSegmentedControl<Value: Hashable & Sendable>: View {
    let options: [LunaSegmentedOption<Value>]
    let selection: Value
    var compact: Bool = false
    let onSelect: (Value) -> Void

    @FocusState private var focusedValue: Value?

    var body: some View {
        let outerShape = RoundedRectangle(cornerRadius: LunaTokens.Radius.chip + 2, style: .continuous)

        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let isSelected = option.value == selection
                let isFocused = focusedValue == option.value
                let state = LunaSegmentedControlState.resolve(isSelected: isSelected, isFocused: isFocused)

                Button {
                    onSelect(option.value)
                } label: {
                    LunaSegmentedSegmentLabel(
                        title: option.title,
                        state: state,
                        compact: compact
                    )
                }
                .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTokens.Radius.chip - 2, style: .continuous))
                .focused($focusedValue, equals: option.value)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])

                if index < options.count - 1 {
                    let nextSelected = options[index + 1].value == selection
                    let nextFocused = focusedValue == options[index + 1].value
                    let hideDivider = isSelected || isFocused || nextSelected || nextFocused
                    Rectangle()
                        .fill(LunaTheme.warmBorderSubtle.opacity(hideDivider ? 0 : 1))
                        .frame(width: 1, height: compact ? 22 : 26)
                }
            }
        }
        .padding(4)
        .background(outerShape.fill(LunaTheme.surface))
        .overlay(
            outerShape
                .strokeBorder(LunaTheme.warmBorder, lineWidth: 1.0)
                .allowsHitTesting(false)
        )
        .focusSection()
    }
}

private struct LunaSegmentedSegmentLabel: View {
    let title: String
    let state: LunaSegmentedControlState
    let compact: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LunaTokens.Radius.chip - 2, style: .continuous)
        let font: SwiftUI.Font = compact
            ? LunaTheme.Font.badge.weight(.semibold)
            : LunaTheme.Font.compactPillLabel.weight(.semibold)

        Text(title)
            .font(font.monospacedDigit())
            .foregroundStyle(state.textColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 16 : 22)
            .frame(minHeight: compact ? 42 : 48)
            .background {
                switch state {
                case .selectedFocused:
                    shape.fill(LunaTheme.playFocusGradient)
                case .selectedUnfocused:
                    shape.fill(LunaTheme.amber)
                case .unselectedFocused:
                    shape.fill(LunaTheme.surfaceElevated)
                case .unselectedUnfocused:
                    Color.clear
                }
            }
            .overlay {
                if state == .selectedFocused {
                    shape
                        .stroke(state.borderColor, lineWidth: LunaFocusStyle.borderWidth)
                        .padding(-2.5)
                        .allowsHitTesting(false)
                } else if state == .unselectedFocused {
                    shape
                        .strokeBorder(state.borderColor, lineWidth: LunaFocusStyle.borderWidth)
                        .allowsHitTesting(false)
                }
            }
            .transaction { $0.animation = nil }
    }
}

// MARK: - Toggle Switch

/// Warm amber pill toggle switch (`78×42 pt`) matching Lampelys 4K v2 settings & player toggles.
struct LunaToggleSwitch: View {
    let isOn: Bool
    let isFocused: Bool

    nonisolated static func resolveTrackFill(isOn: Bool, isFocused: Bool) -> Color {
        if isOn {
            return isFocused ? LunaTheme.playFocusTop : LunaTheme.amber
        }
        return isFocused ? LunaTheme.surfaceSelected : LunaTheme.surfaceElevated
    }

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(Self.resolveTrackFill(isOn: isOn, isFocused: isFocused))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isOn ? Color.clear : (isFocused ? LunaTheme.amber : LunaTheme.warmBorderStrong),
                            lineWidth: isFocused && !isOn ? LunaFocusStyle.borderWidth : 1.0
                        )
                )

            Circle()
                .fill(LunaTheme.linen.opacity(isOn ? 1.0 : 0.90))
                .frame(width: 34, height: 34)
                .padding(4)
                .shadow(color: LunaTheme.pureBlack.opacity(0.32), radius: 2, x: 0, y: 1)
        }
        .frame(width: 78, height: 42)
        .overlay {
            if isFocused && isOn {
                Capsule()
                    .stroke(LunaTheme.focusOuterContour, lineWidth: LunaFocusStyle.borderWidth)
                    .padding(-3)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityValue(isOn ? "På" : "Av")
        .transaction { $0.animation = nil }
    }
}

/// Interactive focusable switch button for standalone row layouts.
struct LunaToggleSwitchButton: View {
    let isOn: Bool
    let accessibilityLabel: String
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            LunaToggleSwitch(isOn: isOn, isFocused: isFocused)
        }
        .lunaChromelessButton(Capsule())
        .focused($isFocused)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Underlined Text Tab & Outline Badge

/// Clean text tab underlined by a warm amber bar when active (`Filmer`, `Serier`, `Huskeliste`, `Sesong 1`).
struct LunaUnderlineTabButton: View {
    let title: String
    var trailingSystemImage: String? = nil
    let isActive: Bool
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(LunaTheme.Font.cardTitle.weight(isActive || isFocused ? .semibold : .medium))
                    .foregroundStyle(isFocused || isActive ? LunaTheme.linen : LunaTheme.muted)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if let trailingSystemImage {
                    Image(systemName: trailingSystemImage)
                        .font(LunaTheme.Font.pillIcon)
                        .foregroundStyle(isFocused || isActive ? LunaTheme.amber : LunaTheme.muted)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 13)
            .overlay(alignment: .bottom) {
                Capsule()
                    .fill(isActive ? LunaTheme.amber : Color.clear)
                    .frame(height: 3)
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isFocused ? LunaTheme.surfaceRaised.opacity(0.90) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isFocused ? LunaTheme.amber : .clear,
                        lineWidth: LunaFocusStyle.borderWidth
                    )
                    .allowsHitTesting(false)
            )
            .transaction { $0.animation = nil }
        }
        .lunaChromelessButton(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .focused($isFocused)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }
}

/// Compact dark framed outline badge (`[● På NVMe]`, `[4K UHD]`, `[Dolby Vision]`, `[Atmos]`).
struct LunaOutlineBadge: View {
    let text: String
    var dotColor: Color? = nil
    var textColor: Color = LunaTheme.linen
    var borderColor: Color = LunaTheme.warmBorder
    var fillColor: Color = LunaTheme.badgeDarkGlass.opacity(0.75)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        HStack(spacing: 7) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
            }
            Text(text)
                .font(LunaTheme.Font.badge.weight(.semibold))
                .foregroundStyle(textColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(shape.fill(fillColor))
        .overlay(
            shape
                .strokeBorder(borderColor, lineWidth: 0.85)
                .allowsHitTesting(false)
        )
    }
}
