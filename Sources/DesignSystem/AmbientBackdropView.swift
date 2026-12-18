import SwiftUI
import UIKit

extension LunaTheme {
    /// Exact `#17130F` UIKit color matching `LunaTheme.espressoBase` for `UINavigationController` / `UIHostingController`.
    nonisolated static let canvasUIColor = UIColor(
        red: 23.0 / 255.0,
        green: 19.0 / 255.0,
        blue: 15.0 / 255.0,
        alpha: 1.0
    )
}

/// Deterministic faint Nordic star point positioned exclusively in the upper atmospheric veil.
struct NordicStarSpec: Sendable, Equatable {
    let x: Double
    let y: Double
    let radius: Double
    let opacity: Double
    let isChampagne: Bool
    let layer: Int
    let isFourPointGlint: Bool

    init(
        x: Double,
        y: Double,
        radius: Double,
        opacity: Double,
        isChampagne: Bool,
        layer: Int = 1,
        isFourPointGlint: Bool = false
    ) {
        self.x = x
        self.y = y
        self.radius = radius
        self.opacity = opacity
        self.isChampagne = isChampagne
        self.layer = layer
        self.isFourPointGlint = isFourPointGlint
    }
}

/// Static, calm Nordic Cinema Lounge backdrop: silky diagonal moonlight sky veil and layered fine stardust
/// fading 100% seamlessly into `#17130F` before the first content row begins, plus an OLED perimeter vignette.
struct AmbientBackdropView: View {
    @Environment(\.lunaRoomAtmosphere) private var room

    nonisolated static let nordicStars: [NordicStarSpec] = [
        // Layer 1: distant fine stardust drifting diagonally across the upper sky veil
        NordicStarSpec(x: 0.048, y: 0.024, radius: 0.55, opacity: 0.07, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.076, y: 0.068, radius: 0.50, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.112, y: 0.042, radius: 0.60, opacity: 0.08, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.146, y: 0.096, radius: 0.55, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.174, y: 0.022, radius: 0.50, opacity: 0.07, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.218, y: 0.074, radius: 0.60, opacity: 0.08, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.252, y: 0.036, radius: 0.55, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.288, y: 0.108, radius: 0.55, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.324, y: 0.052, radius: 0.50, opacity: 0.07, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.372, y: 0.092, radius: 0.60, opacity: 0.07, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.416, y: 0.028, radius: 0.55, opacity: 0.08, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.454, y: 0.078, radius: 0.50, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.496, y: 0.044, radius: 0.60, opacity: 0.07, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.542, y: 0.114, radius: 0.50, opacity: 0.05, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.594, y: 0.062, radius: 0.55, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.648, y: 0.032, radius: 0.50, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.708, y: 0.086, radius: 0.55, opacity: 0.05, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.784, y: 0.048, radius: 0.50, opacity: 0.05, isChampagne: false, layer: 1),
        // Layer 2: mid-depth fine stardust
        NordicStarSpec(x: 0.094, y: 0.030, radius: 0.80, opacity: 0.10, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.132, y: 0.076, radius: 0.75, opacity: 0.09, isChampagne: true, layer: 2),
        NordicStarSpec(x: 0.196, y: 0.054, radius: 0.85, opacity: 0.11, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.236, y: 0.112, radius: 0.75, opacity: 0.08, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.308, y: 0.026, radius: 0.80, opacity: 0.11, isChampagne: true, layer: 2),
        NordicStarSpec(x: 0.348, y: 0.068, radius: 0.80, opacity: 0.10, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.438, y: 0.056, radius: 0.75, opacity: 0.10, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.518, y: 0.088, radius: 0.85, opacity: 0.09, isChampagne: true, layer: 2),
        NordicStarSpec(x: 0.574, y: 0.034, radius: 0.75, opacity: 0.09, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.672, y: 0.066, radius: 0.80, opacity: 0.08, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.746, y: 0.038, radius: 0.75, opacity: 0.08, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.832, y: 0.072, radius: 0.70, opacity: 0.07, isChampagne: false, layer: 2),
        // Layer 3: warm foreground pinpoints & 3 faint four-pointed glints
        NordicStarSpec(x: 0.162, y: 0.044, radius: 1.05, opacity: 0.12, isChampagne: true, layer: 3),
        NordicStarSpec(x: 0.274, y: 0.066, radius: 4.8, opacity: 0.13, isChampagne: true, layer: 3, isFourPointGlint: true),
        NordicStarSpec(x: 0.396, y: 0.048, radius: 1.00, opacity: 0.11, isChampagne: true, layer: 3),
        NordicStarSpec(x: 0.478, y: 0.028, radius: 5.2, opacity: 0.14, isChampagne: true, layer: 3, isFourPointGlint: true),
        NordicStarSpec(x: 0.622, y: 0.052, radius: 0.95, opacity: 0.10, isChampagne: false, layer: 3),
        NordicStarSpec(x: 0.728, y: 0.064, radius: 4.4, opacity: 0.11, isChampagne: true, layer: 3, isFourPointGlint: true),
    ]

    var isPaused: Bool

    init(isPaused: Bool = false) {
        self.isPaused = isPaused
    }

    var body: some View {
        ZStack {
            LunaTheme.espressoBase

            if !isPaused {
                ZStack {
                    LinearGradient(
                        stops: [
                            .init(color: Color(red: 34.0 / 255.0, green: 27.0 / 255.0, blue: 21.0 / 255.0).opacity(0.72), location: 0.0),
                            .init(color: Color(red: 28.0 / 255.0, green: 22.0 / 255.0, blue: 17.0 / 255.0).opacity(0.26), location: 0.42),
                            .init(color: .clear, location: 0.78),
                        ],
                        startPoint: .topLeading,
                        endPoint: UnitPoint(x: 0.76, y: 0.24)
                    )

                    RadialGradient(
                        colors: [
                            LunaTheme.specularRimTop.opacity(room.ambientOpacity * 0.56),
                            LunaTheme.champagneDeep.opacity(room.ambientOpacity * 0.18),
                            .clear,
                        ],
                        center: UnitPoint(x: 0.12, y: 0.04),
                        startRadius: 10,
                        endRadius: 560
                    )

                    RadialGradient(
                        colors: [
                            LunaTheme.champagneLight.opacity(room.ambientOpacity * 0.42),
                            LunaTheme.champagneDeep.opacity(room.ambientOpacity * 0.12),
                            .clear,
                        ],
                        center: UnitPoint(x: 0.36, y: -0.02),
                        startRadius: 16,
                        endRadius: 680
                    )

                    Canvas { context, size in
                        for star in Self.nordicStars {
                            let px = star.x * size.width
                            let py = star.y * size.height
                            let edgeFade = min(1.0, min(star.x, 1.0 - star.x) / 0.10)
                            let verticalFade = max(0.0, min(1.0, (0.155 - star.y) / 0.075))
                            let effectiveOpacity = star.opacity * edgeFade * verticalFade
                            guard effectiveOpacity > 0.004 else { continue }

                            let tint = star.isChampagne ? LunaTheme.champagneLight : LunaTheme.linenPrimary
                            if star.isFourPointGlint {
                                let glowRadius = star.radius * 1.35
                                let glowRect = CGRect(
                                    x: px - glowRadius,
                                    y: py - glowRadius,
                                    width: glowRadius * 2.0,
                                    height: glowRadius * 2.0
                                )
                                context.fill(
                                    Path(ellipseIn: glowRect),
                                    with: .color(LunaTheme.champagneLight.opacity(effectiveOpacity * 0.28))
                                )
                                let arm = star.radius
                                let waist = arm * 0.16
                                var glintPath = Path()
                                glintPath.move(to: CGPoint(x: px, y: py - arm))
                                glintPath.addQuadCurve(
                                    to: CGPoint(x: px + arm, y: py),
                                    control: CGPoint(x: px + waist, y: py - waist)
                                )
                                glintPath.addQuadCurve(
                                    to: CGPoint(x: px, y: py + arm),
                                    control: CGPoint(x: px + waist, y: py + waist)
                                )
                                glintPath.addQuadCurve(
                                    to: CGPoint(x: px - arm, y: py),
                                    control: CGPoint(x: px - waist, y: py + waist)
                                )
                                glintPath.addQuadCurve(
                                    to: CGPoint(x: px, y: py - arm),
                                    control: CGPoint(x: px - waist, y: py - waist)
                                )
                                glintPath.closeSubpath()
                                context.fill(glintPath, with: .color(tint.opacity(effectiveOpacity)))
                            } else {
                                if star.isChampagne && star.layer >= 3 {
                                    let haloRadius = star.radius * 2.8
                                    let haloRect = CGRect(
                                        x: px - haloRadius,
                                        y: py - haloRadius,
                                        width: haloRadius * 2.0,
                                        height: haloRadius * 2.0
                                    )
                                    context.fill(
                                        Path(ellipseIn: haloRect),
                                        with: .color(LunaTheme.champagneLight.opacity(effectiveOpacity * 0.24))
                                    )
                                }
                                let dotRect = CGRect(
                                    x: px - star.radius,
                                    y: py - star.radius,
                                    width: star.radius * 2.0,
                                    height: star.radius * 2.0
                                )
                                context.fill(
                                    Path(ellipseIn: dotRect),
                                    with: .color(tint.opacity(effectiveOpacity))
                                )
                            }
                        }
                    }
                }
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.pureBlack, location: 0.0),
                            .init(color: LunaTheme.pureBlack.opacity(0.82), location: 0.08),
                            .init(color: LunaTheme.pureBlack.opacity(0.28), location: 0.135),
                            .init(color: .clear, location: 0.17),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

                RadialGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: Color.black.opacity(0.16), location: 0.62),
                        .init(color: Color.black.opacity(0.58), location: 1.0),
                    ],
                    center: .center,
                    startRadius: 560,
                    endRadius: 1180
                )

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.86),
                        .init(color: Color.black.opacity(0.32), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// 200 ms focus-debounced blurred artwork ambient glow (`blur: 100`, `saturation: 1.2`, `opacity: 0.16`)
/// for Home & Watchlist backdrops without hitching rapid remote scrolling.
struct LunaFocusAmbientGlowView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let focusedArtworkURL: URL?
    let client: LunaCoreClient?

    @State private var settledArtworkURL: URL?

    init(focusedArtworkURL: URL?, client: LunaCoreClient?) {
        self.focusedArtworkURL = focusedArtworkURL
        self.client = client
    }

    var body: some View {
        Group {
            if let settledArtworkURL {
                CachedArtworkView(
                    url: settledArtworkURL,
                    client: client,
                    maxPixelSize: 256,
                    contentMode: .fill,
                    reuseAnyCachedSize: true,
                    progressiveFallback: true
                )
                .equatable()
                .saturation(1.2)
                .blur(radius: 100)
                .opacity(0.16)
                .drawingGroup()
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.75),
            value: settledArtworkURL
        )
        .task(id: focusedArtworkURL) {
            guard let target = focusedArtworkURL else {
                settledArtworkURL = nil
                return
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            settledArtworkURL = target
        }
    }
}

internal enum NavigationContainerBackdropMode {
    case ambient(isPaused: Bool)
    case probeOnly
}

@MainActor
private enum UIKitNavigationBackdropApplier {
    static func apply(from controller: UIViewController, color: UIColor) {
        var cursor = controller.parent
        while let ancestor = cursor {
            if ancestor.viewIfLoaded?.backgroundColor != color {
                ancestor.viewIfLoaded?.backgroundColor = color
            }
            if let nav = ancestor as? UINavigationController {
                applyNavigationController(nav, color: color)
            }
            if let tab = ancestor as? UITabBarController {
                applyTabBarController(tab, color: color)
            }
            cursor = ancestor.parent
        }
        if let nav = controller.navigationController {
            applyNavigationController(nav, color: color)
        }
        if let tab = controller.tabBarController {
            applyTabBarController(tab, color: color)
        }
        if let window = controller.viewIfLoaded?.window {
            if window.backgroundColor != color {
                window.backgroundColor = color
            }
            if window.overrideUserInterfaceStyle != .dark {
                window.overrideUserInterfaceStyle = .dark
            }
        }
    }

    static func applyNavigationController(_ nav: UINavigationController, color: UIColor) {
        if nav.viewIfLoaded?.backgroundColor != color {
            nav.viewIfLoaded?.backgroundColor = color
        }
        for childVC in nav.viewControllers {
            if childVC.viewIfLoaded?.backgroundColor != color {
                childVC.viewIfLoaded?.backgroundColor = color
            }
        }
        if let navView = nav.viewIfLoaded {
            applyTransitionContainerViews(in: navView, depth: 0, color: color)
        }
    }

    static func applyTabBarController(_ tab: UITabBarController, color: UIColor) {
        if tab.viewIfLoaded?.backgroundColor != color {
            tab.viewIfLoaded?.backgroundColor = color
        }
        for childVC in tab.viewControllers ?? [] {
            if childVC.viewIfLoaded?.backgroundColor != color {
                childVC.viewIfLoaded?.backgroundColor = color
            }
            if let childNav = childVC as? UINavigationController {
                applyNavigationController(childNav, color: color)
            }
        }
    }

    private static func applyTransitionContainerViews(in view: UIView, depth: Int, color: UIColor) {
        guard depth < 2 else { return }
        for subview in view.subviews {
            if subview is UINavigationBar {
                continue
            }
            let className = NSStringFromClass(type(of: subview))
            if className.contains("TransitionView") || className.contains("WrapperView") {
                if subview.backgroundColor != color {
                    subview.backgroundColor = color
                }
            }
            applyTransitionContainerViews(in: subview, depth: depth + 1, color: color)
        }
    }
}

internal final class NonFocusableBackdropProbeView: UIView {
    var onMoveToWindow: (() -> Void)?

    override var canBecomeFocused: Bool { false }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onMoveToWindow?()
        }
    }
}

internal final class BackdropInstallerViewController: UIViewController {
    private var backdropColor: UIColor
    private weak var lastInstalledWindow: UIWindow?

    init(backgroundColor: UIColor) {
        self.backdropColor = backgroundColor
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let probeView = NonFocusableBackdropProbeView(frame: .zero)
        probeView.backgroundColor = .clear
        probeView.isOpaque = false
        probeView.isUserInteractionEnabled = false
        probeView.onMoveToWindow = { [weak self] in
            self?.installContainerBackdrops()
        }
        view = probeView
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        installContainerBackdrops()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        installContainerBackdrops()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        installContainerBackdrops()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if viewIfLoaded?.window !== lastInstalledWindow {
            installContainerBackdrops()
        }
    }

    func applyBackdropColorIfNeeded(_ color: UIColor) {
        guard backdropColor != color || viewIfLoaded?.window !== lastInstalledWindow else { return }
        backdropColor = color
        installContainerBackdrops()
    }

    private func installContainerBackdrops() {
        lastInstalledWindow = viewIfLoaded?.window
        UIKitNavigationBackdropApplier.apply(from: self, color: backdropColor)
    }
}

private struct NavigationContainerBackdropProbe: UIViewControllerRepresentable {
    let backgroundColor: UIColor

    func makeUIViewController(context: Context) -> BackdropInstallerViewController {
        BackdropInstallerViewController(backgroundColor: backgroundColor)
    }

    func updateUIViewController(_ uiViewController: BackdropInstallerViewController, context: Context) {
        uiViewController.applyBackdropColorIfNeeded(backgroundColor)
    }
}

private struct LunaNavigationContainerBackdropModifier: ViewModifier {
    let isEnabled: Bool
    let mode: NavigationContainerBackdropMode

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            switch mode {
            case .ambient(let isPaused):
                ZStack(alignment: .topLeading) {
                    AmbientBackdropView(isPaused: isPaused)
                    NavigationContainerBackdropProbe(backgroundColor: LunaTheme.canvasUIColor)
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    content
                }
            case .probeOnly:
                content.background {
                    NavigationContainerBackdropProbe(backgroundColor: LunaTheme.canvasUIColor)
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        } else {
            content
        }
    }
}

extension View {
    /// tvOS SDK marks `ContainerBackgroundPlacement.navigation` & `.tabView` unavailable, so
    /// each view inside `NavigationStack` pairs a full-bleed SwiftUI backdrop with a non-focusable
    /// UIKit probe that paints the enclosing `UIHostingController`, `UINavigationController`,
    /// `UITabBarController`, transition container, and `UIWindow` to `#0A0908` (`LunaTheme.canvas`).
    @MainActor
    func lunaNavigationContainerBackdrop(
        isEnabled: Bool = true,
        mode: NavigationContainerBackdropMode
    ) -> some View {
        modifier(LunaNavigationContainerBackdropModifier(isEnabled: isEnabled, mode: mode))
    }
}
