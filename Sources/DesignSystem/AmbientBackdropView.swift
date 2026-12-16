import SwiftUI
import UIKit

extension LunaTheme {
    /// Exact `#0F0B09` UIKit color matching `LunaTheme.espressoBase` for `UINavigationController` / `UIHostingController`.
    nonisolated static let canvasUIColor = UIColor(
        red: 15.0 / 255.0,
        green: 11.0 / 255.0,
        blue: 9.0 / 255.0,
        alpha: 1.0
    )
}

/// Static, calm LunaCore menu canvas: warm espresso (`#0F0B09`) with a soft
/// radial walnut room glow (`#261911`) in the upper canvas — paused down to a flat layer during playback.
struct AmbientBackdropView: View {
    @Environment(\.lunaRoomAtmosphere) private var room

    var isPaused: Bool

    init(isPaused: Bool = false) {
        self.isPaused = isPaused
    }

    var body: some View {
        ZStack {
            LunaTheme.espressoBase

            if !isPaused {
                RadialGradient(
                    colors: [
                        LunaTheme.walnutGlow.opacity(0.95),
                        LunaTheme.walnutGlow.opacity(0.42),
                        .clear,
                    ],
                    center: UnitPoint(x: 0.50, y: 0.0),
                    startRadius: 40,
                    endRadius: 1100
                )

                RadialGradient(
                    colors: [
                        LunaTheme.champagneLight.opacity(room.ambientOpacity * 0.72),
                        LunaTheme.champagneDeep.opacity(room.ambientOpacity * 0.25),
                        .clear,
                    ],
                    center: UnitPoint(x: 0.50, y: -0.05),
                    startRadius: 24,
                    endRadius: 960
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
