import SwiftUI

#if os(tvOS)
import UIKit
import QuartzCore

@MainActor
struct NativeTVSearchHost<ResultsContent: View>: UIViewControllerRepresentable {
    @Binding var query: String
    let placeholder: String
    let isRootTab: Bool
    let isActiveTab: Bool
    let focusRequestNonce: Int
    let previewFocusSearchField: Bool
    let onSubmit: @MainActor () -> Void
    let onRevealTopBar: @MainActor () -> Void
    @ViewBuilder let resultsContent: () -> ResultsContent

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> ObsidianSearchContainerViewController {
        let localizedResults = resultsContent()
            .environment(\.locale, Locale(identifier: "nb_NO"))
        let resultsHost = UIHostingController(rootView: AnyView(localizedResults))
        resultsHost.overrideUserInterfaceStyle = .dark
        resultsHost.view.backgroundColor = .clear
        resultsHost.safeAreaRegions = [.container, .keyboard]
        resultsHost.viewRespectsSystemMinimumLayoutMargins = false
        resultsHost.view.insetsLayoutMarginsFromSafeArea = false

        let searchController = UISearchController(searchResultsController: resultsHost)
        searchController.overrideUserInterfaceStyle = .dark
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchResultsUpdater = context.coordinator

        let bar = searchController.searchBar
        bar.delegate = context.coordinator
        bar.placeholder = placeholder
        bar.text = query

        let container = ObsidianSearchContainerViewController(
            searchController: searchController,
            resultsHostingController: resultsHost,
            placeholder: placeholder
        )
        container.onRevealTopBar = onRevealTopBar
        if previewFocusSearchField {
            container.requestSearchBarFocusOnAppear()
        }
        return container
    }

    func updateUIViewController(_ uiViewController: ObsidianSearchContainerViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        uiViewController.onRevealTopBar = onRevealTopBar
        uiViewController.updatePlaceholder(placeholder)

        let bar = uiViewController.searchController.searchBar
        if (bar.text ?? "") != query {
            coordinator.isApplyingProgrammaticQuery = true
            bar.text = query
            coordinator.isApplyingProgrammaticQuery = false
        }

        let localizedResults = resultsContent()
            .environment(\.locale, Locale(identifier: "nb_NO"))
        uiViewController.resultsHostingController.rootView = AnyView(localizedResults)
        uiViewController.resultsHostingController.safeAreaRegions = [.container, .keyboard]
        uiViewController.resultsHostingController.viewRespectsSystemMinimumLayoutMargins = false
        uiViewController.resultsHostingController.view.insetsLayoutMarginsFromSafeArea = false
        uiViewController.stripSystemChromeAndDividers()

        let triggerFocus = isActiveTab && (
            focusRequestNonce != coordinator.lastHandledFocusRequestNonce
                || (previewFocusSearchField && !coordinator.didApplyPreviewFocus)
        )
        if triggerFocus {
            coordinator.lastHandledFocusRequestNonce = focusRequestNonce
            if previewFocusSearchField {
                coordinator.didApplyPreviewFocus = true
            }
            uiViewController.focusSearchBar()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UISearchResultsUpdating, UISearchBarDelegate {
        var parent: NativeTVSearchHost
        var isApplyingProgrammaticQuery: Bool = false
        var lastHandledFocusRequestNonce: Int
        var didApplyPreviewFocus: Bool = false

        init(parent: NativeTVSearchHost) {
            self.parent = parent
            self.lastHandledFocusRequestNonce = parent.focusRequestNonce
        }

        func updateSearchResults(for searchController: UISearchController) {
            guard !isApplyingProgrammaticQuery else { return }
            let nextText = searchController.searchBar.text ?? ""
            guard nextText != parent.query else { return }
            Task { @MainActor [weak self] in
                guard let self, !self.isApplyingProgrammaticQuery else { return }
                let latestText = searchController.searchBar.text ?? ""
                if self.parent.query != latestText {
                    self.parent.query = latestText
                }
                return
            }
        }

        func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
            let nextText = searchBar.text ?? ""
            if parent.query != nextText {
                parent.query = nextText
            }
            parent.onSubmit()
        }

        func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
            let nextText = searchBar.text ?? ""
            if parent.query != nextText {
                parent.query = nextText
            }
        }
    }
}

@MainActor
final class ObsidianSearchContainerViewController: UISearchContainerViewController {
    let resultsHostingController: UIHostingController<AnyView>
    var onRevealTopBar: @MainActor () -> Void = {}

    private var placeholderText: String
    private var shouldFocusSearchBarOnAppear: Bool = false
    private var shouldPreferSearchBarFocus: Bool = false
    private let topEscapeSentinel = TopFocusEscapeSentinelView()
    private let topEscapeGuide = UIFocusGuide()
    private var deferredStripTask: Task<Void, Never>?

    init(
        searchController: UISearchController,
        resultsHostingController: UIHostingController<AnyView>,
        placeholder: String
    ) {
        self.resultsHostingController = resultsHostingController
        self.placeholderText = placeholder
        super.init(searchController: searchController)
        overrideUserInterfaceStyle = .dark
        definesPresentationContext = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        shouldPreferSearchBarFocus
            ? ([searchController.searchBar] + super.preferredFocusEnvironments)
            : super.preferredFocusEnvironments
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .clear
        viewRespectsSystemMinimumLayoutMargins = false
        view.insetsLayoutMarginsFromSafeArea = false
        additionalSafeAreaInsets = .zero
        resultsHostingController.safeAreaRegions = [.container, .keyboard]
        resultsHostingController.viewRespectsSystemMinimumLayoutMargins = false
        resultsHostingController.view.insetsLayoutMarginsFromSafeArea = false
        installTopFocusEscapeBridge()
        configureSearchChrome()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        resultsHostingController.safeAreaRegions = [.container, .keyboard]
        resultsHostingController.viewRespectsSystemMinimumLayoutMargins = false
        resultsHostingController.view.insetsLayoutMarginsFromSafeArea = false
        configureSearchChrome()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        view.bringSubviewToFront(topEscapeSentinel)
        stripSystemChromeAndDividers()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        stripSystemChromeAndDividers()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        configureSearchChrome()
        stripSystemChromeAndDividers(force: true)
        scheduleDeferredChromeStrip()
        if shouldFocusSearchBarOnAppear {
            shouldFocusSearchBarOnAppear = false
            focusSearchBar()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        deferredStripTask?.cancel()
        deferredStripTask = nil
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if context.nextFocusedView?.isDescendant(of: view) == true {
            shouldPreferSearchBarFocus = false
        }
        if context.nextFocusedView === topEscapeSentinel {
            topEscapeSentinel.isEscapeArmed = false
            onRevealTopBar()
            return
        }
        if let nextView = context.nextFocusedView {
            let inHeader = isViewInSearchHeader(nextView)
            topEscapeSentinel.isEscapeArmed = inHeader
            if inHeader {
                stripSystemChromeAndDividers(force: true)
            }
        } else {
            topEscapeSentinel.isEscapeArmed = false
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let isUpPress = presses.contains { $0.type == .upArrow }
        let previousFocused = UIFocusSystem.focusSystem(for: self)?.focusedItem
        super.pressesBegan(presses, with: event)
        guard isUpPress, let previousFocused, isItemInSearchHeader(previousFocused) else { return }

        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            let afterFocused = UIFocusSystem.focusSystem(for: self)?.focusedItem
            let stayedOnSameHeaderItem = (afterFocused as AnyObject?) === (previousFocused as AnyObject?)
            if stayedOnSameHeaderItem {
                self.topEscapeSentinel.isEscapeArmed = false
                self.onRevealTopBar()
            }
            return
        }
    }

    func requestSearchBarFocusOnAppear() {
        shouldFocusSearchBarOnAppear = true
    }

    func focusSearchBar() {
        shouldPreferSearchBarFocus = true
        if view.window == nil {
            shouldFocusSearchBarOnAppear = true
            return
        }
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        scheduleDeferredChromeStrip()
    }

    func updatePlaceholder(_ placeholder: String) {
        guard placeholder != placeholderText else { return }
        placeholderText = placeholder
        applyPlaceholderStyling(to: searchController.searchBar)
    }

    func stripSystemChromeAndDividers(force: Bool = false) {
        _ = force
        view.backgroundColor = .clear
        resultsHostingController.view.backgroundColor = .clear
        let containerWidth = max(view.bounds.width, 1200)
        var visited = Set<ObjectIdentifier>()
        var roots: [UIView] = [view]
        if let searchView = searchController.viewIfLoaded {
            roots.append(searchView)
        }
        roots.append(searchController.searchBar)
        if let barSuperview = searchController.searchBar.superview,
           !(view.isDescendant(of: barSuperview) && barSuperview !== view) {
            roots.append(barSuperview)
        }
        collectChildRoots(from: self, into: &roots)
        collectChildRoots(from: searchController, into: &roots)

        for root in roots {
            stripChromeRecursively(
                in: root,
                excluding: resultsHostingController.view,
                containerWidth: containerWidth,
                visited: &visited
            )
        }
    }

    private func collectChildRoots(from controller: UIViewController, into roots: inout [UIView]) {
        for child in controller.children where child !== resultsHostingController {
            if let childView = child.viewIfLoaded {
                roots.append(childView)
            }
            collectChildRoots(from: child, into: &roots)
        }
    }

    private func scheduleDeferredChromeStrip() {
        deferredStripTask?.cancel()
        deferredStripTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            self?.stripSystemChromeAndDividers(force: true)
            for delayNs: UInt64 in [80_000_000, 300_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                self?.stripSystemChromeAndDividers(force: true)
            }
            return
        }
    }

    private func installTopFocusEscapeBridge() {
        topEscapeSentinel.translatesAutoresizingMaskIntoConstraints = false
        topEscapeSentinel.backgroundColor = .clear
        topEscapeSentinel.isOpaque = false
        view.addSubview(topEscapeSentinel)
        view.addLayoutGuide(topEscapeGuide)

        NSLayoutConstraint.activate([
            topEscapeSentinel.topAnchor.constraint(equalTo: view.topAnchor),
            topEscapeSentinel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topEscapeSentinel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topEscapeSentinel.heightAnchor.constraint(equalToConstant: 2),
            topEscapeGuide.topAnchor.constraint(equalTo: view.topAnchor),
            topEscapeGuide.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topEscapeGuide.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topEscapeGuide.heightAnchor.constraint(equalToConstant: 10),
        ])
        topEscapeGuide.preferredFocusEnvironments = [topEscapeSentinel]
    }

    private func configureSearchChrome() {
        overrideUserInterfaceStyle = .dark
        searchController.overrideUserInterfaceStyle = .dark
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.viewIfLoaded?.backgroundColor = .clear

        let bar = searchController.searchBar
        bar.overrideUserInterfaceStyle = .dark
        bar.backgroundColor = .clear
        bar.barTintColor = .clear
        bar.backgroundImage = UIImage()
        bar.setBackgroundImage(UIImage(), for: .any, barMetrics: .default)
        bar.scopeBarBackgroundImage = UIImage()
        bar.tintColor = UIColor(LunaTheme.amber)
        bar.keyboardAppearance = .dark
        bar.autocapitalizationType = .none
        bar.autocorrectionType = .no
        bar.spellCheckingType = .no
        applyPlaceholderStyling(to: bar)
    }

    private func applyPlaceholderStyling(to bar: UISearchBar) {
        bar.placeholder = placeholderText
        styleSearchTextFields(in: bar, depth: 0)
    }

    private func styleSearchTextFields(in view: UIView, depth: Int) {
        guard depth < 6 else { return }
        for subview in view.subviews {
            if let textField = subview as? UITextField {
                textField.overrideUserInterfaceStyle = .dark
                textField.keyboardAppearance = .dark
                textField.borderStyle = .none
                textField.backgroundColor = UIColor(
                    red: 33.0 / 255.0,
                    green: 25.0 / 255.0,
                    blue: 20.0 / 255.0,
                    alpha: 0.86
                )
                textField.layer.cornerRadius = 18
                textField.layer.cornerCurve = .continuous
                textField.layer.masksToBounds = true
                textField.layer.borderWidth = LunaTheme.topLitBorderWidth
                textField.layer.borderColor = UIColor(LunaTheme.warmSpecular.opacity(0.14)).cgColor
                textField.textColor = UIColor(LunaTheme.linenPrimary)
                textField.tintColor = UIColor(LunaTheme.champagneLight)
                textField.attributedPlaceholder = NSAttributedString(
                    string: placeholderText,
                    attributes: [.foregroundColor: UIColor(LunaTheme.sandMuted.opacity(0.68))]
                )
                stripTextFieldColdMaterial(in: textField)
            }
            styleSearchTextFields(in: subview, depth: depth + 1)
        }
    }

    private func stripTextFieldColdMaterial(in textField: UITextField) {
        for child in textField.subviews {
            let className = String(describing: type(of: child))
            if let visualEffect = child as? UIVisualEffectView {
                visualEffect.effect = nil
                visualEffect.backgroundColor = .clear
                visualEffect.contentView.backgroundColor = .clear
                visualEffect.isHidden = true
            } else if className.contains("Background") {
                child.backgroundColor = .clear
                child.isHidden = true
            }
        }
    }

    private func isItemInSearchHeader(_ item: any UIFocusEnvironment) -> Bool {
        if let itemView = item as? UIView {
            return isViewInSearchHeader(itemView)
        }
        return false
    }

    private func isViewInSearchHeader(_ candidate: UIView) -> Bool {
        guard candidate !== topEscapeSentinel,
              candidate.isDescendant(of: view),
              !candidate.isDescendant(of: resultsHostingController.view) else {
            return false
        }
        return true
    }

    private func stripChromeRecursively(
        in target: UIView,
        excluding resultsView: UIView,
        containerWidth: CGFloat,
        visited: inout Set<ObjectIdentifier>
    ) {
        guard visited.insert(ObjectIdentifier(target)).inserted else {
            return
        }
        if target === resultsView || target === topEscapeSentinel {
            return
        }
        if target is UITextField || target is UICollectionViewCell {
            return
        }

        stripThinDividerSublayers(
            in: target.layer,
            excludingLayer: resultsView.layer,
            containerWidth: containerWidth,
            depth: 0
        )

        if target !== view {
            let className = String(describing: type(of: target))
            let width = max(target.bounds.width, target.frame.width)
            let boundsHeight = target.bounds.height
            let frameHeight = target.frame.height

            if width >= containerWidth * 0.5, target.layer.borderWidth > 0 {
                target.layer.borderWidth = 0
                target.layer.borderColor = nil
            }

            if ((boundsHeight > 0 && boundsHeight <= 6.0) || (frameHeight > 0 && frameHeight <= 6.0))
                && width >= 160
                && !isDescendantOfTextFieldOrCell(target) {
                target.isHidden = true
                target.alpha = 0
                target.layer.opacity = 0
                target.backgroundColor = .clear
                return
            }

            if let imageView = target as? UIImageView,
               let image = imageView.image,
               image.size.height > 0,
               image.size.height <= 4.0,
               width >= 160,
               !isDescendantOfTextFieldOrCell(imageView) {
                imageView.isHidden = true
                imageView.alpha = 0
                imageView.layer.opacity = 0
                return
            }

            if className.contains("UISearchBarBackground")
                || className.contains("Separator")
                || className.contains("Hairline")
                || className.contains("Divider")
                || className.contains("BarBackground")
                || className.contains("Rule")
                || className.contains("LineView") {
                target.isHidden = true
                target.alpha = 0
                target.layer.opacity = 0
                return
            }

            if let visualEffect = target as? UIVisualEffectView {
                if !isDescendantOfTextFieldOrCell(visualEffect),
                   width >= containerWidth * 0.65 || boundsHeight >= 120 || className.contains("Backdrop") {
                    visualEffect.effect = nil
                    visualEffect.backgroundColor = .clear
                    visualEffect.contentView.backgroundColor = .clear
                    visualEffect.isHidden = true
                    return
                }
            } else if !(target is UIScrollView), width >= containerWidth * 0.75, boundsHeight >= 90 {
                target.backgroundColor = .clear
            }
        }

        for subview in target.subviews {
            stripChromeRecursively(
                in: subview,
                excluding: resultsView,
                containerWidth: containerWidth,
                visited: &visited
            )
        }
    }

    private func stripThinDividerSublayers(
        in layer: CALayer,
        excludingLayer: CALayer,
        containerWidth: CGFloat,
        depth: Int
    ) {
        guard depth < 4, let sublayers = layer.sublayers else { return }
        for sublayer in sublayers {
            if sublayer === excludingLayer || sublayer.delegate is UIView {
                continue
            }
            let width = max(sublayer.bounds.width, sublayer.frame.width)
            let boundsHeight = sublayer.bounds.height
            let frameHeight = sublayer.frame.height
            if width >= containerWidth * 0.5, sublayer.borderWidth > 0 {
                sublayer.borderWidth = 0
                sublayer.borderColor = nil
            }
            let isThinLayer = ((boundsHeight > 0 && boundsHeight <= 6.0) || (frameHeight > 0 && frameHeight <= 6.0))
                && width >= 160
            let isThinShapePath: Bool = {
                guard let shape = sublayer as? CAShapeLayer, let path = shape.path else { return false }
                let bbox = path.boundingBoxOfPath
                return !bbox.isNull && bbox.width >= 160 && bbox.height <= 6.0
            }()
            let layerName = (sublayer.name ?? "").lowercased()
            let hasDividerName = layerName.contains("separator")
                || layerName.contains("hairline")
                || layerName.contains("divider")
                || layerName.contains("rule")
            if isThinLayer || isThinShapePath || hasDividerName {
                sublayer.isHidden = true
                sublayer.opacity = 0
                sublayer.backgroundColor = nil
                continue
            }
            stripThinDividerSublayers(
                in: sublayer,
                excludingLayer: excludingLayer,
                containerWidth: containerWidth,
                depth: depth + 1
            )
        }
    }

    private func isDescendantOfTextFieldOrCell(_ candidate: UIView) -> Bool {
        var current: UIView? = candidate
        while let node = current {
            if node is UITextField || node is UICollectionViewCell {
                return true
            }
            current = node.superview
        }
        return false
    }
}

@MainActor
private final class TopFocusEscapeSentinelView: UIView {
    var isEscapeArmed: Bool = false

    override var canBecomeFocused: Bool {
        isEscapeArmed
    }
}
#endif
