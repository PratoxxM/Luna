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
    static let cardBorderWidth: CGFloat = 1.25
    static let borderOpacity: Double = 0.95
    static let glowBlur: CGFloat = 24.0
    static let glowY: CGFloat = 10.0
    static let glowOpacity: Double = 0.14
    static let dropShadowColor: Color = Color.black.opacity(0.68)
    static let dropShadowRadius: CGFloat = 26.0
    static let dropShadowY: CGFloat = 14.0
    static let restingCardShadowColor: Color = Color.black.opacity(0.34)
    static let restingCardShadowRadius: CGFloat = 12.0
    static let restingCardShadowY: CGFloat = 6.0
    static let cardScale: CGFloat = 1.048
    static let controlScale: CGFloat = 1.045
    static let listRowScale: CGFloat = 1.015
    static let fadeSeconds: Double = LunaTokens.Motion.focusFadeSeconds
    static let listMarkerWidth: CGFloat = 3.0

    static var detailFallbackTransition: AnyTransition {
        .scale(scale: 0.96).combined(with: .opacity)
    }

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

    nonisolated static func borderColor(
        isFocused: Bool,
        accentColor: Color = LunaTheme.champagneLight
    ) -> Color {
        guard isFocused else { return .clear }
        return accentColor.opacity(borderOpacity)
    }
}

@MainActor
private struct LunaTwoLayerFocusLiftModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isFocused: Bool
    let scale: CGFloat
    let isDestructive: Bool

    func body(content: Content) -> some View {
        let glowTint = isDestructive ? LunaTheme.terracottaAlert : LunaTheme.focusUnderGlowColor
        content
            .scaleEffect(reduceMotion ? 1.0 : (isFocused ? scale : 1.0))
            .shadow(
                color: isFocused ? LunaFocusStyle.dropShadowColor : .clear,
                radius: LunaFocusStyle.dropShadowRadius,
                x: 0,
                y: LunaFocusStyle.dropShadowY
            )
            .shadow(
                color: isFocused ? glowTint.opacity(LunaFocusStyle.glowOpacity) : .clear,
                radius: LunaFocusStyle.glowBlur,
                x: 0,
                y: LunaFocusStyle.glowY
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

    init(
        kind: LunaFocusKind,
        isFocused: Bool,
        cornerRadius: CGFloat = LunaTokens.Radius.card,
        accentColor: Color = LunaTheme.champagneLight
    ) {
        self.kind = kind
        self.isFocused = isFocused
        self.cornerRadius = cornerRadius
        self.accentColor = accentColor
        self.customAccent = accentColor != LunaTheme.champagneLight && accentColor != LunaTheme.amber
    }

    func body(content: Content) -> some View {
        let isDestructive = customAccent && (accentColor == LunaTheme.terracottaAlert || accentColor == LunaTheme.coral)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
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
                        shape
                            .strokeBorder(
                                rimGradient,
                                lineWidth: LunaFocusStyle.cardBorderWidth
                            )
                            .allowsHitTesting(false)
                    }
                }
            }
            .lunaTwoLayerFocusLift(
                isFocused: isFocused,
                scale: targetScale,
                isDestructive: isDestructive
            )
    }
}

/// Inner focus frame applied to card labels: subtle resting edge + shadow,
/// top-lit beeswax/bronze specular rim (`1.25 pt`) + warm two-layer focus lift (`1.048×`) on focus.
@MainActor
private struct LunaCardFocusFrameModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isFocused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(
                        isFocused
                            ? LunaTheme.specularFocusRimGradient
                            : LunaTheme.topLitBorderGradient,
                        lineWidth: isFocused ? LunaFocusStyle.cardBorderWidth : LunaTheme.topLitBorderWidth
                    )
                    .allowsHitTesting(false)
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
                isDestructive: false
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

/// Lightweight per-card memoization box for `resolveArtworkURL` so focus transitions or parent
/// re-renders with identical `(path, baseURL, target)` never re-run `URLComponents` parsing.
@MainActor
internal final class ArtworkURLMemoBox {
    private var hasCachedResult: Bool = false
    private var lastPath: String?
    private var lastBaseURL: URL?
    private var lastTarget: LunaCoreClient.ArtworkTargetWidth?
    private var lastResolvedURL: URL?

    nonisolated init() {}

    func resolve(
        path: String?,
        client: LunaCoreClient?,
        target: LunaCoreClient.ArtworkTargetWidth
    ) -> URL? {
        guard let client else {
            return resolve(path: path, baseURL: nil, target: target) { nil }
        }
        return resolve(path: path, baseURL: client.baseURL, target: target) {
            client.resolveArtworkURL(path, target: target)
        }
    }

    func resolve(
        path: String?,
        baseURL: URL?,
        target: LunaCoreClient.ArtworkTargetWidth,
        resolver: () -> URL?
    ) -> URL? {
        if hasCachedResult,
           lastPath == path,
           lastBaseURL == baseURL,
           lastTarget == target {
            return lastResolvedURL
        }
        let resolved = resolver()
        hasCachedResult = true
        lastPath = path
        lastBaseURL = baseURL
        lastTarget = target
        lastResolvedURL = resolved
        return resolved
    }
}

/// Lightweight non-observable tracker of currently mounted `LazyVGrid` / `LazyHStack` card IDs.
/// Updating `mountedIDs` in `.onAppear` / `.onDisappear` triggers zero SwiftUI view invalidations,
/// while guaranteeing downward entry focus from `LunaTopBarView` or filter bars lands on the first
/// currently mounted card even when `index == 0` has scrolled offscreen and unmounted.
@MainActor
final class MountedEntryCardTracker {
    private(set) var mountedIDs: Set<String> = []

    init() {}

    var hasAnyMounted: Bool {
        !mountedIDs.isEmpty
    }

    func markAppeared(_ id: String) {
        mountedIDs.insert(id)
    }

    func markDisappeared(_ id: String) {
        mountedIDs.remove(id)
    }

    func resolveEntryID(orderedIDs: [String]) -> String? {
        if let firstMounted = orderedIDs.first(where: { mountedIDs.contains($0) }) {
            return firstMounted
        }
        return orderedIDs.first
    }
}

extension View {
    func lunaTwoLayerFocusLift(
        isFocused: Bool,
        scale: CGFloat = LunaFocusStyle.controlScale,
        isDestructive: Bool = false
    ) -> some View {
        modifier(
            LunaTwoLayerFocusLiftModifier(
                isFocused: isFocused,
                scale: scale,
                isDestructive: isDestructive
            )
        )
    }

    func lunaDetailFallbackTransition(enabled: Bool) -> some View {
        modifier(LunaDetailFallbackTransitionModifier(enabled: enabled))
    }

    @ViewBuilder
    func lunaOptionalZoomTransitionSource<ID: Hashable>(id: ID?, in namespace: Namespace.ID?) -> some View {
        if let id, let namespace {
            if #available(tvOS 18.0, *) {
                self.matchedTransitionSource(id: id, in: namespace)
            } else {
                self
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func lunaZoomTransitionSource<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View {
        if #available(tvOS 18.0, *) {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func lunaZoomNavigationTransition<ID: Hashable>(sourceID: ID, in namespace: Namespace.ID) -> some View {
        if #available(tvOS 18.0, *) {
            self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self.lunaDetailFallbackTransition(enabled: true)
        }
    }

    func lunaFocusSurface(
        _ kind: LunaFocusKind,
        isFocused: Bool,
        cornerRadius: CGFloat = LunaTokens.Radius.card,
        accentColor: Color = LunaTheme.amber
    ) -> some View {
        modifier(
            LunaFocusSurfaceModifier(
                kind: kind,
                isFocused: isFocused,
                cornerRadius: cornerRadius,
                accentColor: accentColor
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

    @MainActor
    func lunaTrackMountedCard(id: String, in tracker: MountedEntryCardTracker) -> some View {
        self
            .onAppear { tracker.markAppeared(id) }
            .onDisappear { tracker.markDisappeared(id) }
    }

    @MainActor
    func lunaRequestDirectFocus(
        nonce: Int,
        isFocused: FocusState<Bool>.Binding
    ) -> some View {
        modifier(
            LunaDirectFocusRequestModifier(
                nonce: nonce,
                isFocused: isFocused
            )
        )
    }

    @MainActor
    func lunaEntryFocusTarget<Value: Hashable>(
        nonce: Int,
        isActive: Bool = true,
        triggerOnInitialNonZeroNonce: Bool = false,
        focus: FocusState<Value?>.Binding,
        target: @escaping @MainActor () -> Value?,
        onTrigger: (@MainActor () -> Void)? = nil
    ) -> some View {
        modifier(
            LunaEntryFocusTargetModifier(
                nonce: nonce,
                isActive: isActive,
                triggerOnInitialNonZeroNonce: triggerOnInitialNonZeroNonce,
                focus: focus,
                target: target,
                onTrigger: onTrigger
            )
        )
    }
}

@MainActor
private struct LunaDirectFocusRequestModifier: ViewModifier {
    let nonce: Int
    let isFocused: FocusState<Bool>.Binding

    @State private var acknowledgedNonce: Int = 0
    @State private var retryTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onAppear {
                triggerIfNeeded(currentNonce: nonce)
            }
            .onChange(of: nonce) { _, newNonce in
                triggerIfNeeded(currentNonce: newNonce)
            }
            .onDisappear {
                retryTask?.cancel()
                retryTask = nil
            }
    }

    private func triggerIfNeeded(currentNonce: Int) {
        guard currentNonce > 0 else {
            retryTask?.cancel()
            retryTask = nil
            acknowledgedNonce = 0
            return
        }
        guard currentNonce != acknowledgedNonce else { return }
        acknowledgedNonce = currentNonce
        retryTask?.cancel()
        isFocused.wrappedValue = true
        let focusBinding = isFocused
        retryTask = Task { @MainActor in
            for delayNs: UInt64 in [16_000_000, 48_000_000, 140_000_000, 260_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                if !focusBinding.wrappedValue {
                    focusBinding.wrappedValue = true
                } else {
                    return
                }
            }
            return
        }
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

@MainActor
private struct LunaEntryFocusTargetModifier<Value: Hashable>: ViewModifier {
    let nonce: Int
    let isActive: Bool
    let triggerOnInitialNonZeroNonce: Bool
    let focus: FocusState<Value?>.Binding
    let target: @MainActor () -> Value?
    let onTrigger: (@MainActor () -> Void)?

    @State private var lastTriggeredNonce: Int = 0
    @State private var retryTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onAppear {
                if triggerOnInitialNonZeroNonce,
                   nonce > 0,
                   isActive,
                   nonce != lastTriggeredNonce {
                    triggerFocusHandoff(for: nonce)
                }
            }
            .onChange(of: nonce) { _, newNonce in
                guard newNonce > 0 else {
                    retryTask?.cancel()
                    retryTask = nil
                    lastTriggeredNonce = 0
                    return
                }
                guard isActive, newNonce != lastTriggeredNonce else { return }
                triggerFocusHandoff(for: newNonce)
            }
            .onChange(of: isActive) { _, newIsActive in
                if !newIsActive {
                    retryTask?.cancel()
                    retryTask = nil
                }
            }
            .onDisappear {
                retryTask?.cancel()
                retryTask = nil
            }
    }

    private func triggerFocusHandoff(for currentNonce: Int) {
        retryTask?.cancel()
        retryTask = nil
        lastTriggeredNonce = currentNonce
        onTrigger?()
        guard let resolvedTarget = target() else { return }
        focus.wrappedValue = resolvedTarget
        let focusBinding = focus
        retryTask = Task { @MainActor in
            for delayNs: UInt64 in [16_000_000, 48_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                if focusBinding.wrappedValue == nil {
                    focusBinding.wrappedValue = resolvedTarget
                } else {
                    return
                }
            }
            return
        }
    }
}
