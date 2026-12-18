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
    private var isSearchHeaderFocused: Bool = false
    private var isApplyingSearchChrome: Bool = false
    private var hasConfiguredSearchBarStaticChrome: Bool = false
    private let topEscapeSentinel = TopFocusEscapeSentinelView()
    private let topEscapeGuide = UIFocusGuide()
    private var deferredStripTask: Task<Void, Never>?

    nonisolated static func isSpecialKeyboardKeyLabel(_ raw: String?) -> Bool {
        NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel(raw)
    }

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
            isSearchHeaderFocused = false
            topEscapeSentinel.isEscapeArmed = false
            onRevealTopBar()
            return
        }
        if let nextView = context.nextFocusedView {
            let inHeader = isViewInSearchHeader(nextView)
            isSearchHeaderFocused = inHeader
            topEscapeSentinel.isEscapeArmed = inHeader
            NativeTVSearchChromeStyler.styleSearchTextFields(
                in: searchController.searchBar,
                placeholderText: placeholderText,
                isHeaderFocused: isSearchHeaderFocused
            )
            if inHeader {
                stripSystemChromeAndDividers(force: true)
            }
        } else {
            isSearchHeaderFocused = false
            topEscapeSentinel.isEscapeArmed = false
            NativeTVSearchChromeStyler.styleSearchTextFields(
                in: searchController.searchBar,
                placeholderText: placeholderText,
                isHeaderFocused: false
            )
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
        searchController.searchBar.placeholder = placeholderText
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(
            in: searchController.searchBar,
            placeholderText: placeholderText,
            isHeaderFocused: isSearchHeaderFocused
        )
    }

    func stripSystemChromeAndDividers(force: Bool = false) {
        _ = force
        guard !isApplyingSearchChrome else { return }
        isApplyingSearchChrome = true
        defer { isApplyingSearchChrome = false }

        if view.backgroundColor != .clear {
            view.backgroundColor = .clear
        }
        if resultsHostingController.view.backgroundColor != .clear {
            resultsHostingController.view.backgroundColor = .clear
        }
        NativeTVSearchChromeStyler.applySearchBarMarginsIfNeeded(to: searchController.searchBar)
        let containerWidth = max(view.bounds.width, 1200)
        let roots = collectStylingRoots()

        var visited = Set<ObjectIdentifier>()
        for root in roots {
            NativeTVSearchChromeStyler.stripChromeRecursively(
                in: root,
                containerView: view,
                excluding: resultsHostingController.view,
                sentinel: topEscapeSentinel,
                containerWidth: containerWidth,
                visited: &visited
            )
        }
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(
            in: searchController.searchBar,
            placeholderText: placeholderText,
            isHeaderFocused: isSearchHeaderFocused
        )

        var keyVisited = Set<ObjectIdentifier>()
        var styledKeyCount = 0
        for root in roots {
            NativeTVSearchChromeStyler.styleSearchKeyboardSpecialKeys(
                in: root,
                excluding: resultsHostingController.view,
                sentinel: topEscapeSentinel,
                visited: &keyVisited,
                styledKeyCount: &styledKeyCount
            )
        }
        if styledKeyCount == 0 {
            var planeVisited = Set<ObjectIdentifier>()
            for root in roots {
                NativeTVSearchChromeStyler.applyKeyplaneFallbackIfNeeded(
                    in: root,
                    excluding: resultsHostingController.view,
                    sentinel: topEscapeSentinel,
                    styledKeyCount: styledKeyCount,
                    visited: &planeVisited
                )
            }
        }
    }

    private func collectStylingRoots() -> [UIView] {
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
        return roots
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
        guard !isApplyingSearchChrome else { return }
        isApplyingSearchChrome = true
        defer { isApplyingSearchChrome = false }

        if overrideUserInterfaceStyle != .dark {
            overrideUserInterfaceStyle = .dark
        }
        if searchController.overrideUserInterfaceStyle != .dark {
            searchController.overrideUserInterfaceStyle = .dark
        }
        if searchController.obscuresBackgroundDuringPresentation {
            searchController.obscuresBackgroundDuringPresentation = false
        }
        if searchController.hidesNavigationBarDuringPresentation {
            searchController.hidesNavigationBarDuringPresentation = false
        }
        if let searchView = searchController.viewIfLoaded, searchView.backgroundColor != .clear {
            searchView.backgroundColor = .clear
        }

        let bar = searchController.searchBar
        if !hasConfiguredSearchBarStaticChrome {
            hasConfiguredSearchBarStaticChrome = true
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
        }
        if bar.placeholder != placeholderText {
            bar.placeholder = placeholderText
        }
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(
            in: bar,
            placeholderText: placeholderText,
            isHeaderFocused: isSearchHeaderFocused
        )
    }

    private func resolveCurrentHeaderFocusState() -> Bool {
        guard let focusedItem = UIFocusSystem.focusSystem(for: self)?.focusedItem else {
            return false
        }
        if let focusedView = focusedItem as? UIView {
            return isViewInSearchHeader(focusedView)
        }
        return false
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
}

@MainActor
private final class TopFocusEscapeSentinelView: UIView {
    var isEscapeArmed: Bool = false

    override var canBecomeFocused: Bool {
        isEscapeArmed
    }
}
#endif
