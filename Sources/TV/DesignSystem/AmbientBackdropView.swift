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

    init(
        x: Double,
        y: Double,
        radius: Double,
        opacity: Double,
        isChampagne: Bool,
        layer: Int = 1
    ) {
        self.x = x
        self.y = y
        self.radius = radius
        self.opacity = opacity
        self.isChampagne = isChampagne
        self.layer = layer
    }
}

/// Static, calm Nordic Cinema Lounge backdrop: silky diagonal moonlight sky veil and layered fine stardust
/// fading 100% seamlessly into `#17130F` before the first content row begins, plus an OLED perimeter vignette.
struct AmbientBackdropView: View {
    @Environment(\.lunaRoomAtmosphere) private var room

    nonisolated static let veilWarmHighlight = Color(red: 200.0 / 255.0, green: 164.0 / 255.0, blue: 104.0 / 255.0)
    nonisolated static let veilWarmShadow = Color(red: 125.0 / 255.0, green: 95.0 / 255.0, blue: 56.0 / 255.0)
    nonisolated static let ditherTileSize: Int = 128
    nonisolated static let ditherTileOpacity: Double = 0.015

    nonisolated static func makeDeterministicDitherCGImage(size: Int = ditherTileSize) -> CGImage? {
        let clampedSize = max(16, size)
        let pixelCount = clampedSize * clampedSize
        var pixels = [UInt8](repeating: 128, count: pixelCount)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        for i in 0..<pixelCount {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z = z ^ (z >> 31)
            pixels[i] = UInt8(truncatingIfNeeded: z >> 56)
        }
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else {
            return nil
        }
        return CGImage(
            width: clampedSize,
            height: clampedSize,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: clampedSize,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private static let cachedDitherUIImage: UIImage? = {
        makeDeterministicDitherCGImage(size: ditherTileSize).map { UIImage(cgImage: $0, scale: 1.0, orientation: .up) }
    }()

    nonisolated static let nordicStars: [NordicStarSpec] = [
        // Layer 1: ultra-fine stardust clustered strictly inside the diagonal moon/nebula corridor
        NordicStarSpec(x: 0.055, y: 0.022, radius: 0.45, opacity: 0.055, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.088, y: 0.048, radius: 0.50, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.118, y: 0.026, radius: 0.55, opacity: 0.065, isChampagne: true, layer: 1),
        NordicStarSpec(x: 0.145, y: 0.072, radius: 0.48, opacity: 0.055, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.178, y: 0.036, radius: 0.52, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.214, y: 0.086, radius: 0.50, opacity: 0.055, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.256, y: 0.042, radius: 0.55, opacity: 0.065, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.292, y: 0.098, radius: 0.48, opacity: 0.05, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.334, y: 0.054, radius: 0.52, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.378, y: 0.084, radius: 0.50, opacity: 0.055, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.424, y: 0.030, radius: 0.48, opacity: 0.06, isChampagne: false, layer: 1),
        NordicStarSpec(x: 0.468, y: 0.068, radius: 0.50, opacity: 0.055, isChampagne: false, layer: 1),
        // Layer 2: mid-depth fine stardust inside the luminous veil core
        NordicStarSpec(x: 0.096, y: 0.032, radius: 0.65, opacity: 0.075, isChampagne: true, layer: 2),
        NordicStarSpec(x: 0.138, y: 0.062, radius: 0.68, opacity: 0.08, isChampagne: true, layer: 2),
        NordicStarSpec(x: 0.194, y: 0.048, radius: 0.72, opacity: 0.085, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.238, y: 0.024, radius: 0.65, opacity: 0.075, isChampagne: true, layer: 2),
        NordicStarSpec(x: 0.278, y: 0.074, radius: 0.68, opacity: 0.075, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.316, y: 0.036, radius: 0.70, opacity: 0.08, isChampagne: true, layer: 2),
        NordicStarSpec(x: 0.358, y: 0.066, radius: 0.66, opacity: 0.075, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.402, y: 0.046, radius: 0.68, opacity: 0.08, isChampagne: true, layer: 2),
        NordicStarSpec(x: 0.448, y: 0.054, radius: 0.64, opacity: 0.07, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.494, y: 0.042, radius: 0.62, opacity: 0.065, isChampagne: false, layer: 2),
        NordicStarSpec(x: 0.538, y: 0.072, radius: 0.58, opacity: 0.055, isChampagne: false, layer: 2),
        // Layer 3: soft warm stardust pinpoints strictly within the veil core (zero isolated glints)
        NordicStarSpec(x: 0.158, y: 0.040, radius: 0.85, opacity: 0.10, isChampagne: true, layer: 3),
        NordicStarSpec(x: 0.228, y: 0.056, radius: 0.82, opacity: 0.095, isChampagne: true, layer: 3),
        NordicStarSpec(x: 0.302, y: 0.052, radius: 0.88, opacity: 0.105, isChampagne: true, layer: 3),
        NordicStarSpec(x: 0.388, y: 0.034, radius: 0.80, opacity: 0.09, isChampagne: true, layer: 3),
        NordicStarSpec(x: 0.476, y: 0.050, radius: 0.78, opacity: 0.08, isChampagne: true, layer: 3),
    ]

    var isPaused: Bool

    init(isPaused: Bool = false) {
        self.isPaused = isPaused
    }

    private var roomVeilScale: Double {
        switch room {
        case .living: return 1.0
        case .neutral: return 0.94
        case .cinema: return 0.88
        }
    }

    var body: some View {
        ZStack {
            LunaTheme.espressoBase

            if !isPaused {
                // Perimeter OLED vignette sits UNDER the upper moonlight veil so top-left sky stays luminous
                RadialGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.42),
                        .init(color: Color.black.opacity(0.07), location: 0.68),
                        .init(color: Color.black.opacity(0.19), location: 0.86),
                        .init(color: Color.black.opacity(0.34), location: 1.0),
                    ],
                    center: UnitPoint(x: 0.46, y: 0.36),
                    startRadius: 520,
                    endRadius: 1380
                )

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.80),
                        .init(color: Color.black.opacity(0.10), location: 0.91),
                        .init(color: Color.black.opacity(0.24), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                AmbientSkyVeilLayer(roomVeilScale: roomVeilScale)
                    .equatable()

                // Static deterministic 128×128 monochrome micro-dither eliminates 8-bit gradient banding
                if let ditherTile = Self.cachedDitherUIImage {
                    Image(uiImage: ditherTile)
                        .resizable(resizingMode: .tile)
                        .opacity(Self.ditherTileOpacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct AmbientSkyVeilLayer: View, Equatable {
    let roomVeilScale: Double

    var body: some View {
        ZStack {
            // Primary asymmetric diagonal moonlight wash fading smoothly before card rows
            LinearGradient(
                stops: [
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.125 * roomVeilScale), location: 0.0),
                    .init(color: AmbientBackdropView.veilWarmHighlight.opacity(0.072 * roomVeilScale), location: 0.24),
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.036 * roomVeilScale), location: 0.50),
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.012 * roomVeilScale), location: 0.74),
                    .init(color: .clear, location: 0.96),
                ],
                startPoint: .topLeading,
                endPoint: UnitPoint(x: 0.76, y: 0.26)
            )

            // Moon-anchored asymmetric elliptical glow radiating from the upper-left crescent emblem
            EllipticalGradient(
                stops: [
                    .init(color: AmbientBackdropView.veilWarmHighlight.opacity(0.115 * roomVeilScale), location: 0.0),
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.072 * roomVeilScale), location: 0.28),
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.032 * roomVeilScale), location: 0.58),
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.010 * roomVeilScale), location: 0.82),
                    .init(color: .clear, location: 1.0),
                ],
                center: UnitPoint(x: 0.11, y: 0.02),
                startRadiusFraction: 0.0,
                endRadiusFraction: 0.64
            )

            // Soft offset nebula ribbon unifying the top bar without concentric rings
            EllipticalGradient(
                stops: [
                    .init(color: AmbientBackdropView.veilWarmHighlight.opacity(0.075 * roomVeilScale), location: 0.0),
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.042 * roomVeilScale), location: 0.36),
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.015 * roomVeilScale), location: 0.68),
                    .init(color: .clear, location: 1.0),
                ],
                center: UnitPoint(x: 0.36, y: -0.02),
                startRadiusFraction: 0.0,
                endRadiusFraction: 0.54
            )

            // Gentle upper-right warm whisper near utility buttons
            EllipticalGradient(
                stops: [
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.040 * roomVeilScale), location: 0.0),
                    .init(color: AmbientBackdropView.veilWarmShadow.opacity(0.014 * roomVeilScale), location: 0.52),
                    .init(color: .clear, location: 1.0),
                ],
                center: UnitPoint(x: 0.88, y: 0.01),
                startRadiusFraction: 0.0,
                endRadiusFraction: 0.34
            )

            Canvas { context, size in
                for star in AmbientBackdropView.nordicStars {
                    let px = star.x * size.width
                    let py = star.y * size.height
                    let leadingFade = min(1.0, max(0.0, (star.x - 0.02) / 0.08))
                    let trailingFade = min(1.0, max(0.0, (0.58 - star.x) / 0.18))
                    let verticalFade = max(0.0, min(1.0, (0.145 - star.y) / 0.075))
                    let veilEnvelope = leadingFade * trailingFade * verticalFade
                    let effectiveOpacity = star.opacity * veilEnvelope * roomVeilScale
                    guard effectiveOpacity > 0.004 else { continue }

                    let tint = star.isChampagne ? AmbientBackdropView.veilWarmHighlight : LunaTheme.linenPrimary
                    if star.layer >= 3 {
                        let haloRadius = star.radius * 3.0
                        let haloRect = CGRect(
                            x: px - haloRadius,
                            y: py - haloRadius,
                            width: haloRadius * 2.0,
                            height: haloRadius * 2.0
                        )
                        context.fill(
                            Path(ellipseIn: haloRect),
                            with: .color(AmbientBackdropView.veilWarmHighlight.opacity(effectiveOpacity * 0.28))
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
        .mask {
            LinearGradient(
                stops: [
                    .init(color: LunaTheme.pureBlack, location: 0.0),
                    .init(color: LunaTheme.pureBlack.opacity(0.90), location: 0.08),
                    .init(color: LunaTheme.pureBlack.opacity(0.42), location: 0.145),
                    .init(color: LunaTheme.pureBlack.opacity(0.09), location: 0.19),
                    .init(color: .clear, location: 0.22),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

/// 200 ms focus-debounced blurred artwork ambient glow (`blur: 100`, `saturation: 1.2`, `opacity: 0.16`)
/// for Home & Watchlist backdrops without hitching rapid remote scrolling or invalidating parent views.
struct LunaFocusAmbientGlowView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let glowBox: FocusedArtworkGlowBox
    let isPaused: Bool
    let client: LunaCoreClient?

    @State private var settledArtworkURL: URL?

    init(glowBox: FocusedArtworkGlowBox, isPaused: Bool = false, client: LunaCoreClient?) {
        self.glowBox = glowBox
        self.isPaused = isPaused
        self.client = client
    }

    var body: some View {
        let targetArtworkURL = isPaused ? nil : glowBox.artworkURL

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
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.pureBlack.opacity(0.20), location: 0.0),
                            .init(color: LunaTheme.pureBlack.opacity(0.65), location: 0.12),
                            .init(color: LunaTheme.pureBlack, location: 0.24),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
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
        .task(id: targetArtworkURL) {
            guard let target = targetArtworkURL else {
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
        if !tab.isTabBarHidden {
            tab.setTabBarHidden(true, animated: false)
        }
        if !tab.tabBar.isHidden {
            tab.tabBar.isHidden = true
        }
        if tab.tabBar.isUserInteractionEnabled {
            tab.tabBar.isUserInteractionEnabled = false
        }
        if tab.tabBar.alpha != 0 {
            tab.tabBar.alpha = 0
        }
        if let focusSystem = UIFocusSystem.focusSystem(for: tab),
           let focusedView = focusSystem.focusedItem as? UIView,
           focusedView.isDescendant(of: tab.tabBar) {
            focusSystem.requestFocusUpdate(to: tab)
            focusSystem.updateFocusIfNeeded()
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
    /// `UITabBarController`, transition container, and `UIWindow` to `#17130F` (`LunaTheme.espressoBase`).
    @MainActor
    func lunaNavigationContainerBackdrop(
        isEnabled: Bool = true,
        mode: NavigationContainerBackdropMode
    ) -> some View {
        modifier(LunaNavigationContainerBackdropModifier(isEnabled: isEnabled, mode: mode))
    }
}
