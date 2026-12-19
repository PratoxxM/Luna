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

extension View {
    func lunaChromelessButton<S: Shape>(_ shape: S) -> some View {
        self
            .buttonStyle(LunaChromelessButtonStyle())
            .contentShape(shape)
            .focusEffectDisabled(true)
    }
}
