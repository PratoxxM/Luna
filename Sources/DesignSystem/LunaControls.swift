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
        textColor(hdrSafe: false)
    }

    func textColor(hdrSafe: Bool) -> Color {
        switch self {
        case .selectedFocused, .unselectedFocused:
            return hdrSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.linenPrimary
        case .selectedUnfocused:
            return LunaTheme.champagneLight
        case .unselectedUnfocused:
            return LunaTheme.sandMuted
        }
    }

    var fillColor: Color {
        switch self {
        case .selectedFocused, .unselectedFocused:
            return LunaTheme.controlFocusedFill
        case .selectedUnfocused:
            return LunaTheme.controlSelectedFill
        case .unselectedUnfocused:
            return .clear
        }
    }

    var contourBorderColor: Color {
        switch self {
        case .selectedFocused, .unselectedFocused:
            return LunaTheme.controlFocusedBorderColor
        case .selectedUnfocused:
            return LunaTheme.controlSelectedBorderColor
        case .unselectedUnfocused:
            return .clear
        }
    }

    var contourBorderWidth: CGFloat {
        switch self {
        case .selectedFocused, .unselectedFocused:
            return LunaTheme.controlFocusedBorderWidth
        case .selectedUnfocused:
            return LunaTheme.controlSelectedBorderWidth
        case .unselectedUnfocused:
            return 0
        }
    }

    var borderColor: Color {
        // Section 2C.2: no harsh rectangular border rings on focused or selected segments.
        .clear
    }
}

/// Horizontal tvOS segmented control inside a `#17130F` recessed well (`Nordic Cinema Lounge`).
/// Selected unfocused uses `#292119` + `1.0 pt` `#D6B77A` @ 32% + `#D6B77A` text;
/// focused segments lift with `#292119`, `1.5 pt` `#D6B77A`, `#F4EBDD` text, and two-layer focus lift.
struct LunaSegmentedControl<Value: Hashable & Sendable>: View {
    let options: [LunaSegmentedOption<Value>]
    let selection: Value
    var compact: Bool = false
    var hdrSafe: Bool = false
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
                        compact: compact,
                        hdrSafe: hdrSafe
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
        .background(
            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                .fill(LunaTheme.espressoBase.opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                .strokeBorder(LunaTheme.linenPrimary.opacity(0.08), lineWidth: LunaTheme.topLitBorderWidth)
                .allowsHitTesting(false)
        )
        .focusSection()
    }
}

private struct LunaSegmentedSegmentLabel: View {
    let title: String
    let state: LunaSegmentedControlState
    let compact: Bool
    let hdrSafe: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LunaTokens.Radius.chip - 2, style: .continuous)
        let isFocused = (state == .selectedFocused || state == .unselectedFocused)
        let font: SwiftUI.Font = compact
            ? LunaTheme.Font.badge.weight(.semibold)
            : LunaTheme.Font.compactPillLabel.weight(.semibold)

        Text(title)
            .font(font.monospacedDigit())
            .foregroundStyle(state.textColor(hdrSafe: hdrSafe))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 16 : 22)
            .frame(minHeight: compact ? 42 : 48)
            .background {
                if isFocused {
                    shape.fill(LunaTheme.controlFocusedGradient)
                } else if state == .selectedUnfocused {
                    shape.fill(LunaTheme.primaryCTARestingFill)
                }
            }
            .overlay {
                if isFocused {
                    shape
                        .strokeBorder(LunaTheme.specularFocusRimGradient, lineWidth: LunaTheme.controlFocusedBorderWidth)
                        .allowsHitTesting(false)
                } else if state == .selectedUnfocused {
                    shape
                        .strokeBorder(LunaTheme.selectedRestingRimGradient, lineWidth: 1.0)
                        .allowsHitTesting(false)
                }
            }
            .transaction { $0.animation = nil }
            .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
    }
}

// MARK: - Toggle Switch

/// Muted warm bronze-champagne pill toggle switch (`78×42 pt`) calibrated for dark OLED viewing.
struct LunaToggleSwitch: View {
    let isOn: Bool
    let isFocused: Bool
    var hdrSafe: Bool = false

    nonisolated static func resolveTrackFill(isOn: Bool, isFocused: Bool) -> Color {
        if isOn {
            return isFocused ? LunaTheme.toggleOnTrackFocused : LunaTheme.toggleOnTrackResting
        }
        return LunaTheme.toggleOffTrack
    }

    nonisolated static func resolveThumbFill(isOn: Bool, isFocused: Bool, hdrSafe: Bool = false) -> Color {
        if isOn {
            return isFocused ? (hdrSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.linenPrimary) : LunaTheme.champagneLight
        }
        return isFocused ? LunaTheme.sandMuted : LunaTheme.sandMuted.opacity(0.76)
    }

    nonisolated static func resolveBorderColor(isOn: Bool, isFocused: Bool) -> Color {
        if isFocused { return LunaTheme.controlFocusedBorderColor }
        return isOn ? LunaTheme.champagneLight.opacity(0.36) : LunaTheme.linenPrimary.opacity(0.12)
    }

    nonisolated static func resolveBorderWidth(isOn: Bool, isFocused: Bool) -> CGFloat {
        if isFocused { return LunaTheme.controlFocusedBorderWidth }
        return isOn ? LunaTheme.controlSelectedBorderWidth : LunaTheme.topLitBorderWidth
    }

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(Self.resolveTrackFill(isOn: isOn, isFocused: isFocused))
                .overlay {
                    if isFocused {
                        Capsule()
                            .strokeBorder(
                                LunaTheme.specularFocusRimGradient,
                                lineWidth: LunaTheme.controlFocusedBorderWidth
                            )
                            .allowsHitTesting(false)
                    } else if isOn {
                        Capsule()
                            .strokeBorder(
                                LunaTheme.selectedRestingRimGradient,
                                lineWidth: 1.0
                            )
                            .allowsHitTesting(false)
                    } else {
                        Capsule()
                            .strokeBorder(
                                LunaTheme.controlRestingRimGradient,
                                lineWidth: LunaTheme.topLitBorderWidth
                            )
                            .allowsHitTesting(false)
                    }
                }

            Circle()
                .fill(Self.resolveThumbFill(isOn: isOn, isFocused: isFocused, hdrSafe: hdrSafe))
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

/// Editorial serif section tab underlined by a full-width thin matte-bronze thread when active
/// (`Sesong 28 ⌄`, inline seasons), lifting into a dark bronze specular pill on focus.
struct LunaUnderlineTabButton: View {
    let title: String
    var trailingSystemImage: String? = nil
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                    .font(LunaTheme.Font.sectionSerif)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if let trailingSystemImage {
                    Image(systemName: trailingSystemImage)
                        .font(LunaTheme.Font.pillIcon)
                        .opacity(0.84)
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
        let textColor = (isFocused || isActive) ? LunaTheme.linenPrimary : LunaTheme.sandMuted

        configuration.label
            .foregroundStyle(textColor)
            .overlay(alignment: .bottom) {
                if isActive && !isFocused {
                    Capsule()
                        .fill(LunaTheme.tabActiveThread.opacity(0.85))
                        .frame(height: 1.75)
                        .shadow(color: LunaTheme.tabActiveThread.opacity(0.22), radius: 4, x: 0, y: 1)
                        .offset(y: 7)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .background {
                if isFocused {
                    shape.fill(LunaTheme.controlFocusedGradient)
                }
            }
            .overlay {
                if isFocused {
                    shape
                        .strokeBorder(LunaTheme.specularFocusRimGradient, lineWidth: LunaTheme.controlFocusedBorderWidth)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .scaleEffect(pressScale)
            .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
            .focusEffectDisabled(true)
    }
}

/// Compact frameless micro-rectangle technical badge (`[4K UHD]`, `[Dolby Vision]`, `[Atmos]`).
struct LunaOutlineBadge: View {
    let text: String
    var dotColor: Color? = nil
    var textColor: Color = LunaTheme.sandMuted
    var borderColor: Color = .clear
    var fillColor: Color = .clear

    var body: some View {
        LunaSmokedBadge(
            text: text,
            dotColor: dotColor,
            textColor: textColor,
            cornerRadius: LunaTheme.cinemaTagRadius,
            horizontalPadding: 10,
            verticalPadding: 4,
            tracking: LunaTheme.techBadgeTracking
        )
    }
}
