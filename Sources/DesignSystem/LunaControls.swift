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
        case .selectedFocused, .unselectedFocused:
            return LunaTheme.linenPrimary
        case .selectedUnfocused:
            return LunaTheme.champagneLight
        case .unselectedUnfocused:
            return LunaTheme.sandMuted
        }
    }

    var borderColor: Color {
        // Section 2C.2: no harsh rectangular border rings on focused or selected segments.
        .clear
    }
}

/// Horizontal tvOS segmented control inside a smoked top-lit frame (`Section 2C.2`).
/// Selected unfocused uses calm `champagneLight @ 18%` + `champagneLight` text;
/// focused segments lift with brushed `champagneGradient`, `espressoInk` text, and two-layer focus lift.
struct LunaSegmentedControl<Value: Hashable & Sendable>: View {
    let options: [LunaSegmentedOption<Value>]
    let selection: Value
    var compact: Bool = false
    let onSelect: (Value) -> Void

    @FocusState private var focusedValue: Value?

    var body: some View {
        let outerRadius = LunaTokens.Radius.chip + 2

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
                        .fill(LunaTheme.rowSeparator.opacity(hideDivider ? 0 : 1))
                        .frame(width: 1, height: compact ? 22 : 26)
                }
            }
        }
        .padding(4)
        .lunaSmokedSurface(cornerRadius: outerRadius, baseOpacity: 0.68, specularOpacity: 0.05)
        .focusSection()
    }
}

private struct LunaSegmentedSegmentLabel: View {
    let title: String
    let state: LunaSegmentedControlState
    let compact: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LunaTokens.Radius.chip - 2, style: .continuous)
        let isFocused = (state == .selectedFocused || state == .unselectedFocused)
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
                case .selectedFocused, .unselectedFocused:
                    ZStack {
                        shape.fill(LunaTheme.espressoBase.opacity(LunaTheme.controlFocusedBaseOpacity))
                        shape.fill(LunaTheme.champagneDeep.opacity(LunaTheme.controlFocusedTintOpacity))
                        shape.fill(LunaTheme.warmSpecular.opacity(LunaTheme.controlFocusedSpecularOpacity))
                    }
                case .selectedUnfocused:
                    shape.fill(LunaTheme.champagneDeep.opacity(0.22))
                case .unselectedUnfocused:
                    Color.clear
                }
            }
            .overlay {
                if isFocused {
                    shape
                        .strokeBorder(LunaTheme.controlFocusedBorderColor, lineWidth: LunaTheme.controlFocusedBorderWidth)
                        .allowsHitTesting(false)
                } else if state == .selectedUnfocused {
                    shape
                        .strokeBorder(LunaTheme.controlSelectedBorderColor, lineWidth: LunaTheme.topLitBorderWidth)
                        .allowsHitTesting(false)
                }
            }
            .transaction { $0.animation = nil }
            .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
    }
}

// MARK: - Toggle Switch

/// Warm champagne pill toggle switch (`78×42 pt`) without white outer focus rings.
struct LunaToggleSwitch: View {
    let isOn: Bool
    let isFocused: Bool

    nonisolated static func resolveTrackFill(isOn: Bool, isFocused: Bool) -> Color {
        if isOn {
            return isFocused ? LunaTheme.ctaBronzeLight : LunaTheme.ctaBronzeDeep
        }
        return isFocused ? LunaTheme.champagneDeep.opacity(0.26) : LunaTheme.surfaceElevated
    }

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(
                    isOn
                        ? AnyShapeStyle(LunaTheme.primaryCTAFocusedGradient)
                        : AnyShapeStyle(Self.resolveTrackFill(isOn: isOn, isFocused: isFocused))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LunaTheme.topLitBorderGradient,
                            lineWidth: isOn ? 0 : LunaTheme.topLitBorderWidth
                        )
                        .allowsHitTesting(false)
                )

            Circle()
                .fill(isOn ? LunaTheme.espressoInk : LunaTheme.hdrSafeTextPrimary)
                .frame(width: 34, height: 34)
                .padding(4)
                .shadow(color: Color.black.opacity(0.32), radius: 2, x: 0, y: 1)
        }
        .frame(width: 78, height: 42)
        .lunaTwoLayerFocusLift(isFocused: isFocused, scale: 1.04)
        .accessibilityValue(isOn ? "På" : "Av")
        .transaction { $0.animation = nil }
    }
}

// MARK: - Underlined Text Tab & Smoked Badge

/// Soft glass tab underlined by a brushed champagne bar when active (`Sesong 1`, etc.), zero harsh borders.
struct LunaUnderlineTabButton: View {
    let title: String
    var trailingSystemImage: String? = nil
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(LunaTheme.Font.cardTitle.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if let trailingSystemImage {
                    Image(systemName: trailingSystemImage)
                        .font(LunaTheme.Font.pillIcon)
                }
            }
        }
        .buttonStyle(LunaUnderlineTabButtonStyle(isActive: isActive))
        .focusEffectDisabled(true)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }
}

private struct LunaUnderlineTabButtonStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        LunaUnderlineTabBody(configuration: configuration, isActive: isActive)
    }
}

private struct LunaUnderlineTabBody: View {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let configuration: ButtonStyle.Configuration
    let isActive: Bool

    var body: some View {
        let shape = Capsule()
        let pressScale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0
        let textColor = (isFocused || isActive) ? LunaTheme.linenPrimary : LunaTheme.sandMuted.opacity(0.75)

        configuration.label
            .foregroundStyle(textColor)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 13)
            .background {
                if isFocused {
                    shape.fill(LunaTheme.champagneLight.opacity(0.16))
                } else if isActive {
                    shape.fill(LunaTheme.warmSpecular.opacity(0.09))
                }
            }
            .overlay {
                if isFocused || isActive {
                    shape
                        .strokeBorder(LunaTheme.topLitBorderGradient, lineWidth: LunaTheme.topLitBorderWidth)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if isActive || isFocused {
                    Capsule()
                        .fill(LunaTheme.champagneGradient)
                        .frame(width: 26, height: 3)
                        .padding(.bottom, 4)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .scaleEffect(pressScale)
            .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
            .focusEffectDisabled(true)
    }
}

/// Compact frameless Tier 2 smoked glass badge (`[● På NVMe]`, `[4K UHD]`, `[Dolby Vision]`, `[Atmos]`).
struct LunaOutlineBadge: View {
    let text: String
    var dotColor: Color? = nil
    var textColor: Color = LunaTheme.linenPrimary
    var borderColor: Color = .clear
    var fillColor: Color = .clear

    var body: some View {
        LunaSmokedBadge(
            text: text,
            dotColor: dotColor,
            textColor: textColor,
            cornerRadius: 8,
            horizontalPadding: 12,
            verticalPadding: 5,
            tracking: LunaTheme.techBadgeTracking
        )
    }
}
