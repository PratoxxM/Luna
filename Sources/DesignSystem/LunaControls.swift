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
            return LunaTheme.primaryRestingIconColor
        case .unselectedUnfocused:
            return LunaTheme.sandMuted
        }
    }

    var fillColor: Color {
        switch self {
        case .selectedFocused, .unselectedFocused:
            return LunaTheme.controlFocusedFill
        case .selectedUnfocused:
            return LunaTheme.segmentSelectedFill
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

/// Unified recessed dark capsule rail (`#14100C` well, subtle inner bevel).
/// Selected unfocused rests quietly in `#261D15` with `#C8AC78` ink and zero glow;
/// focused segments lift with vertical mahogany gradient (`#2E2319` -> `#1D1610`),
/// directional specular bronze rim, `#F4EBDD` text, and two-layer focus lift.
struct LunaSegmentedControl<Value: Hashable & Sendable>: View {
    nonisolated static var wellFillColor: Color { LunaTheme.segmentedWellFill }

    let options: [LunaSegmentedOption<Value>]
    let selection: Value
    var compact: Bool = false
    var hdrSafe: Bool = false
    var externalFocus: FocusState<String?>.Binding? = nil
    var focusID: ((Value) -> String)? = nil
    var defaultFocusID: String? = nil
    var defaultFocusNamespace: Namespace.ID? = nil
    let onSelect: (Value) -> Void

    @FocusState private var internalFocusedValue: Value?

    private func isOptionFocused(_ option: LunaSegmentedOption<Value>) -> Bool {
        if let externalFocus, let focusID {
            return externalFocus.wrappedValue == focusID(option.value)
        }
        return internalFocusedValue == option.value
    }

    private func isOptionSelected(_ option: LunaSegmentedOption<Value>) -> Bool {
        option.value == selection
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let isSelected = isOptionSelected(option)
                let isFocused = isOptionFocused(option)
                let state = LunaSegmentedControlState.resolve(isSelected: isSelected, isFocused: isFocused)
                let resolvedID = focusID?(option.value)

                segmentButton(
                    option: option,
                    isSelected: isSelected,
                    state: state,
                    resolvedID: resolvedID
                )

                if index < options.count - 1 {
                    let nextOption = options[index + 1]
                    let hideDivider = isSelected || isFocused || isOptionSelected(nextOption) || isOptionFocused(nextOption)
                    Rectangle()
                        .fill(LunaTheme.rowSeparator.opacity(hideDivider ? 0 : 0.85))
                        .frame(width: 1, height: compact ? 20 : 24)
                }
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(Self.wellFillColor)
        )
        .overlay(
            Capsule()
                .strokeBorder(LunaTheme.segmentedWellRimGradient, lineWidth: 0.9)
                .allowsHitTesting(false)
        )
        .focusSection()
    }

    @ViewBuilder
    private func segmentButton(
        option: LunaSegmentedOption<Value>,
        isSelected: Bool,
        state: LunaSegmentedControlState,
        resolvedID: String?
    ) -> some View {
        let base = Button {
            onSelect(option.value)
        } label: {
            LunaSegmentedSegmentLabel(
                title: option.title,
                state: state,
                compact: compact,
                hdrSafe: hdrSafe
            )
        }
        .lunaChromelessButton(Capsule())
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])

        if let externalFocus, let resolvedID {
            let focusedBase = base
                .id(resolvedID)
                .focused(externalFocus, equals: resolvedID)
            if let defaultFocusNamespace, let defaultFocusID {
                focusedBase.prefersDefaultFocus(resolvedID == defaultFocusID, in: defaultFocusNamespace)
            } else {
                focusedBase
            }
        } else {
            base.focused($internalFocusedValue, equals: option.value)
        }
    }
}

internal struct LunaSegmentedSegmentLabel: View {
    let title: String
    let state: LunaSegmentedControlState
    let compact: Bool
    let hdrSafe: Bool

    var body: some View {
        let isFocused = (state == .selectedFocused || state == .unselectedFocused)
        let font: SwiftUI.Font = compact
            ? LunaTheme.Font.badge.weight(.semibold)
            : LunaTheme.Font.compactPillLabel.weight(.semibold)

        Text(title)
            .font(font.monospacedDigit())
            .foregroundStyle(state.textColor(hdrSafe: hdrSafe))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 18 : 22)
            .frame(minHeight: compact ? 42 : 48)
            .background {
                if isFocused {
                    Capsule().fill(LunaTheme.controlFocusedGradient)
                } else if state == .selectedUnfocused {
                    Capsule().fill(LunaTheme.segmentSelectedFill)
                }
            }
            .overlay {
                if isFocused {
                    Capsule()
                        .strokeBorder(LunaTheme.specularFocusRimGradient, lineWidth: LunaTheme.controlFocusedBorderWidth)
                        .allowsHitTesting(false)
                } else if state == .selectedUnfocused {
                    Capsule()
                        .strokeBorder(LunaTheme.selectedRestingRimGradient, lineWidth: 0.9)
                        .allowsHitTesting(false)
                }
            }
            .transaction { $0.animation = nil }
            .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
    }
}

// MARK: - Underlined Text Tab & Smoked Badge

/// Editorial serif section tab underlined by a warm matte-bronze thread when active,
/// or a tactile dark bronze dropdown chip (`Sesong 28 ⌄`) when `trailingSystemImage` is provided.
struct LunaUnderlineTabButton: View {
    nonisolated static let restingUnderlineHeight: CGFloat = 2.0
    nonisolated static let restingUnderlineColor: Color = LunaTheme.tabActiveThread.opacity(0.70)
    nonisolated static let dropdownChipRestingFill = Color(red: 34.0 / 255.0, green: 26.0 / 255.0, blue: 19.0 / 255.0)
    nonisolated static let restingUnderlineOffsetY: CGFloat = 9.0

    nonisolated static func usesDropdownChipStyle(trailingSystemImage: String?) -> Bool {
        trailingSystemImage != nil
    }

    nonisolated static func showsRestingUnderline(
        isActive: Bool,
        isFocused: Bool,
        trailingSystemImage: String?
    ) -> Bool {
        isActive && !isFocused && trailingSystemImage == nil
    }

    nonisolated static func resolveChevronColor(isFocused: Bool, isActive: Bool) -> Color {
        if isFocused { return LunaTheme.champagneLight }
        return isActive ? LunaTheme.primaryRestingIconColor : LunaTheme.sandMuted
    }

    let title: String
    var trailingSystemImage: String? = nil
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LunaUnderlineTabLabel(
                title: title,
                trailingSystemImage: trailingSystemImage,
                isActive: isActive
            )
        }
        .buttonStyle(
            LunaUnderlineTabButtonStyle(
                isActive: isActive,
                isDropdownChip: Self.usesDropdownChipStyle(trailingSystemImage: trailingSystemImage)
            )
        )
        .focusEffectDisabled(true)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }
}

private struct LunaUnderlineTabLabel: View {
    @Environment(\.isFocused) private var isFocused

    let title: String
    let trailingSystemImage: String?
    let isActive: Bool

    var body: some View {
        let textColor = (isFocused || isActive) ? LunaTheme.linenPrimary : LunaTheme.sandMuted
        HStack(spacing: 10) {
            Text(title)
                .font(LunaTheme.Font.sectionSerif)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            if let trailingSystemImage {
                Image(systemName: trailingSystemImage)
                    .font(LunaTheme.Font.pillIcon.weight(.semibold))
                    .foregroundStyle(LunaUnderlineTabButton.resolveChevronColor(isFocused: isFocused, isActive: isActive))
            }
        }
        .overlay(alignment: .bottom) {
            if LunaUnderlineTabButton.showsRestingUnderline(
                isActive: isActive,
                isFocused: isFocused,
                trailingSystemImage: trailingSystemImage
            ) {
                Capsule()
                    .fill(LunaUnderlineTabButton.restingUnderlineColor)
                    .frame(height: LunaUnderlineTabButton.restingUnderlineHeight)
                    .shadow(color: LunaTheme.tabActiveThread.opacity(0.28), radius: 4, x: 0, y: 1)
                    .offset(y: LunaUnderlineTabButton.restingUnderlineOffsetY)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct LunaUnderlineTabButtonStyle: ButtonStyle {
    let isActive: Bool
    let isDropdownChip: Bool

    func makeBody(configuration: Configuration) -> some View {
        LunaUnderlineTabBody(configuration: configuration, isActive: isActive, isDropdownChip: isDropdownChip)
    }
}

private struct LunaUnderlineTabBody: View {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let configuration: ButtonStyle.Configuration
    let isActive: Bool
    let isDropdownChip: Bool

    var body: some View {
        let shape = Capsule()
        let pressScale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0

        configuration.label
            .padding(.horizontal, isDropdownChip ? 22 : 18)
            .padding(.top, isDropdownChip ? 10 : 8)
            .padding(.bottom, isDropdownChip ? 10 : 14)
            .background {
                if isFocused {
                    shape.fill(LunaTheme.primaryCTAFocusedMahoganyGradient)
                } else if isDropdownChip {
                    shape.fill(LunaUnderlineTabButton.dropdownChipRestingFill)
                }
            }
            .overlay {
                if isFocused {
                    shape
                        .strokeBorder(
                            isDropdownChip ? LunaTheme.primaryCTAFocusedRimGradient : LunaTheme.specularFocusRimGradient,
                            lineWidth: isDropdownChip ? LunaTheme.primaryCTAFocusedBorderWidth : 1.5
                        )
                        .allowsHitTesting(false)
                } else if isDropdownChip {
                    shape
                        .strokeBorder(LunaTheme.primaryRestingRimGradient, lineWidth: 1.0)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .scaleEffect(pressScale)
            .lunaTwoLayerFocusLift(
                isFocused: isFocused,
                scale: LunaFocusStyle.controlScale,
                glowColor: isDropdownChip ? LunaTheme.cardFocusHaloColor : nil,
                glowOpacity: isDropdownChip ? LunaFocusStyle.primaryCTAGlowOpacity : LunaFocusStyle.glowOpacity,
                glowBlur: isDropdownChip ? LunaFocusStyle.primaryCTAGlowBlur : LunaFocusStyle.glowBlur
            )
            .focusEffectDisabled(true)
    }
}

/// Recessed `#14100C` capsule filter rail (`48 pt` outer height) shared across Library, Person & Search
/// without adding `.focusSection()` so horizontal navigation flows freely to adjacent pills.
struct LunaFilterSegmentedRail<Value: Hashable & Sendable, FocusID: Hashable>: View {
    nonisolated static var outerHeight: CGFloat { LunaTokens.Layout.compactControlH }
    nonisolated static var segmentHeight: CGFloat { 40 }

    let options: [LunaSegmentedOption<Value>]
    let selection: Value
    let focused: FocusState<FocusID?>.Binding
    let focusValue: (Value) -> FocusID
    let defaultFocusValue: FocusID
    let focusNamespace: Namespace.ID
    let onSelect: (Value) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let isSelected = option.value == selection
                let targetFocusID = focusValue(option.value)
                let isFocused = focused.wrappedValue == targetFocusID
                let state = LunaSegmentedControlState.resolve(isSelected: isSelected, isFocused: isFocused)

                Button { onSelect(option.value) } label: {
                    Text(option.title)
                        .font(LunaTheme.Font.compactPillLabel.weight(.semibold))
                        .foregroundStyle(state.textColor(hdrSafe: false))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 20)
                        .frame(minHeight: Self.segmentHeight, maxHeight: Self.segmentHeight)
                        .background {
                            if isFocused { Capsule().fill(LunaTheme.controlFocusedGradient) }
                            else if state == .selectedUnfocused { Capsule().fill(LunaTheme.segmentSelectedFill) }
                        }
                        .overlay {
                            if isFocused {
                                Capsule().strokeBorder(LunaTheme.specularFocusRimGradient, lineWidth: LunaTheme.controlFocusedBorderWidth).allowsHitTesting(false)
                            } else if state == .selectedUnfocused {
                                Capsule().strokeBorder(LunaTheme.selectedRestingRimGradient, lineWidth: 0.9).allowsHitTesting(false)
                            }
                        }
                        .transaction { $0.animation = nil }
                        .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
                }
                .lunaChromelessButton(Capsule())
                .focused(focused, equals: targetFocusID)
                .prefersDefaultFocus(defaultFocusValue == targetFocusID, in: focusNamespace)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])

                if index < options.count - 1 {
                    let next = options[index + 1]
                    let hideDivider = isSelected || isFocused || next.value == selection || focused.wrappedValue == focusValue(next.value)
                    Rectangle().fill(LunaTheme.rowSeparator.opacity(hideDivider ? 0 : 0.85)).frame(width: 1, height: 20)
                }
            }
        }
        .padding(4)
        .frame(minHeight: Self.outerHeight, maxHeight: Self.outerHeight)
        .background(Capsule().fill(LunaTheme.segmentedWellFill))
        .overlay(Capsule().strokeBorder(LunaTheme.segmentedWellRimGradient, lineWidth: 0.9).allowsHitTesting(false))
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
