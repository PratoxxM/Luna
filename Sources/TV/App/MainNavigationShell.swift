import AVFoundation
import SwiftUI
import UIKit
import LunaEngine

struct MainNavigationShell: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var navBarVisibility: LunaNavigationBarVisibility

    let playbackEngine: LunaPlaybackEngine
    let previewConfiguration: PreviewLaunchConfiguration?
    @State private var selectedTab: MainNavigationTab
    @State private var lastBootstrapRefreshAt: Date = .distantPast
    @State private var bootstrapRefreshNonce: Int = 0
    @State private var allowColdHomeCardFocus: Bool
    @State private var isTopBarPreviewFocusDeferred: Bool
    @State private var capabilitySettleTask: Task<Void, Never>?
    @State private var playerExitVeilOpacity: Double = 0.0
    @State private var playerExitVeilTask: Task<Void, Never>?

    @State private var homeViewModel: HomeViewModel
    @State private var moviesViewModel = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
    @State private var seriesViewModel = CatalogBrowseViewModel(mediaType: "series", isRootTab: true)
    @State private var libraryViewModel = LibraryViewModel()
    @State private var searchViewModel: SearchViewModel
    @State private var searchTopBarState = SearchTopBarCoordinationState()

    init(
        playbackEngine: LunaPlaybackEngine,
        previewConfiguration: PreviewLaunchConfiguration? = nil
    ) {
        self.playbackEngine = playbackEngine
        self.previewConfiguration = previewConfiguration
        let initialTab: MainNavigationTab
        switch previewConfiguration?.screen {
        case .catalog:
            initialTab = .movies
        case .catalogSeries, .details, .detailSeasons:
            initialTab = .series
        case .library:
            initialTab = .library
        case .search:
            initialTab = .search
        case .settings, .settingsSubtitles, .settingsAudio, .settingsDiagnostics:
            initialTab = .settings
        default:
            initialTab = .home
        }
        let vis = LunaNavigationBarVisibility()
        vis.syncActiveTab(initialTab)
        _navBarVisibility = State(initialValue: vis)
        _selectedTab = State(initialValue: initialTab)
        let shouldAllowColdFocus = (previewConfiguration == nil
            || previewConfiguration?.screen == .home
            || previewConfiguration?.screen == .homePoster)
            && previewConfiguration?.focusDirection != .up
        _allowColdHomeCardFocus = State(initialValue: shouldAllowColdFocus)
        let deferTopBarFocus = previewConfiguration != nil
            && previewConfiguration?.focusDirection != .up
            && (initialTab == .search || initialTab == .settings)
        _isTopBarPreviewFocusDeferred = State(initialValue: deferTopBarFocus)

        let defaults = UserDefaults.standard
        let initialHost = (previewConfiguration != nil)
            ? PreviewMockFixtures.previewHost
            : (defaults.string(forKey: SideloadSafeStorage.serverURLKey).flatMap { URL(string: $0)?.host })
        let initialRoom = (previewConfiguration != nil)
            ? PreviewMockFixtures.previewRoomName
            : (defaults.string(forKey: SideloadSafeStorage.roomNameKey) ?? "Stua")
        let initialProfile = (previewConfiguration != nil)
            ? PreviewMockFixtures.previewHardwareProfile
            : (defaults.string(forKey: SideloadSafeStorage.hardwareProfileKey) ?? HardwareProfilePreset.hdr10512.rawValue)
        _homeViewModel = State(
            initialValue: HomeViewModel(
                initialServerHost: initialHost,
                initialRoomName: initialRoom,
                initialHardwareProfile: initialProfile
            )
        )
        let initialSearchQuery = Self.initialPreviewSearchQuery(for: previewConfiguration)
        _searchViewModel = State(
            initialValue: SearchViewModel(
                initialQuery: initialSearchQuery,
                isRootTab: true
            )
        )
    }

    var body: some View {
        if let screen = previewConfiguration?.screen, screen.isPlayerScreen {
            let previewPanel: PlayerQuickPanelTab? = {
                switch screen {
                case .playerSource: return .source
                case .playerAudio: return .audio
                case .playerPicture: return .picture
                case .playerSubtitles: return .subtitles
                case .playerError, .playback503: return nil
                default: return nil
                }
            }()
            let previewError: String? = switch screen {
            case .playerError: "Kunne ikke lese svaret fra LunaCore akkurat nå."
            case .playback503: "Kildene svarer ikke akkurat nå. Prøv igjen om litt."
            default: nil
            }
            PlayerContainerView(
                engine: playbackEngine,
                comfort: sessionStore.comfort,
                initialRequest: PreviewMockFixtures.playerLaunchRequest(for: screen),
                isPreviewMode: true,
                previewScreenTarget: screen,
                previewFocusDirection: previewConfiguration?.focusDirection ?? .down,
                previewQuickPanel: previewPanel,
                previewFatalError: previewError,
                onDismiss: {}
            )
            .environment(\.lunaRoomAtmosphere, sessionStore.effectiveRoomAtmosphere)
            .environment(sessionStore)
            .environment(sessionStore.comfort)
            .preferredColorScheme(.dark)
        } else if previewConfiguration?.screen == .customRow {
            NavigationStack {
                CustomRowBrowseView(
                    title: "Nordisk spenning",
                    pathOrRowId: "/api/tv/v2/rows/custom%3Anordic-noir"
                )
            }
            .ignoresSafeArea()
            .environment(\.lunaSubpageVisibility, navBarVisibility.sink)
            .environment(\.lunaRoomAtmosphere, sessionStore.effectiveRoomAtmosphere)
            .environment(sessionStore.comfort)
        } else if previewConfiguration?.screen == .person {
            NavigationStack {
                CustomRowBrowseView(
                    title: PreviewMockFixtures.previewFeaturedPerson.name,
                    pathOrRowId: PreviewMockFixtures.previewFeaturedPerson.filmographyRowPath
                )
            }
            .ignoresSafeArea()
            .environment(\.lunaSubpageVisibility, navBarVisibility.sink)
            .environment(\.lunaRoomAtmosphere, sessionStore.effectiveRoomAtmosphere)
            .environment(sessionStore.comfort)
        } else if previewConfiguration?.screen == .details || previewConfiguration?.screen == .detailSeasons {
            NavigationStack {
                MediaDetailView(
                    mediaType: "series",
                    itemId: "series:tmdb:246810",
                    initialTitle: "Luksusfellen",
                    previewAutoOpenSheet: previewConfiguration?.screen == .detailSeasons ? .seasons : nil
                )
            }
            .ignoresSafeArea()
            .environment(\.lunaSubpageVisibility, navBarVisibility.sink)
            .environment(\.lunaRoomAtmosphere, sessionStore.effectiveRoomAtmosphere)
            .environment(sessionStore.comfort)
        } else if let screen = previewConfiguration?.screen,
                  let autoOpenSheet: PreviewDetailAutoOpenSheet? = {
                      switch screen {
                      case .detailMovie: return Optional<PreviewDetailAutoOpenSheet>.none
                      case .detailSourcePicker: return .sourcePicker
                      case .detailMore: return .more
                      case .detailOverview: return .overview
                      case .detailDelete: return .delete
                      default: return nil
                      }
                  }(),
                  screen == .detailMovie || autoOpenSheet != nil {
            NavigationStack {
                MediaDetailView(
                    mediaType: "movie",
                    itemId: "movie:tmdb:693134",
                    initialTitle: "Dune: Part Two",
                    previewAutoOpenSheet: autoOpenSheet
                )
            }
            .ignoresSafeArea()
            .environment(\.lunaSubpageVisibility, navBarVisibility.sink)
            .environment(\.lunaRoomAtmosphere, sessionStore.effectiveRoomAtmosphere)
            .environment(sessionStore.comfort)
        } else {
            mainTabbedShell
        }
    }

    nonisolated static func previewSettingsCategory(for screen: PreviewScreenTarget?) -> SettingsCategory {
        switch screen {
        case .settingsSubtitles: return .subtitles
        case .settingsAudio: return .advanced
        case .settingsDiagnostics: return .system
        case .settings, .none: return .audioAndVideo
        default: return .audioAndVideo
        }
    }

    nonisolated static func shouldHideTopBarForSearch(
        selectedTab: MainNavigationTab,
        trimmedSearchQuery: String,
        isSearchFocusInResults: Bool,
        isTopBarFocused: Bool,
        isSearchTopBarManuallyRevealed: Bool
    ) -> Bool {
        guard selectedTab == .search else { return false }
        if isTopBarFocused || isSearchTopBarManuallyRevealed { return false }
        return !trimmedSearchQuery.isEmpty || isSearchFocusInResults
    }

    nonisolated static func shouldSeedDuneSearchQuery(for config: PreviewLaunchConfiguration?) -> Bool {
        config?.screen == .search && config?.focusDirection != .select && config?.focusDirection != .left
    }

    nonisolated static func initialPreviewSearchQuery(for config: PreviewLaunchConfiguration?) -> String {
        guard config?.screen == .search else { return "" }
        switch config?.focusDirection {
        case .select: return ""
        case .left: return "Shrek"
        case .none, .up, .down, .right: return "Dune"
        }
    }

    private var previewSettingsCategory: SettingsCategory {
        Self.previewSettingsCategory(for: previewConfiguration?.screen)
    }

    private var mainTabbedShell: some View {
        @Bindable var sessionStore = sessionStore
        let isPlaybackActive = sessionStore.activePlaybackTarget != nil
        let focusPosterPreview = previewConfiguration?.screen == .homePoster

        let suppressesTopBarInitialFocus = previewConfiguration != nil
            && previewConfiguration?.focusDirection != .up
            && (selectedTab == .search || selectedTab == .settings)

        return ZStack(alignment: .topLeading) {
            TabView(selection: $selectedTab) {
                NavigationStack {
                    HomeView(
                        viewModel: homeViewModel,
                        isActiveTab: selectedTab == .home,
                        previewFocusPosterRow: focusPosterPreview,
                        allowInitialColdFocus: allowColdHomeCardFocus
                    )
                    .toolbar(.hidden, for: .tabBar)
                    .lunaNavigationContainerBackdrop(mode: .ambient(isPaused: isPlaybackActive))
                }
                .toolbar(.hidden, for: .tabBar)
                .tabItem {
                    Label(MainNavigationTab.home.title, systemImage: MainNavigationTab.home.systemImage)
                }
                .tag(MainNavigationTab.home)

                NavigationStack {
                    CatalogBrowseView(
                        viewModel: moviesViewModel,
                        mediaType: "movie",
                        initialGenre: nil,
                        isActiveTab: selectedTab == .movies,
                        isRootTab: true
                    )
                    .toolbar(.hidden, for: .tabBar)
                    .lunaNavigationContainerBackdrop(mode: .ambient(isPaused: isPlaybackActive))
                }
                .toolbar(.hidden, for: .tabBar)
                .tabItem {
                    Label(MainNavigationTab.movies.title, systemImage: MainNavigationTab.movies.systemImage)
                }
                .tag(MainNavigationTab.movies)

                NavigationStack {
                    CatalogBrowseView(
                        viewModel: seriesViewModel,
                        mediaType: "series",
                        initialGenre: nil,
                        isActiveTab: selectedTab == .series,
                        isRootTab: true
                    )
                    .toolbar(.hidden, for: .tabBar)
                    .lunaNavigationContainerBackdrop(mode: .ambient(isPaused: isPlaybackActive))
                }
                .toolbar(.hidden, for: .tabBar)
                .tabItem {
                    Label(MainNavigationTab.series.title, systemImage: MainNavigationTab.series.systemImage)
                }
                .tag(MainNavigationTab.series)

                NavigationStack {
                    LibraryHubView(
                        viewModel: libraryViewModel,
                        isActiveTab: selectedTab == .library
                    ) { targetTab in
                        selectedTab = targetTab
                    }
                    .toolbar(.hidden, for: .tabBar)
                    .lunaNavigationContainerBackdrop(mode: .ambient(isPaused: isPlaybackActive))
                }
                .toolbar(.hidden, for: .tabBar)
                .tabItem {
                    Label(MainNavigationTab.library.title, systemImage: MainNavigationTab.library.systemImage)
                }
                .tag(MainNavigationTab.library)

                NavigationStack {
                    SearchView(
                        viewModel: searchViewModel,
                        initialQuery: searchViewModel.initialQuery,
                        isRootTab: true,
                        isActiveTab: selectedTab == .search,
                        previewFocusSearchField: previewConfiguration?.screen == .search
                            && (previewConfiguration?.focusDirection == .select || previewConfiguration?.focusDirection == .left || previewConfiguration?.focusDirection == .right),
                        previewFocusFirstResult: previewConfiguration?.screen == .search && previewConfiguration?.focusDirection == .down,
                        onSearchResultsFocusChanged: { searchTopBarState.updateResultsFocus($0) },
                        onSearchRevealTopBar: { searchTopBarState.revealTopBarForSearch() },
                        onSearchQueryChanged: { searchTopBarState.handleQueryChanged(trimmedQuery: $0) }
                    )
                    .toolbar(.hidden, for: .tabBar)
                    .lunaNavigationContainerBackdrop(mode: .ambient(isPaused: isPlaybackActive))
                }
                .toolbar(.hidden, for: .tabBar)
                .tabItem {
                    Label(MainNavigationTab.search.title, systemImage: MainNavigationTab.search.systemImage)
                }
                .tag(MainNavigationTab.search)

                NavigationStack {
                    SettingsView(
                        initialCategory: previewSettingsCategory,
                        isActiveTab: selectedTab == .settings
                    )
                    .toolbar(.hidden, for: .tabBar)
                    .lunaNavigationContainerBackdrop(mode: .ambient(isPaused: isPlaybackActive))
                }
                .toolbar(.hidden, for: .tabBar)
                .tabItem {
                    Label(MainNavigationTab.settings.title, systemImage: MainNavigationTab.settings.systemImage)
                }
                .tag(MainNavigationTab.settings)
            }
            .ignoresSafeArea()
            .toolbar(.hidden, for: .tabBar)

            TopBarOverlayHostView(
                navBarVisibility: navBarVisibility,
                searchViewModel: searchViewModel,
                searchTopBarState: searchTopBarState,
                selectedTab: $selectedTab,
                isPlaybackActive: isPlaybackActive,
                suppressesInitialDefaultFocus: suppressesTopBarInitialFocus,
                isPreviewFocusDeferred: isTopBarPreviewFocusDeferred,
                onClearColdHomeCardFocus: {
                    if allowColdHomeCardFocus {
                        allowColdHomeCardFocus = false
                    }
                }
            )
            .zIndex(10)

            if playerExitVeilOpacity > 0.001 {
                LunaTheme.espressoBase
                    .opacity(playerExitVeilOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .zIndex(20)
            }
        }
        .environment(\.lunaSubpageVisibility, navBarVisibility.sink)
        .modifier(
            NavigationShellVisibilityBridgeModifier(
                navBarVisibility: navBarVisibility,
                searchTopBarState: searchTopBarState,
                selectedTab: selectedTab,
                isPlaybackActive: isPlaybackActive
            )
        )
        .environment(\.lunaRoomAtmosphere, sessionStore.effectiveRoomAtmosphere)
        .environment(\.lunaHandoffDismissNonce, sessionStore.handoffDismissNonce)
        .environment(sessionStore.comfort)
        .onAppear {
            navBarVisibility.syncActiveTab(selectedTab)
        }
        .onDisappear {
            capabilitySettleTask?.cancel()
            capabilitySettleTask = nil
            playerExitVeilTask?.cancel()
            playerExitVeilTask = nil
        }
        .onChange(of: selectedTab) { _, newTab in
            if allowColdHomeCardFocus {
                allowColdHomeCardFocus = false
            }
            searchTopBarState.resetForTabChange()
            navBarVisibility.syncActiveTab(newTab)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            DiskSWRStore.clearMemory()
            let tabsToUnload = TabMemoryEvictionPolicy.inactiveTabsToUnload(activeTab: selectedTab)
            if tabsToUnload.contains(.home) { homeViewModel.unloadForMemoryWarning() }
            if tabsToUnload.contains(.movies) { moviesViewModel.unloadForMemoryWarning() }
            if tabsToUnload.contains(.series) { seriesViewModel.unloadForMemoryWarning() }
            if tabsToUnload.contains(.library) { libraryViewModel.unloadForMemoryWarning() }
            if tabsToUnload.contains(.search) { searchViewModel.unloadForMemoryWarning() }
        }
        .fullScreenCover(item: $sessionStore.activePlaybackTarget) { launchRequest in
            PlayerContainerView(
                engine: playbackEngine,
                comfort: sessionStore.comfort,
                initialRequest: launchRequest,
                onDismiss: {
                    sessionStore.activePlaybackTarget = nil
                }
            )
            .environment(\.lunaRoomAtmosphere, sessionStore.effectiveRoomAtmosphere)
            .environment(sessionStore)
            .environment(sessionStore.comfort)
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .onChange(of: sessionStore.activePlaybackTarget) { oldTarget, newTarget in
            if newTarget != nil {
                playerExitVeilTask?.cancel()
                playerExitVeilTask = nil
                playerExitVeilOpacity = 0.0
            } else if oldTarget != nil {
                playerExitVeilTask?.cancel()
                guard !reduceMotion else {
                    playerExitVeilOpacity = 0.0
                    return
                }
                playerExitVeilOpacity = 1.0
                playerExitVeilTask = Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    withAnimation(
                        .easeInOut(duration: PlaybackCurtainPresentationPolicy.curtainExitFadeDurationSeconds)
                    ) {
                        playerExitVeilOpacity = 0.0
                    }
                }
            }
        }
        .task {
            navBarVisibility.syncActiveTab(selectedTab)
            if previewConfiguration?.focusDirection == .up {
                searchTopBarState.revealTopBarForSearch()
                navBarVisibility.handleMenuPressToRevealTopBar()
            } else if isTopBarPreviewFocusDeferred {
                let targetTab = selectedTab
                let shouldRequestContentFocus = targetTab == .settings
                    || (targetTab == .search && (previewConfiguration?.focusDirection == .select || previewConfiguration?.focusDirection == .left || previewConfiguration?.focusDirection == .right))
                Task { @MainActor in
                    if shouldRequestContentFocus {
                        await Task.yield()
                        navBarVisibility.requestContentEntryFocus(for: targetTab)
                    }
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    guard !Task.isCancelled else { return }
                    isTopBarPreviewFocusDeferred = false
                    return
                }
            }
            if previewConfiguration == nil {
                sessionStore.setAppForegroundActive(scenePhase == .active)
            }
            if sessionStore.activePlaybackTarget == nil {
                PlayerAudioSessionCoordinator.shared.sampleMenuRefreshRateIfIdle(hasActivePlayback: false)
            }
            sessionStore.refreshDetectedDeviceCapabilities()
            await refreshBootstrapProfile()
        }
        .task(id: sessionStore.pendingHandoffPlaybackTarget?.id) {
            guard sessionStore.pendingHandoffPlaybackTarget != nil else { return }
            if sessionStore.activePlaybackTarget != nil {
                sessionStore.activePlaybackTarget = nil
                try? await Task.sleep(nanoseconds: 300_000_000)
            } else if navBarVisibility.isModalActive || navBarVisibility.isSubpageActive {
                try? await Task.sleep(nanoseconds: 220_000_000)
            }
            guard !Task.isCancelled else { return }
            sessionStore.promotePendingHandoffPlaybackTarget()
        }
        .task(id: bootstrapRefreshNonce) {
            guard bootstrapRefreshNonce > 0 else { return }
            await refreshBootstrapProfile()
        }
        .onChange(of: scenePhase) { oldPhase, phase in
            if previewConfiguration == nil {
                if phase == .background {
                    sessionStore.setAppForegroundActive(false)
                } else if phase == .active {
                    sessionStore.setAppForegroundActive(true)
                }
            }
            if phase != .active {
                capabilitySettleTask?.cancel()
                capabilitySettleTask = nil
            }
            if phase == .background {
                ArtworkPipeline.shared.handleSceneDidEnterBackground()
                if sessionStore.activePlaybackTarget == nil {
                    LunaPrewarmService.discardPrewarmedSources()
                    LunaPrewarmService.discardRetainedSessionCache()
                }
            }
            if PlayerAudioSessionCoordinator.shouldResetHeldDisplayCriteriaOnScenePhase(
                isBackgroundScene: phase == .background,
                hasActivePlayback: sessionStore.activePlaybackTarget != nil,
                engineState: playbackEngine.state
            ) {
                PlayerAudioSessionCoordinator.shared.flushDeferredDisplayCriteriaResetIfIdle(engine: playbackEngine)
            }
            if phase != .active {
                return
            }
            ArtworkPipeline.shared.handleSceneDidBecomeActive()
            sessionStore.refreshDetectedDeviceCapabilities()
            if LunaPlaybackEngine.displayCapabilities.supportsHDR == false {
                capabilitySettleTask?.cancel()
                capabilitySettleTask = Task {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled, sessionStore.isAppForegroundActive else { return }
                    sessionStore.refreshDetectedDeviceCapabilities(forceSync: true)
                }
            }
            guard sessionStore.activePlaybackTarget == nil else {
                return
            }
            PlayerAudioSessionCoordinator.shared.sampleMenuRefreshRateIfIdle(hasActivePlayback: false)
            let minInterval: TimeInterval = (oldPhase == .background) ? 3 : 30
            guard Date().timeIntervalSince(lastBootstrapRefreshAt) >= minInterval else {
                return
            }
            bootstrapRefreshNonce &+= 1
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in
            guard scenePhase == .active else { return }
            sessionStore.refreshDetectedDeviceCapabilities()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.renderingCapabilitiesChangeNotification).receive(on: DispatchQueue.main)) { _ in
            guard scenePhase == .active else { return }
            sessionStore.refreshDetectedDeviceCapabilities()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.modeDidChangeNotification).receive(on: DispatchQueue.main)) { _ in
            guard scenePhase == .active else { return }
            sessionStore.refreshDetectedDeviceCapabilities()
        }
        .onChange(of: sessionStore.comfort.roomProfileLock) { _, _ in
            sessionStore.refreshDetectedDeviceCapabilities()
        }
        .onChange(of: sessionStore.comfort.menuDisplayMode) { _, mode in
            guard sessionStore.activePlaybackTarget == nil else { return }
            let supportsDV = LunaPlaybackEngine.displayCapabilities.supportsDolbyVision
            switch mode.effectiveMode(supportsDolbyVision: supportsDV) {
            case .sdr60Hz:
                PlayerAudioSessionCoordinator.shared.flushDeferredDisplayCriteriaResetIfIdle(engine: playbackEngine)
            case .dolbyVision60Hz:
                PlayerAudioSessionCoordinator.shared.applyMenu60HzCriteriaForMode(
                    mode,
                    outgoingVideoFormat: .dolbyVision,
                    supportsDolbyVision: supportsDV
                )
                PlayerAudioSessionCoordinator.shared.holdDisplayCriteriaUntilBackground(engine: playbackEngine)
            case .preserveHDR60HzQMS, .preserveExactMatch:
                break
            }
        }
    }

    private func refreshBootstrapProfile() async {
        guard sessionStore.isPaired else { return }
        lastBootstrapRefreshAt = Date()
        await sessionStore.refreshProfileFromServer()
    }
}

private struct TopBarOverlayHostView: View {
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
            isSearchTopBarManuallyRevealed: searchTopBarState.isTopBarManuallyRevealed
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

private struct NavigationShellVisibilityBridgeModifier: ViewModifier {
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
