import SwiftUI

@MainActor
private func scheduleSyncResetFocusRecovery(
    existingTask: inout Task<Void, Never>?,
    moveFocusToPlus: @escaping @MainActor () -> Void,
    isOnPlusOrMinus: @escaping @MainActor () -> Bool
) {
    moveFocusToPlus()
    existingTask?.cancel()
    existingTask = Task { @MainActor in
        await Task.yield()
        guard !Task.isCancelled else { return }
        if !isOnPlusOrMinus() { moveFocusToPlus() }
        for delayNs: UInt64 in [16_000_000, 48_000_000] {
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            if !isOnPlusOrMinus() { moveFocusToPlus() } else { return }
        }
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
        .background(Capsule().fill(LunaTheme.segmentedWellFill))
        .overlay(Capsule().strokeBorder(LunaTheme.segmentedWellRimGradient, lineWidth: 0.9).allowsHitTesting(false))
        .focusSection()
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.45)
        .onDisappear { resetFocusTask?.cancel(); resetFocusTask = nil }
    }

    @ViewBuilder
    private func stepperButton(title: String, state: LunaSegmentedControlState, externalID: String, internalTarget: InternalFocus, action: @escaping () -> Void) -> some View {
        let base = Button(action: action) {
            LunaSegmentedSegmentLabel(title: title, state: state, compact: compact, hdrSafe: hdrSafe)
        }.lunaChromelessButton(Capsule())
        if let externalFocus { base.id(externalID).focused(externalFocus, equals: externalID) }
        else { base.focused($internalFocus, equals: internalTarget) }
    }

    private func handleReset() {
        scheduleSyncResetFocusRecovery(
            existingTask: &resetFocusTask,
            moveFocusToPlus: moveFocusToPlus,
            isOnPlusOrMinus: { isPlusFocused || isMinusFocused }
        )
        onReset()
    }

    private func moveFocusToPlus() {
        if let externalFocus { externalFocus.wrappedValue = plusID }
        else { internalFocus = .plus }
    }
}

// MARK: - Inline Sync Stepper

/// Unified recessed `#14100C` capsule stepper (`[-X ms | active value | +X ms]`).
/// Tapping the center readout resets to `0 ms` when non-zero, shifting focus to `+` cleanly;
/// at `0 ms` the center readout rests quietly and is disabled.
struct LunaInlineSyncStepper: View {
    private enum InternalFocus: Hashable {
        case minus
        case center
        case plus
    }

    nonisolated static var wellFillColor: Color { LunaTheme.segmentedWellFill }

    nonisolated static func formattedOffset(_ offsetMs: Int) -> String {
        if offsetMs > 0 {
            return "+\(offsetMs) ms"
        }
        if offsetMs < 0 {
            return "\u{2212}\(abs(offsetMs)) ms"
        }
        return "0 ms"
    }

    nonisolated static func isCenterResetEnabled(offsetMs: Int, isEnabled: Bool = true) -> Bool {
        isEnabled && offsetMs != 0
    }

    nonisolated static func centerTextColor(offsetMs: Int, isFocused: Bool, isHDRSafe: Bool) -> Color {
        if offsetMs == 0 {
            return LunaTheme.sandMuted.opacity(0.72)
        }
        if isFocused {
            return isHDRSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.linenPrimary
        }
        return LunaTheme.primaryRestingIconColor
    }

    let offsetMs: Int
    var stepMs: Int = 25
    var minusLabel: String? = nil
    var plusLabel: String? = nil
    var compact: Bool = true
    var isHDRSafe: Bool = false
    var isEnabled: Bool = true
    var externalFocus: FocusState<String?>.Binding? = nil
    var focusPrefix: String = "inline-sync"
    let onMinus: () -> Void
    let onReset: () -> Void
    let onPlus: () -> Void

    @FocusState private var internalFocus: InternalFocus?
    @State private var resetFocusTask: Task<Void, Never>? = nil

    private var minusID: String { "\(focusPrefix)-minus" }
    private var centerID: String { "\(focusPrefix)-center" }
    private var plusID: String { "\(focusPrefix)-plus" }

    private var resolvedMinusLabel: String {
        minusLabel ?? "\u{2212}\(stepMs) ms"
    }

    private var resolvedPlusLabel: String {
        plusLabel ?? "+\(stepMs) ms"
    }

    private var isMinusFocused: Bool {
        if let externalFocus { return externalFocus.wrappedValue == minusID }
        return internalFocus == .minus
    }

    private var isCenterFocused: Bool {
        if let externalFocus { return externalFocus.wrappedValue == centerID }
        return internalFocus == .center
    }

    private var isPlusFocused: Bool {
        if let externalFocus { return externalFocus.wrappedValue == plusID }
        return internalFocus == .plus
    }

    var body: some View {
        let isNonZero = offsetMs != 0
        let hideFirstDivider = isMinusFocused || isCenterFocused || isNonZero
        let hideSecondDivider = isCenterFocused || isPlusFocused || isNonZero

        HStack(spacing: 4) {
            stepButton(
                title: resolvedMinusLabel,
                state: LunaSegmentedControlState.resolve(isSelected: false, isFocused: isMinusFocused),
                externalID: minusID,
                internalTarget: .minus,
                action: onMinus
            )

            Rectangle()
                .fill(LunaTheme.rowSeparator.opacity(hideFirstDivider ? 0 : 0.85))
                .frame(width: 1, height: compact ? 20 : 24)

            centerResetButton(isNonZero: isNonZero)

            Rectangle()
                .fill(LunaTheme.rowSeparator.opacity(hideSecondDivider ? 0 : 0.85))
                .frame(width: 1, height: compact ? 20 : 24)

            stepButton(
                title: resolvedPlusLabel,
                state: LunaSegmentedControlState.resolve(isSelected: false, isFocused: isPlusFocused),
                externalID: plusID,
                internalTarget: .plus,
                action: onPlus
            )
        }
        .padding(4)
        .background(Capsule().fill(Self.wellFillColor))
        .overlay(Capsule().strokeBorder(LunaTheme.segmentedWellRimGradient, lineWidth: 0.9).allowsHitTesting(false))
        .focusSection()
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.45)
        .onDisappear { resetFocusTask?.cancel(); resetFocusTask = nil }
    }

    @ViewBuilder
    private func centerResetButton(isNonZero: Bool) -> some View {
        let isFocused = isNonZero && isCenterFocused
        let font: SwiftUI.Font = compact
            ? LunaTheme.Font.badge.weight(.semibold)
            : LunaTheme.Font.compactPillLabel.weight(.semibold)

        let base = Button(action: handleReset) {
            Text(Self.formattedOffset(offsetMs))
                .font(font.monospacedDigit())
                .foregroundStyle(Self.centerTextColor(offsetMs: offsetMs, isFocused: isFocused, isHDRSafe: isHDRSafe))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, compact ? 14 : 18)
                .frame(minWidth: compact ? 92 : 104, minHeight: compact ? 42 : 48)
                .background {
                    if isFocused {
                        Capsule().fill(LunaTheme.controlFocusedGradient)
                    } else if isNonZero {
                        Capsule().fill(LunaTheme.segmentSelectedFill)
                    }
                }
                .overlay {
                    if isFocused {
                        Capsule()
                            .strokeBorder(LunaTheme.specularFocusRimGradient, lineWidth: LunaTheme.controlFocusedBorderWidth)
                            .allowsHitTesting(false)
                    } else if isNonZero {
                        Capsule()
                            .strokeBorder(LunaTheme.selectedRestingRimGradient, lineWidth: 0.9)
                            .allowsHitTesting(false)
                    }
                }
                .transaction { $0.animation = nil }
                .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
        }
        .lunaChromelessButton(Capsule())
        .disabled(!Self.isCenterResetEnabled(offsetMs: offsetMs, isEnabled: isEnabled))
        .accessibilityLabel(isNonZero ? "\(Self.formattedOffset(offsetMs)), nullstill til 0 ms" : "0 ms")

        if let externalFocus {
            base
                .id(centerID)
                .focused(externalFocus, equals: centerID)
        } else {
            base.focused($internalFocus, equals: .center)
        }
    }

    @ViewBuilder
    private func stepButton(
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
                hdrSafe: isHDRSafe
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
        guard offsetMs != 0 else { return }
        scheduleSyncResetFocusRecovery(
            existingTask: &resetFocusTask,
            moveFocusToPlus: moveFocusToPlus,
            isOnPlusOrMinus: { isPlusFocused || isMinusFocused }
        )
        onReset()
    }

    private func moveFocusToPlus() {
        if let externalFocus { externalFocus.wrappedValue = plusID }
        else { internalFocus = .plus }
    }
}

// MARK: - Toggle Switch & Recessed Toggle Well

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

/// Recessed `#14100C` capsule well framing `LunaToggleSwitch` so off-state toggles keep a visible,
/// right-aligned capsule contour flush with neighboring segmented control rails.
struct LunaRecessedToggleWell: View {
    nonisolated static var wellFillColor: Color { LunaTheme.segmentedWellFill }
    nonisolated static let wellPadding: CGFloat = 4.0
    nonisolated static let wellOuterHeight: CGFloat = 50.0

    let isOn: Bool
    let isFocused: Bool
    var isHDRSafe: Bool = false

    var body: some View {
        LunaToggleSwitch(isOn: isOn, isFocused: isFocused, hdrSafe: isHDRSafe)
            .padding(Self.wellPadding)
            .frame(minHeight: Self.wellOuterHeight, maxHeight: Self.wellOuterHeight)
            .background(
                Capsule()
                    .fill(Self.wellFillColor)
            )
            .overlay(
                Capsule()
                    .strokeBorder(LunaTheme.segmentedWellRimGradient, lineWidth: 0.9)
                    .allowsHitTesting(false)
            )
    }
}
