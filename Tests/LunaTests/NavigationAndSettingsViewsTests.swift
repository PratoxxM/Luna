import AetherBridge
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
        XCTAssertEqual(MainNavigationTab.utilityTabs, [.search, .settings])
        XCTAssertEqual(LunaTopBarView.focusDebounceNanoseconds, 180_000_000)
        XCTAssertEqual(LunaTopBarView.contentTopPadding, 162)
        XCTAssertEqual(ScrollTopZone.collapseThreshold, 88)

        let visibility = LunaNavigationBarVisibility()
        visibility.syncActiveTab(.home)
        XCTAssertFalse(visibility.isTopBarHidden)
        XCTAssertTrue(visibility.shouldInterceptMenuPress(hasActivePlayback: false))
        XCTAssertFalse(visibility.shouldInterceptMenuPress(hasActivePlayback: true))

        let topPressAt = Date(timeIntervalSinceReferenceDate: 500)
        visibility.handleMenuPressToRevealTopBar(now: topPressAt)
        XCTAssertEqual(visibility.focusRequestNonce, 1)
        XCTAssertFalse(visibility.shouldInterceptMenuPress(hasActivePlayback: false))

        for tab in MainNavigationTab.allCases {
            visibility.syncActiveTab(tab)
            visibility.updateTopBarFocused(false, now: topPressAt.addingTimeInterval(0.30))
            XCTAssertTrue(visibility.shouldInterceptMenuPress(hasActivePlayback: false))
            let subToken = UUID()
            visibility.enterSubpage(subToken)
            XCTAssertFalse(visibility.shouldInterceptMenuPress(hasActivePlayback: false))
            visibility.leaveSubpage(subToken)
        }

        visibility.syncActiveTab(.home)
        visibility.updateTopBarFocused(false, now: topPressAt.addingTimeInterval(0.60))
        visibility.reportScrollSample(nil, ScrollTopSample.capture(scrolledOffsetY: 420), for: .home)
        XCTAssertTrue(visibility.isCollapsedByScroll && visibility.isTopBarHidden)

        // 140 ms Frame-0 focus bounce grace keeps top bar expanded; Down-swipe at 250 ms re-collapses
        let pressAt = Date(timeIntervalSinceReferenceDate: 1_000)
        visibility.handleMenuPressToRevealTopBar(now: pressAt)
        visibility.updateTopBarFocused(true, now: pressAt.addingTimeInterval(0.01))
        visibility.updateTopBarFocused(false, now: pressAt.addingTimeInterval(0.05))
        XCTAssertFalse(visibility.isCollapsedByScroll)

        visibility.updateTopBarFocused(true, now: pressAt.addingTimeInterval(0.08))
        visibility.updateTopBarFocused(false, now: pressAt.addingTimeInterval(0.25))
        XCTAssertTrue(visibility.isCollapsedByScroll)

        // Up navigation reveals top bar safely without bypassing Menu
        visibility.syncActiveTab(.settings)
        visibility.reportScrollSample(nil, ScrollTopSample.capture(scrolledOffsetY: 420), for: .settings)
        XCTAssertTrue(visibility.isCollapsedByScroll)
        let nonceBeforeUp = visibility.scrollToTopNonce
        visibility.handleUpNavigationToRevealTopBar(now: Date(timeIntervalSinceReferenceDate: 3_000))
        XCTAssertFalse(visibility.isCollapsedByScroll)
        XCTAssertFalse(visibility.pendingMenuBypassExit)
        XCTAssertEqual(visibility.scrollToTopNonce, nonceBeforeUp + 1)

        // Filter-pinned tabs (.movies, .series, .library) never collapse on scroll
        for pinnedTab in [MainNavigationTab.movies, .series, .library] {
            XCTAssertFalse(LunaNavigationBarVisibility.allowsScrollCollapse(for: pinnedTab))
            visibility.syncActiveTab(pinnedTab)
            visibility.updateTopBarFocused(false, now: Date(timeIntervalSinceReferenceDate: 3_100))
            visibility.reportScrollSample(nil, ScrollTopSample.capture(scrolledOffsetY: 420), for: pinnedTab)
            XCTAssertFalse(visibility.isCollapsedByScroll)
            XCTAssertFalse(visibility.isTopBarHidden)
        }

        // .search hides top bar during search content entry and reveals it on Up / Menu
        XCTAssertFalse(LunaNavigationBarVisibility.allowsScrollCollapse(for: .search))
        visibility.syncActiveTab(.search)
        XCTAssertFalse(visibility.isSearchTopBarRevealed)
        XCTAssertTrue(visibility.isTopBarHidden)
        visibility.handleUpNavigationToRevealTopBar(now: Date(timeIntervalSinceReferenceDate: 3_200))
        XCTAssertTrue(visibility.isSearchTopBarRevealed)
        XCTAssertFalse(visibility.isTopBarHidden)
        visibility.requestContentEntryFocus(for: .search)
        XCTAssertFalse(visibility.isSearchTopBarRevealed)
        XCTAssertTrue(visibility.isTopBarHidden)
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

        XCTAssertFalse(SettingsView.shouldRevealTopBarOnUpMove(isActiveTab: false, directionIsUp: true, focusedCategory: .audioAndVideo, isRightPanel: false))
        XCTAssertTrue(SettingsView.shouldRevealTopBarOnUpMove(isActiveTab: true, directionIsUp: true, focusedCategory: .audioAndVideo, isRightPanel: false))
        XCTAssertFalse(SettingsView.shouldRevealTopBarOnUpMove(isActiveTab: true, directionIsUp: true, focusedCategory: .audioAndVideo, isRightPanel: true))
        for lowerCategory in SettingsCategory.allCases.dropFirst() {
            XCTAssertFalse(SettingsView.shouldRevealTopBarOnUpMove(isActiveTab: true, directionIsUp: true, focusedCategory: lowerCategory, isRightPanel: false))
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
            LibraryBrowseSnapshot(payload: libPayload, localItems: [], localOffset: 0, localHasMore: false, fetchedAt: Date(), refreshNonce: 1),
            for: "http://lunacore.local:8090#watchlist#all#all#recent#Stua#hdr10-512"
        )

        let store = AppSessionStore(defaults: scope.defaults)
        let pairedURL = try XCTUnwrap(URL(string: "https://media-box.example.test:8920"))
        store.completePairing(
            baseURL: pairedURL,
            token: "test-token-value-1234",
            pairedDevice: TvPairedDeviceInfo(
                deviceId: store.deviceID, deviceName: "Apple TV", roomName: "Stua",
                hardwareProfile: "hdr10-512", overrides: TvDeviceOverrides()
            )
        )
        XCTAssertEqual(store.appliedTLSConfiguredHost, "media-box.example.test")
        XCTAssertTrue(AppSessionStore.shouldTrustServerHost("media-box.example.test", configuredHost: store.appliedTLSConfiguredHost, allowSelfSignedLanTLS: store.allowSelfSignedLanTLS))

        let prevNonce = store.homeRefreshNonce
        store.unpairDevice()
        XCTAssertEqual(CatalogBrowseMemoryCache.shared.entryCount, 0)
        XCTAssertEqual(LibraryBrowseMemoryCache.shared.entryCount, 0)
        XCTAssertNotEqual(store.homeRefreshNonce, prevNonce)

        store.resetAllConnectionSettings()
        XCTAssertNil(store.serverBaseURL)
        XCTAssertNil(store.appliedTLSConfiguredHost)
        XCTAssertFalse(AppSessionStore.shouldTrustServerHost("media-box.example.test", configuredHost: store.appliedTLSConfiguredHost, allowSelfSignedLanTLS: store.allowSelfSignedLanTLS))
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
        store.setRoomAndProfile(roomName: "Stua", hardwareProfile: "hdr10-512")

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
                    caps: DisplayCapabilities(supportsHDR: true, supportsDolbyVision: lockMode == .kjellerstua, supportsHDR10: true, supportsHLG: true)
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
            rootView: MainNavigationShell(engine: engineScope.engine).environment(store).environment(store.comfort)
        )
        window.rootViewController = shellHost
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 150_000_000)
        let installers = collectDescendants(of: shellHost).compactMap { $0 as? BackdropInstallerViewController }
        XCTAssertFalse(installers.isEmpty)
        try assertCanvasUIColor(window.backgroundColor)
    }

    @MainActor
    private func collectDescendants(of controller: UIViewController) -> [UIViewController] {
        var result: [UIViewController] = []
        for child in controller.children {
            result.append(child)
            result.append(contentsOf: collectDescendants(of: child))
        }
        return result
    }

    private func assertCanvasUIColor(_ color: UIColor?, file: StaticString = #filePath, line: UInt = #line) throws {
        let resolved = try XCTUnwrap(color, file: file, line: line).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&r, green: &g, blue: &b, alpha: &a), file: file, line: line)
        XCTAssertEqual(Double(r), 10.0 / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(g), 9.0 / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(b), 8.0 / 255.0, accuracy: 0.01, file: file, line: line)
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
        XCTAssertEqual(Array(try XCTUnwrap(dvAtoms["dvcC"]).prefix(5)), [0x01, 0x00, 0x10, 0x35, 0x10])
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
    func testSearchTopBarOverlayAndLibraryLoadScrollHelpers() async throws {
        // 1. MainNavigationShell.isSearchTopBarOverlayVisible + LunaNavigationBarVisibility
        XCTAssertTrue(MainNavigationShell.isSearchTopBarOverlayVisible(selectedTab: .search, isTopBarHidden: false))
        XCTAssertFalse(MainNavigationShell.isSearchTopBarOverlayVisible(selectedTab: .search, isTopBarHidden: true))
        for tab in MainNavigationTab.allCases where tab != .search {
            XCTAssertFalse(MainNavigationShell.isSearchTopBarOverlayVisible(selectedTab: tab, isTopBarHidden: false))
            XCTAssertFalse(MainNavigationShell.isSearchTopBarOverlayVisible(selectedTab: tab, isTopBarHidden: true))
        }

        let visibility = LunaNavigationBarVisibility()
        visibility.syncActiveTab(.search)
        XCTAssertFalse(MainNavigationShell.isSearchTopBarOverlayVisible(selectedTab: .search, isTopBarHidden: visibility.isTopBarHidden))
        visibility.handleUpNavigationToRevealTopBar(now: Date(timeIntervalSinceReferenceDate: 4_000))
        XCTAssertTrue(MainNavigationShell.isSearchTopBarOverlayVisible(selectedTab: .search, isTopBarHidden: visibility.isTopBarHidden))
        visibility.requestContentEntryFocus(for: .search)
        XCTAssertFalse(MainNavigationShell.isSearchTopBarOverlayVisible(selectedTab: .search, isTopBarHidden: visibility.isTopBarHidden))

        // 2. LibraryHubView.shouldScrollToTopOnLoadCompletion + UIWindow render
        XCTAssertTrue(LibraryHubView.shouldScrollToTopOnLoadCompletion(isLoading: false, entryCardID: nil))
        XCTAssertFalse(LibraryHubView.shouldScrollToTopOnLoadCompletion(isLoading: true, entryCardID: nil))
        XCTAssertFalse(LibraryHubView.shouldScrollToTopOnLoadCompletion(isLoading: false, entryCardID: "movie:tmdb:100"))
        XCTAssertFalse(LibraryHubView.shouldScrollToTopOnLoadCompletion(isLoading: true, entryCardID: "movie:tmdb:100"))

        // 3. SearchView + TVSearchContainerHost top-bar overlay offset, searchBar alpha & escape bridge
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.searchoverlay")
        defer { scope.cleanup() }
        let store = AppSessionStore(defaults: scope.defaults)

        let windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = windowScene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let libraryHost = UIHostingController(
            rootView: LibraryHubView(viewModel: LibraryViewModel(), isActiveTab: true)
                .environment(store)
                .environment(store.comfort)
        )
        window.rootViewController = libraryHost
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 40_000_000)
        XCTAssertEqual(libraryHost.view.bounds.size, CGSize(width: 1920, height: 1080))

        let searchOverlayHost = UIHostingController(
            rootView: SearchView(
                viewModel: SearchViewModel(initialQuery: "", isRootTab: true),
                initialQuery: "",
                isRootTab: true,
                isActiveTab: true,
                isTopBarOverlayVisible: true
            )
            .environment(store)
            .environment(store.comfort)
        )
        window.rootViewController = searchOverlayHost
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 80_000_000)
        window.layoutIfNeeded()

        let overlayContainer = try XCTUnwrap(
            collectDescendants(of: searchOverlayHost).compactMap { $0 as? UISearchContainerViewController }.first
        )
        XCTAssertEqual(overlayContainer.searchController.searchBar.alpha, 0, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(overlayContainer.view.frame.minY, 112)
        let overlayBridge = try XCTUnwrap(
            overlayContainer.parent?.view.subviews.first(where: { abs($0.bounds.height - 2) < 0.5 })
        )
        XCTAssertFalse(overlayBridge.canBecomeFocused)

        let searchStandardHost = UIHostingController(
            rootView: SearchView(
                viewModel: SearchViewModel(initialQuery: "", isRootTab: true),
                initialQuery: "",
                isRootTab: true,
                isActiveTab: true,
                isTopBarOverlayVisible: false
            )
            .environment(store)
            .environment(store.comfort)
        )
        window.rootViewController = searchStandardHost
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 150_000_000)
        window.layoutIfNeeded()

        let standardContainer = try XCTUnwrap(
            collectDescendants(of: searchStandardHost).compactMap { $0 as? UISearchContainerViewController }.first
        )
        XCTAssertEqual(standardContainer.searchController.searchBar.alpha, 1, accuracy: 0.001)
        XCTAssertLessThan(standardContainer.view.frame.minY, 10)
        let standardBridge = try XCTUnwrap(
            standardContainer.parent?.view.subviews.first(where: { abs($0.bounds.height - 2) < 0.5 })
        )
        XCTAssertTrue(standardBridge.canBecomeFocused)

        // Direct TVSearchHostViewController<EmptyView> toggle + focus-escape verification
        var revealCallbackCount = 0
        let makeHost: (Bool, Bool, Int) -> TVSearchContainerHost<EmptyView> = { isActive, overlayVisible, nonce in
            TVSearchContainerHost(
                query: .constant(""), placeholder: LunaCopy.searchPlaceholder,
                isRootTab: true, isActiveTab: isActive, isTopBarOverlayVisible: overlayVisible,
                focusSearchFieldNonce: nonce,
                onRevealTopBar: { revealCallbackCount += 1 }, onMenuRevealTopBar: {}, onSuppressMenuReveal: {}, onSubmit: {}
            ) { EmptyView() }
        }
        let containerHost = UIHostingController(rootView: makeHost(true, true, 0))
        window.rootViewController = containerHost
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 60_000_000)
        window.layoutIfNeeded()

        let hostVC = try XCTUnwrap(
            collectDescendants(of: containerHost).compactMap { $0 as? TVSearchHostViewController<EmptyView> }.first
        )
        XCTAssertEqual(hostVC.currentSearchContainerTopConstant, TVSearchHostViewController<EmptyView>.topBarOverlayOffset, accuracy: 0.001)
        XCTAssertEqual(hostVC.currentSearchBarAlpha, 0, accuracy: 0.001)
        XCTAssertFalse(hostVC.isTopEscapeBridgeEnabled)

        containerHost.rootView = makeHost(true, false, 1)
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 280_000_000)
        window.layoutIfNeeded()

        XCTAssertEqual(hostVC.currentSearchContainerTopConstant, 0, accuracy: 0.001)
        XCTAssertEqual(hostVC.currentSearchBarAlpha, 1, accuracy: 0.001)
        XCTAssertTrue(hostVC.isTopEscapeBridgeEnabled)
        XCTAssertFalse(hostVC.isTopBarRevealed)
        let hostBridge = try XCTUnwrap(hostVC.view.subviews.first(where: { abs($0.bounds.height - 2) < 0.5 }))
        XCTAssertTrue(hostBridge.canBecomeFocused)

        // Escape bridge redirect sets isTopBarRevealed = true and cycling isActiveTab resets it cleanly
        hostVC.triggerTopBarRevealFromEscapeBridge()
        XCTAssertEqual(revealCallbackCount, 1)
        XCTAssertTrue(hostVC.isTopBarRevealed)
        XCTAssertFalse(hostVC.isTopEscapeBridgeEnabled)
        XCTAssertFalse(hostBridge.canBecomeFocused)

        containerHost.rootView = makeHost(false, false, 1)
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 40_000_000)
        XCTAssertFalse(hostVC.isTopBarRevealed)
        XCTAssertFalse(hostVC.isTopEscapeBridgeEnabled)
        XCTAssertFalse(hostBridge.canBecomeFocused)

        containerHost.rootView = makeHost(true, false, 1)
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 40_000_000)
        XCTAssertFalse(hostVC.isTopBarRevealed)
        XCTAssertTrue(hostVC.isTopEscapeBridgeEnabled)
        XCTAssertTrue(hostBridge.canBecomeFocused)
    }
}
