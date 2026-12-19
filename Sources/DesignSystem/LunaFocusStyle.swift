import SwiftUI

enum LunaFocusKind: Sendable {
    case card
    case control
    case listRow
}

enum LunaFocusStyle {
    static let springResponse: Double = 0.26
    static let springDamping: Double = 0.80
    static let borderWidth: CGFloat = LunaTheme.topLitBorderWidth
    static let cardBorderWidth: CGFloat = 2.0
    static let cardInnerSeparatorWidth: CGFloat = 1.0
    static let borderOpacity: Double = 0.95
    static let glowBlur: CGFloat = 24.0
    static let glowY: CGFloat = 10.0
    static let glowOpacity: Double = 0.14
    static let cardGlowBlur: CGFloat = 34.0
    static let cardGlowOpacity: Double = 0.24
    static let primaryCTAGlowBlur: CGFloat = 26.0
    static let primaryCTAGlowOpacity: Double = 0.22
    static let dropShadowColor: Color = Color.black.opacity(0.68)
    static let dropShadowRadius: CGFloat = 26.0
    static let dropShadowY: CGFloat = 14.0
    static let cardDropShadowColor: Color = Color.black.opacity(0.76)
    static let cardDropShadowRadius: CGFloat = 28.0
    static let cardDropShadowY: CGFloat = 16.0
    static let restingCardShadowColor: Color = Color.black.opacity(0.34)
    static let restingCardShadowRadius: CGFloat = 12.0
    static let restingCardShadowY: CGFloat = 6.0
    static let cardScale: CGFloat = 1.048
    static let controlScale: CGFloat = 1.045
    static let listRowScale: CGFloat = 1.015
    static let fadeSeconds: Double = LunaTokens.Motion.focusFadeSeconds

    static var focusSpring: Animation {
        .spring(response: springResponse, dampingFraction: springDamping)
    }

    static var focusFade: Animation {
        .easeOut(duration: fadeSeconds)
    }

    nonisolated static func spring(reduceMotion: Bool) -> Animation {
        reduceMotion ? .linear(duration: 0.01) : focusSpring
    }

    nonisolated static func calmEaseOut(duration: Double = 0.22, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: duration)
    }

    nonisolated static func captionRevealAnimation(isFocused: Bool, reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .linear(duration: 0.01)
            : (isFocused ? focusFade.delay(0.06) : .easeOut(duration: 0.12))
    }

    nonisolated static func scaleEffect(for kind: LunaFocusKind, isFocused: Bool) -> CGFloat {
        guard isFocused else { return 1.0 }
        switch kind {
        case .card:
            return cardScale
        case .control:
            return controlScale
        case .listRow:
            return listRowScale
        }
    }
}

@MainActor
private struct LunaTwoLayerFocusLiftModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isFocused: Bool
    let scale: CGFloat
    let isDestructive: Bool
    let glowColor: Color?
    let glowOpacity: Double
    let glowBlur: CGFloat
    let dropShadowColor: Color
    let dropShadowRadius: CGFloat
    let dropShadowY: CGFloat

    func body(content: Content) -> some View {
        let glowTint = isDestructive
            ? LunaTheme.terracottaAlert
            : (glowColor ?? LunaTheme.focusUnderGlowColor)
        content
            .scaleEffect(reduceMotion ? 1.0 : (isFocused ? scale : 1.0))
            .shadow(
                color: isFocused ? dropShadowColor : .clear,
                radius: isFocused ? dropShadowRadius : 0,
                x: 0,
                y: isFocused ? dropShadowY : 0
            )
            .shadow(
                color: isFocused ? glowTint.opacity(glowOpacity) : .clear,
                radius: isFocused ? glowBlur : 0,
                x: 0,
                y: isFocused ? LunaFocusStyle.glowY : 0
            )
            .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: isFocused)
    }
}

@MainActor
private struct LunaFocusSurfaceModifier: ViewModifier {
    let kind: LunaFocusKind
    let isFocused: Bool
    let cornerRadius: CGFloat
    let accentColor: Color
    let customAccent: Bool
    let prominentGlow: Bool

    init(
        kind: LunaFocusKind,
        isFocused: Bool,
        cornerRadius: CGFloat = LunaTokens.Radius.card,
        accentColor: Color = LunaTheme.champagneLight,
        prominentGlow: Bool = false
    ) {
        self.kind = kind
        self.isFocused = isFocused
        self.cornerRadius = cornerRadius
        self.accentColor = accentColor
        self.customAccent = accentColor != LunaTheme.champagneLight && accentColor != LunaTheme.amber
        self.prominentGlow = prominentGlow
    }

    func body(content: Content) -> some View {
        let isDestructive = customAccent && (accentColor == LunaTheme.terracottaAlert || accentColor == LunaTheme.coral)
        let isCard = kind == .card
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let innerInset = LunaFocusStyle.cardBorderWidth - 0.25
        let innerShape = RoundedRectangle(cornerRadius: max(0, cornerRadius - innerInset), style: .continuous)
        let rimGradient = isDestructive ? LunaTheme.destructiveSpecularFocusRimGradient : LunaTheme.specularFocusRimGradient
        let targetScale = LunaFocusStyle.scaleEffect(for: kind, isFocused: true)

        content
            .overlay {
                if isFocused {
                    switch kind {
                    case .listRow:
                        shape
                            .strokeBorder(
                                rimGradient,
                                lineWidth: LunaTheme.controlFocusedBorderWidth
                            )
                            .allowsHitTesting(false)
                    case .control:
                        EmptyView()
                    case .card:
                        ZStack {
                            innerShape
                                .strokeBorder(
                                    LunaTheme.cardFocusInnerSeparator,
                                    lineWidth: LunaFocusStyle.cardInnerSeparatorWidth
                                )
                                .padding(innerInset)
                            shape
                                .strokeBorder(
                                    isDestructive ? rimGradient : LunaTheme.cardSpecularFocusRimGradient,
                                    lineWidth: LunaFocusStyle.cardBorderWidth
                                )
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
            .lunaTwoLayerFocusLift(
                isFocused: isFocused,
                scale: targetScale,
                isDestructive: isDestructive,
                glowColor: (isCard || prominentGlow) ? LunaTheme.cardFocusHaloColor : nil,
                glowOpacity: isCard ? LunaFocusStyle.cardGlowOpacity : (prominentGlow ? LunaFocusStyle.primaryCTAGlowOpacity : LunaFocusStyle.glowOpacity),
                glowBlur: isCard ? LunaFocusStyle.cardGlowBlur : (prominentGlow ? LunaFocusStyle.primaryCTAGlowBlur : LunaFocusStyle.glowBlur),
                dropShadowColor: isCard ? LunaFocusStyle.cardDropShadowColor : LunaFocusStyle.dropShadowColor,
                dropShadowRadius: isCard ? LunaFocusStyle.cardDropShadowRadius : LunaFocusStyle.dropShadowRadius,
                dropShadowY: isCard ? LunaFocusStyle.cardDropShadowY : LunaFocusStyle.dropShadowY
            )
    }
}

/// Inner focus frame applied to card labels: subtle resting edge + shadow,
/// dark `#0D0A07` inner separation edge + top-lit bronze specular rim (`2.0 pt`) + warm halo lift (`1.048×`) on focus.
@MainActor
private struct LunaCardFocusFrameModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isFocused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let innerInset = LunaFocusStyle.cardBorderWidth - 0.25
        let innerShape = RoundedRectangle(cornerRadius: max(0, cornerRadius - innerInset), style: .continuous)

        content
            .clipShape(shape)
            .overlay {
                if isFocused {
                    ZStack {
                        innerShape
                            .strokeBorder(
                                LunaTheme.cardFocusInnerSeparator,
                                lineWidth: LunaFocusStyle.cardInnerSeparatorWidth
                            )
                            .padding(innerInset)
                        shape
                            .strokeBorder(
                                LunaTheme.cardSpecularFocusRimGradient,
                                lineWidth: LunaFocusStyle.cardBorderWidth
                            )
                    }
                    .allowsHitTesting(false)
                } else {
                    shape
                        .strokeBorder(
                            LunaTheme.topLitBorderGradient,
                            lineWidth: LunaTheme.topLitBorderWidth
                        )
                        .allowsHitTesting(false)
                }
            }
            .shadow(
                color: isFocused ? .clear : LunaFocusStyle.restingCardShadowColor,
                radius: LunaFocusStyle.restingCardShadowRadius,
                x: 0,
                y: LunaFocusStyle.restingCardShadowY
            )
            .lunaTwoLayerFocusLift(
                isFocused: isFocused,
                scale: LunaFocusStyle.cardScale,
                isDestructive: false,
                glowColor: LunaTheme.cardFocusHaloColor,
                glowOpacity: LunaFocusStyle.cardGlowOpacity,
                glowBlur: LunaFocusStyle.cardGlowBlur,
                dropShadowColor: LunaFocusStyle.cardDropShadowColor,
                dropShadowRadius: LunaFocusStyle.cardDropShadowRadius,
                dropShadowY: LunaFocusStyle.cardDropShadowY
            )
    }
}

@MainActor
private struct LunaFocusCaptionRevealModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isVisible: Bool
    let isFocused: Bool
    let animate: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1.0 : 0.0)
            .animation(
                animate
                    ? LunaFocusStyle.captionRevealAnimation(isFocused: isFocused, reduceMotion: reduceMotion)
                    : nil,
                value: isFocused
            )
            .allowsHitTesting(false)
    }
}

extension View {
    func lunaTwoLayerFocusLift(
        isFocused: Bool,
        scale: CGFloat = LunaFocusStyle.controlScale,
        isDestructive: Bool = false,
        glowColor: Color? = nil,
        glowOpacity: Double = LunaFocusStyle.glowOpacity,
        glowBlur: CGFloat = LunaFocusStyle.glowBlur,
        dropShadowColor: Color = LunaFocusStyle.dropShadowColor,
        dropShadowRadius: CGFloat = LunaFocusStyle.dropShadowRadius,
        dropShadowY: CGFloat = LunaFocusStyle.dropShadowY
    ) -> some View {
        modifier(
            LunaTwoLayerFocusLiftModifier(
                isFocused: isFocused,
                scale: scale,
                isDestructive: isDestructive,
                glowColor: glowColor,
                glowOpacity: glowOpacity,
                glowBlur: glowBlur,
                dropShadowColor: dropShadowColor,
                dropShadowRadius: dropShadowRadius,
                dropShadowY: dropShadowY
            )
        )
    }

    func lunaDetailFallbackTransition(enabled: Bool) -> some View {
        modifier(LunaDetailFallbackTransitionModifier(enabled: enabled))
    }

    @ViewBuilder
    func lunaOptionalZoomTransitionSource<ID: Hashable>(id: ID?, in namespace: Namespace.ID?) -> some View {
        if let id, let namespace {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    func lunaZoomNavigationTransition<ID: Hashable>(sourceID: ID, in namespace: Namespace.ID) -> some View {
        self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
    }

    func lunaFocusSurface(
        _ kind: LunaFocusKind,
        isFocused: Bool,
        cornerRadius: CGFloat = LunaTokens.Radius.card,
        accentColor: Color = LunaTheme.amber,
        prominentGlow: Bool = false
    ) -> some View {
        modifier(
            LunaFocusSurfaceModifier(
                kind: kind,
                isFocused: isFocused,
                cornerRadius: cornerRadius,
                accentColor: accentColor,
                prominentGlow: prominentGlow
            )
        )
    }

    /// Soft trailing-edge fade with negative outer bleed so focus zoom and warm under-glow
    /// along the top, bottom, and leading edges are never clipped by the mask.
    /// Pass `clearTailWidth > 0` on exact-width 16:9 shelves to hide the off-margin next card cleanly.
    func lunaTrailingEdgeFade(
        width: CGFloat = 96,
        clearTailWidth: CGFloat = 0,
        verticalBleed: CGFloat = 64,
        leadingBleed: CGFloat = 48
    ) -> some View {
        self
            .padding(.top, verticalBleed)
            .padding(.bottom, verticalBleed)
            .padding(.leading, leadingBleed)
            .mask {
                HStack(spacing: 0) {
                    LunaTheme.pureBlack
                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.pureBlack, location: 0.0),
                            .init(color: LunaTheme.pureBlack.opacity(0.65), location: 0.40),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: width)
                    if clearTailWidth > 0 {
                        Color.clear
                            .frame(width: clearTailWidth)
                    }
                }
            }
            .padding(.top, -verticalBleed)
            .padding(.bottom, -verticalBleed)
            .padding(.leading, -leadingBleed)
    }

    func lunaCardFocusFrame(
        cornerRadius: CGFloat = LunaTokens.Radius.card,
        isFocused: Bool
    ) -> some View {
        modifier(LunaCardFocusFrameModifier(cornerRadius: cornerRadius, isFocused: isFocused))
    }

    func lunaFocusCaptionReveal(
        isVisible: Bool,
        isFocused: Bool,
        animate: Bool = true
    ) -> some View {
        modifier(
            LunaFocusCaptionRevealModifier(
                isVisible: isVisible,
                isFocused: isFocused,
                animate: animate
            )
        )
    }
}

@MainActor
private struct LunaDetailFallbackTransitionModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPresented: Bool = false

    let enabled: Bool

    func body(content: Content) -> some View {
        let shouldAnimate = enabled && !reduceMotion
        content
            .scaleEffect(shouldAnimate ? (isPresented ? 1.0 : 0.96) : 1.0)
            .opacity(shouldAnimate ? (isPresented ? 1.0 : 0.0) : 1.0)
            .onAppear {
                guard shouldAnimate else {
                    isPresented = true
                    return
                }
                withAnimation(LunaFocusStyle.focusSpring) {
                    isPresented = true
                }
            }
    }
}
