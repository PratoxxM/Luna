import SwiftUI

struct TopBarOverlayHostView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let navBarVisibility: LunaNavigationBarVisibility
    let searchViewModel: SearchViewModel
    let searchTopBarState: SearchTopBarCoordinationState
    @Binding var selectedTab: MainNavigationTab
    let isPlaybackActive: Bool
    var suppressesInitialDefaultFocus: Bool = false
    var isPreviewFocusDeferred: Bool = false
    let onClearColdHomeCardFocus: @MainActor () -> Void

    var body: some View {
        let hideTopBarForSearch = MainNavigationShell.shouldHideTopBarForSearch(
            selectedTab: selectedTab,
            trimmedSearchQuery: searchViewModel.trimmedQuery,
            isSearchFocusInResults: searchTopBarState.isFocusInResults,
            isTopBarFocused: navBarVisibility.isTopBarFocused,
            isSearchTopBarManuallyRevealed: searchTopBarState.isTopBarManuallyRevealed,
            isSearchScrolledDown: searchTopBarState.isResultsScrolledDown
        )
        let hideTopBar = navBarVisibility.isTopBarHidden || hideTopBarForSearch
        let showTopBarScrim = !hideTopBar && navBarVisibility.isActiveTabScrolledAwayFromTop
        let showScrolledTopVignette = hideTopBar && !navBarVisibility.isSubpageActive && !isPlaybackActive
        let isUpwardBridgeEnabled = !hideTopBar
            && !isPreviewFocusDeferred
            && selectedTab != .search
            && !navBarVisibility.isTopBarFocused
            && !navBarVisibility.isModalActive
            && !isPlaybackActive

        ZStack(alignment: .topLeading) {
            LunaScrollEdgeVignette(edge: .top, height: LunaScrollEdgeVignette.scrolledTopHeight)
                .opacity(showScrolledTopVignette ? 1 : 0)
                .animation(
                    LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion) ?? .linear(duration: 0.01),
                    value: showScrolledTopVignette
                )

            LinearGradient(
                stops: [
                    .init(color: LunaTheme.espressoBase.opacity(0.64), location: 0.0),
                    .init(color: LunaTheme.espressoBase.opacity(0.22), location: 0.55),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 146)
            .ignoresSafeArea(edges: [.top, .horizontal])
            .opacity(showTopBarScrim ? 1 : 0)
            .allowsHitTesting(false)
            .animation(
                LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion) ?? .linear(duration: 0.01),
                value: showTopBarScrim
            )

            LunaTopBarView(
                selectedTab: $selectedTab,
                focusRequestNonce: navBarVisibility.focusRequestNonce,
                isUpwardBridgeEnabled: isUpwardBridgeEnabled,
                suppressesInitialDefaultFocus: suppressesInitialDefaultFocus,
                onFocusPresenceChanged: { isFocused in
                    navBarVisibility.updateTopBarFocused(isFocused)
                    if isFocused {
                        onClearColdHomeCardFocus()
                    }
                },
                onRequestDownwardContentFocus: { tab in
                    onClearColdHomeCardFocus()
                    if tab == .search { searchTopBarState.clearManualReveal() }
                    navBarVisibility.requestContentEntryFocus(for: tab)
                }
            )
            .opacity(hideTopBar ? 0 : 1)
            .offset(y: (!reduceMotion && hideTopBar) ? -24 : 0)
            .allowsHitTesting(!hideTopBar)
            .disabled(hideTopBar || isPreviewFocusDeferred)
            .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: hideTopBar)
        }
    }
}

struct NavigationShellVisibilityBridgeModifier: ViewModifier {
    let navBarVisibility: LunaNavigationBarVisibility
    let searchTopBarState: SearchTopBarCoordinationState
    let selectedTab: MainNavigationTab
    let isPlaybackActive: Bool

    func body(content: Content) -> some View {
        let interceptMenu = navBarVisibility.shouldInterceptMenuPress(hasActivePlayback: isPlaybackActive)
        content
            .environment(\.lunaScrollToTopNonce, navBarVisibility.scrollToTopNonce)
            .environment(\.lunaContentEntryFocusNonce, navBarVisibility.contentEntryFocusNonce)
            .onExitCommand(perform: interceptMenu ? {
                if selectedTab == .search { searchTopBarState.revealTopBarForSearch() }
                navBarVisibility.handleMenuPressToRevealTopBar()
            } : nil)
    }
}
