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

extension View {
    func lunaChromelessButton<S: Shape>(_ shape: S) -> some View {
        self
            .buttonStyle(LunaChromelessButtonStyle())
            .contentShape(shape)
            .focusEffectDisabled(true)
    }
}
