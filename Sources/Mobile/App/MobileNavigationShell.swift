import AVFoundation
import SwiftUI
import LunaEngine

enum MobileTab: String, CaseIterable, Identifiable {
    case home
    case browse
    case library
    case search
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Hjem"
        case .browse: return "Utforsk"
        case .library: return "Bibliotek"
        case .search: return "Søk"
        case .settings: return "Innstillinger"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .browse: return "square.grid.2x2"
        case .library: return "bookmark.fill"
        case .search: return "magnifyingglass"
        case .settings: return "gearshape.fill"
        }
    }
}

struct MobileNavigationShell: View {
    @Bindable var session: AppSessionStore
    let playbackEngine: LunaPlaybackEngine
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var selectedTab: MobileTab = .home
    @State private var iPadDetailPath = NavigationPath()
    @State private var homeViewModel = HomeViewModel()
    @State private var moviesViewModel = CatalogBrowseViewModel(mediaType: "movie", isRootTab: true)
    @State private var seriesViewModel = CatalogBrowseViewModel(mediaType: "series", isRootTab: true)
    @State private var libraryViewModel = LibraryViewModel()
    @State private var searchViewModel = SearchViewModel(isRootTab: true)
    @State private var routeClassification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()

    var body: some View {
        ZStack {
            MobileAmbientBackground()

            if session.isPaired {
                Group {
                    if sizeClass == .regular {
                        iPadSplitShell
                    } else {
                        iPhoneTabShell
                    }
                }
                .tint(LunaTheme.champagneLight)
            } else {
                MobilePairingView(session: session)
            }
        }
        .fullScreenCover(item: $session.activePlaybackTarget) { request in
            MobilePlayerView(
                request: request,
                session: session,
                engine: playbackEngine,
                onDismiss: {
                    session.activePlaybackTarget = nil
                }
            )
            .interactiveDismissDisabled()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
            routeClassification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        }
    }

    private var iPhoneTabShell: some View {
        TabView(selection: $selectedTab) {
            ForEach(MobileTab.allCases) { tab in
                NavigationStack {
                    tabContent(for: tab)
                        .navigationDestination(for: MobileRouteItem.self) { item in
                            MobileDetailView(
                                mediaType: item.mediaType,
                                itemId: item.itemId,
                                initialTitle: item.title,
                                session: session
                            )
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
            List(MobileTab.allCases, selection: Binding(
                get: { Optional(selectedTab) },
                set: { if let next = $0 { selectedTab = next } }
            )) { tab in
                Label(tab.title, systemImage: tab.systemImage)
                    .font(LunaTheme.Font.tabTitle)
                    .foregroundStyle(selectedTab == tab ? LunaTheme.champagneLight : LunaTheme.linenPrimary)
                    .listRowBackground(
                        selectedTab == tab ? LunaTheme.emphasizedSelectedPillFill : Color.clear
                    )
                    .tag(tab)
            }
            .scrollContentBackground(.hidden)
            .background(MobileAmbientBackground())
            .navigationTitle("Luna")
            .safeAreaInset(edge: .bottom) {
                MobileAudioRouteBadge(classification: routeClassification)
                    .padding(.bottom, 12)
            }
        } detail: {
            NavigationStack(path: $iPadDetailPath) {
                tabContent(for: selectedTab)
                    .navigationDestination(for: MobileRouteItem.self) { item in
                        MobileDetailView(
                            mediaType: item.mediaType,
                            itemId: item.itemId,
                            initialTitle: item.title,
                            session: session
                        )
                    }
            }
        }
        .onChange(of: selectedTab) { _, _ in
            iPadDetailPath = NavigationPath()
        }
    }

    @ViewBuilder
    private func tabContent(for tab: MobileTab) -> some View {
        switch tab {
        case .home:
            MobileHomeView(
                session: session,
                viewModel: homeViewModel,
                routeClassification: routeClassification
            )
        case .browse:
            MobileBrowseView(
                session: session,
                moviesViewModel: moviesViewModel,
                seriesViewModel: seriesViewModel
            )
        case .library:
            MobileLibraryView(session: session, viewModel: libraryViewModel)
        case .search:
            MobileSearchView(session: session, viewModel: searchViewModel)
        case .settings:
            MobileSettingsView(session: session, routeClassification: $routeClassification)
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
