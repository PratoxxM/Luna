import SwiftUI

#if os(tvOS)
import UIKit

@MainActor
final class SearchResultsHostingController: UIHostingController<AnyView> {
    override func viewDidLoad() { super.viewDidLoad(); setContentScrollView(nil, for: .all) }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); setContentScrollView(nil, for: .all) }
    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? { nil }
}

/// Full-screen tvOS `UISearchContainerViewController` host preserving native keyboard,
/// dictation, Continuity Keyboard, and focus routing between header and results.
@MainActor
struct NativeTVSearchHost<ResultsContent: View>: UIViewControllerRepresentable {
    @Binding var query: String
    let placeholder: String
    let isRootTab: Bool
    let isActiveTab: Bool
    let focusRequestNonce: Int
    var focusResultsRequestNonce: Int = 0
    let previewFocusSearchField: Bool
    var previewFocusResults: Bool = false
    let onSubmit: @MainActor () -> Void
    let onRevealTopBar: @MainActor () -> Void
    var onResultsFocusChanged: @MainActor (Bool) -> Void = { _ in }
    @ViewBuilder let resultsContent: () -> ResultsContent

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> ObsidianSearchContainerViewController {
        let localizedResults = resultsContent()
            .environment(\.locale, Locale(identifier: "nb_NO"))
        let resultsHost = SearchResultsHostingController(rootView: AnyView(localizedResults))
        resultsHost.overrideUserInterfaceStyle = .dark
        resultsHost.view.backgroundColor = .clear
        resultsHost.safeAreaRegions = [.container, .keyboard]
        resultsHost.viewRespectsSystemMinimumLayoutMargins = false
        resultsHost.view.insetsLayoutMarginsFromSafeArea = false
        resultsHost.additionalSafeAreaInsets = .zero

        let searchController = UISearchController(searchResultsController: resultsHost)
        searchController.overrideUserInterfaceStyle = .dark
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchResultsUpdater = context.coordinator

        let bar = searchController.searchBar
        bar.delegate = context.coordinator; bar.placeholder = placeholder; bar.text = query
        let container = ObsidianSearchContainerViewController(
            searchController: searchController, resultsHostingController: resultsHost,
            placeholder: placeholder, isRootTab: isRootTab
        )
        container.onRevealTopBar = onRevealTopBar
        container.onResultsFocusChanged = onResultsFocusChanged
        if previewFocusSearchField { container.requestSearchBarFocusOnAppear(forcePreviewVisualFocus: true) }
        else if previewFocusResults { container.requestResultsFocusOnAppear() }
        return container
    }

    func updateUIViewController(_ uiViewController: ObsidianSearchContainerViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        uiViewController.onRevealTopBar = onRevealTopBar
        uiViewController.onResultsFocusChanged = onResultsFocusChanged
        uiViewController.updatePlaceholder(placeholder)

        let bar = uiViewController.searchController.searchBar
        let nextIsEmpty = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !coordinator.hasPendingUserText, (bar.text ?? "") != query {
            coordinator.isApplyingProgrammaticQuery = true
            bar.text = query
            coordinator.isApplyingProgrammaticQuery = false
        }
        if nextIsEmpty != coordinator.lastObservedQueryIsEmpty {
            coordinator.lastObservedQueryIsEmpty = nextIsEmpty
            uiViewController.scheduleDeferredChromeStrip()
        }

        uiViewController.resultsHostingController.safeAreaRegions = [.container, .keyboard]
        uiViewController.resultsHostingController.viewRespectsSystemMinimumLayoutMargins = false
        uiViewController.resultsHostingController.view.insetsLayoutMarginsFromSafeArea = false
        uiViewController.resultsHostingController.additionalSafeAreaInsets = .zero
        uiViewController.stripSystemChromeAndDividers()

        let triggerHeaderFocus = isActiveTab && (
            focusRequestNonce != coordinator.lastHandledFocusRequestNonce
                || (previewFocusSearchField && !coordinator.didApplyPreviewFocus)
        )
        if triggerHeaderFocus {
            coordinator.lastHandledFocusRequestNonce = focusRequestNonce
            if previewFocusSearchField { coordinator.didApplyPreviewFocus = true }
            uiViewController.focusSearchBar()
        }
        if isActiveTab && focusResultsRequestNonce != coordinator.lastHandledFocusResultsRequestNonce {
            coordinator.lastHandledFocusResultsRequestNonce = focusResultsRequestNonce
            uiViewController.focusResults()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UISearchResultsUpdating, UISearchBarDelegate {
        var parent: NativeTVSearchHost
        var isApplyingProgrammaticQuery: Bool = false
        /// Typed text not yet written to `query`; keeps `updateUIViewController` from reverting a keystroke.
        private(set) var hasPendingUserText: Bool = false
        var lastHandledFocusRequestNonce: Int
        var lastHandledFocusResultsRequestNonce: Int
        var didApplyPreviewFocus: Bool = false
        var lastObservedQueryIsEmpty: Bool

        init(parent: NativeTVSearchHost) {
            self.parent = parent
            self.lastHandledFocusRequestNonce = parent.focusRequestNonce
            self.lastHandledFocusResultsRequestNonce = parent.focusResultsRequestNonce
            self.lastObservedQueryIsEmpty = parent.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        func updateSearchResults(for searchController: UISearchController) {
            guard !isApplyingProgrammaticQuery else { return }
            let nextText = searchController.searchBar.text ?? ""
            guard nextText != parent.query else { return }
            let nextIsEmpty = nextText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let crossedEmptyBoundary = (nextIsEmpty != lastObservedQueryIsEmpty)
            lastObservedQueryIsEmpty = nextIsEmpty
            let hostContainer = searchController.parent as? ObsidianSearchContainerViewController
            hasPendingUserText = true
            Task { @MainActor [weak self, weak hostContainer] in
                guard let self else { return }
                self.hasPendingUserText = false
                guard !self.isApplyingProgrammaticQuery else { return }
                let latestText = searchController.searchBar.text ?? ""
                if self.parent.query != latestText { self.parent.query = latestText }
                if crossedEmptyBoundary { hostContainer?.scheduleDeferredChromeStrip() }
                return
            }
        }
        func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
            let nextText = searchBar.text ?? ""
            if parent.query != nextText { parent.query = nextText }
            parent.onSubmit()
        }
        func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
            let nextText = searchBar.text ?? ""
            if parent.query != nextText { parent.query = nextText }
        }
    }
}

@MainActor
final class ObsidianSearchContainerViewController: UISearchContainerViewController {
    let resultsHostingController: SearchResultsHostingController
    let isRootTab: Bool
    var onRevealTopBar: @MainActor () -> Void = {}
    var onResultsFocusChanged: @MainActor (Bool) -> Void = { _ in }
    private(set) var isResultsFocused: Bool = false

    private var placeholderText: String
    private var shouldFocusSearchBarOnAppear: Bool = false
    private var shouldPreferSearchBarFocus: Bool = false
    private var shouldFocusResultsOnAppear: Bool = false
    private var shouldPreferResultsFocus: Bool = false
    private var isPreviewForcedHeaderFocus: Bool = false
    private var isSearchHeaderFocused: Bool = false
    private var isApplyingSearchChrome: Bool = false
    private var hasConfiguredSearchBarStaticChrome: Bool = false
    private var isConsumingMenuPress: Bool = false
    private let topEscapeSentinel = TopFocusEscapeSentinelView()
    private let topEscapeGuide = UIFocusGuide()
    private var deferredStripTask: Task<Void, Never>?

    nonisolated static let resultsTopInsetAdjustment: CGFloat = 0.0

    /// Only a root tab has a top bar to escape to; arming the sentinel on a pushed search page
    /// would strand focus on an invisible 2 pt view.
    nonisolated static func shouldArmTopEscape(isRootTab: Bool, isHeaderFocused: Bool) -> Bool {
        isRootTab && isHeaderFocused
    }

    nonisolated static func isSpecialKeyboardKeyLabel(_ raw: String?) -> Bool {
        NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel(raw)
    }

    init(
        searchController: UISearchController,
        resultsHostingController: SearchResultsHostingController,
        placeholder: String,
        isRootTab: Bool = true
    ) {
        self.resultsHostingController = resultsHostingController
        self.placeholderText = placeholder
        self.isRootTab = isRootTab
        super.init(searchController: searchController)
        overrideUserInterfaceStyle = .dark
        definesPresentationContext = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if shouldPreferSearchBarFocus {
            return super.preferredFocusEnvironments + [searchController.searchBar]
        }
        if shouldPreferResultsFocus, resultsHostingController.viewIfLoaded?.window != nil {
            return [resultsHostingController] + super.preferredFocusEnvironments
        }
        return super.preferredFocusEnvironments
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
        resultsHostingController.additionalSafeAreaInsets = .zero
        installTopFocusEscapeBridge()
        configureSearchChrome()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hideEnclosingNativeTabBarIfNeeded()
    }
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        hideEnclosingNativeTabBarIfNeeded()
        resultsHostingController.safeAreaRegions = [.container, .keyboard]
        resultsHostingController.viewRespectsSystemMinimumLayoutMargins = false
        resultsHostingController.view.insetsLayoutMarginsFromSafeArea = false
        configureSearchChrome()
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); view.bringSubviewToFront(topEscapeSentinel); stripSystemChromeAndDividers() }
    override func viewSafeAreaInsetsDidChange() { super.viewSafeAreaInsetsDidChange(); stripSystemChromeAndDividers() }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hideEnclosingNativeTabBarIfNeeded()
        configureSearchChrome(); stripSystemChromeAndDividers(force: true); scheduleDeferredChromeStrip()
        if shouldFocusSearchBarOnAppear { shouldFocusSearchBarOnAppear = false; focusSearchBar() }
        else if shouldFocusResultsOnAppear { shouldFocusResultsOnAppear = false; focusResults() }
    }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); deferredStripTask?.cancel(); deferredStripTask = nil }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if context.nextFocusedView === topEscapeSentinel {
            isPreviewForcedHeaderFocus = false; isSearchHeaderFocused = false; topEscapeSentinel.isEscapeArmed = false
            updateResultsFocusState(false)
            NativeTVSearchChromeStyler.styleSearchTextFields(in: searchController.searchBar, placeholderText: placeholderText, isHeaderFocused: false)
            onRevealTopBar()
            return
        }
        if let nextItem = context.nextFocusedItem {
            let inResults = isEnvironmentInResults(nextItem)
            let inHeader = !inResults && isEnvironmentInSearchHeader(nextItem)
            updateResultsFocusState(inResults)
            if inResults { isPreviewForcedHeaderFocus = false }
            if inHeader || inResults { shouldPreferSearchBarFocus = false; shouldPreferResultsFocus = false }
            isSearchHeaderFocused = inHeader || isPreviewForcedHeaderFocus
            topEscapeSentinel.isEscapeArmed = Self.shouldArmTopEscape(isRootTab: isRootTab, isHeaderFocused: inHeader)
            NativeTVSearchChromeStyler.styleSearchTextFields(in: searchController.searchBar, placeholderText: placeholderText, isHeaderFocused: isSearchHeaderFocused)
            if inHeader { stripSystemChromeAndDividers(force: true) }
        } else {
            isSearchHeaderFocused = isPreviewForcedHeaderFocus
            topEscapeSentinel.isEscapeArmed = false
            NativeTVSearchChromeStyler.styleSearchTextFields(in: searchController.searchBar, placeholderText: placeholderText, isHeaderFocused: isSearchHeaderFocused)
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let isMenuPress = presses.contains { $0.type == .menu }
        let isUpPress = presses.contains { $0.type == .upArrow }
        let previousFocused = UIFocusSystem.focusSystem(for: self)?.focusedItem

        if isMenuPress { isConsumingMenuPress = false }
        if isMenuPress,
           isRootTab,
           presentedViewController == nil,
           let previousFocused,
           !isEnvironmentInResults(previousFocused),
           isEnvironmentInSearchHeader(previousFocused) {
            isConsumingMenuPress = true
            resignHeaderFocusPreference()
            onRevealTopBar()
            return
        }

        super.pressesBegan(presses, with: event)
        guard isUpPress,
              isRootTab,
              let previousFocused,
              !isEnvironmentInResults(previousFocused),
              isEnvironmentInSearchHeader(previousFocused) else {
            return
        }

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

    // A Menu press consumed in `pressesBegan` must not reach `super` when it ends, or the system may
    // treat the unmatched release as a second Back while focus is already moving to the top bar.
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if consumeMenuPressIfNeeded(presses) { return }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if consumeMenuPressIfNeeded(presses) { return }
        super.pressesCancelled(presses, with: event)
    }

    private func consumeMenuPressIfNeeded(_ presses: Set<UIPress>) -> Bool {
        guard isConsumingMenuPress, presses.contains(where: { $0.type == .menu }) else { return false }
        isConsumingMenuPress = false
        return true
    }

    func requestSearchBarFocusOnAppear(forcePreviewVisualFocus: Bool = false) {
        isPreviewForcedHeaderFocus = forcePreviewVisualFocus
        shouldPreferResultsFocus = false
        shouldFocusResultsOnAppear = false
        shouldPreferSearchBarFocus = true
        shouldFocusSearchBarOnAppear = true
    }

    func requestResultsFocusOnAppear() {
        isPreviewForcedHeaderFocus = false
        shouldPreferSearchBarFocus = false
        shouldFocusSearchBarOnAppear = false
        shouldPreferResultsFocus = true
        shouldFocusResultsOnAppear = true
    }

    func resignHeaderFocusPreference() {
        isPreviewForcedHeaderFocus = false
        shouldPreferSearchBarFocus = false
        shouldFocusSearchBarOnAppear = false
        isSearchHeaderFocused = false
        topEscapeSentinel.isEscapeArmed = false
        NativeTVSearchChromeStyler.styleSearchTextFields(
            in: searchController.searchBar,
            placeholderText: placeholderText,
            isHeaderFocused: false
        )
    }

    func focusSearchBar() {
        shouldPreferResultsFocus = false
        shouldFocusResultsOnAppear = false
        shouldPreferSearchBarFocus = true
        if view.window == nil {
            shouldFocusSearchBarOnAppear = true
            return
        }
        requestFocusUpdateRoutingThroughCommonAncestor(to: self)
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(
            in: searchController.searchBar,
            placeholderText: placeholderText,
            isHeaderFocused: isSearchHeaderFocused
        )
        scheduleDeferredChromeStrip()
    }

    func focusResults() {
        isPreviewForcedHeaderFocus = false
        shouldPreferSearchBarFocus = false
        shouldFocusSearchBarOnAppear = false
        shouldPreferResultsFocus = true
        guard view.window != nil else {
            shouldFocusResultsOnAppear = true
            return
        }
        let target: any UIFocusEnvironment = (resultsHostingController.viewIfLoaded?.window != nil)
            ? resultsHostingController
            : self
        requestFocusUpdateRoutingThroughCommonAncestor(to: target)
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(
            in: searchController.searchBar,
            placeholderText: placeholderText,
            isHeaderFocused: isSearchHeaderFocused
        )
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
        if view.backgroundColor != .clear { view.backgroundColor = .clear }
        if resultsHostingController.view.backgroundColor != .clear { resultsHostingController.view.backgroundColor = .clear }
        NativeTVSearchChromeStyler.applySearchBarMarginsIfNeeded(to: searchController.searchBar)
        let containerWidth = max(view.bounds.width, 1200)
        let roots = collectStylingRoots()
        var visited = Set<ObjectIdentifier>()
        for root in roots {
            NativeTVSearchChromeStyler.stripChromeRecursively(in: root, containerView: view, excluding: resultsHostingController.view, sentinel: topEscapeSentinel, containerWidth: containerWidth, visited: &visited)
        }
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(in: searchController.searchBar, placeholderText: placeholderText, isHeaderFocused: isSearchHeaderFocused)
        var keyVisited = Set<ObjectIdentifier>(); var styledKeyCount = 0
        for root in roots {
            NativeTVSearchChromeStyler.styleSearchKeyboardSpecialKeys(in: root, excluding: resultsHostingController.view, sentinel: topEscapeSentinel, visited: &keyVisited, styledKeyCount: &styledKeyCount)
        }
        if styledKeyCount == 0 {
            var planeVisited = Set<ObjectIdentifier>()
            for root in roots {
                NativeTVSearchChromeStyler.applyKeyplaneFallbackIfNeeded(in: root, excluding: resultsHostingController.view, sentinel: topEscapeSentinel, styledKeyCount: styledKeyCount, visited: &planeVisited)
            }
        }
    }

    private func collectStylingRoots() -> [UIView] {
        var roots: [UIView] = [view]
        if let searchView = searchController.viewIfLoaded { roots.append(searchView) }
        roots.append(searchController.searchBar)
        if let barSuperview = searchController.searchBar.superview, !(view.isDescendant(of: barSuperview) && barSuperview !== view) {
            roots.append(barSuperview)
        }
        collectChildRoots(from: self, into: &roots)
        collectChildRoots(from: searchController, into: &roots)
        return roots
    }

    private func collectChildRoots(from controller: UIViewController, into roots: inout [UIView]) {
        for child in controller.children where child !== resultsHostingController {
            if let childView = child.viewIfLoaded { roots.append(childView) }
            collectChildRoots(from: child, into: &roots)
        }
    }

    func scheduleDeferredChromeStrip() {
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

    /// Forwards every resolved focus move. `SearchTopBarCoordinationState` ignores repeats and can be reset
    /// independently (top-bar reveal, tab change), so deduplicating here would leave the two out of sync.
    private func updateResultsFocusState(_ inResults: Bool) {
        isResultsFocused = inResults
        let callback = onResultsFocusChanged
        Task { @MainActor in
            callback(inResults)
            return
        }
    }

    private func hideEnclosingNativeTabBarIfNeeded() {
        guard let tab = tabBarController else { return }
        if !tab.isTabBarHidden { tab.setTabBarHidden(true, animated: false) }
        if !tab.tabBar.isHidden { tab.tabBar.isHidden = true }
        if tab.tabBar.isUserInteractionEnabled { tab.tabBar.isUserInteractionEnabled = false }
        if tab.tabBar.alpha != 0 { tab.tabBar.alpha = 0 }
        if let focusSystem = UIFocusSystem.focusSystem(for: tab),
           let focusedView = focusSystem.focusedItem as? UIView,
           focusedView.isDescendant(of: tab.tabBar) {
            focusSystem.requestFocusUpdate(to: tab)
            focusSystem.updateFocusIfNeeded()
        }
    }

    private func requestFocusUpdateRoutingThroughCommonAncestor(to preferredTarget: any UIFocusEnvironment) {
        guard let focusSystem = UIFocusSystem.focusSystem(for: self) else {
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            return
        }
        let anchor: any UIFocusEnvironment
        if let focused = focusSystem.focusedItem {
            if Self.environment(preferredTarget, contains: focused) { anchor = preferredTarget }
            else if Self.environment(self, contains: focused) { anchor = self }
            else if let nav = navigationController, Self.environment(nav, contains: focused) { anchor = nav }
            else if let tab = tabBarController, Self.environment(tab, contains: focused) { anchor = tab }
            else if let window = view.window { anchor = window }
            else { anchor = preferredTarget }
        } else {
            anchor = tabBarController ?? view.window ?? preferredTarget
        }
        focusSystem.requestFocusUpdate(to: anchor)
        focusSystem.updateFocusIfNeeded()
    }

    private static func environment(
        _ ancestor: any UIFocusEnvironment,
        contains descendant: any UIFocusEnvironment
    ) -> Bool {
        let ancestorRef = ancestor as AnyObject
        var current: (any UIFocusEnvironment)? = descendant
        for _ in 0..<48 {
            guard let env = current else { return false }
            if (env as AnyObject) === ancestorRef { return true }
            current = env.parentFocusEnvironment
        }
        return false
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
        if overrideUserInterfaceStyle != .dark { overrideUserInterfaceStyle = .dark }
        if searchController.overrideUserInterfaceStyle != .dark { searchController.overrideUserInterfaceStyle = .dark }
        if searchController.obscuresBackgroundDuringPresentation { searchController.obscuresBackgroundDuringPresentation = false }
        if searchController.hidesNavigationBarDuringPresentation { searchController.hidesNavigationBarDuringPresentation = false }
        if let searchView = searchController.viewIfLoaded, searchView.backgroundColor != .clear { searchView.backgroundColor = .clear }
        let bar = searchController.searchBar
        if !hasConfiguredSearchBarStaticChrome {
            hasConfiguredSearchBarStaticChrome = true
            bar.overrideUserInterfaceStyle = .dark; bar.backgroundColor = .clear; bar.barTintColor = .clear
            bar.backgroundImage = UIImage(); bar.setBackgroundImage(UIImage(), for: .any, barMetrics: .default)
            bar.scopeBarBackgroundImage = UIImage(); bar.tintColor = UIColor(LunaTheme.amber)
            bar.keyboardAppearance = .dark; bar.autocapitalizationType = .none
            bar.autocorrectionType = .no; bar.spellCheckingType = .no
        }
        if bar.placeholder != placeholderText { bar.placeholder = placeholderText }
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(in: bar, placeholderText: placeholderText, isHeaderFocused: isSearchHeaderFocused)
    }

    func resolveCurrentHeaderFocusState() -> Bool {
        if let focusedItem = UIFocusSystem.focusSystem(for: self)?.focusedItem {
            if isEnvironmentInResults(focusedItem) {
                return false
            }
            if isEnvironmentInSearchHeader(focusedItem) {
                return true
            }
        }
        return isPreviewForcedHeaderFocus
    }

    func isEnvironmentInSearchHeader(_ candidate: any UIFocusEnvironment) -> Bool {
        var current: (any UIFocusEnvironment)? = candidate
        for _ in 0..<32 {
            guard let env = current else { return false }
            let ref = env as AnyObject
            if ref === topEscapeSentinel
                || ref === resultsHostingController
                || ref === resultsHostingController.view {
                return false
            }
            if let envView = env as? UIView {
                if envView === topEscapeSentinel
                    || envView === resultsHostingController.view
                    || envView.isDescendant(of: resultsHostingController.view) {
                    return false
                }
                if envView.isDescendant(of: searchController.searchBar)
                    || envView.isDescendant(of: view) {
                    return true
                }
                if let searchView = searchController.viewIfLoaded,
                   envView.isDescendant(of: searchView) {
                    return true
                }
            }
            if ref === searchController.searchBar
                || ref === searchController
                || ref === self {
                return true
            }
            let typeName = String(describing: type(of: env))
            if typeName.contains("KBKey")
                || typeName.contains("Keyplane")
                || typeName.contains("SystemInput")
                || typeName.contains("SearchTextField")
                || typeName.contains("SearchBar") {
                return true
            }
            current = env.parentFocusEnvironment
        }
        return false
    }

    private func isEnvironmentInResults(_ candidate: any UIFocusEnvironment) -> Bool {
        var current: (any UIFocusEnvironment)? = candidate
        for _ in 0..<32 {
            guard let env = current else { return false }
            let ref = env as AnyObject
            if ref === resultsHostingController || ref === resultsHostingController.view {
                return true
            }
            if let envView = env as? UIView, envView.isDescendant(of: resultsHostingController.view) {
                return true
            }
            current = env.parentFocusEnvironment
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
