import LunaEngine
import AVKit
import CoreGraphics
import CoreMedia
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class NavigationAndSettingsViewsTests: XCTestCase {
    @MainActor
    func testTopBarScrollCollapseMenuWakeupBounceGraceAndUpNavigationReveal() {
        XCTAssertEqual(MainNavigationTab.primaryTabs, [.home, .movies, .series, .library])
        XCTAssertEqual(MainNavigationTab.library.title, "Huskeliste")
        XCTAssertEqual(MainNavigationTab.primaryTabs.map(\.title), ["Hjem", "Filmer", "Serier", "Huskeliste"])
        XCTAssertEqual(MainNavigationTab.utilityTabs, [.search, .settings])
        XCTAssertEqual(MainNavigationTab.settings.systemImage, "gearshape")
        XCTAssertEqual(LunaTopBarView.focusDebounceNanoseconds, 180_000_000)
        XCTAssertEqual(LunaTopBarView.contentTopPadding, 162)
        XCTAssertEqual(ScrollTopZone.collapseThreshold, 88)
    }

    @MainActor
    func testTabMemoryInvalidationTLSResetAndEntryFocusHelpers() throws {
        let tracker = MountedEntryCardTracker()
        let ids = (0..<30).map { "movie:tmdb:\(1000 + $0)" }
        XCTAssertEqual(tracker.resolveEntryID(orderedIDs: ids), ids[0])
        for i in 18..<30 { tracker.markAppeared(ids[i]) }
        XCTAssertEqual(tracker.resolveEntryID(orderedIDs: ids), ids[18])

        XCTAssertEqual(SettingsCategory.allCases, [.audioAndVideo, .subtitles, .advanced, .system])
        XCTAssertEqual(SettingsCategory.audioAndVideo.title, "Lyd og bilde")
        XCTAssertEqual(SettingsCategory.subtitles.title, "Undertekster")
        XCTAssertEqual(SettingsCategory.advanced.title, "Avansert")
        XCTAssertEqual(SettingsCategory.system.title, "System")

        XCTAssertFalse(SettingsView.shouldRevealTopBarOnUpMove(isActiveTab: false, directionIsUp: true, focusedCategory: .audioAndVideo))
        XCTAssertTrue(SettingsView.shouldRevealTopBarOnUpMove(isActiveTab: true, directionIsUp: true, focusedCategory: .audioAndVideo))
        for lowerCategory in SettingsCategory.allCases.dropFirst() {
            XCTAssertFalse(SettingsView.shouldRevealTopBarOnUpMove(isActiveTab: true, directionIsUp: true, focusedCategory: lowerCategory))
        }

        XCTAssertEqual(CustomRowBrowseView.resolveInitialFocusTarget(currentEntryCardID: nil, oldFirstID: nil, newFirstID: "movie:tmdb:100"), "movie:tmdb:100")
        XCTAssertNil(CustomRowBrowseView.resolveInitialFocusTarget(currentEntryCardID: "movie:tmdb:100", oldFirstID: "movie:tmdb:100", newFirstID: "movie:tmdb:101"))

        let scope = try IsolatedDefaultsScope(prefix: "luna.test.tabmem")
        defer {
            CatalogBrowseMemoryCache.shared.clear()
            LibraryBrowseMemoryCache.shared.clear()
            scope.cleanup()
        }

        CatalogBrowseMemoryCache.shared.store(
            CatalogBrowseSnapshot(
                items: [TvMediaCard(itemId: "movie:tmdb:550", mediaType: "movie", ids: TvMediaIds(tmdb: 550), title: "Fight Club")],
                availableGenres: [], selectedGenreLabel: nil, hasMore: false, currentPage: 1, fetchedAt: Date(), refreshNonce: 1
            ),
            for: "http://lunacore.local:8090#movie#all#popular#false#false#Stua#hdr10-512"
        )
        let libPayload = TvLibraryResponse(
            ok: true, section: "watchlist",
            counts: TvLibraryCounts(watchlist: 1, localTotal: 0, nvme: 0, archive: 0, vfs: 0, customLists: 0),
            watchlist: [], localItems: []
        )
        LibraryBrowseMemoryCache.shared.store(
            LibraryBrowseSnapshot(payload: libPayload, fetchedAt: Date(), refreshNonce: 1),
            for: "http://lunacore.local:8090#watchlist#all#all#recent#Stua#hdr10-512"
        )

        let store = AppSessionStore(defaults: scope.defaults)
        let pairedURL = try XCTUnwrap(URL(string: "https://media-box.example.test:8920"))
        store.completePairing(
            baseURL: pairedURL,
            token: "test-token-value-1234",
            pairedDevice: TvPairedDeviceInfo(
                deviceId: store.core.deviceID, deviceName: "Apple TV", roomName: "Stua",
                hardwareProfile: "hdr10-512", overrides: TvDeviceOverrides()
            )
        )
        XCTAssertEqual(store.serverBaseURL?.host?.lowercased(), "media-box.example.test")
        XCTAssertTrue(ServerFailoverPolicy.shouldTrustServerHost("media-box.example.test", configuredHost: store.serverBaseURL?.host?.lowercased(), allowSelfSignedLanTLS: store.core.allowSelfSignedLanTLS))

        let prevNonce = store.homeRefreshNonce
        store.unpairDevice()
        XCTAssertEqual(CatalogBrowseMemoryCache.shared.entryCount, 0)
        XCTAssertEqual(LibraryBrowseMemoryCache.shared.entryCount, 0)
        XCTAssertNotEqual(store.homeRefreshNonce, prevNonce)

        store.resetAllConnectionSettings()
        XCTAssertNil(store.serverBaseURL)
        XCTAssertFalse(ServerFailoverPolicy.shouldTrustServerHost("media-box.example.test", configuredHost: store.serverBaseURL?.host?.lowercased(), allowSelfSignedLanTLS: store.core.allowSelfSignedLanTLS))
    }

    @MainActor
    func testSettingsPairingDeleteSheetsAndNavigationWindowBackdrops() async throws {
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.navbackdrop")
        defer { scope.cleanup() }
        let engineScope = try SharedTestEngineScope()
        defer { engineScope.stop() }

        let probeView = NonFocusableBackdropProbeView(frame: .zero)
        XCTAssertFalse(probeView.canBecomeFocused)

        let store = AppSessionStore(defaults: scope.defaults)
        store.completePairing(
            baseURL: try XCTUnwrap(URL(string: "https://media-box.example.test:8920")),
            token: "test-token-nav-backdrop",
            pairedDevice: TvPairedDeviceInfo(
                deviceId: "dev-nav-backdrop",
                deviceName: "Apple TV",
                roomName: "Stua",
                hardwareProfile: "hdr10-512"
            )
        )

        let windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = windowScene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let topBarHost = UIHostingController(rootView: LunaTopBarView(selectedTab: .constant(.settings)))
        let topBarFit = topBarHost.sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertGreaterThan(topBarFit.width, 400)
        XCTAssertLessThanOrEqual(topBarFit.height, 140)

        let deleteTarget = TvDeleteRequestTarget(kind: "movie", itemId: "movie:tmdb:550", tmdbId: 550, title: "Fight Club", scope: .title)
        let deleteHost = UIHostingController(
            rootView: DetailDeleteSheetView(target: deleteTarget, onDeleted: { _ in }, onCancel: {}).environment(store)
        )
        let pairingHost = UIHostingController(rootView: PairingOnboardingView(isPreviewMode: true).environment(store))
        _ = deleteHost.sizeThatFits(in: CGSize(width: 1920, height: 1080))
        _ = pairingHost.sizeThatFits(in: CGSize(width: 1920, height: 1080))

        store.comfort.skipStep = .thirty
        store.comfort.subtitlePlacement = .cinemaLow
        store.comfort.hideEpisodeSpoilers = true
        store.comfort.audioDelayMs = -75

        for category in SettingsCategory.allCases {
            let settingsHost = UIHostingController(
                rootView: SettingsView(initialCategory: category).environment(store).environment(store.comfort)
            )
            window.rootViewController = settingsHost
            window.makeKeyAndVisible()
            window.layoutIfNeeded()
            try? await Task.sleep(nanoseconds: 15_000_000)
            XCTAssertEqual(settingsHost.view.bounds.size, CGSize(width: 1920, height: 1080))
        }

        for lockMode in RoomProfileLockMode.allCases {
            store.comfort.roomProfileLock = lockMode
            store.refreshDetectedDeviceCapabilities()
            let roomHost = UIHostingController(
                rootView: SettingsAudioVideoSectionView(
                    caps: LunaDisplayCapabilities(supportsHDR: true, supportsDolbyVision: lockMode == .kjellerstua, supportsHDR10: true, supportsHLG: true)
                )
                .environment(store)
                .environment(store.comfort)
            )
            window.rootViewController = roomHost
            window.layoutIfNeeded()
            try? await Task.sleep(nanoseconds: 10_000_000)
            XCTAssertEqual(roomHost.view.bounds.size, CGSize(width: 1920, height: 1080))
        }
        let subtitlesSectionHost = UIHostingController(
            rootView: SettingsSubtitlesSectionView().environment(store.comfort)
        )
        let advancedSectionHost = UIHostingController(
            rootView: SettingsAdvancedSectionView().environment(store.comfort)
        )
        store.core.serverStorageSummary = PreviewMockFixtures.previewStorageSummary
        let systemSectionHost = UIHostingController(
            rootView: SettingsServerDiagnosticsSectionView(
                cacheBytes: 12_582_912,
                cacheClearedNotice: .constant(false),
                showReconnectDialog: .constant(false),
                onRefreshCacheMetrics: {}
            )
            .environment(store)
        )
        for sectionHost in [subtitlesSectionHost, advancedSectionHost, systemSectionHost] {
            window.rootViewController = sectionHost
            window.layoutIfNeeded()
            try? await Task.sleep(nanoseconds: 10_000_000)
            XCTAssertEqual(sectionHost.view.bounds.size, CGSize(width: 1920, height: 1080))
        }
        XCTAssertGreaterThan(systemSectionHost.sizeThatFits(in: CGSize(width: 1920, height: 1080)).height, 200)
        store.comfort.roomProfileLock = .auto
        store.comfort.audioDelayMs = 0

        let rootHost = UIHostingController(
            rootView: HomeView().environment(store).lunaNavigationContainerBackdrop(mode: .ambient(isPaused: false))
        )
        rootHost.additionalSafeAreaInsets = UIEdgeInsets(top: 60, left: 80, bottom: 60, right: 80)
        let nav = UINavigationController(rootViewController: rootHost)
        window.rootViewController = nav
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 120_000_000)

        try assertCanvasUIColor(window.backgroundColor)
        try assertCanvasUIColor(nav.view.backgroundColor)
        try assertCanvasUIColor(rootHost.view.backgroundColor)

        let pushedHost = UIHostingController(
            rootView: MediaDetailView(mediaType: "movie", itemId: "movie:tmdb:550", initialTitle: "Fight Club").environment(store)
        )
        nav.pushViewController(pushedHost, animated: false)
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 90_000_000)
        try assertCanvasUIColor(pushedHost.view.backgroundColor)
        nav.popViewController(animated: false)

        // Series MediaDetailView & DetailSeasonsSectionView render cleanly without ComfortPreferences in Environment
        let seriesDetailHost = UIHostingController(
            rootView: MediaDetailView(mediaType: "series", itemId: "series:tmdb:246810", initialTitle: "Luksusfellen").environment(store)
        )
        let seasonsHost = UIHostingController(
            rootView: DetailSeasonsSectionView(
                detail: PreviewMockFixtures.luksusfellenDetail,
                seasons: PreviewMockFixtures.luksusfellenSeasons,
                selectedSeasonNumber: .constant(28),
                episodes: PreviewMockFixtures.luksusfellenSeason28Episodes,
                isLoadingEpisodes: false,
                client: nil,
                detailGutter: LunaTheme.horizontalGutter,
                hideEpisodeSpoilers: true,
                showSeasonPickerSheet: .constant(false),
                onSelectSeason: { _ in },
                onPlayEpisode: { _ in },
                onPickEpisodeSource: { _ in },
                onToggleEpisodeWatched: { _ in },
                onDeleteEpisode: { _ in }
            )
            .environment(store)
        )
        window.rootViewController = seriesDetailHost
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertGreaterThan(seasonsHost.sizeThatFits(in: CGSize(width: 1920, height: 1080)).height, 200)

        let shellHost = UIHostingController(
            rootView: MainNavigationShell(playbackEngine: engineScope.engine).environment(store).environment(store.comfort)
        )
        window.rootViewController = shellHost
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 150_000_000)
        let installers = TestViewTree.collectViewControllers(of: shellHost).compactMap { $0 as? BackdropInstallerViewController }
        XCTAssertFalse(installers.isEmpty)
        try assertCanvasUIColor(window.backgroundColor)
    }

    private func assertCanvasUIColor(_ color: UIColor?, file: StaticString = #filePath, line: UInt = #line) throws {
        let resolved = try XCTUnwrap(color, file: file, line: line).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&r, green: &g, blue: &b, alpha: &a), file: file, line: line)
        XCTAssertEqual(Double(r), 23.0 / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(g), 19.0 / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(b), 15.0 / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(a), 1.0, accuracy: 0.01, file: file, line: line)
    }

    @MainActor
    func testQMS60HzMenuAndDetailDisplayCriteria() throws {
        let coordinator = PlayerAudioSessionCoordinator()
        XCTAssertNil(PlayerAudioSessionCoordinator.snappedMenuRefreshRate(fromHz: 23.976))
        XCTAssertEqual(try XCTUnwrap(PlayerAudioSessionCoordinator.snappedMenuRefreshRate(fromHz: 50.01)), 50.0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(PlayerAudioSessionCoordinator.snappedMenuRefreshRate(fromHz: 59.94)), Float(60_000.0 / 1_001.0), accuracy: 0.001)
        XCTAssertTrue(coordinator.recordSampledMenuRefreshRate(rawHz: 50.0, hasPreferredDisplayCriteria: false, isDisplayModeSwitchInProgress: false, hasActivePlayback: false))
        XCTAssertEqual(coordinator.effectiveMenuRefreshRateHz, 50.0, accuracy: 0.001)

        XCTAssertNil(PlayerAudioSessionCoordinator.hdrMenuFormatDescription(for: .sdr))
        let dvDesc = try XCTUnwrap(PlayerAudioSessionCoordinator.hdrMenuFormatDescription(for: .dolbyVision))
        let dvExts = try XCTUnwrap(CMFormatDescriptionGetExtensions(dvDesc) as? [CFString: Any])
        let dvAtoms = try XCTUnwrap(dvExts[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] as? [String: Data])
        XCTAssertEqual(Array(try XCTUnwrap(dvAtoms["dvcC"]).prefix(5)), [0x01, 0x00, 0x10, 0x4D, 0x10])
        XCTAssertNotNil(PlayerAudioSessionCoordinator.hdrMenuFormatDescription(for: .hlg))
        XCTAssertNil(MenuHDRDynamicRange(videoFormat: .sdr))
        XCTAssertEqual(MenuHDRDynamicRange(videoFormat: .hdr10), .pqHDR)
        XCTAssertEqual(MenuHDRDynamicRange(videoFormat: .hdr10Plus), .pqHDR)
        XCTAssertEqual(MenuHDRDynamicRange(videoFormat: .hlg), .hlg)
        XCTAssertEqual(MenuHDRDynamicRange(videoFormat: .dolbyVision), .dolbyVision)
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: false, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: true,
            lastAppliedRefreshRate: 60.0, lastAppliedDynamicRange: .pqHDR,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: true, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: true,
            lastAppliedRefreshRate: 50.0, lastAppliedDynamicRange: .pqHDR,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))
        // Matching lastAppliedCriteria + value state deduplicates even if AVDisplayCriteria.isEqual only checks pointer identity
        XCTAssertFalse(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: true, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: true,
            lastAppliedRefreshRate: 60.0, lastAppliedDynamicRange: .pqHDR,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))
        // External preferredDisplayCriteria change at same 60 Hz rate must re-apply target criteria
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: true, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: false,
            lastAppliedRefreshRate: 60.0, lastAppliedDynamicRange: .pqHDR,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))
        XCTAssertTrue(PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: true, currentCriteriaMatchesCandidate: false,
            currentCriteriaMatchesLastApplied: true,
            lastAppliedRefreshRate: 60.0, lastAppliedDynamicRange: .dolbyVision,
            targetRefreshRate: 60.0, targetDynamicRange: .pqHDR
        ))

        let qmsCoordinator = PlayerAudioSessionCoordinator()
        var activeCriteria: AVDisplayCriteria?
        var criteriaSetCount = 0
        qmsCoordinator.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: .hdr10,
            isDisplayCriteriaMatchingEnabled: true,
            currentDisplayCriteria: { activeCriteria },
            setDisplayCriteria: { activeCriteria = $0; criteriaSetCount += 1 }
        )
        XCTAssertEqual(criteriaSetCount, 1)
        XCTAssertEqual(qmsCoordinator.appliedMenuDisplayCriteriaState?.dynamicRange, .pqHDR)
        XCTAssertNotNil(qmsCoordinator.lastAppliedMenuDisplayCriteria)

        var resetCount = 0
        qmsCoordinator.holdDisplayCriteriaUntilBackground(
            shouldExecute: { true },
            performReset: { activeCriteria = nil; resetCount += 1 }
        )
        XCTAssertEqual(qmsCoordinator.appliedMenuDisplayCriteriaState?.dynamicRange, .pqHDR)
        XCTAssertNotNil(qmsCoordinator.lastAppliedMenuDisplayCriteria)

        // Untouched activeCriteria with same PQ dynamic range (.hdr10Plus) is deduplicated
        qmsCoordinator.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: .hdr10Plus,
            isDisplayCriteriaMatchingEnabled: true,
            currentDisplayCriteria: { activeCriteria },
            setDisplayCriteria: { activeCriteria = $0; criteriaSetCount += 1 }
        )
        XCTAssertEqual(criteriaSetCount, 1)

        // External 60 Hz dynamic-range override (e.g. Dolby Vision) forces restoration
        activeCriteria = AVDisplayCriteria(refreshRate: 60.0, formatDescription: dvDesc)
        qmsCoordinator.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: .hdr10,
            isDisplayCriteriaMatchingEnabled: true,
            currentDisplayCriteria: { activeCriteria },
            setDisplayCriteria: { activeCriteria = $0; criteriaSetCount += 1 }
        )
        XCTAssertEqual(criteriaSetCount, 2)

        qmsCoordinator.handleDetailDisappear(isLaunchingPlayback: true, isShowingSourcePicker: false)
        qmsCoordinator.handleDetailDisappear(isLaunchingPlayback: false, isShowingSourcePicker: false, keepDisplayModeInMenu: true)
        XCTAssertEqual(resetCount, 0)
        qmsCoordinator.handleDetailDisappear(isLaunchingPlayback: false, isShowingSourcePicker: false)
        XCTAssertEqual(resetCount, 1)
        XCTAssertNil(qmsCoordinator.appliedMenuDisplayCriteriaState)
        XCTAssertNil(qmsCoordinator.lastAppliedMenuDisplayCriteria)

        qmsCoordinator.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: .hlg,
            isDisplayCriteriaMatchingEnabled: true,
            currentDisplayCriteria: { activeCriteria },
            setDisplayCriteria: { activeCriteria = $0; criteriaSetCount += 1 }
        )
        XCTAssertEqual(qmsCoordinator.appliedMenuDisplayCriteriaState?.dynamicRange, .hlg)
        qmsCoordinator.cancelDeferredDisplayCriteriaReset()
        XCTAssertNil(qmsCoordinator.appliedMenuDisplayCriteriaState)
        XCTAssertNil(qmsCoordinator.lastAppliedMenuDisplayCriteria)
    }

    @MainActor
    func testLibraryLoadScrollHelpers() async throws {
        XCTAssertTrue(LibraryHubView.shouldScrollToTopOnLoadCompletion(isLoading: false, entryCardID: nil))
        XCTAssertFalse(LibraryHubView.shouldScrollToTopOnLoadCompletion(isLoading: true, entryCardID: nil))
        XCTAssertFalse(LibraryHubView.shouldScrollToTopOnLoadCompletion(isLoading: false, entryCardID: "movie:tmdb:100"))
        XCTAssertFalse(LibraryHubView.shouldScrollToTopOnLoadCompletion(isLoading: true, entryCardID: "movie:tmdb:100"))
    }

    @MainActor
    func testShellAtmospherePairingQRSettingsAndMoreSheetSeasonAction() throws {
        XCTAssertTrue(SearchView.shouldRevealTopBarOnUpMove(isRootTab: true, isActiveTab: true, directionIsUp: true, isOnTopSearchField: true))
        XCTAssertFalse(SearchView.shouldRevealTopBarOnUpMove(isRootTab: true, isActiveTab: true, directionIsUp: true, isOnTopSearchField: false))
        // Natural top-bar hide/reveal coordination for full-screen UISearchContainerViewController
        XCTAssertFalse(MainNavigationShell.shouldHideTopBarForSearch(selectedTab: .search, trimmedSearchQuery: "", isSearchFocusInResults: false, isTopBarFocused: false, isSearchTopBarManuallyRevealed: false))
        XCTAssertTrue(MainNavigationShell.shouldHideTopBarForSearch(selectedTab: .search, trimmedSearchQuery: "", isSearchFocusInResults: true, isTopBarFocused: false, isSearchTopBarManuallyRevealed: false))
        XCTAssertTrue(MainNavigationShell.shouldHideTopBarForSearch(selectedTab: .search, trimmedSearchQuery: "Shrek", isSearchFocusInResults: false, isTopBarFocused: false, isSearchTopBarManuallyRevealed: false))
        XCTAssertFalse(MainNavigationShell.shouldHideTopBarForSearch(selectedTab: .search, trimmedSearchQuery: "Shrek", isSearchFocusInResults: false, isTopBarFocused: true, isSearchTopBarManuallyRevealed: false))
        XCTAssertFalse(MainNavigationShell.shouldHideTopBarForSearch(selectedTab: .search, trimmedSearchQuery: "Shrek", isSearchFocusInResults: true, isTopBarFocused: false, isSearchTopBarManuallyRevealed: true))
        XCTAssertFalse(MainNavigationShell.shouldHideTopBarForSearch(selectedTab: .home, trimmedSearchQuery: "Shrek", isSearchFocusInResults: true, isTopBarFocused: false, isSearchTopBarManuallyRevealed: false))

        let topBarCoord = SearchTopBarCoordinationState()
        topBarCoord.updateResultsFocus(true)
        XCTAssertTrue(topBarCoord.isFocusInResults)
        topBarCoord.revealTopBarForSearch()
        XCTAssertFalse(topBarCoord.isFocusInResults)
        XCTAssertTrue(topBarCoord.isTopBarManuallyRevealed)
        // Re-reporting results focus after a reveal must hide the top bar again
        topBarCoord.updateResultsFocus(true)
        XCTAssertTrue(topBarCoord.isFocusInResults)
        XCTAssertFalse(topBarCoord.isTopBarManuallyRevealed)
        topBarCoord.revealTopBarForSearch()
        topBarCoord.handleQueryChanged(trimmedQuery: "Dune")
        XCTAssertFalse(topBarCoord.isTopBarManuallyRevealed)
        topBarCoord.revealTopBarForSearch()
        topBarCoord.clearManualReveal()
        XCTAssertFalse(topBarCoord.isTopBarManuallyRevealed)
        topBarCoord.updateResultsFocus(true)
        topBarCoord.revealTopBarForSearch()
        topBarCoord.resetForTabChange()
        XCTAssertFalse(topBarCoord.isFocusInResults)
        XCTAssertFalse(topBarCoord.isTopBarManuallyRevealed)
        XCTAssertEqual(TopBarTabPillButton.restingIndicatorBottomPadding, 1.0, accuracy: 0.1)
        XCTAssertEqual(TopBarTabPillButton.restingIndicatorWidthRatio, 0.62, accuracy: 0.001)
        XCTAssertEqual(TopBarTabPillButton.restingIndicatorWidth(forTextWidth: 100), 62.0, accuracy: 0.1)
        XCTAssertEqual(LunaTopBarView.emblemToTabsSpacing, 28.0, accuracy: 0.1)
        XCTAssertEqual(LunaTopBarView.primaryTabSpacing, 16.0, accuracy: 0.1)
        XCTAssertEqual(LunaCrescentMarkView.organicTiltDegrees, -17.0, accuracy: 0.1)
        XCTAssertFalse(LunaCrescentShape().path(in: CGRect(x: 0, y: 0, width: 100, height: 100)).isEmpty)
        XCTAssertEqual(LunaScrollEdgeVignette.scrolledTopHeight, 52.0, accuracy: 0.1)
        XCTAssertEqual(LunaScrollEdgeVignette.scrollableBottomHeight, 36.0, accuracy: 0.1)

        XCTAssertTrue(TopBarTabPillButton.isUtilityActiveResting(isActive: true, isFocused: false, isBarFocused: false))
        XCTAssertFalse(TopBarTabPillButton.isUtilityActiveResting(isActive: true, isFocused: true, isBarFocused: true))
        try assertRGB(TopBarTabPillButton.utilityActiveRestingFill, r: 40, g: 31, b: 23)
        try assertRGB(TopBarTabPillButton.utilityActiveRestingIconColor, r: 223, g: 194, b: 140)
        XCTAssertEqual(TopBarTabPillButton.utilityActiveRestingBorderOpacity, 0.34, accuracy: 0.001)
        XCTAssertEqual(
            TopBarTabPillButton.resolveTextColor(isActive: true, isFocused: false, isBarFocused: false, isIconOnly: true),
            TopBarTabPillButton.utilityActiveRestingIconColor
        )
        XCTAssertEqual(
            TopBarTabPillButton.resolveTextColor(isActive: true, isFocused: true, isBarFocused: true, isIconOnly: true),
            LunaTheme.linenPrimary
        )

        // Static deterministic 128×128 anti-banding dither tile
        XCTAssertEqual(AmbientBackdropView.ditherTileSize, 128)
        XCTAssertEqual(AmbientBackdropView.ditherTileOpacity, 0.015, accuracy: 0.001)
        let tileA = try XCTUnwrap(AmbientBackdropView.makeDeterministicDitherCGImage())
        let tileB = try XCTUnwrap(AmbientBackdropView.makeDeterministicDitherCGImage())
        let bytesA = try XCTUnwrap(tileA.dataProvider?.data as Data?)
        XCTAssertEqual(bytesA, try XCTUnwrap(tileB.dataProvider?.data as Data?))
        XCTAssertGreaterThan(Set(bytesA).count, 200)

        // Onboarding QR renderer & status pill copy
        let qrImage = try XCTUnwrap(LunaPairingQRRenderer.makeCGImage(for: "https://example.invalid/tv/pair?code=482917"))
        XCTAssertGreaterThan(qrImage.width, 20)
        XCTAssertGreaterThan(qrImage.height, 20)
        let hostURL = try XCTUnwrap(URL(string: "https://example.invalid"))
        XCTAssertEqual(PairingOnboardingView.statusPillText(baseURL: hostURL, isExpired: false), "Venter på godkjenning · example.invalid")
        XCTAssertEqual(PairingOnboardingView.statusPillText(baseURL: hostURL, isExpired: true), "Kode utløpt · example.invalid")

        // Settings two-tier sidebar, natural room profile subtitle, live subtitle preview & storage
        let sdrAuto = SettingsAudioVideoSectionView.roomProfileNaturalSubtitle(lockMode: .auto, supportsDolbyVision: false, supportsHDR10: false, supportsHLG: false, activeRoomName: "Stua", speakerLayout: "5.1.2")
        XCTAssertEqual(sdrAuto.prefix + sdrAuto.detail, "Oppdaget automatisk: Stua\u{00A0}· SDR\u{00A0}· 5.1.2")
        let hdrAuto = SettingsAudioVideoSectionView.roomProfileNaturalSubtitle(lockMode: .auto, supportsDolbyVision: false, supportsHDR10: true, supportsHLG: false, activeRoomName: "Stua", speakerLayout: "5.1.2", supportsAtmos: true)
        XCTAssertEqual(hdrAuto.prefix + hdrAuto.detail, "Oppdaget automatisk: Stua\u{00A0}· HDR10+\u{00A0}· Atmos 5.1.2")

        XCTAssertEqual(SettingsView.sidebarRowCornerRadius, 13.0, accuracy: 0.001)
        XCTAssertEqual(SettingsSectionPanel<EmptyView>.headerFont, LunaTheme.Font.sectionSerif)
        XCTAssertEqual(SettingsAdvancedSectionView.audioSyncTitle, "Fast lydsynk (HDMI / eARC)")
        XCTAssertGreaterThanOrEqual(SettingsSubtitlePreviewStripView.stripHeight, 76)
        XCTAssertLessThanOrEqual(SettingsSubtitlePreviewStripView.stripHeight, 84)
        XCTAssertEqual(SettingsSubtitlePreviewStripView.previewPointSize(for: .small), 22.0)
        XCTAssertEqual(SettingsSubtitlePreviewStripView.previewPointSize(for: .normal), 26.0)
        XCTAssertEqual(SettingsSubtitlePreviewStripView.previewPointSize(for: .large), 30.0)
        XCTAssertGreaterThanOrEqual(SettingsStorageCapacityCard.barHeight, 10.0)
        XCTAssertEqual(SettingsStorageCapacityCard.nvmeBarColor, LunaTheme.champagneLight)
        XCTAssertEqual(SettingsStorageCapacityCard.archiveBarColor, LunaTheme.sandMuted)
        XCTAssertFalse(SettingsServerDiagnosticsSectionView.maintenanceRowsAreDestructive)
        XCTAssertEqual(SettingsServerDiagnosticsSectionView.clearCacheRowTitle(formattedCacheSize: "5,7 MB", cacheBytes: 5_976_883), "Tøm hurtigbuffer\u{00A0}· 5,7 MB")
        XCTAssertEqual(SettingsServerDiagnosticsSectionView.clearCacheRowTitle(formattedCacheSize: "0 MB", cacheBytes: 0), "Tøm hurtigbuffer")
        // Master-Detail focus routing & cycling helpers
        XCTAssertEqual(SettingsFocusModel.firstDetailRow(for: .audioAndVideo), .roomProfile)
        XCTAssertEqual(SettingsFocusModel.firstDetailRow(for: .advanced), .menuDisplayMode)
        XCTAssertEqual(
            SettingsFocusModel.targetOnMoveRightFromSidebar(focused: .sidebar(.subtitles)),
            .detail(.hdrSubtitlePreset)
        )
        XCTAssertEqual(
            SettingsFocusModel.targetOnMoveRightFromSidebar(
                focused: .sidebar(.advanced),
                rememberedRows: [.advanced: .audioSync, .subtitles: .hdrSubtitlePreset]
            ),
            .detail(.audioSync)
        )
        XCTAssertEqual(
            SettingsFocusModel.targetOnMoveLeftFromDetail(focused: .detail(.audioSync), selectedCategory: .advanced),
            .sidebar(.advanced)
        )
        XCTAssertNil(
            SettingsFocusModel.targetOnMoveLeftFromDetail(
                focused: .detail(.fallbackServerURL),
                selectedCategory: .system,
                isEditingInlineField: true
            )
        )
        XCTAssertEqual(SettingsFocusModel.nextCycleValue(current: "a", in: ["a", "b", "c"]), "b")
        XCTAssertEqual(SettingsFocusModel.nextCycleValue(current: "c", in: ["a", "b", "c"]), "a")
        XCTAssertTrue(SettingsFocusModel.isSidebarRowFocusable(category: .audioAndVideo, selectedCategory: .audioAndVideo, activePane: .detail))
        XCTAssertFalse(SettingsFocusModel.isSidebarRowFocusable(category: .system, selectedCategory: .audioAndVideo, activePane: .detail))
        XCTAssertTrue(SettingsFocusModel.isSidebarRowFocusable(category: .system, selectedCategory: .audioAndVideo, activePane: .sidebar))
        XCTAssertEqual(SettingsFocusModel.nextSelectedCategory(current: .audioAndVideo, focused: .sidebar(.system), activePane: .detail), .audioAndVideo)
        XCTAssertEqual(SettingsFocusModel.nextSelectedCategory(current: .audioAndVideo, focused: .sidebar(.system), activePane: .sidebar), .system)
        XCTAssertEqual(SettingsFocusModel.targetOnExitFromDetail(selectedCategory: .audioAndVideo), .sidebar(.audioAndVideo))
        XCTAssertTrue(LunaTopBarView.isTabFocusable(tab: .series, selectedTab: .series, isBarFocused: false))
        XCTAssertFalse(LunaTopBarView.isTabFocusable(tab: .search, selectedTab: .series, isBarFocused: false))
        XCTAssertFalse(LunaTopBarView.isTabFocusable(tab: .settings, selectedTab: .series, isBarFocused: false))
        XCTAssertTrue(LunaTopBarView.isTabFocusable(tab: .search, selectedTab: .series, isBarFocused: true))

        let previewScope = try IsolatedDefaultsScope(prefix: "luna.test.nav.subpreview")
        defer { previewScope.cleanup() }
        let stripFit = UIHostingController(rootView: SettingsSubtitlePreviewStripView(comfort: ComfortPreferences(defaults: previewScope.defaults))).sizeThatFits(in: CGSize(width: 1200, height: 240))
        XCTAssertGreaterThan(stripFit.width, 400)
        XCTAssertLessThanOrEqual(stripFit.height, 140)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let host = UIHostingController(
            rootView: DetailMoreSheetView(
                item: PreviewMockFixtures.luksusfellenDetail,
                hasLocalEpisodes: true,
                selectedSeasonNumber: 28,
                canDeleteSelectedSeason: true,
                canReadOverview: true,
                watchedActionTitle: "Marker som sett",
                seasonWatchedActionTitle: LunaCopy.markSeasonWatched(28),
                isSelectedSeasonWatched: false,
                onReadOverview: {}, onToggleWatched: {}, onToggleSeasonWatched: { _ in },
                onToggleMonitor: {}, onDeleteSeason: { _ in }, onDeleteTitle: {}, onClose: {}
            )
        )
        window.rootViewController = host
        window.layoutIfNeeded()
        XCTAssertGreaterThan(host.sizeThatFits(in: CGSize(width: 1920, height: 1080)).height, 300)
    }

    // MARK: - Search top bar (A1)

    @MainActor
    func testScrollingResultsKeepsTopBarHiddenUntilBackAtTop() {
        let state = SearchTopBarCoordinationState()
        state.updateResultsScrollZone(.scrolledDown)
        XCTAssertTrue(state.isResultsScrolledDown)
        state.updateResultsScrollZone(.midBand)
        XCTAssertTrue(state.isResultsScrolledDown)
        state.updateResultsScrollZone(.atTop)
        XCTAssertFalse(state.isResultsScrolledDown)
    }

    @MainActor
    func testSearchTopBarPolicyHidesForScrolledResultsUnlessBarHasFocus() {
        XCTAssertTrue(MainNavigationShell.shouldHideTopBarForSearch(
            selectedTab: .search, trimmedSearchQuery: "", isSearchFocusInResults: false,
            isTopBarFocused: false, isSearchTopBarManuallyRevealed: false, isSearchScrolledDown: true
        ))
        XCTAssertFalse(MainNavigationShell.shouldHideTopBarForSearch(
            selectedTab: .search, trimmedSearchQuery: "", isSearchFocusInResults: false,
            isTopBarFocused: true, isSearchTopBarManuallyRevealed: false, isSearchScrolledDown: true
        ))
        XCTAssertFalse(MainNavigationShell.shouldHideTopBarForSearch(
            selectedTab: .home, trimmedSearchQuery: "", isSearchFocusInResults: false,
            isTopBarFocused: false, isSearchTopBarManuallyRevealed: false, isSearchScrolledDown: true
        ))
    }

    // MARK: - Row focus tracking (B1)

    @MainActor
    func testRowFocusTrackerStaysFocusedWhenMovingBetweenCards() async {
        let tracker = LunaRowFocusTracker()
        tracker.update(key: "one", isFocused: true)
        tracker.update(key: "one", isFocused: false)
        tracker.update(key: "two", isFocused: true)
        await Task.yield()
        await Task.yield()
        XCTAssertTrue(tracker.hasFocus)
        tracker.clear()
        XCTAssertFalse(tracker.hasFocus)
    }
}
