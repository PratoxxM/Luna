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
}

/// Static, calm Nordic Cinema Lounge backdrop: warm `#211A14` → `#17130F` upper atmosphere with
/// a subtle starfield veil and an OLED-friendly perimeter vignette — paused down to a flat base during playback.
struct AmbientBackdropView: View {
    @Environment(\.lunaRoomAtmosphere) private var room

    nonisolated static let nordicStars: [NordicStarSpec] = [
        NordicStarSpec(x: 0.068, y: 0.042, radius: 0.90, opacity: 0.09, isChampagne: false),
        NordicStarSpec(x: 0.095, y: 0.118, radius: 1.15, opacity: 0.11, isChampagne: false),
        NordicStarSpec(x: 0.128, y: 0.056, radius: 0.85, opacity: 0.13, isChampagne: false),
        NordicStarSpec(x: 0.154, y: 0.184, radius: 1.05, opacity: 0.08, isChampagne: false),
        NordicStarSpec(x: 0.182, y: 0.032, radius: 1.30, opacity: 0.16, isChampagne: true),
        NordicStarSpec(x: 0.215, y: 0.092, radius: 0.80, opacity: 0.12, isChampagne: false),
        NordicStarSpec(x: 0.244, y: 0.226, radius: 0.95, opacity: 0.07, isChampagne: false),
        NordicStarSpec(x: 0.272, y: 0.048, radius: 1.05, opacity: 0.15, isChampagne: false),
        NordicStarSpec(x: 0.304, y: 0.146, radius: 1.25, opacity: 0.12, isChampagne: false),
        NordicStarSpec(x: 0.332, y: 0.024, radius: 0.85, opacity: 0.14, isChampagne: false),
        NordicStarSpec(x: 0.362, y: 0.104, radius: 1.40, opacity: 0.19, isChampagne: true),
        NordicStarSpec(x: 0.394, y: 0.268, radius: 0.85, opacity: 0.06, isChampagne: false),
        NordicStarSpec(x: 0.418, y: 0.062, radius: 0.90, opacity: 0.14, isChampagne: false),
        NordicStarSpec(x: 0.448, y: 0.172, radius: 1.10, opacity: 0.10, isChampagne: false),
        NordicStarSpec(x: 0.476, y: 0.034, radius: 1.00, opacity: 0.17, isChampagne: false),
        NordicStarSpec(x: 0.506, y: 0.122, radius: 0.85, opacity: 0.12, isChampagne: false),
        NordicStarSpec(x: 0.532, y: 0.214, radius: 1.00, opacity: 0.08, isChampagne: false),
        NordicStarSpec(x: 0.558, y: 0.046, radius: 1.35, opacity: 0.18, isChampagne: true),
        NordicStarSpec(x: 0.586, y: 0.154, radius: 0.85, opacity: 0.11, isChampagne: false),
        NordicStarSpec(x: 0.614, y: 0.082, radius: 1.15, opacity: 0.14, isChampagne: false),
        NordicStarSpec(x: 0.642, y: 0.288, radius: 0.80, opacity: 0.06, isChampagne: false),
        NordicStarSpec(x: 0.668, y: 0.028, radius: 0.95, opacity: 0.15, isChampagne: false),
        NordicStarSpec(x: 0.696, y: 0.132, radius: 1.10, opacity: 0.11, isChampagne: false),
        NordicStarSpec(x: 0.724, y: 0.058, radius: 1.35, opacity: 0.17, isChampagne: true),
        NordicStarSpec(x: 0.752, y: 0.196, radius: 0.90, opacity: 0.08, isChampagne: false),
        NordicStarSpec(x: 0.778, y: 0.088, radius: 1.00, opacity: 0.13, isChampagne: false),
        NordicStarSpec(x: 0.808, y: 0.242, radius: 0.85, opacity: 0.07, isChampagne: false),
        NordicStarSpec(x: 0.834, y: 0.040, radius: 1.20, opacity: 0.14, isChampagne: false),
        NordicStarSpec(x: 0.862, y: 0.144, radius: 0.90, opacity: 0.10, isChampagne: false),
        NordicStarSpec(x: 0.888, y: 0.072, radius: 1.25, opacity: 0.12, isChampagne: true),
        NordicStarSpec(x: 0.916, y: 0.168, radius: 0.85, opacity: 0.08, isChampagne: false),
        NordicStarSpec(x: 0.942, y: 0.052, radius: 0.90, opacity: 0.09, isChampagne: false),
        NordicStarSpec(x: 0.228, y: 0.160, radius: 0.80, opacity: 0.09, isChampagne: false),
        NordicStarSpec(x: 0.348, y: 0.212, radius: 0.95, opacity: 0.08, isChampagne: false),
        NordicStarSpec(x: 0.492, y: 0.298, radius: 0.80, opacity: 0.06, isChampagne: false),
        NordicStarSpec(x: 0.626, y: 0.194, radius: 1.00, opacity: 0.08, isChampagne: false),
        NordicStarSpec(x: 0.742, y: 0.118, radius: 0.85, opacity: 0.11, isChampagne: false),
        NordicStarSpec(x: 0.848, y: 0.218, radius: 0.90, opacity: 0.07, isChampagne: false),
        NordicStarSpec(x: 0.116, y: 0.264, radius: 0.80, opacity: 0.06, isChampagne: false),
        NordicStarSpec(x: 0.574, y: 0.318, radius: 0.80, opacity: 0.06, isChampagne: false),
    ]

    var isPaused: Bool

    init(isPaused: Bool = false) {
        self.isPaused = isPaused
    }

    var body: some View {
        ZStack {
            LunaTheme.espressoBase

            if !isPaused {
                LinearGradient(
                    stops: [
                        .init(color: LunaTheme.surfacePanel, location: 0.0),
                        .init(color: LunaTheme.surfacePanel.opacity(0.60), location: 0.18),
                        .init(color: LunaTheme.surfacePanel.opacity(0.16), location: 0.34),
                        .init(color: .clear, location: 0.48),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                RadialGradient(
                    colors: [
                        LunaTheme.champagneLight.opacity(room.ambientOpacity * 0.42),
                        LunaTheme.champagneDeep.opacity(room.ambientOpacity * 0.14),
                        .clear,
                    ],
                    center: UnitPoint(x: 0.50, y: -0.06),
                    startRadius: 20,
                    endRadius: 860
                )

                Canvas { context, size in
                    for star in Self.nordicStars {
                        let px = star.x * size.width
                        let py = star.y * size.height
                        let edgeFade = min(1.0, min(star.x, 1.0 - star.x) / 0.12)
                        let verticalFade = max(0.0, min(1.0, (0.35 - star.y) / 0.18))
                        let effectiveOpacity = star.opacity * edgeFade * verticalFade
                        guard effectiveOpacity > 0.005 else { continue }

                        let tint = star.isChampagne ? LunaTheme.champagneLight : LunaTheme.linenPrimary
                        if star.isChampagne {
                            let haloRadius = star.radius * 3.2
                            let haloRect = CGRect(
                                x: px - haloRadius,
                                y: py - haloRadius,
                                width: haloRadius * 2.0,
                                height: haloRadius * 2.0
                            )
                            context.fill(
                                Path(ellipseIn: haloRect),
                                with: .color(LunaTheme.champagneLight.opacity(effectiveOpacity * 0.28))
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
