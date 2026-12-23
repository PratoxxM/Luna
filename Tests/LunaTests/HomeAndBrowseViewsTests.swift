import CoreGraphics
import Foundation
import LunaEngine
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class HomeAndBrowseViewsTests: XCTestCase {
    @MainActor
    func testHomeViewDynamicRowsTonightSpotlightShelfGeometryAndMediaCardMutator() throws {
        let basePayload = PreviewMockFixtures.homeResponse
        let rows = CatalogShelfIndexer.prepareVisibleRows(from: basePayload)
        XCTAssertEqual(HomeView.effectiveDisplayRows(rows: rows, tonight: basePayload.tonight).count, rows.count)

        let spotlightCard = PreviewMockFixtures.dunePartTwoCard
        let coldTonight = TvTonightPayload(
            ok: true,
            reason: "new_on_nvme",
            reasonLabel: "Nytt på NVMe · Starter umiddelbart",
            item: spotlightCard
        )
        let nonContinueRows = rows.filter { $0.rowId != "medialogg-continue" && $0.sourceKind != "system_continue" }
        let augmented = HomeView.effectiveDisplayRows(rows: nonContinueRows, tonight: coldTonight)
        XCTAssertEqual(augmented.first?.rowId, "tonight-spotlight")
        XCTAssertEqual(augmented.first?.items.first?.itemId, spotlightCard.itemId)

        let filtered = CatalogShelfIndexer.filterVisibleRows([
            TvShelfRow(rowId: "empty", title: "Tom", rowStyle: "poster", items: []),
            TvShelfRow(rowId: "upcoming-episodes", title: "Kommende", rowStyle: "upcoming_backdrop", sourceKind: "system_upcoming", items: [spotlightCard]),
        ])
        XCTAssertEqual(filtered.map(\.rowId), ["upcoming-episodes"])

        // 6-column poster row, 3-column & 4-column backdrop geometry inside 80 pt gutters
        let posterRowWidth = 2 * LunaTheme.horizontalGutter + 6 * ShelfRowView.posterCardWidth + 5 * ShelfRowView.posterCardSpacing
        XCTAssertEqual(posterRowWidth, 1920.0, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.posterCardWidth, LunaTokens.Layout.gridPosterW, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.posterCardHeight, LunaTokens.Layout.gridPosterH, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.posterTrailingClearTailWidth, 50.0, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.posterTrailingFadeWidth, 14.0, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.headerToShelfSpacing, 17.0, accuracy: 0.1)
        XCTAssertEqual(HomeView.contentTopPadding, 130.0, accuracy: 0.1)
        XCTAssertEqual(HomeView.rowStackSpacing, 12.0, accuracy: 0.1)
        XCTAssertEqual(CustomRowBrowseView.headerToGridSpacing, 26.0, accuracy: 0.1)

        XCTAssertEqual(ShelfRowView.continueBackdropWidth, 564)
        XCTAssertEqual(ShelfRowView.continueBackdropHeight, 317)
        XCTAssertEqual(ShelfRowView.continueCardSpacing, 34)
        XCTAssertEqual(2 * LunaTheme.horizontalGutter + 3 * ShelfRowView.continueBackdropWidth + 2 * ShelfRowView.continueCardSpacing, 1920)
        let threeCol = ShelfRowView.resolvedCompactBackdropMetrics(itemCount: 3)
        let fourCol = ShelfRowView.resolvedCompactBackdropMetrics(itemCount: 4)
        XCTAssertEqual(2 * LunaTheme.horizontalGutter + 3 * threeCol.width + 2 * threeCol.spacing, 1920.0, accuracy: 0.1)
        XCTAssertLessThan(threeCol.height, ShelfRowView.continueBackdropHeight)
        XCTAssertEqual(fourCol.width, ShelfRowView.compactBackdropWidth, accuracy: 0.1)
        XCTAssertEqual(fourCol.height, ShelfRowView.compactBackdropHeight, accuracy: 0.1)
        XCTAssertEqual(2 * LunaTheme.horizontalGutter + 4 * ShelfRowView.compactBackdropWidth + 3 * ShelfRowView.compactBackdropSpacing, 1920)

        let newRow = TvShelfRow(rowId: "new-episodes", title: "Nye episoder", sourceKind: "active_series", items: [])
        XCTAssertTrue(ShelfRowView.isNewEpisodesRow(newRow))
        let popRow = TvShelfRow(rowId: "popular", title: "Populært nå", sourceKind: "catalog", items: [])
        XCTAssertFalse(ShelfRowView.isNewEpisodesRow(popRow))

        // Card title contrast, z-order, scrim & leading episode meta prefixes
        try assertRGB(PosterCardView.focusedTitleColor, r: 244, g: 235, b: 221)
        try assertRGB(PosterCardView.restingTitleColor, r: 207, g: 195, b: 180)
        XCTAssertGreaterThan(PosterCardView.captionFocusedZIndex, PosterCardView.artworkFocusedZIndex)
        try assertRGB(BackdropCardView.focusedTitleColor, r: 244, g: 235, b: 221)
        try assertRGB(BackdropCardView.restingTitleColor, r: 207, g: 195, b: 180)
        XCTAssertGreaterThan(BackdropCardView.captionFocusedZIndex, BackdropCardView.artworkFocusedZIndex)
        XCTAssertEqual(BackdropCardView.progressScrimStartLocation, 0.76, accuracy: 0.001)
        try assertRGB(BackdropCardView.continuePlayTriangleColor, r: 234, g: 219, b: 195)
        XCTAssertEqual(BackdropCardView.continuePlayTriangleOffsetX, 1.5, accuracy: 0.01)

        let newSeriesCard = TvMediaCard(itemId: "series:tmdb:1001", mediaType: "series", ids: TvMediaIds(tmdb: 1001), title: "Eksempelserie", year: 2024, imdbRating: 8.2, hasNewEpisode: true)
        XCTAssertEqual(PosterCardView.resolvedLeadingMetaPrefix(for: newSeriesCard, showTechnicalMeta: false, preferEpisodeMeta: true), "Ny episode")
        let newEpWithCode = TvMediaCard(itemId: "series:tmdb:1002", mediaType: "series", ids: TvMediaIds(tmdb: 1002), title: "Eksempelserie 2", episodeCode: "S02E05", hasNewEpisode: true)
        XCTAssertEqual(PosterCardView.resolvedLeadingMetaPrefix(for: newEpWithCode, showTechnicalMeta: false, preferEpisodeMeta: true), "Ny · S2E5")
        XCTAssertEqual(PosterCardView.resolvedLeadingMetaPrefix(for: newEpWithCode, showTechnicalMeta: false, preferEpisodeMeta: true, suppressNewLabel: true), "S2 · E5")
        let movieCard = TvMediaCard(itemId: "movie:tmdb:2001", mediaType: "movie", ids: TvMediaIds(tmdb: 2001), title: "Eksempelfilm", year: 2025, imdbRating: 8.0)
        XCTAssertNil(PosterCardView.resolvedLeadingMetaPrefix(for: movieCard, showTechnicalMeta: false, preferEpisodeMeta: true))

        XCTAssertNil(BackdropCardView.resolvedContinueTopBadge(for: PreviewMockFixtures.luksusfellenCard))
        XCTAssertEqual(BackdropCardView.resolvedContinueTopBadge(for: PreviewMockFixtures.lykkelandCard)?.label, "Fra iPhone")
        XCTAssertEqual(BackdropCardView.resolvedContinueTopBadge(for: PreviewMockFixtures.lykkelandCard)?.showsAmberDot, false)
        XCTAssertEqual(BackdropCardView.resolvedContinueTopBadge(for: PreviewMockFixtures.severanceCard)?.label, "I kveld")
        XCTAssertTrue(BackdropCardView.showsFocusedContinuePlayBadge(variant: .continueWatching, isFocused: true))
        XCTAssertFalse(BackdropCardView.showsFocusedContinuePlayBadge(variant: .continueWatching, isFocused: false))
        XCTAssertFalse(BackdropCardView.showsFocusedContinuePlayBadge(variant: .upcomingEpisode, isFocused: true))

        // MediaCardMutator playback launch rules
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.mutator")
        defer { scope.cleanup() }
        let store = AppSessionStore(defaults: scope.defaults)

        let upcomingCard = TvMediaCard(itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396), title: "Severance", availability: TvAvailabilityInfo(state: "upcoming", tier: "usenet"))
        XCTAssertFalse(MediaCardMutator.canLaunchPlayback(for: upcomingCard))
        MediaCardMutator.launchPlayback(for: upcomingCard, sessionStore: store)
        XCTAssertNil(store.activePlaybackTarget)

        let readyCard = TvMediaCard(itemId: "movie:tmdb:693134", mediaType: "movie", ids: TvMediaIds(tmdb: 693134), title: "Dune: Part Two", availability: TvAvailabilityInfo(state: "instant", tier: "nvme"))
        XCTAssertTrue(MediaCardMutator.canLaunchPlayback(for: readyCard))
        MediaCardMutator.launchPlayback(for: readyCard, sessionStore: store)
        XCTAssertEqual(store.activePlaybackTarget?.itemId, "movie:tmdb:693134")

        let continueSeriesCard = TvMediaCard(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
            title: "Severance", episodeCode: "S01E04", episodeTitle: nil,
            directPlayTarget: TvDirectPlayTarget(itemId: "episode:tmdb:95396:s1:e4", mediaType: "episode", tmdbId: 95396, season: 1, episode: 4, startPositionSeconds: 120, mode: "resume"),
            nextUp: TvNextUpPointer(season: 1, episode: 4)
        )
        let resolvedTarget = MediaCardMutator.resolvePlayTarget(for: continueSeriesCard)
        XCTAssertEqual(resolvedTarget.itemId, "episode:tmdb:95396:s1:e4")
        XCTAssertEqual(resolvedTarget.seriesTitle, "Severance")

        let base = try XCTUnwrap(URL(string: "http://lunacore.local:8090"))
        let client = LunaCoreClient(baseURL: base, deviceID: "tv-card-test", deviceToken: "tok", allowSelfSignedLanTLS: false)
        let shelf = ShelfRowView(
            row: augmented[0], tonightReasonLabel: coldTonight.reasonLabel, isDefaultFocusRow: true,
            mountedTracker: MountedEntryCardTracker(), entryCardKey: nil, entryFocusNonce: 0,
            focusNamespace: Namespace().wrappedValue, client: client,
            onSelectCard: { _ in }, onPlayContinueCard: { _ in }, onPickSourceForCard: { _ in },
            onToggleWatchlist: { _ in }, onMarkWatched: { _ in }, onRemoveFromOngoing: { _ in },
            onRemoveFromList: { _, _ in }, onSeeAllRow: { _ in }
        )
        XCTAssertEqual(shelf.tonightReasonLabel, coldTonight.reasonLabel)
    }

    @MainActor
    func testCatalogFilterBarLibraryPersonHeadersAndSearchInlineKeyboardUI() async throws {
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.ui.browse")
        defer { scope.cleanup() }
        let store = AppSessionStore(defaults: scope.defaults)

        let windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = windowScene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let genreChip = try JSONDecoder().decode(
            TvGenreChip.self,
            from: Data(#"{"slug":"komedie","label":"Komedie","browsePath":"/api/tv/v2/catalog/movie?genre=komedie"}"#.utf8)
        )
        let norskChip = try XCTUnwrap(PreviewMockFixtures.genreChips.first(where: { $0.slug == "norsk" }))
        XCTAssertTrue(CatalogBrowseViewModel.isNorwegianGenreChip(norskChip))
        XCTAssertFalse(CatalogBrowseViewModel.isNorwegianGenreChip(genreChip))
        XCTAssertEqual(CatalogFilterBarView.localIconName, "internaldrive")
        XCTAssertEqual(CatalogFilterBarView.norskIconName, "globe")
        XCTAssertEqual(LunaFilterSortTriggerButton.trailingIconName, "chevron.down")
        XCTAssertEqual(LunaFilterHideWatchedButton.iconName(isActive: false), "eye.slash")
        XCTAssertEqual(LunaFilterHideWatchedButton.iconName(isActive: true), "eye.slash.fill")
        XCTAssertEqual(CatalogFilterBarView.compactGenreLabel("Sci-Fi og fantasy", slug: "sci-fi"), "Sci-Fi")
        XCTAssertEqual(CatalogFilterBarView.genreTriggerTitle(selectedGenreSlug: nil, selectedGenreLabel: nil, availableGenres: [genreChip]), "Sjanger: Alle")
        XCTAssertEqual(CatalogFilterBarView.genreTriggerTitle(selectedGenreSlug: "komedie", selectedGenreLabel: "Komedie", availableGenres: [genreChip]), "Sjanger: Komedie")
        XCTAssertEqual(CatalogFilterBarView.formattedResultCount(count: 13, hasMore: false), "13 titler")
        XCTAssertEqual(CatalogFilterBarView.formattedResultCount(count: 1, hasMore: false), "1 tittel")
        XCTAssertEqual(CatalogFilterBarView.formattedResultCount(count: 24, hasMore: true), "24+ titler")
        XCTAssertNil(CatalogFilterBarView.formattedResultCount(count: 0, hasMore: false))
        XCTAssertFalse(CatalogFilterBarView.hasActiveFilters(selectedGenreSlug: nil, norskOnly: false, localOnly: false, unwatchedOnly: false))
        XCTAssertTrue(CatalogFilterBarView.hasActiveFilters(selectedGenreSlug: nil, norskOnly: true, localOnly: false, unwatchedOnly: false))
        XCTAssertEqual(PersonFilmographyHeaderView.subtitleText(role: "Skuespiller", count: 7), "Skuespiller\u{00A0}· 7 titler")

        // Filter bar height parity with/without realGenres & callback wiring
        let chip = try JSONDecoder().decode(
            TvGenreChip.self,
            from: Data(#"{"slug":"drama","label":"Drama","browsePath":"/api/tv/v2/catalog/movie?genre=drama"}"#.utf8)
        )
        var focusEvents: [Bool] = []
        var scrollTopCount = 0
        var moveDownCount = 0
        let emptyGenresBar = CatalogFilterBarView(
            categoryTitle: "Filmer", realGenres: [],
            selectedSort: .constant("popular"), localOnly: .constant(false), unwatchedOnly: .constant(false), norskOnly: .constant(false),
            selectedGenreSlug: .constant(nil), selectedGenreLabel: .constant(nil),
            entryFocusNonce: 0, isEntryActive: true,
            onScrollToTop: { scrollTopCount += 1 },
            onMoveDown: { moveDownCount += 1 },
            onFocusPresenceChanged: { focusEvents.append($0) }
        )
        let withGenresBar = CatalogFilterBarView(
            categoryTitle: "Filmer", realGenres: [chip],
            selectedSort: .constant("popular"), localOnly: .constant(false), unwatchedOnly: .constant(false), norskOnly: .constant(false),
            selectedGenreSlug: .constant(nil), selectedGenreLabel: .constant(nil),
            entryFocusNonce: 0, isEntryActive: true,
            onScrollToTop: {}, onMoveDown: {}
        )
        let emptyGenresHeight = UIHostingController(rootView: emptyGenresBar).sizeThatFits(in: CGSize(width: 1920, height: 1080)).height
        let withGenresHeight = UIHostingController(rootView: withGenresBar).sizeThatFits(in: CGSize(width: 1920, height: 1080)).height
        XCTAssertEqual(emptyGenresHeight, withGenresHeight, accuracy: 0.5)
        emptyGenresBar.onFocusPresenceChanged(true)
        emptyGenresBar.onFocusPresenceChanged(false)
        emptyGenresBar.onScrollToTop()
        emptyGenresBar.onMoveDown()
        XCTAssertEqual(focusEvents, [true, false])
        XCTAssertEqual(scrollTopCount, 1)
        XCTAssertEqual(moveDownCount, 1)

        // Poster row sizing across storage states
        let ssdCard = TvMediaCard(itemId: "movie:tmdb:101", mediaType: "movie", ids: TvMediaIds(tmdb: 101), title: "SSD Film", year: 2024, imdbRating: 8.5, availability: TvAvailabilityInfo(state: "instant", tier: "ssd"))
        let archiveCard = TvMediaCard(itemId: "movie:tmdb:102", mediaType: "movie", ids: TvMediaIds(tmdb: 102), title: "Arkiv Film", year: 2017, imdbRating: 8.0, availability: TvAvailabilityInfo(state: "instant", tier: "archive"))
        let splitCard = TvMediaCard(itemId: "series:tmdb:103", mediaType: "series", ids: TvMediaIds(tmdb: 103), title: "Split Serie", year: 2008, imdbRating: 7.8, availability: TvAvailabilityInfo(state: "instant", tier: "ssd_archive"))
        let posterRowSize = UIHostingController(
            rootView: HStack(spacing: LunaTokens.Layout.gridCardGap) {
                PosterCardView(card: ssdCard, client: nil, width: LunaTokens.Layout.gridPosterW, showRestingTitle: true, onSelect: {})
                PosterCardView(card: archiveCard, client: nil, width: LunaTokens.Layout.gridPosterW, showRestingTitle: true, onSelect: {})
                PosterCardView(card: splitCard, client: nil, width: LunaTokens.Layout.gridPosterW, showRestingTitle: true, onSelect: {})
            }.environment(store.comfort)
        ).sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertGreaterThan(posterRowSize.width, LunaTokens.Layout.gridPosterW * 3)
        XCTAssertGreaterThan(posterRowSize.height, (LunaTokens.Layout.gridPosterW * 1.5).rounded())

        // Search filter visibility, spacing, full-screen UISearchContainerViewController & keyboard layout
        XCTAssertFalse(SearchView.shouldShowKindFilterRow(trimmedQuery: ""))
        XCTAssertFalse(SearchView.shouldShowKindFilterRow(trimmedQuery: "   "))
        XCTAssertFalse(SearchView.shouldShowKindFilterRow(trimmedQuery: "a"))
        XCTAssertTrue(SearchView.shouldShowKindFilterRow(trimmedQuery: "Sh"))
        XCTAssertTrue(SearchView.shouldShowKindFilterRow(trimmedQuery: "Scrubs"))
        XCTAssertTrue(SearchView.shouldShowKindFilterRow(trimmedQuery: "Eksempel"))
        XCTAssertEqual(SearchView.clearRecentHistoryIconName, "xmark.circle")
        XCTAssertLessThan(SearchView.activeSearchSectionSpacing, SearchView.idleSearchSectionSpacing)

        let textFieldHost = UIHostingController(rootView: LunaTextField(LunaCopy.searchPlaceholder, text: .constant(""), leadingSystemImage: "magnifyingglass").environment(store.comfort))
        XCTAssertGreaterThanOrEqual(textFieldHost.sizeThatFits(in: CGSize(width: 680, height: 120)).height, LunaTokens.Layout.controlH)
        window.rootViewController = textFieldHost
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 40_000_000)
        for tf in collectTextFields(in: window) {
            XCTAssertFalse(tf.canBecomeFocused)
            XCTAssertFalse(tf.isFirstResponder)
        }

        let previewStore = AppSessionStore(
            previewConfiguration: PreviewLaunchConfiguration(screen: .search, focusDirection: .select)
        )
        let searchVM = SearchViewModel(initialQuery: "", isRootTab: true)
        let searchHost = UIHostingController(
            rootView: SearchView(viewModel: searchVM, initialQuery: "", isRootTab: true, isActiveTab: true)
                .environment(previewStore)
                .environment(previewStore.comfort)
        )
        window.rootViewController = searchHost
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 140_000_000)
        XCTAssertEqual(searchHost.view.bounds.size, CGSize(width: 1920, height: 1080))
        XCTAssertNil(searchHost.presentedViewController)
        let searchContainers = TestViewTree.collectViewControllers(includingRoot: true, of: searchHost)
            .compactMap { $0 as? ObsidianSearchContainerViewController }
        XCTAssertEqual(searchContainers.count, 1)
        let searchContainer = try XCTUnwrap(searchContainers.first)
        let resultsHost = try XCTUnwrap(searchContainer.searchController.searchResultsController as? SearchResultsHostingController)
        XCTAssertEqual(resultsHost.safeAreaRegions, [.container, .keyboard])
        XCTAssertEqual(resultsHost.additionalSafeAreaInsets, .zero)
        XCTAssertNil(resultsHost.contentScrollView(for: .top))
        XCTAssertEqual(searchContainer.overrideUserInterfaceStyle, .dark)
        XCTAssertEqual(searchContainer.searchController.overrideUserInterfaceStyle, .dark)
        XCTAssertEqual(searchContainer.searchController.obscuresBackgroundDuringPresentation, false)
        XCTAssertEqual(searchContainer.searchController.searchBar.keyboardAppearance, .dark)
        XCTAssertGreaterThanOrEqual(searchContainer.view.bounds.height, 800)
        XCTAssertTrue(ObsidianSearchContainerViewController.isSpecialKeyboardKeyLabel("123"))
        XCTAssertTrue(ObsidianSearchContainerViewController.isSpecialKeyboardKeyLabel("SPACE"))
        XCTAssertFalse(ObsidianSearchContainerViewController.isSpecialKeyboardKeyLabel("a"))

        // (a) Verify searchBar and UIKit inline keyboard are both visible and do not overlap in Y
        searchContainer.focusSearchBar()
        let searchBar = searchContainer.searchController.searchBar
        var visibleKeyboardViews: [UIView] = []
        for _ in 0..<40 {
            window.layoutIfNeeded()
            visibleKeyboardViews = collectKeyboardSubviews(in: window, excluding: resultsHost.view, searchBar: searchBar)
            if !visibleKeyboardViews.isEmpty { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        // Let the first keyboard layout and the deferred chrome strip settle before measuring.
        try? await Task.sleep(nanoseconds: 450_000_000)
        window.layoutIfNeeded()
        visibleKeyboardViews = collectKeyboardSubviews(in: window, excluding: resultsHost.view, searchBar: searchBar)
        XCTAssertFalse(searchBar.isHidden)
        XCTAssertGreaterThan(searchBar.alpha, 0.9)
        let barFrame = searchBar.convert(searchBar.bounds, to: window)
        let searchTextField = try XCTUnwrap(collectTextFields(in: searchBar).first)
        XCTAssertFalse(searchTextField.isHidden)
        XCTAssertGreaterThan(searchTextField.alpha, 0.9)
        let textFieldFrame = searchTextField.convert(searchTextField.bounds, to: window)
        XCTAssertGreaterThanOrEqual(textFieldFrame.height, 40)
        XCTAssertNil(searchTextField.layer.sublayers?.first(where: { $0.name == "luna.searchField.dictationHint" }))

        XCTAssertFalse(visibleKeyboardViews.isEmpty, "Expected visible UIKit keyboard subview in 1920x1080 window")
        let kbMinY = try XCTUnwrap(visibleKeyboardViews.map { $0.convert($0.bounds, to: window).minY }.min())
        XCTAssertLessThanOrEqual(textFieldFrame.maxY, kbMinY + 1.0)
        for kbView in visibleKeyboardViews {
            let kbRect = kbView.convert(kbView.bounds, to: window)
            XCTAssertFalse(kbRect.intersects(textFieldFrame), "Keyboard view \(type(of: kbView)) \(kbRect) overlaps search text field \(textFieldFrame)")
            if !kbView.isDescendant(of: searchBar) {
                XCTAssertLessThanOrEqual(barFrame.maxY, kbRect.minY + 1.0)
            }
        }

        // (b) Programmatic text entry via UISearchResultsUpdating updates query, filter visibility, and results
        let updater = try XCTUnwrap(searchContainer.searchController.searchResultsUpdater)
        searchBar.text = "Scrubs"
        updater.updateSearchResults(for: searchContainer.searchController)
        for _ in 0..<30 where searchVM.query != "Scrubs" {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(searchVM.query, "Scrubs")
        XCTAssertEqual(searchBar.text, "Scrubs")
        XCTAssertEqual(searchVM.trimmedQuery, "Scrubs")
        XCTAssertTrue(SearchView.shouldShowKindFilterRow(trimmedQuery: searchVM.trimmedQuery))

        searchBar.text = "Dune"
        updater.updateSearchResults(for: searchContainer.searchController)
        for _ in 0..<60 where searchVM.query != "Dune" || !searchVM.hasCompletedSearchForCurrentQuery {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        window.layoutIfNeeded()
        XCTAssertEqual(searchVM.query, "Dune")
        XCTAssertTrue(searchVM.hasCompletedSearchForCurrentQuery)
        XCTAssertFalse(searchVM.results.isEmpty)
        XCTAssertFalse(searchVM.people.isEmpty)
        XCTAssertGreaterThanOrEqual(resultsHost.view.bounds.height, 600)
        XCTAssertFalse(resultsHost.view.isHidden)

        searchBar.text = ""
        updater.updateSearchResults(for: searchContainer.searchController)
        for _ in 0..<30 where !searchVM.query.isEmpty {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(searchVM.query, "")
        XCTAssertFalse(SearchView.shouldShowKindFilterRow(trimmedQuery: searchVM.trimmedQuery))

        let duneSearchHost = UIHostingController(rootView: SearchView(viewModel: SearchViewModel(initialQuery: "Dune", isRootTab: false), initialQuery: "Dune", isRootTab: false, isActiveTab: true).environment(previewStore).environment(previewStore.comfort))
        window.rootViewController = duneSearchHost
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(duneSearchHost.view.bounds.size, CGSize(width: 1920, height: 1080))
        XCTAssertNil(duneSearchHost.presentedViewController)

        let personHost = UIHostingController(
            rootView: NavigationStack {
                CustomRowBrowseView(title: "Timothée Chalamet", pathOrRowId: "person:1190668")
            }
            .environment(store)
            .environment(store.comfort)
        )
        window.rootViewController = personHost
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 40_000_000)
        XCTAssertEqual(personHost.view.bounds.size, CGSize(width: 1920, height: 1080))
        _ = LibraryHubView(viewModel: LibraryViewModel(), isActiveTab: true)
    }

    @MainActor
    func testMainNavigationShellSearchDownPreviewHidesNativeTabBarAndShowsDuneResults() async throws {
        let engineScope = try SharedTestEngineScope()
        defer { engineScope.stop() }
        let config = PreviewLaunchConfiguration(screen: .search, focusDirection: .down)
        let previewStore = AppSessionStore(previewConfiguration: config)
        let windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = windowScene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let host = UIHostingController(
            rootView: MainNavigationShell(playbackEngine: engineScope.engine, previewConfiguration: config)
                .environment(previewStore)
                .environment(previewStore.comfort)
        )
        window.rootViewController = host
        window.makeKeyAndVisible()

        var searchContainer: ObsidianSearchContainerViewController?
        for _ in 0..<50 {
            window.layoutIfNeeded()
            let allVCs = TestViewTree.collectViewControllers(includingRoot: true, of: host)
            let containers = allVCs.compactMap { $0 as? ObsidianSearchContainerViewController }
            let tabs = allVCs.compactMap { $0 as? UITabBarController }
            let focusedInTabBar: Bool = {
                guard let focusedView = UIFocusSystem.focusSystem(for: window)?.focusedItem as? UIView else { return false }
                return tabs.contains { focusedView.isDescendant(of: $0.tabBar) }
            }()
            if let container = containers.first,
               let resultsView = container.resultsHostingController.viewIfLoaded,
               resultsView.window != nil,
               !resultsView.isHidden,
               !focusedInTabBar {
                searchContainer = container
                break
            }
            if let container = containers.first,
               let resultsView = container.resultsHostingController.viewIfLoaded,
               resultsView.window != nil,
               !resultsView.isHidden {
                searchContainer = container
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        let tabControllers = TestViewTree.collectViewControllers(includingRoot: true, of: host)
            .compactMap { $0 as? UITabBarController }
        XCTAssertFalse(tabControllers.isEmpty)
        for tab in tabControllers {
            XCTAssertTrue(tab.isTabBarHidden)
            XCTAssertTrue(tab.tabBar.isHidden)
            XCTAssertFalse(tab.tabBar.isUserInteractionEnabled)
            XCTAssertEqual(tab.tabBar.alpha, 0, accuracy: 0.001)
        }

        let container = try XCTUnwrap(searchContainer)
        XCTAssertFalse(container.view.isHidden)
        XCTAssertGreaterThanOrEqual(container.view.bounds.height, 800)
        XCTAssertEqual(container.searchController.searchBar.text, "Dune")
        XCTAssertFalse(container.searchController.searchBar.isHidden)

        let resultsView = try XCTUnwrap(container.resultsHostingController.viewIfLoaded)
        XCTAssertNotNil(resultsView.window)
        XCTAssertFalse(resultsView.isHidden)
        XCTAssertGreaterThanOrEqual(resultsView.bounds.height, 500)

        if let focusedView = UIFocusSystem.focusSystem(for: window)?.focusedItem as? UIView {
            for tab in tabControllers {
                XCTAssertFalse(
                    focusedView.isDescendant(of: tab.tabBar),
                    "Focus remained in UITabBar: class=\(type(of: focusedView)) frame=\(focusedView.frame) tabBar.isHidden=\(tab.tabBar.isHidden) isTabBarHidden=\(tab.isTabBarHidden)"
                )
            }
        }
    }

    @MainActor
    private func collectTextFields(in view: UIView) -> [UITextField] {
        var result: [UITextField] = []
        if let tf = view as? UITextField { result.append(tf) }
        for subview in view.subviews { result.append(contentsOf: collectTextFields(in: subview)) }
        return result
    }

    @MainActor
    private func collectKeyboardSubviews(
        in view: UIView,
        excluding excludedView: UIView?,
        searchBar: UIView
    ) -> [UIView] {
        if let excludedView, view === excludedView || view.isDescendant(of: excludedView) {
            return []
        }
        // A hidden ancestor hides its whole subtree, so it cannot count as a visible keyboard.
        if view.isHidden || view.alpha <= 0.01 { return [] }
        var result: [UIView] = []
        let name = String(describing: type(of: view))
        let matchesKeyboardName = name.contains("Keyplane")
            || name.contains("KBKey")
            || name.contains("KeyboardLayout")
            || name.contains("SystemInput")
            || name.contains("Keyboard")
        let wrapsSearchBar = searchBar === view || searchBar.isDescendant(of: view)
        if matchesKeyboardName && !wrapsSearchBar && !(view is UITextField)
            && view.bounds.height >= 24 && view.bounds.height <= 260 && view.bounds.width >= 160 {
            result.append(view)
        }
        for subview in view.subviews {
            result.append(contentsOf: collectKeyboardSubviews(in: subview, excluding: excludedView, searchBar: searchBar))
        }
        return result
    }

    // MARK: - Custom row reload (A3)

    @MainActor
    func testCustomRowKeepsLoadedPagesWhenNothingChanged() {
        XCTAssertEqual(CustomRowReloadPolicy.action(
            loadedContentKey: "a", contentKey: "a", loadedRefreshNonce: 2, refreshNonce: 2, itemCount: 120
        ), .keep)
    }

    @MainActor
    func testCustomRowRefreshKeepsLoadedDepthAndContentChangeStartsOver() {
        XCTAssertEqual(CustomRowReloadPolicy.action(
            loadedContentKey: "a", contentKey: "a", loadedRefreshNonce: 2, refreshNonce: 3, itemCount: 120
        ), .refresh(loadedCount: 120))
        XCTAssertEqual(CustomRowReloadPolicy.action(
            loadedContentKey: "a", contentKey: "b", loadedRefreshNonce: 2, refreshNonce: 2, itemCount: 120
        ), .reloadFirstPage)
        XCTAssertEqual(CustomRowReloadPolicy.action(
            loadedContentKey: nil, contentKey: "a", loadedRefreshNonce: 0, refreshNonce: 0, itemCount: 0
        ), .reloadFirstPage)
    }

    // MARK: - Filter bar focus (A6)

    @MainActor
    func testFilterBarNeverRestoresFocusToHiddenResetButton() {
        let restored = CatalogFilterBarView.restoreFocusID(
            lastFocused: "reset-filters", fallback: "genre-all", hasActiveFilters: false
        )
        XCTAssertEqual(restored, "genre-all")
    }
}
