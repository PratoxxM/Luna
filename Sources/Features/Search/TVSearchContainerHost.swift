#if os(tvOS)
import SwiftUI
import UIKit

@MainActor
struct TVSearchContainerHost<ResultsContent: View>: UIViewControllerRepresentable {
    @Binding var query: String
    let placeholder: String
    let isRootTab: Bool
    let isActiveTab: Bool
    let isTopBarOverlayVisible: Bool
    let focusSearchFieldNonce: Int
    let onRevealTopBar: @MainActor () -> Void
    let onMenuRevealTopBar: @MainActor () -> Void
    let onSuppressMenuReveal: @MainActor () -> Void
    let onSubmit: @MainActor () -> Void
    @ViewBuilder let resultsContent: () -> ResultsContent

    init(
        query: Binding<String>,
        placeholder: String,
        isRootTab: Bool,
        isActiveTab: Bool,
        isTopBarOverlayVisible: Bool = false,
        focusSearchFieldNonce: Int,
        onRevealTopBar: @escaping @MainActor () -> Void,
        onMenuRevealTopBar: @escaping @MainActor () -> Void,
        onSuppressMenuReveal: @escaping @MainActor () -> Void,
        onSubmit: @escaping @MainActor () -> Void,
        @ViewBuilder resultsContent: @escaping () -> ResultsContent
    ) {
        self._query = query
        self.placeholder = placeholder
        self.isRootTab = isRootTab
        self.isActiveTab = isActiveTab
        self.isTopBarOverlayVisible = isTopBarOverlayVisible
        self.focusSearchFieldNonce = focusSearchFieldNonce
        self.onRevealTopBar = onRevealTopBar
        self.onMenuRevealTopBar = onMenuRevealTopBar
        self.onSuppressMenuReveal = onSuppressMenuReveal
        self.onSubmit = onSubmit
        self.resultsContent = resultsContent
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> TVSearchHostViewController<ResultsContent> {
        let coordinator = context.coordinator
        let resultsVC = UIHostingController(rootView: resultsContent())
        resultsVC.edgesForExtendedLayout = []
        resultsVC.overrideUserInterfaceStyle = .dark
        resultsVC.view.backgroundColor = .clear
        resultsVC.view.isOpaque = false
        resultsVC.view.insetsLayoutMarginsFromSafeArea = true

        let searchController = UISearchController(searchResultsController: resultsVC)
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchResultsUpdater = coordinator
        searchController.searchBar.placeholder = placeholder
        searchController.searchBar.barStyle = .black
        searchController.searchBar.searchBarStyle = .minimal
        searchController.searchBar.tintColor = TVSearchHostViewController<ResultsContent>.lampelysAmber
        searchController.searchBar.autocorrectionType = .no
        searchController.searchBar.spellCheckingType = .no
        searchController.searchBar.autocapitalizationType = .none
        searchController.searchBar.returnKeyType = .search
        searchController.searchBar.keyboardAppearance = .dark
        searchController.searchBar.overrideUserInterfaceStyle = .dark
        searchController.searchBar.delegate = coordinator

        let containerVC = UISearchContainerViewController(searchController: searchController)
        containerVC.overrideUserInterfaceStyle = .dark
        containerVC.view.backgroundColor = .clear
        containerVC.view.isOpaque = false

        let hostVC = TVSearchHostViewController(
            searchContainerVC: containerVC,
            resultsHostingVC: resultsVC
        )
        hostVC.syncInitialState(query: query, coordinator: coordinator)
        hostVC.isRootTab = isRootTab
        hostVC.isActiveTab = isActiveTab
        hostVC.isTopBarOverlayVisible = isTopBarOverlayVisible
        hostVC.onRevealTopBar = onRevealTopBar
        hostVC.onMenuRevealTopBar = onMenuRevealTopBar
        hostVC.onSuppressMenuReveal = onSuppressMenuReveal
        coordinator.hostVC = hostVC
        return hostVC
    }

    func updateUIViewController(_ uiViewController: TVSearchHostViewController<ResultsContent>, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        uiViewController.resultsHostingVC.rootView = resultsContent()
        uiViewController.isRootTab = isRootTab
        uiViewController.isActiveTab = isActiveTab
        if uiViewController.isTopBarOverlayVisible != isTopBarOverlayVisible {
            uiViewController.isTopBarOverlayVisible = isTopBarOverlayVisible
        }
        uiViewController.onRevealTopBar = onRevealTopBar
        uiViewController.onMenuRevealTopBar = onMenuRevealTopBar
        uiViewController.onSuppressMenuReveal = onSuppressMenuReveal
        uiViewController.syncSearchBarState(
            query: query,
            placeholder: placeholder,
            coordinator: coordinator
        )

        if focusSearchFieldNonce != coordinator.appliedFocusSearchFieldNonce {
            coordinator.appliedFocusSearchFieldNonce = focusSearchFieldNonce
            if focusSearchFieldNonce > 0 {
                uiViewController.requestSearchBarFocus()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UISearchResultsUpdating, UISearchBarDelegate {
        var parent: TVSearchContainerHost
        weak var hostVC: TVSearchHostViewController<ResultsContent>?
        var isSyncingFromSwiftUI: Bool = false
        var appliedFocusSearchFieldNonce: Int = 0

        init(parent: TVSearchContainerHost) {
            self.parent = parent
        }

        func updateSearchResults(for searchController: UISearchController) {
            searchController.searchResultsController?.view.isHidden = false
            guard !isSyncingFromSwiftUI,
                  let hostVC,
                  hostVC.hasCompletedPostAppearSync,
                  !searchController.isBeingPresented else {
                return
            }
            let updatedText = searchController.searchBar.text ?? ""
            if updatedText.isEmpty && !parent.query.isEmpty && hostVC.shouldProtectInitialSeededQuery {
                hostVC.reapplySearchBarTextIfNeeded()
                return
            }
            forwardUserEditedText(updatedText)
        }

        func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
            forwardUserEditedText(searchText)
        }

        func forwardUserEditedText(_ updatedText: String) {
            guard !isSyncingFromSwiftUI,
                  let hostVC,
                  hostVC.viewIfLoaded?.window != nil,
                  !hostVC.isBeingDismissed,
                  !hostVC.isMovingFromParent else {
                return
            }
            hostVC.acceptUserEditedQuery(updatedText)
            if updatedText != parent.query {
                parent.query = updatedText
            }
        }

        func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
            if let hostVC,
               hostVC.isViewVisible,
               hostVC.viewIfLoaded?.window != nil,
               !hostVC.isBeingDismissed,
               !hostVC.isMovingFromParent {
                let updatedText = searchBar.text ?? ""
                if updatedText != parent.query {
                    parent.query = updatedText
                }
            }
            parent.onSubmit()
        }
    }
}

@MainActor
final class TVSearchHostViewController<ResultsContent: View>: UIViewController, UIGestureRecognizerDelegate {
    static var topBarOverlayOffset: CGFloat { 112 }
    static var lampelysWarmWhite: UIColor { UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 1.0) }
    static var lampelysAmber: UIColor { UIColor(red: 0.878, green: 0.659, blue: 0.329, alpha: 1.0) }
    static var lampelysPlaceholder: UIColor { UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 0.45) }

    let searchContainerVC: UISearchContainerViewController
    let resultsHostingVC: UIHostingController<ResultsContent>

    var isRootTab: Bool = true { didSet { updateTopEscapeBridgeState() } }
    var isActiveTab: Bool = true {
        didSet {
            if !isActiveTab { isTopBarRevealed = false }
            updateTopEscapeBridgeState()
        }
    }
    var isTopBarOverlayVisible: Bool = false {
        didSet {
            if !isTopBarOverlayVisible { isTopBarRevealed = false }
            applyTopBarOverlayState()
            updateTopEscapeBridgeState()
        }
    }
    private(set) var searchContainerTopConstraint: NSLayoutConstraint?

    var currentSearchContainerTopConstant: CGFloat { searchContainerTopConstraint?.constant ?? 0 }
    var currentSearchBarAlpha: CGFloat { searchContainerVC.searchController.searchBar.alpha }
    var isTopEscapeBridgeEnabled: Bool { topEscapeBridge.isBridgeEnabled }
    var onRevealTopBar: (@MainActor () -> Void)? {
        didSet {
            topEscapeBridge.onRedirect = { [weak self] in self?.triggerTopBarRevealFromEscapeBridge() }
        }
    }
    var onMenuRevealTopBar: (@MainActor () -> Void)?
    var onSuppressMenuReveal: (@MainActor () -> Void)?
    private(set) var isViewVisible: Bool = false
    private(set) var hasCompletedPostAppearSync: Bool = false
    private(set) var isTopBarRevealed: Bool = false { didSet { updateTopEscapeBridgeState() } }

    private let topEscapeBridge = TopBarEscapeBridgeUIView()
    private var menuGestureRecognizer: UITapGestureRecognizer?
    private var pendingFocusSearchField: Bool = false
    private var isInitialMountSuppressed: Bool = true
    private var initialMountResetTask: Task<Void, Never>?
    private var postAppearSyncTask: Task<Void, Never>?
    private var latestExpectedQuery: String = ""
    private var latestPlaceholder: String = ""
    private var hasReceivedUserEdit: Bool = false
    private var initialSeedProtectionUntil: Date = .distantPast
    private weak var activeCoordinator: AnyObject?
    private var focusSuppressResetTask: Task<Void, Never>?
    private var didObserveDictationOnMenuPressBegan: Bool = false

    var shouldProtectInitialSeededQuery: Bool {
        !hasReceivedUserEdit && Date() < initialSeedProtectionUntil
    }

    init(
        searchContainerVC: UISearchContainerViewController,
        resultsHostingVC: UIHostingController<ResultsContent>
    ) {
        self.searchContainerVC = searchContainerVC
        self.resultsHostingVC = resultsHostingVC
        super.init(nibName: nil, bundle: nil)
        self.definesPresentationContext = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        definesPresentationContext = true
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .clear
        view.isOpaque = false

        topEscapeBridge.translatesAutoresizingMaskIntoConstraints = false
        topEscapeBridge.onRedirect = { [weak self] in
            self?.triggerTopBarRevealFromEscapeBridge()
        }
        topEscapeBridge.onNonUpwardFocusRecovery = { [weak self] in
            guard let self else { return }
            self.setNeedsFocusUpdate()
            self.updateFocusIfNeeded()
        }
        view.addSubview(topEscapeBridge)

        addChild(searchContainerVC)
        searchContainerVC.view.translatesAutoresizingMaskIntoConstraints = false
        searchContainerVC.view.backgroundColor = .clear
        searchContainerVC.view.isOpaque = false
        view.addSubview(searchContainerVC.view)
        searchContainerVC.didMove(toParent: self)

        let topConstraint = searchContainerVC.view.topAnchor.constraint(
            equalTo: topEscapeBridge.bottomAnchor,
            constant: isTopBarOverlayVisible ? Self.topBarOverlayOffset : 0
        )
        searchContainerTopConstraint = topConstraint

        NSLayoutConstraint.activate([
            topEscapeBridge.topAnchor.constraint(equalTo: view.topAnchor),
            topEscapeBridge.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topEscapeBridge.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topEscapeBridge.heightAnchor.constraint(equalToConstant: 2),

            topConstraint,
            searchContainerVC.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchContainerVC.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            searchContainerVC.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        installMenuGestureRecognizer()
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleSearchBarTextFieldDidChange(_:)),
            name: UITextField.textDidChangeNotification, object: nil
        )
        applyTopBarOverlayState()
        updateTopEscapeBridgeState()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        resultsHostingVC.view.isHidden = false
        applySearchBarTextFieldStyling()
        if hasCompletedPostAppearSync {
            reapplySearchBarTextIfNeeded()
        } else if view.window != nil {
            schedulePostAppearPresentationAndSync()
        }
        scheduleInitialMountSuppressionReleaseIfNeeded()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isViewVisible = true
        resultsHostingVC.view.isHidden = false
        applySearchBarTextFieldStyling()
        scheduleInitialMountSuppressionReleaseIfNeeded()
        schedulePostAppearPresentationAndSync()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if resultsHostingVC.view.isHidden {
            resultsHostingVC.view.isHidden = false
        }
        applySearchBarTextFieldStyling()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isViewVisible = false
        postAppearSyncTask?.cancel()
        postAppearSyncTask = nil
        initialMountResetTask?.cancel()
        initialMountResetTask = nil
        focusSuppressResetTask?.cancel()
        focusSuppressResetTask = nil
    }

    private func schedulePostAppearPresentationAndSync() {
        postAppearSyncTask?.cancel()
        postAppearSyncTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self, self.viewIfLoaded?.window != nil else { return }
            for _ in 0..<10 {
                if self.searchContainerVC.searchController.viewIfLoaded?.window != nil {
                    break
                }
                try? await Task.sleep(nanoseconds: 8_000_000)
                guard !Task.isCancelled, self.viewIfLoaded?.window != nil else { return }
            }
            if self.searchContainerVC.searchController.viewIfLoaded?.window == nil,
               self.searchContainerVC.viewIfLoaded?.window != nil,
               !self.searchContainerVC.searchController.isBeingPresented {
                self.searchContainerVC.searchController.isActive = true
                await Task.yield()
                guard !Task.isCancelled, self.viewIfLoaded?.window != nil else { return }
            }
            self.hasCompletedPostAppearSync = true
            if !self.latestExpectedQuery.isEmpty && !self.hasReceivedUserEdit {
                self.initialSeedProtectionUntil = Date().addingTimeInterval(0.35)
            }
            self.reapplySearchBarTextIfNeeded()
            self.applySearchBarTextFieldStyling()
            self.resultsHostingVC.view.isHidden = false
            self.postAppearSyncTask = nil
            if self.pendingFocusSearchField {
                self.setNeedsFocusUpdate()
                self.updateFocusIfNeeded()
            }
        }
    }

    private func scheduleInitialMountSuppressionReleaseIfNeeded() {
        guard isInitialMountSuppressed, initialMountResetTask == nil else { return }
        initialMountResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000)
            guard !Task.isCancelled, let self else { return }
            self.initialMountResetTask = nil
            if self.isInitialMountSuppressed {
                self.isInitialMountSuppressed = false
                self.updateTopEscapeBridgeState()
            }
        }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if pendingFocusSearchField {
            return [searchContainerVC.searchController.searchBar, searchContainerVC]
        }
        return [searchContainerVC]
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if let nextView = context.nextFocusedView {
            if nextView !== topEscapeBridge, isInitialMountSuppressed {
                initialMountResetTask?.cancel()
                initialMountResetTask = nil
                isInitialMountSuppressed = false
                updateTopEscapeBridgeState()
            }
            if isActiveTab, nextView !== topEscapeBridge, let resultsView = resultsHostingVC.viewIfLoaded, nextView.isDescendant(of: resultsView) {
                isTopBarRevealed = false
            }
            if pendingFocusSearchField {
                pendingFocusSearchField = false
                topEscapeBridge.isSuppressingFocus = false
                focusSuppressResetTask?.cancel()
                focusSuppressResetTask = nil
            }
        }
    }

    func triggerTopBarRevealFromEscapeBridge() {
        isTopBarRevealed = true
        onRevealTopBar?()
    }

    func syncInitialState(
        query: String,
        coordinator: TVSearchContainerHost<ResultsContent>.Coordinator
    ) {
        activeCoordinator = coordinator
        latestExpectedQuery = query
    }

    func syncSearchBarState(
        query: String,
        placeholder: String,
        coordinator: TVSearchContainerHost<ResultsContent>.Coordinator
    ) {
        activeCoordinator = coordinator
        latestExpectedQuery = query
        latestPlaceholder = placeholder
        let searchBar = searchContainerVC.searchController.searchBar
        if searchBar.placeholder != placeholder {
            searchBar.placeholder = placeholder
        }
        applySearchBarTextFieldStyling()
        guard hasCompletedPostAppearSync else { return }
        if (searchBar.text ?? "") != query {
            coordinator.isSyncingFromSwiftUI = true
            searchBar.text = query
            coordinator.isSyncingFromSwiftUI = false
        }
    }

    func requestSearchBarFocus() {
        isTopBarRevealed = false
        pendingFocusSearchField = true
        topEscapeBridge.isSuppressingFocus = true
        focusSuppressResetTask?.cancel()
        focusSuppressResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self else { return }
            self.pendingFocusSearchField = false
            self.topEscapeBridge.isSuppressingFocus = false
            self.focusSuppressResetTask = nil
        }
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    func acceptUserEditedQuery(_ text: String) {
        hasReceivedUserEdit = true
        latestExpectedQuery = text
        if !text.isEmpty && searchContainerVC.searchController.searchBar.alpha < 1 {
            searchContainerVC.searchController.searchBar.alpha = 1
        }
        applySearchBarTextFieldStyling()
    }

    func applySearchBarTextFieldStyling() {
        let searchBar = searchContainerVC.searchController.searchBar
        guard let tf = Self.findFirstTextField(in: searchBar) else { return }
        tf.overrideUserInterfaceStyle = .dark
        tf.textColor = Self.lampelysWarmWhite
        tf.tintColor = Self.lampelysAmber
        let ph = latestPlaceholder.isEmpty ? (searchBar.placeholder ?? "") : latestPlaceholder
        if !ph.isEmpty && tf.attributedPlaceholder?.string != ph {
            tf.attributedPlaceholder = NSAttributedString(
                string: ph,
                attributes: [.foregroundColor: Self.lampelysPlaceholder]
            )
        }
    }

    func reapplySearchBarTextIfNeeded() {
        let searchBar = searchContainerVC.searchController.searchBar
        guard (searchBar.text ?? "") != latestExpectedQuery else { return }
        if let coordinator = activeCoordinator as? TVSearchContainerHost<ResultsContent>.Coordinator {
            coordinator.isSyncingFromSwiftUI = true
            searchBar.text = latestExpectedQuery
            coordinator.isSyncingFromSwiftUI = false
        } else {
            searchBar.text = latestExpectedQuery
        }
    }

    @objc private func handleSearchBarTextFieldDidChange(_ notification: Notification) {
        guard let tf = notification.object as? UITextField,
              tf.isDescendant(of: searchContainerVC.searchController.searchBar),
              let coordinator = activeCoordinator as? TVSearchContainerHost<ResultsContent>.Coordinator else {
            return
        }
        coordinator.forwardUserEditedText(tf.text ?? "")
    }

    private func applyTopBarOverlayState() {
        searchContainerTopConstraint?.constant = isTopBarOverlayVisible ? Self.topBarOverlayOffset : 0
        searchContainerVC.searchController.searchBar.alpha = isTopBarOverlayVisible ? 0 : 1
        if isViewLoaded {
            view.setNeedsLayout()
            if view.window != nil {
                view.layoutIfNeeded()
            }
        }
    }

    private func updateTopEscapeBridgeState() {
        topEscapeBridge.isBridgeEnabled = isRootTab && isActiveTab && !isTopBarRevealed && !isTopBarOverlayVisible && !isInitialMountSuppressed
    }

    private func installMenuGestureRecognizer() {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleMenuTap(_:)))
        recognizer.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        view.addGestureRecognizer(recognizer)
        menuGestureRecognizer = recognizer
    }

    private static func findFirstTextField(in root: UIView) -> UITextField? {
        if let tf = root as? UITextField { return tf }
        for subview in root.subviews {
            if let found = findFirstTextField(in: subview) { return found }
        }
        return nil
    }

    private var isDictationActive: Bool {
        guard let textField = Self.findFirstTextField(in: searchContainerVC.searchController.searchBar) else { return false }
        if textField.markedTextRange != nil { return true }
        return textField.textInputMode?.primaryLanguage?.lowercased().contains("dictation") == true
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) {
            let dictating = isDictationActive
            didObserveDictationOnMenuPressBegan = dictating
            if dictating && isRootTab && isActiveTab && !isTopBarRevealed { onSuppressMenuReveal?() }
        }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesEnded(presses, with: event)
        if presses.contains(where: { $0.type == .menu }) { didObserveDictationOnMenuPressBegan = false }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesCancelled(presses, with: event)
        if presses.contains(where: { $0.type == .menu }) { didObserveDictationOnMenuPressBegan = false }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === menuGestureRecognizer else { return true }
        if isRootTab && isActiveTab && !isTopBarRevealed && (isDictationActive || didObserveDictationOnMenuPressBegan) {
            onSuppressMenuReveal?()
            return false
        }
        return isRootTab && isActiveTab && !isTopBarRevealed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === menuGestureRecognizer else { return false }
        return otherGestureRecognizer.allowedPressTypes.contains(NSNumber(value: UIPress.PressType.menu.rawValue))
    }

    @objc private func handleMenuTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, isRootTab, isActiveTab, !isTopBarRevealed,
              !isDictationActive, !didObserveDictationOnMenuPressBegan else { return }
        isTopBarRevealed = true
        onMenuRevealTopBar?()
    }
}

@MainActor
private final class TopBarEscapeBridgeUIView: UIView {
    var isBridgeEnabled: Bool = false
    var isSuppressingFocus: Bool = false
    var onRedirect: (() -> Void)?
    var onNonUpwardFocusRecovery: (() -> Void)?
    private var isBouncing: Bool = false
    private var redirectTask: Task<Void, Never>?
    private var cooldownTask: Task<Void, Never>?

    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear; isOpaque = false }
    required init?(coder: NSCoder) { super.init(coder: coder); backgroundColor = .clear; isOpaque = false }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            redirectTask?.cancel(); redirectTask = nil
            cooldownTask?.cancel(); cooldownTask = nil
            isBouncing = false
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
    override var canBecomeFocused: Bool { isBridgeEnabled && !isBouncing && !isSuppressingFocus }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard context.nextFocusedView === self else { return }
        let isUpwardEscape = context.focusHeading.contains(.up) && context.previouslyFocusedView != nil
        isBouncing = true
        redirectTask?.cancel(); cooldownTask?.cancel()
        if isUpwardEscape {
            redirectTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled else { return }
                self?.onRedirect?()
            }
            cooldownTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 140_000_000)
                guard !Task.isCancelled else { return }
                self?.isBouncing = false
            }
        } else {
            redirectTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self else { return }
                self.onNonUpwardFocusRecovery?()
                self.isBouncing = false
            }
        }
    }
}
#endif
