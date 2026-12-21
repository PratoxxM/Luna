import SwiftUI

#if os(tvOS)
import UIKit

enum ObsidianSearchHeaderMetrics {
    nonisolated static let defaultHeaderHeight: CGFloat = 240.0
    nonisolated static let minimumHeaderHeight: CGFloat = 220.0
    nonisolated static let maximumHeaderHeight: CGFloat = 276.0
    nonisolated static let bottomBreathingRoom: CGFloat = 12.0

    nonisolated static func clampedHeaderHeight(measuredContentHeight: CGFloat) -> CGFloat {
        guard measuredContentHeight.isFinite, measuredContentHeight > 0 else { return defaultHeaderHeight }
        return min(maximumHeaderHeight, max(minimumHeaderHeight, measuredContentHeight.rounded(.up)))
    }
}

/// Inert placeholder results controller required on tvOS (`searchResultsController: nil` throws).
/// Keeps `SearchResultsContentView` decoupled as a sibling SwiftUI view below the fixed header frame.
@MainActor
final class EmptySearchResultsViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .clear; view.isOpaque = false
        view.isUserInteractionEnabled = false; view.accessibilityElementsHidden = true
        setContentScrollView(nil, for: .all)
    }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); setContentScrollView(nil, for: .all) }
    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? { nil }
    override var preferredFocusEnvironments: [any UIFocusEnvironment] { [] }
}

/// Decoupled tvOS `UISearchContainerViewController` host rendering only the search bar and keyboard.
@MainActor
struct NativeTVSearchHost: UIViewControllerRepresentable {
    @Binding var query: String
    let placeholder: String
    let isRootTab: Bool
    let isActiveTab: Bool
    let focusRequestNonce: Int
    let previewFocusSearchField: Bool
    let onSubmit: @MainActor () -> Void
    let onRevealTopBar: @MainActor () -> Void
    var onMoveDownToResults: @MainActor () -> Void = {}
    var onMeasuredHeaderHeight: @MainActor (CGFloat) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> ObsidianSearchContainerViewController {
        let emptyResults = EmptySearchResultsViewController()
        let searchController = UISearchController(searchResultsController: emptyResults)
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
            placeholder: placeholder
        )
        container.onRevealTopBar = onRevealTopBar
        container.onMoveDownToResults = onMoveDownToResults
        container.onMeasuredHeaderHeight = onMeasuredHeaderHeight
        if previewFocusSearchField {
            container.requestSearchBarFocusOnAppear(forcePreviewVisualFocus: true)
        }
        return container
    }

    func updateUIViewController(_ uiViewController: ObsidianSearchContainerViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        uiViewController.onRevealTopBar = onRevealTopBar
        uiViewController.onMoveDownToResults = onMoveDownToResults
        uiViewController.onMeasuredHeaderHeight = onMeasuredHeaderHeight
        uiViewController.updatePlaceholder(placeholder)

        let bar = uiViewController.searchController.searchBar
        let nextIsEmpty = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if (bar.text ?? "") != query {
            coordinator.isApplyingProgrammaticQuery = true
            bar.text = query
            coordinator.isApplyingProgrammaticQuery = false
        }
        if nextIsEmpty != coordinator.lastObservedQueryIsEmpty {
            coordinator.lastObservedQueryIsEmpty = nextIsEmpty
            uiViewController.scheduleDeferredChromeStrip()
        }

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
        var lastObservedQueryIsEmpty: Bool

        init(parent: NativeTVSearchHost) {
            self.parent = parent
            self.lastHandledFocusRequestNonce = parent.focusRequestNonce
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
            Task { @MainActor [weak self, weak hostContainer] in
                guard let self, !self.isApplyingProgrammaticQuery else { return }
                let latestText = searchController.searchBar.text ?? ""
                if self.parent.query != latestText {
                    self.parent.query = latestText
                }
                if crossedEmptyBoundary {
                    hostContainer?.scheduleDeferredChromeStrip()
                }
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
    var onRevealTopBar: @MainActor () -> Void = {}
    var onMoveDownToResults: @MainActor () -> Void = {}
    var onMeasuredHeaderHeight: @MainActor (CGFloat) -> Void = { _ in }

    private var placeholderText: String
    private var shouldFocusSearchBarOnAppear: Bool = false
    private var shouldPreferSearchBarFocus: Bool = false
    private var isPreviewForcedHeaderFocus: Bool = false
    private var isSearchHeaderFocused: Bool = false
    private var isApplyingSearchChrome: Bool = false
    private var hasConfiguredSearchBarStaticChrome: Bool = false
    private var lastReportedHeaderHeight: CGFloat = ObsidianSearchHeaderMetrics.defaultHeaderHeight
    private let topEscapeSentinel = TopFocusEscapeSentinelView()
    private let topEscapeGuide = UIFocusGuide()
    private var deferredStripTask: Task<Void, Never>?

    nonisolated static let resultsTopInsetAdjustment: CGFloat = 0.0
    nonisolated static let defaultHeaderHeight: CGFloat = ObsidianSearchHeaderMetrics.defaultHeaderHeight
    nonisolated static let minimumHeaderHeight: CGFloat = ObsidianSearchHeaderMetrics.minimumHeaderHeight
    nonisolated static let maximumHeaderHeight: CGFloat = ObsidianSearchHeaderMetrics.maximumHeaderHeight

    nonisolated static func isSpecialKeyboardKeyLabel(_ raw: String?) -> Bool {
        NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel(raw)
    }

    init(
        searchController: UISearchController,
        placeholder: String
    ) {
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
        if shouldPreferSearchBarFocus {
            return super.preferredFocusEnvironments + [searchController.searchBar]
        }
        return super.preferredFocusEnvironments
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .clear
        view.clipsToBounds = true
        viewRespectsSystemMinimumLayoutMargins = false
        view.insetsLayoutMarginsFromSafeArea = false
        additionalSafeAreaInsets = .zero
        installTopFocusEscapeBridge()
        configureSearchChrome()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        configureSearchChrome()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guardSearchHeaderBoundsAndVisibility()
        view.bringSubviewToFront(topEscapeSentinel)
        stripSystemChromeAndDividers()
        measureHeaderContentHeight()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        stripSystemChromeAndDividers()
        measureHeaderContentHeight()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        configureSearchChrome()
        stripSystemChromeAndDividers(force: true)
        scheduleDeferredChromeStrip()
        measureHeaderContentHeight()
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
        if context.nextFocusedView === topEscapeSentinel {
            isPreviewForcedHeaderFocus = false
            isSearchHeaderFocused = false
            topEscapeSentinel.isEscapeArmed = false
            NativeTVSearchChromeStyler.styleSearchTextFields(
                in: searchController.searchBar,
                placeholderText: placeholderText,
                isHeaderFocused: false
            )
            onRevealTopBar()
            return
        }
        if let nextItem = context.nextFocusedItem {
            let inHeader = isEnvironmentInSearchHeader(nextItem)
            if inHeader {
                shouldPreferSearchBarFocus = false
            } else {
                isPreviewForcedHeaderFocus = false
            }
            let effectiveHeaderFocus = inHeader || isPreviewForcedHeaderFocus
            isSearchHeaderFocused = effectiveHeaderFocus
            topEscapeSentinel.isEscapeArmed = inHeader
            NativeTVSearchChromeStyler.styleSearchTextFields(
                in: searchController.searchBar,
                placeholderText: placeholderText,
                isHeaderFocused: effectiveHeaderFocus
            )
            if inHeader {
                stripSystemChromeAndDividers(force: true)
            }
        } else {
            let effectiveHeaderFocus = isPreviewForcedHeaderFocus
            isSearchHeaderFocused = effectiveHeaderFocus
            topEscapeSentinel.isEscapeArmed = false
            NativeTVSearchChromeStyler.styleSearchTextFields(
                in: searchController.searchBar,
                placeholderText: placeholderText,
                isHeaderFocused: effectiveHeaderFocus
            )
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let isUpPress = presses.contains { $0.type == .upArrow }
        let isDownPress = presses.contains { $0.type == .downArrow }
        let previousFocused = UIFocusSystem.focusSystem(for: self)?.focusedItem
        super.pressesBegan(presses, with: event)
        guard let previousFocused, isEnvironmentInSearchHeader(previousFocused) else { return }
        guard isUpPress || isDownPress else { return }

        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            let afterFocused = UIFocusSystem.focusSystem(for: self)?.focusedItem
            let stayedOnSameHeaderItem = (afterFocused as AnyObject?) === (previousFocused as AnyObject?)
            if stayedOnSameHeaderItem {
                if isUpPress {
                    self.topEscapeSentinel.isEscapeArmed = false
                    self.onRevealTopBar()
                } else if isDownPress {
                    self.topEscapeSentinel.isEscapeArmed = false
                    self.onMoveDownToResults()
                }
            }
            return
        }
    }

    func requestSearchBarFocusOnAppear(forcePreviewVisualFocus: Bool = false) {
        isPreviewForcedHeaderFocus = forcePreviewVisualFocus
        shouldPreferSearchBarFocus = true
        shouldFocusSearchBarOnAppear = true
    }

    func resignHeaderFocusPreference() {
        isPreviewForcedHeaderFocus = false
        shouldPreferSearchBarFocus = false
        shouldFocusSearchBarOnAppear = false
        isSearchHeaderFocused = false
        topEscapeSentinel.isEscapeArmed = false
        NativeTVSearchChromeStyler.styleSearchTextFields(in: searchController.searchBar, placeholderText: placeholderText, isHeaderFocused: false)
    }

    func focusSearchBar() {
        shouldPreferSearchBarFocus = true
        if view.window == nil { shouldFocusSearchBarOnAppear = true; return }
        if let focusSystem = UIFocusSystem.focusSystem(for: self) {
            focusSystem.requestFocusUpdate(to: self); focusSystem.updateFocusIfNeeded()
        } else {
            setNeedsFocusUpdate(); updateFocusIfNeeded()
        }
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(in: searchController.searchBar, placeholderText: placeholderText, isHeaderFocused: isSearchHeaderFocused)
        scheduleDeferredChromeStrip()
    }

    func updatePlaceholder(_ placeholder: String) {
        guard placeholder != placeholderText else { return }
        placeholderText = placeholder; searchController.searchBar.placeholder = placeholderText
        isSearchHeaderFocused = resolveCurrentHeaderFocusState()
        NativeTVSearchChromeStyler.styleSearchTextFields(in: searchController.searchBar, placeholderText: placeholderText, isHeaderFocused: isSearchHeaderFocused)
    }

    func stripSystemChromeAndDividers(force: Bool = false) {
        _ = force
        guard !isApplyingSearchChrome else { return }
        isApplyingSearchChrome = true
        defer { isApplyingSearchChrome = false }
        if view.backgroundColor != .clear { view.backgroundColor = .clear }
        guardSearchHeaderBoundsAndVisibility()
        NativeTVSearchChromeStyler.applySearchBarMarginsIfNeeded(to: searchController.searchBar)
        let containerWidth = max(view.bounds.width, 1200)
        let roots = collectStylingRoots()
        let excludedResultsView = searchController.searchResultsController?.viewIfLoaded
        var visited = Set<ObjectIdentifier>()
        for root in roots {
            NativeTVSearchChromeStyler.stripChromeRecursively(in: root, containerView: view, excluding: excludedResultsView, sentinel: topEscapeSentinel, containerWidth: containerWidth, visited: &visited)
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
                excluding: excludedResultsView,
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
                    excluding: excludedResultsView,
                    sentinel: topEscapeSentinel,
                    styledKeyCount: styledKeyCount,
                    visited: &planeVisited
                )
            }
        }
    }

    @discardableResult
    func measureHeaderContentHeight() -> CGFloat {
        guard view.window != nil, view.bounds.width > 100 else {
            return lastReportedHeaderHeight
        }
        var maxContentY: CGFloat = 0
        let bar = searchController.searchBar
        if !bar.isHidden, bar.alpha > 0.01, bar.bounds.height > 8 {
            let barRect = bar.convert(bar.bounds, to: view)
            if barRect.maxY > maxContentY {
                maxContentY = barRect.maxY
            }
        }
        var visited = Set<ObjectIdentifier>()
        var roots: [UIView] = [view]
        if let searchView = searchController.viewIfLoaded, searchView !== view {
            roots.append(searchView)
        }
        for root in roots {
            collectKeyboardContentMaxY(in: root, visited: &visited, maxContentY: &maxContentY, depth: 0)
        }
        let targetHeight = maxContentY > 0
            ? ObsidianSearchHeaderMetrics.clampedHeaderHeight(
                measuredContentHeight: maxContentY + ObsidianSearchHeaderMetrics.bottomBreathingRoom
            )
            : Self.defaultHeaderHeight
        if abs(targetHeight - lastReportedHeaderHeight) >= 2.0 {
            lastReportedHeaderHeight = targetHeight
            let callback = onMeasuredHeaderHeight
            Task { @MainActor in
                callback(targetHeight)
            }
        }
        return targetHeight
    }

    private func collectKeyboardContentMaxY(
        in node: UIView,
        visited: inout Set<ObjectIdentifier>,
        maxContentY: inout CGFloat,
        depth: Int
    ) {
        guard depth <= 8, visited.insert(ObjectIdentifier(node)).inserted else { return }
        if node === topEscapeSentinel || node.isHidden || node.alpha <= 0.01 { return }
        if let resultsView = searchController.searchResultsController?.viewIfLoaded,
           node === resultsView || node.isDescendant(of: resultsView) {
            return
        }
        let className = String(describing: type(of: node))
        let isInputContent = node is UITextField
            || node is UISearchBar
            || className.contains("Keyplane")
            || className.contains("Keyboard")
            || className.contains("SystemInput")
            || className.contains("Dictation")
        if isInputContent, node.bounds.height >= 24, node.bounds.height <= 260, node.bounds.width >= 80 {
            let rect = node.convert(node.bounds, to: view)
            if rect.minY >= -2, rect.maxY <= Self.maximumHeaderHeight + 40, rect.maxY > maxContentY {
                maxContentY = rect.maxY
            }
        }
        for subview in node.subviews {
            collectKeyboardContentMaxY(in: subview, visited: &visited, maxContentY: &maxContentY, depth: depth + 1)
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
        let excludedResults = searchController.searchResultsController
        for child in controller.children where child !== excludedResults {
            if let childView = child.viewIfLoaded {
                roots.append(childView)
            }
            collectChildRoots(from: child, into: &roots)
        }
    }

    func scheduleDeferredChromeStrip() {
        deferredStripTask?.cancel()
        deferredStripTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            self?.stripSystemChromeAndDividers(force: true)
            self?.measureHeaderContentHeight()
            for delayNs: UInt64 in [80_000_000, 300_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                self?.stripSystemChromeAndDividers(force: true)
                self?.measureHeaderContentHeight()
            }
        }
    }

    private func guardSearchHeaderBoundsAndVisibility() {
        let bar = searchController.searchBar
        if bar.isHidden { bar.isHidden = false }
        if bar.alpha < 0.99 { bar.alpha = 1.0 }
        if bar.transform.ty < -0.5 { bar.transform.ty = 0 }
        if bar.frame.origin.y < -0.5 { bar.frame.origin.y = 0 }
        var parentViews: [UIView] = [view]
        if let searchView = searchController.viewIfLoaded, searchView !== view {
            parentViews.append(searchView)
        }
        let resultsView = searchController.searchResultsController?.viewIfLoaded
        for parent in parentViews {
            for subview in parent.subviews where subview !== topEscapeSentinel {
                if let resultsView, subview === resultsView || resultsView.isDescendant(of: subview) {
                    continue
                }
                if subview.transform.ty < -0.5 { subview.transform.ty = 0 }
                if subview.frame.origin.y < -0.5 { subview.frame.origin.y = 0 }
            }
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

    func resolveCurrentHeaderFocusState() -> Bool {
        if let focusedItem = UIFocusSystem.focusSystem(for: self)?.focusedItem {
            if isEnvironmentInSearchHeader(focusedItem) {
                return true
            }
            return false
        }
        return isPreviewForcedHeaderFocus
    }

    func isEnvironmentInSearchHeader(_ candidate: any UIFocusEnvironment) -> Bool {
        let excludedResults = searchController.searchResultsController
        let excludedResultsView = excludedResults?.viewIfLoaded
        var current: (any UIFocusEnvironment)? = candidate
        for _ in 0..<32 {
            guard let env = current else { return false }
            let ref = env as AnyObject
            if ref === topEscapeSentinel
                || (excludedResults != nil && ref === excludedResults)
                || (excludedResultsView != nil && ref === excludedResultsView) {
                return false
            }
            if let envView = env as? UIView {
                if envView === topEscapeSentinel {
                    return false
                }
                if let excludedResultsView,
                   envView === excludedResultsView || envView.isDescendant(of: excludedResultsView) {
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
}

@MainActor
private final class TopFocusEscapeSentinelView: UIView {
    var isEscapeArmed: Bool = false

    override var canBecomeFocused: Bool {
        isEscapeArmed
    }
}
#endif
