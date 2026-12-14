import SwiftUI

#if os(tvOS)
import UIKit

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
        let resultsHost = UIHostingController(rootView: AnyView(resultsContent()))
        resultsHost.overrideUserInterfaceStyle = .dark
        resultsHost.view.backgroundColor = .clear
        resultsHost.additionalSafeAreaInsets = .zero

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

        uiViewController.resultsHostingController.rootView = AnyView(resultsContent())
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
    private var lastStrippedWidth: CGFloat = -1
    private var lastStrippedSubviewCount: Int = -1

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
        resultsHostingController.additionalSafeAreaInsets = .zero
        installTopFocusEscapeBridge()
        configureSearchChrome()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        resultsHostingController.additionalSafeAreaInsets = .zero
        configureSearchChrome()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        view.bringSubviewToFront(topEscapeSentinel)
        stripSystemChromeAndDividers()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        configureSearchChrome()
        stripSystemChromeAndDividers(force: true)
        if shouldFocusSearchBarOnAppear {
            shouldFocusSearchBarOnAppear = false
            focusSearchBar()
        }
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
            topEscapeSentinel.isEscapeArmed = isViewInSearchHeader(nextView)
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
    }

    func updatePlaceholder(_ placeholder: String) {
        guard placeholder != placeholderText else { return }
        placeholderText = placeholder
        applyPlaceholderStyling(to: searchController.searchBar)
    }

    func stripSystemChromeAndDividers(force: Bool = false) {
        view.backgroundColor = .clear
        resultsHostingController.view.backgroundColor = .clear
        let containerWidth = max(view.bounds.width, 1200)
        let signatureCount = view.subviews.count + (searchController.viewIfLoaded?.subviews.count ?? 0)
        guard force || abs(containerWidth - lastStrippedWidth) > 0.5 || signatureCount != lastStrippedSubviewCount else {
            return
        }
        lastStrippedWidth = containerWidth
        lastStrippedSubviewCount = signatureCount
        stripChromeRecursively(
            in: view,
            excluding: resultsHostingController.view,
            containerWidth: containerWidth
        )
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
                textField.backgroundColor = UIColor(LunaTheme.surface)
                textField.textColor = UIColor(LunaTheme.linen)
                textField.tintColor = UIColor(LunaTheme.amber)
                textField.attributedPlaceholder = NSAttributedString(
                    string: placeholderText,
                    attributes: [.foregroundColor: UIColor(LunaTheme.muted)]
                )
            }
            styleSearchTextFields(in: subview, depth: depth + 1)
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

    private func stripChromeRecursively(in target: UIView, excluding resultsView: UIView, containerWidth: CGFloat) {
        if target === resultsView || target === topEscapeSentinel {
            return
        }
        if target is UITextField || target is UICollectionViewCell {
            return
        }

        if target !== view {
            let className = String(describing: type(of: target))
            let width = target.bounds.width
            let height = target.bounds.height

            if height > 0 && height <= 4.0 && width >= 300 {
                target.isHidden = true
                target.alpha = 0
                target.backgroundColor = .clear
                return
            }

            if className.contains("UISearchBarBackground")
                || className.contains("Separator")
                || className.contains("Hairline") {
                target.isHidden = true
                target.alpha = 0
                return
            }

            if let visualEffect = target as? UIVisualEffectView {
                if !isDescendantOfTextFieldOrCell(visualEffect),
                   width >= containerWidth * 0.65 || height >= 120 || className.contains("Backdrop") {
                    visualEffect.effect = nil
                    visualEffect.backgroundColor = .clear
                    visualEffect.contentView.backgroundColor = .clear
                    visualEffect.isHidden = true
                    return
                }
            } else if !(target is UIScrollView), width >= containerWidth * 0.75, height >= 90 {
                target.backgroundColor = .clear
            }
        }

        for subview in target.subviews {
            stripChromeRecursively(in: subview, excluding: resultsView, containerWidth: containerWidth)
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
