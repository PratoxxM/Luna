import AVFoundation
import SwiftUI
import LunaEngine

enum MobileTab: String, CaseIterable, Identifiable {
    case home
    case browse
    case library
    case downloads
    case search
    case settings

    static let iPhoneTabs: [MobileTab] = [.home, .browse, .library, .downloads, .search]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Hjem"
        case .browse: return "Utforsk"
        case .library: return "Huskeliste"
        case .downloads: return "Nedlastinger"
        case .search: return "Søk"
        case .settings: return "Innstillinger"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .browse: return "square.grid.2x2"
        case .library: return "bookmark.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .search: return "magnifyingglass"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Where each tab has navigated to. iPhone tabs and the iPad sidebar share it, so rotating or
/// resizing the window keeps the open page.
struct MobileTabPaths: Equatable {
    private var paths: [MobileTab: [MobileRouteItem]] = [:]

    subscript(tab: MobileTab) -> [MobileRouteItem] {
        get { paths[tab] ?? [] }
        set { paths[tab] = newValue }
    }

    /// Tapping the tab that is already open goes back to its first page.
    mutating func select(_ tab: MobileTab, current: MobileTab) {
        if tab == current { paths[tab] = nil }
    }
}

enum MobilePlayerLaunchTarget: Identifiable {
    case online(PlaybackLaunchRequest)
    case offline(OfflineDownloadManifest)

    var id: String {
        switch self {
        case .online(let req): return "online:\(req.id)"
        case .offline(let manifest): return "offline:\(manifest.downloadId)"
        }
    }
}

struct MobileNavigationShell: View {
    @Bindable var session: AppSessionStore
    let playbackEngine: LunaPlaybackEngine
    let downloadManager: OfflineDownloadManager
    let progressQueue: OfflineProgressQueue
    let syncCoordinator: OfflineSyncCoordinator
    let onRetryConnection: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var selectedTab: MobileTab
    @State private var tabPaths = MobileTabPaths()
    @State private var showSettingsSheet = false
    @State private var activeOfflineManifest: OfflineDownloadManifest?
    @State private var pipCoordinator: MobilePiPCoordinator
    @State private var homeViewModel = HomeViewModel()
    @State private var moviesViewModel = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
    @State private var seriesViewModel = CatalogBrowseViewModel(mediaType: "series", isRootTab: true)
    @State private var libraryViewModel = LibraryViewModel()
    @State private var searchViewModel = SearchViewModel(isRootTab: true)
    @State private var routeClassification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
    @Environment(\.scenePhase) private var scenePhase

    init(
        session: AppSessionStore,
        playbackEngine: LunaPlaybackEngine,
        downloadManager: OfflineDownloadManager,
        progressQueue: OfflineProgressQueue,
        syncCoordinator: OfflineSyncCoordinator,
        onRetryConnection: @escaping () -> Void,
        initialTab: MobileTab = .home
    ) {
        self.session = session
        self.playbackEngine = playbackEngine
        self.downloadManager = downloadManager
        self.progressQueue = progressQueue
        self.syncCoordinator = syncCoordinator
        self.onRetryConnection = onRetryConnection
        _selectedTab = State(initialValue: initialTab)
        _pipCoordinator = State(initialValue: MobilePiPCoordinator(engine: playbackEngine))
    }

    private var activePlayerTarget: Binding<MobilePlayerLaunchTarget?> {
        Binding(
            get: {
                if let manifest = activeOfflineManifest {
                    return .offline(manifest)
                }
                if let req = session.activePlaybackTarget {
                    return .online(req)
                }
                return nil
            },
            set: { next in
                if next == nil {
                    activeOfflineManifest = nil
                    session.activePlaybackTarget = nil
                }
            }
        )
    }

    var body: some View {
        ZStack {
            MobileAmbientBackground()

            // Gate strictly on local paired credentials (`hasPairedCredentials`), never LAN reachability.
            if session.isPaired {
                VStack(spacing: 0) {
                    if !syncCoordinator.isServerReachable {
                        MobileOfflineBanner(
                            pendingSyncCount: progressQueue.pendingCount,
                            onRetry: onRetryConnection
                        )
                    }

                    Group {
                        if sizeClass == .regular {
                            iPadSplitShell
                        } else {
                            iPhoneTabShell
                        }
                    }
                    .tint(LunaTheme.champagneLight)
                }
                .background(
                    LunaPiPAnchorSurface(engine: playbackEngine)
                        .frame(width: 1, height: 1)
                        .opacity(0.001)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                )
            } else {
                MobilePairingView(session: session)
            }
        }
        .fullScreenCover(item: activePlayerTarget) { target in
            switch target {
            case .online(let request):
                MobilePlayerView(
                    request: request,
                    offlineManifest: nil,
                    session: session,
                    engine: playbackEngine,
                    pipCoordinator: pipCoordinator,
                    downloadManager: downloadManager,
                    progressQueue: progressQueue,
                    syncCoordinator: syncCoordinator,
                    onDismiss: {
                        session.activePlaybackTarget = nil
                    },
                    onRestoreFromPiP: { restoredTarget in
                        restoreTargetFromPiP(restoredTarget)
                    }
                )
                .interactiveDismissDisabled()
            case .offline(let manifest):
                MobilePlayerView(
                    request: nil,
                    offlineManifest: manifest,
                    session: session,
                    engine: playbackEngine,
                    pipCoordinator: pipCoordinator,
                    downloadManager: downloadManager,
                    progressQueue: progressQueue,
                    syncCoordinator: syncCoordinator,
                    onDismiss: {
                        activeOfflineManifest = nil
                    },
                    onRestoreFromPiP: { restoredTarget in
                        restoreTargetFromPiP(restoredTarget)
                    },
                    onPlayNextOffline: playNextOffline
                )
                .interactiveDismissDisabled()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, next in
            pipCoordinator.isAppInBackground = (next == .background)
        }
        .task(id: session.pendingHandoffPlaybackTarget?.id) {
            guard let pending = session.pendingHandoffPlaybackTarget else { return }
            pipCoordinator.stopAndFinalizeActivePiPIfNeeded(ifDifferentFrom: "online:\(pending.id)")
            if activeOfflineManifest != nil {
                activeOfflineManifest = nil
                try? await Task.sleep(nanoseconds: 250_000_000)
            } else if session.activePlaybackTarget != nil {
                session.activePlaybackTarget = nil
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            guard !Task.isCancelled else { return }
            session.core.promotePendingHandoffPlaybackTarget()
        }
        .sheet(isPresented: $showSettingsSheet) {
            NavigationStack {
                MobileSettingsView(
                    session: session,
                    routeClassification: $routeClassification,
                    downloadManager: downloadManager
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Ferdig") { showSettingsSheet = false }
                            .foregroundStyle(LunaTheme.champagneLight)
                    }
                }
            }
            .presentationBackground(LunaTheme.surfacePanel)
        }
        .onChange(of: sizeClass, initial: true) { _, next in
            // Narrow layouts have no settings tab; keep the page open as a sheet instead.
            if next == .compact, selectedTab == .settings {
                selectedTab = .home
                showSettingsSheet = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
            routeClassification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        }
    }

    /// The finished cover must be gone before the next one can be presented.
    private func playNextOffline(_ manifest: OfflineDownloadManifest) {
        activeOfflineManifest = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            activeOfflineManifest = manifest
        }
    }

    private func restoreTargetFromPiP(_ target: MobilePlayerLaunchTarget) {
        switch target {
        case .online(let request):
            activeOfflineManifest = nil
            session.activePlaybackTarget = request
        case .offline(let manifest):
            session.activePlaybackTarget = nil
            activeOfflineManifest = manifest
        }
    }

    private var playingDownloadIds: Set<String> {
        var ids = Set<String>()
        if let activeOfflineManifest { ids.insert(activeOfflineManifest.downloadId) }
        if case .offline(let manifest) = pipCoordinator.retainedTarget { ids.insert(manifest.downloadId) }
        return ids
    }

    private func path(for tab: MobileTab) -> Binding<[MobileRouteItem]> {
        Binding(get: { tabPaths[tab] }, set: { tabPaths[tab] = $0 })
    }

    private var iPhoneTabShell: some View {
        TabView(selection: $selectedTab) {
            ForEach(MobileTab.iPhoneTabs) { tab in
                NavigationStack(path: path(for: tab)) {
                    tabContent(for: tab)
                        .navigationDestination(for: MobileRouteItem.self) { item in
                            MobileDetailView(
                                mediaType: item.mediaType,
                                itemId: item.itemId,
                                initialTitle: item.title,
                                session: session,
                                downloadManager: downloadManager,
                                progressQueue: progressQueue,
                                onPlayOffline: { activeOfflineManifest = $0 }
                            )
                        }
                        .toolbar {
                            if tab == .home || tab == .downloads {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button {
                                        showSettingsSheet = true
                                    } label: {
                                        Image(systemName: "gearshape")
                                            .font(LunaTheme.Font.tabIcon)
                                            .foregroundStyle(LunaTheme.linenPrimary)
                                    }
                                }
                            }
                        }
                }
                .tabItem {
                    Label(tab.title, systemImage: tab.systemImage)
                }
                .tag(tab)
            }
        }
    }

    private var iPadSplitShell: some View {
        NavigationSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    MobileBrandMark()
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                    ForEach(MobileTab.allCases) { tab in
                        sidebarRow(tab)
                    }
                }
                .padding(.horizontal, 12)
            }
            .background(MobileAmbientBackground())
            .navigationTitle("Luna")
            .toolbar(removing: .title)
            .navigationSplitViewColumnWidth(240)
            .safeAreaInset(edge: .bottom) {
                if routeClassification.isWorthAnnouncing {
                    MobileAudioRouteBadge(classification: routeClassification)
                        .padding(.bottom, 12)
                }
            }
        } detail: {
            NavigationStack(path: path(for: selectedTab)) {
                tabContent(for: selectedTab)
                    .navigationDestination(for: MobileRouteItem.self) { item in
                        MobileDetailView(
                            mediaType: item.mediaType,
                            itemId: item.itemId,
                            initialTitle: item.title,
                            session: session,
                            downloadManager: downloadManager,
                            progressQueue: progressQueue,
                            onPlayOffline: { activeOfflineManifest = $0 }
                        )
                    }
            }
            .id(selectedTab)
        }
    }

    /// Plain buttons: a selectable `List` draws the system focus ring around its rows.
    private func sidebarRow(_ tab: MobileTab) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            tabPaths.select(tab, current: selectedTab)
            selectedTab = tab
        } label: {
            HStack(spacing: 12) {
                Image(systemName: tab.systemImage)
                    .frame(width: 24)
                Text(tab.title)
                Spacer(minLength: 0)
            }
            .font(LunaTheme.Font.tabTitle)
            .foregroundStyle(isSelected ? LunaTheme.champagneLight : LunaTheme.linenPrimary)
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? LunaTheme.emphasizedSelectedPillFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func tabContent(for tab: MobileTab) -> some View {
        switch tab {
        case .home:
            MobileHomeView(
                session: session,
                viewModel: homeViewModel,
                routeClassification: routeClassification,
                downloadManager: downloadManager,
                progressQueue: progressQueue,
                syncCoordinator: syncCoordinator,
                onOpenDownloads: { selectedTab = .downloads },
                onPlayOffline: { activeOfflineManifest = $0 }
            )
        case .browse:
            MobileBrowseView(
                session: session,
                moviesViewModel: moviesViewModel,
                seriesViewModel: seriesViewModel
            )
        case .library:
            MobileLibraryView(session: session, viewModel: libraryViewModel)
        case .downloads:
            MobileDownloadsView(
                session: session,
                downloadManager: downloadManager,
                progressQueue: progressQueue,
                syncCoordinator: syncCoordinator,
                playingDownloadIds: { playingDownloadIds },
                onPlayOffline: { activeOfflineManifest = $0 }
            )
        case .search:
            MobileSearchView(session: session, viewModel: searchViewModel)
        case .settings:
            MobileSettingsView(
                session: session,
                routeClassification: $routeClassification,
                downloadManager: downloadManager
            )
        }
    }
}

private struct MobileDetailStreamPrewarmer: DetailStreamPrewarming {
    func registerStreamSecret(_ secret: String) {
        _ = LunaEngineSecurity.registerSecret(secret)
    }

    func unregisterStreamSecret(_ secret: String) {
        LunaEngineSecurity.unregisterSecret(secret)
    }

    func prewarmIfNeeded(url: URL, httpHeaders: [String: String], byteBudget: Int) async {
        if !LunaPrewarmService.isPrewarmed(url: url) {
            _ = await LunaPrewarmService.prewarm(
                url: url,
                httpHeaders: httpHeaders,
                byteBudget: byteBudget
            )
        }
    }

    func discardPrewarmedSources() {
        LunaPrewarmService.discardPrewarmedSources()
    }
}

extension AppSessionStore: MediaDetailSessionContext {
    var keepDisplayModeInMenuAfterPlayback: Bool { false }

    var detailStreamPrewarmer: any DetailStreamPrewarming {
        MobileDetailStreamPrewarmer()
    }

    func handleDetailDisappear(isLaunchingPlayback: Bool, isShowingSourcePicker: Bool) {
        PlayerAudioSessionCoordinator.shared.handleDetailDisappear(
            isLaunchingPlayback: isLaunchingPlayback,
            isShowingSourcePicker: isShowingSourcePicker,
            keepDisplayModeInMenu: false
        )
    }
}
