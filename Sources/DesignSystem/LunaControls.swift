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

private struct LunaSegmentedSegmentLabel: View {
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

// MARK: - Sync Stepper Rail

/// Unified recessed dark capsule stepper group (`Nullstill` optional + `−25 ms` / `+25 ms`)
/// matching `LunaSegmentedControl` visually across Settings and Player drawers.
struct LunaSyncStepperControl: View {
    private enum InternalFocus: Hashable {
        case reset
        case minus
        case plus
    }

    let minusLabel: String
    let plusLabel: String
    var resetTitle: String = "Nullstill"
    let isNonZero: Bool
    var compact: Bool = true
    var hdrSafe: Bool = false
    var isEnabled: Bool = true
    var externalFocus: FocusState<String?>.Binding? = nil
    var focusPrefix: String = "sync"
    let onMinus: () -> Void
    let onReset: () -> Void
    let onPlus: () -> Void

    @FocusState private var internalFocus: InternalFocus?
    @State private var resetFocusTask: Task<Void, Never>? = nil

    private var resetID: String { "\(focusPrefix)-zero" }
    private var minusID: String { "\(focusPrefix)-minus" }
    private var plusID: String { "\(focusPrefix)-plus" }

    private var isResetFocused: Bool {
        if let externalFocus { return externalFocus.wrappedValue == resetID }
        return internalFocus == .reset
    }

    private var isMinusFocused: Bool {
        if let externalFocus { return externalFocus.wrappedValue == minusID }
        return internalFocus == .minus
    }

    private var isPlusFocused: Bool {
        if let externalFocus { return externalFocus.wrappedValue == plusID }
        return internalFocus == .plus
    }

    var body: some View {
        let hideFirstDivider = isResetFocused || isMinusFocused || isNonZero
        let hideSecondDivider = isMinusFocused || isPlusFocused

        HStack(spacing: 4) {
            if isNonZero {
                stepperButton(
                    title: resetTitle,
                    state: LunaSegmentedControlState.resolve(isSelected: true, isFocused: isResetFocused),
                    externalID: resetID,
                    internalTarget: .reset,
                    action: handleReset
                )

                Rectangle()
                    .fill(LunaTheme.rowSeparator.opacity(hideFirstDivider ? 0 : 0.85))
                    .frame(width: 1, height: compact ? 20 : 24)
            }

            stepperButton(
                title: minusLabel,
                state: LunaSegmentedControlState.resolve(isSelected: false, isFocused: isMinusFocused),
                externalID: minusID,
                internalTarget: .minus,
                action: onMinus
            )

            Rectangle()
                .fill(LunaTheme.rowSeparator.opacity(hideSecondDivider ? 0 : 0.85))
                .frame(width: 1, height: compact ? 20 : 24)

            stepperButton(
                title: plusLabel,
                state: LunaSegmentedControlState.resolve(isSelected: false, isFocused: isPlusFocused),
                externalID: plusID,
                internalTarget: .plus,
                action: onPlus
            )
        }
        .padding(4)
        .background(
            Capsule()
                .fill(LunaTheme.segmentedWellFill)
        )
        .overlay(
            Capsule()
                .strokeBorder(LunaTheme.segmentedWellRimGradient, lineWidth: 0.9)
                .allowsHitTesting(false)
        )
        .focusSection()
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.45)
        .onDisappear {
            resetFocusTask?.cancel()
            resetFocusTask = nil
        }
    }

    @ViewBuilder
    private func stepperButton(
        title: String,
        state: LunaSegmentedControlState,
        externalID: String,
        internalTarget: InternalFocus,
        action: @escaping () -> Void
    ) -> some View {
        let base = Button(action: action) {
            LunaSegmentedSegmentLabel(
                title: title,
                state: state,
                compact: compact,
                hdrSafe: hdrSafe
            )
        }
        .lunaChromelessButton(Capsule())

        if let externalFocus {
            base
                .id(externalID)
                .focused(externalFocus, equals: externalID)
        } else {
            base.focused($internalFocus, equals: internalTarget)
        }
    }

    private func handleReset() {
        moveFocusToPlus()
        onReset()
        resetFocusTask?.cancel()
        resetFocusTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            if !isPlusFocused && !isMinusFocused {
                moveFocusToPlus()
            }
            for delayNs: UInt64 in [16_000_000, 48_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                if !isPlusFocused && !isMinusFocused {
                    moveFocusToPlus()
                } else {
                    return
                }
            }
        }
    }

    private func moveFocusToPlus() {
        if let externalFocus {
            externalFocus.wrappedValue = plusID
        } else {
            internalFocus = .plus
        }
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
            if hdrSafe {
                return isFocused ? LunaTheme.hdrSafeTextPrimary : LunaTheme.toggleOnThumbHDRSafe
            }
            return isFocused ? LunaTheme.linenPrimary : LunaTheme.toggleOnThumbResting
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
