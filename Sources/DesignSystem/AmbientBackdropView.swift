import SwiftUI
import UIKit

extension LunaTheme {
    /// Exact `#0A0908` UIKit color matching `LunaTheme.canvas` for `UINavigationController` / `UIHostingController`.
    nonisolated static let canvasUIColor = UIColor(
        red: 10.0 / 255.0,
        green: 9.0 / 255.0,
        blue: 8.0 / 255.0,
        alpha: 1.0
    )

    /// Elevated warm espresso `#181512` for UIKit search input surfaces.
    nonisolated static let searchFieldUIColor = UIColor(
        red: 24.0 / 255.0,
        green: 21.0 / 255.0,
        blue: 18.0 / 255.0,
        alpha: 1.0
    )

    /// Warm linen `#F5F0E8` for UIKit search input text.
    nonisolated static let linenUIColor = UIColor(
        red: 245.0 / 255.0,
        green: 240.0 / 255.0,
        blue: 232.0 / 255.0,
        alpha: 1.0
    )
}

/// Static, calm LunaCore menu canvas: near-black warm charcoal (`#0A0908`) with a subtle
/// top warm candlelight shimmer — zero shifting poster colors or BlurHash crossfades during scrolling,
/// and paused down to a single flat layer whenever full-screen video playback is active.
struct AmbientBackdropView: View {
    @Environment(\.lunaRoomAtmosphere) private var room

    var isPaused: Bool

    init(isPaused: Bool = false) {
        self.isPaused = isPaused
    }

    var body: some View {
        ZStack {
            LunaTheme.canvas

            if !isPaused {
                // Warm espresso depth at the top matching LunaCore Lampelys surface warmth
                LinearGradient(
                    stops: [
                        .init(color: room.tintColor.opacity(0.52), location: 0.0),
                        .init(color: room.tintColor.opacity(0.20), location: 0.34),
                        .init(color: .clear, location: 0.72),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Soft warm candlelight glow without washed-out gray/slate cast
                RadialGradient(
                    colors: [
                        LunaTheme.amber.opacity(room.ambientOpacity * 1.45),
                        LunaTheme.amberDeep.opacity(room.ambientOpacity * 0.55),
                        .clear,
                    ],
                    center: UnitPoint(x: 0.50, y: -0.05),
                    startRadius: 24,
                    endRadius: 980
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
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
            if let searchContainer = ancestor as? UISearchContainerViewController {
                applySearchContainerAppearance(searchContainer, color: color)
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

    static func applySearchContainerAppearance(_ searchContainer: UISearchContainerViewController, color: UIColor) {
        if searchContainer.overrideUserInterfaceStyle != .dark {
            searchContainer.overrideUserInterfaceStyle = .dark
        }
        if searchContainer.viewIfLoaded?.backgroundColor != color {
            searchContainer.viewIfLoaded?.backgroundColor = color
        }
        let searchController = searchContainer.searchController
        if searchController.overrideUserInterfaceStyle != .dark {
            searchController.overrideUserInterfaceStyle = .dark
        }
        if searchController.viewIfLoaded?.backgroundColor != color {
            searchController.viewIfLoaded?.backgroundColor = color
        }
        let searchBar = searchController.searchBar
        if searchBar.overrideUserInterfaceStyle != .dark {
            searchBar.overrideUserInterfaceStyle = .dark
        }
        if searchBar.keyboardAppearance != .dark {
            searchBar.keyboardAppearance = .dark
        }
        if searchBar.backgroundColor != .clear {
            searchBar.backgroundColor = .clear
        }
        applySearchTextFieldAppearance(in: searchBar, depth: 0)
    }

    private static func applySearchTextFieldAppearance(in view: UIView, depth: Int) {
        guard depth < 6 else { return }
        for subview in view.subviews {
            if let textField = subview as? UITextField {
                if textField.overrideUserInterfaceStyle != .dark {
                    textField.overrideUserInterfaceStyle = .dark
                }
                if textField.keyboardAppearance != .dark {
                    textField.keyboardAppearance = .dark
                }
                if textField.backgroundColor != LunaTheme.searchFieldUIColor {
                    textField.backgroundColor = LunaTheme.searchFieldUIColor
                }
                if textField.textColor != LunaTheme.linenUIColor {
                    textField.textColor = LunaTheme.linenUIColor
                }
            }
            applySearchTextFieldAppearance(in: subview, depth: depth + 1)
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
            if let searchContainer = childVC as? UISearchContainerViewController {
                applySearchContainerAppearance(searchContainer, color: color)
            }
            for nestedVC in childVC.children {
                if let nestedSearch = nestedVC as? UISearchContainerViewController {
                    applySearchContainerAppearance(nestedSearch, color: color)
                }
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
