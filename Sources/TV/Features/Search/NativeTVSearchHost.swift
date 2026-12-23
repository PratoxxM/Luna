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
#endif
