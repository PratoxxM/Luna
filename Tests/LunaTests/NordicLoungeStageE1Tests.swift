import CoreGraphics
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class NordicLoungeStageE1Tests: XCTestCase {
    @MainActor
    func testFormPrimitivesRecessedToggleWellAndInlineSyncStepper() throws {
        try assertRGB(LunaRecessedToggleWell.wellFillColor, r: 20, g: 16, b: 12)
        XCTAssertEqual(LunaRecessedToggleWell.wellPadding, 4.0, accuracy: 0.01)
        XCTAssertEqual(LunaRecessedToggleWell.wellOuterHeight, 50.0, accuracy: 0.01)

        try assertRGB(LunaInlineSyncStepper.wellFillColor, r: 20, g: 16, b: 12)
        XCTAssertEqual(LunaInlineSyncStepper.formattedOffset(0), "0 ms")
        XCTAssertEqual(LunaInlineSyncStepper.formattedOffset(50), "+50 ms")
        XCTAssertEqual(LunaInlineSyncStepper.formattedOffset(-25), "\u{2212}25 ms")
        XCTAssertFalse(LunaInlineSyncStepper.isCenterResetEnabled(offsetMs: 0, isEnabled: true))
        XCTAssertTrue(LunaInlineSyncStepper.isCenterResetEnabled(offsetMs: 25, isEnabled: true))
        XCTAssertFalse(LunaInlineSyncStepper.isCenterResetEnabled(offsetMs: 25, isEnabled: false))
        XCTAssertEqual(
            LunaInlineSyncStepper.centerTextColor(offsetMs: 50, isFocused: true, isHDRSafe: true),
            LunaTheme.hdrSafeTextPrimary
        )
        XCTAssertEqual(
            LunaInlineSyncStepper.centerTextColor(offsetMs: 50, isFocused: false, isHDRSafe: true),
            LunaTheme.primaryRestingIconColor
        )

        let canvas = CGSize(width: 960, height: 120)
        for offset in [0, 50] {
            for hdr in [false, true] {
                let well = LunaRecessedToggleWell(isOn: offset != 0, isFocused: false, isHDRSafe: hdr)
                let wellFit = UIHostingController(rootView: well).sizeThatFits(in: canvas)
                XCTAssertEqual(wellFit.height, 50.0, accuracy: 1.0)

                let inline = LunaInlineSyncStepper(
                    offsetMs: offset,
                    isHDRSafe: hdr,
                    onMinus: {},
                    onReset: {},
                    onPlus: {}
                )
                let inlineFit = UIHostingController(rootView: inline).sizeThatFits(in: canvas)
                XCTAssertGreaterThan(inlineFit.width, 220)
                XCTAssertLessThanOrEqual(inlineFit.height, 96)
            }
        }
    }

    @MainActor
    func testCardTitleBrightnessHierarchyAndCaptionZOrder() throws {
        try assertRGB(PosterCardView.focusedTitleColor, r: 244, g: 235, b: 221)
        try assertRGB(PosterCardView.restingTitleColor, r: 207, g: 195, b: 180)
        XCTAssertGreaterThan(PosterCardView.captionFocusedZIndex, PosterCardView.artworkFocusedZIndex)

        try assertRGB(BackdropCardView.focusedTitleColor, r: 244, g: 235, b: 221)
        try assertRGB(BackdropCardView.restingTitleColor, r: 207, g: 195, b: 180)
        XCTAssertGreaterThan(BackdropCardView.captionFocusedZIndex, BackdropCardView.artworkFocusedZIndex)
        XCTAssertEqual(BackdropCardView.progressScrimStartLocation, 0.76, accuracy: 0.001)
        try assertRGB(BackdropCardView.continuePlayTriangleColor, r: 234, g: 219, b: 195)
        XCTAssertEqual(BackdropCardView.continuePlayTriangleOffsetX, 1.5, accuracy: 0.01)

        try assertRGB(EpisodeCardView.focusedTitleColor, r: 244, g: 235, b: 221)
        try assertRGB(EpisodeCardView.restingTitleColor, r: 207, g: 195, b: 180)
        XCTAssertGreaterThan(EpisodeCardView.captionFocusedZIndex, EpisodeCardView.artworkFocusedZIndex)
        XCTAssertEqual(EpisodeCardView.progressScrimStartLocation, 0.76, accuracy: 0.001)
        XCTAssertTrue(EpisodeCardView.showsNextForYouRestingContour(isNextForYou: true, isFocused: false))
        XCTAssertFalse(EpisodeCardView.showsNextForYouRestingContour(isNextForYou: true, isFocused: true))
    }

    @MainActor
    func testShellCrescentTiltTopBarGeometryAndScrollVignettes() throws {
        XCTAssertEqual(LunaCrescentMarkView.organicTiltDegrees, -17.0, accuracy: 0.1)
        XCTAssertEqual(LunaTopBarView.emblemToTabsSpacing, 28.0, accuracy: 0.1)
        XCTAssertEqual(LunaTopBarView.primaryTabSpacing, 16.0, accuracy: 0.1)
        XCTAssertEqual(TopBarTabPillButton.restingIndicatorWidthRatio, 0.62, accuracy: 0.001)
        XCTAssertEqual(TopBarTabPillButton.restingIndicatorWidth(forTextWidth: 100), 62.0, accuracy: 0.1)
        XCTAssertEqual(LunaScrollEdgeVignette.scrolledTopHeight, 52.0, accuracy: 0.1)
        XCTAssertEqual(LunaScrollEdgeVignette.scrollableBottomHeight, 36.0, accuracy: 0.1)
    }

    @MainActor
    func testHomeThreeColumnUpcomingNewEpisodesFiltersAndOnboardingQR() throws {
        let threeCol = ShelfRowView.resolvedCompactBackdropMetrics(itemCount: 3)
        let fourCol = ShelfRowView.resolvedCompactBackdropMetrics(itemCount: 4)
        XCTAssertEqual(2 * LunaTheme.horizontalGutter + 3 * threeCol.width + 2 * threeCol.spacing, 1920.0, accuracy: 0.1)
        XCTAssertLessThan(threeCol.height, ShelfRowView.continueBackdropHeight)
        XCTAssertEqual(fourCol.width, ShelfRowView.compactBackdropWidth, accuracy: 0.1)
        XCTAssertEqual(fourCol.height, ShelfRowView.compactBackdropHeight, accuracy: 0.1)

        let newRow = TvShelfRow(rowId: "new-episodes", title: "Nye episoder", sourceKind: "active_series", items: [])
        XCTAssertTrue(ShelfRowView.isNewEpisodesRow(newRow))
        let popRow = TvShelfRow(rowId: "popular", title: "Populært nå", sourceKind: "catalog", items: [])
        XCTAssertFalse(ShelfRowView.isNewEpisodesRow(popRow))

        let epCard = TvMediaCard(
            itemId: "series:tmdb:9001", mediaType: "series", ids: TvMediaIds(tmdb: 9001),
            title: "Eksempelserie", episodeCode: "S03E01", hasNewEpisode: true
        )
        XCTAssertEqual(
            PosterCardView.resolvedLeadingMetaPrefix(
                for: epCard, showTechnicalMeta: false, preferEpisodeMeta: true, suppressNewLabel: true
            ),
            "S3 · E1"
        )

        XCTAssertEqual(CatalogFilterBarView.localIconName, "internaldrive")
        XCTAssertEqual(CatalogFilterBarView.norskIconName, "globe")
        XCTAssertEqual(CatalogFilterBarView.sortTrailingIconName, "chevron.down")
        XCTAssertEqual(CatalogFilterBarView.formattedResultCount(count: 13, hasMore: false), "13 titler")
        XCTAssertEqual(CatalogFilterBarView.formattedResultCount(count: 1, hasMore: false), "1 tittel")
        XCTAssertEqual(CatalogFilterBarView.formattedResultCount(count: 24, hasMore: true), "24+ titler")
        XCTAssertNil(CatalogFilterBarView.formattedResultCount(count: 0, hasMore: false))
        XCTAssertEqual(LibraryFilterStripsView.sortTrailingIconName, "chevron.down")
        XCTAssertEqual(PersonFilmographyHeaderView.subtitleText(role: "Skuespiller", count: 7), "Skuespiller\u{00A0}· 7 titler")

        let qrImage = try XCTUnwrap(LunaPairingQRRenderer.makeCGImage(for: "https://example.invalid/tv/pair?code=482917"))
        XCTAssertGreaterThan(qrImage.width, 20)
        XCTAssertGreaterThan(qrImage.height, 20)
        let hostURL = try XCTUnwrap(URL(string: "https://example.invalid"))
        XCTAssertEqual(
            PairingOnboardingView.statusPillText(baseURL: hostURL, isExpired: false),
            "Venter på godkjenning · example.invalid"
        )
        XCTAssertEqual(
            PairingOnboardingView.statusPillText(baseURL: hostURL, isExpired: true),
            "Kode utløpt · example.invalid"
        )
    }

    @MainActor
    func testDetailHeroModalsSeasonScrollIndicatorAndSourceColumns() throws {
        try assertRGB(DetailHeroHeaderView.watchlistSavedIconColor, r: 223, g: 194, b: 140)
        XCTAssertEqual(DetailHeroHeaderView.resolvedHeroActionOrder(canRestart: false).first, .play)
        XCTAssertEqual(DetailHeroHeaderView.resolvedHeroActionOrder(canRestart: true), [.play, .edition, .restart, .watchlist, .watched, .more])
        XCTAssertEqual(DetailHeroHeaderView.editionButtonTitle(sourceCount: 6), "Utgave\u{00A0}· 6")
        XCTAssertEqual(DetailHeroHeaderView.editionButtonTitle(sourceCount: 1), "Utgave")
        let attr = DetailHeroHeaderView.formattedSynopsisAttributedText(previewText: "Kort tekst…", isTruncated: true, canOpenOverview: true)
        XCTAssertTrue(String(attr.characters).hasSuffix("… Mer"))

        let refUTC = Date(timeIntervalSince1970: 1_795_211_880)
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let inProgressMovie = TvItemDetail(
            itemId: "movie:tmdb:88001", mediaType: "movie", ids: TvMediaIds(tmdb: 88001),
            title: "Eksempelfilm", year: 2024, runtimeSeconds: 9960, genres: ["Sci-Fi", "Eventyr"],
            directors: ["Regissør Eksempel"], inWatchlist: true, watched: false,
            progress: TvWatchProgress(positionSeconds: 5640, durationSeconds: 9960, percent: 56.6, watched: false)
        )
        XCTAssertEqual(
            DetailHeroHeaderView.detailTrailingMetadataParts(for: inProgressMovie, referenceDate: refUTC, timeZone: utc),
            ["72 min igjen", "Slutter 23:10"]
        )

        let seasonEps = [
            TvEpisodeCard(itemId: "e1", seasonNumber: 2, episodeNumber: 1, title: "E1", overview: "Synlig tekst", runtimeSeconds: 2700, watched: true),
            TvEpisodeCard(itemId: "e2", seasonNumber: 2, episodeNumber: 2, title: "E2", overview: "Hemmelig tekst", runtimeSeconds: 2700, watched: false),
        ]
        XCTAssertEqual(DetailSeasonsSectionView.episodesMetaText(episodes: seasonEps, selectedSeasonSummary: nil), "1 av 2 sett\u{00A0}· Ca. 45 min")
        XCTAssertEqual(DetailSeasonsSectionView.focusedEpisodeSynopsisText(for: seasonEps[0], hideSpoilers: true), "Synlig tekst")
        XCTAssertEqual(DetailSeasonsSectionView.focusedEpisodeSynopsisText(for: seasonEps[1], hideSpoilers: true), LunaCopy.episodeSpoilerHiddenCopy)

        let partial = TvSeasonSummary(seasonNumber: 27, name: "Season 27", episodeCount: 10, watchedCount: 8, watched: false)
        let watched = TvSeasonSummary(seasonNumber: 26, name: "Season 26", episodeCount: 10, watchedCount: 10, watched: true)
        XCTAssertEqual(DetailSeasonsSectionView.seasonProgressFraction(for: partial, selectedSeasonNumber: 28, loadedEpisodes: seasonEps, seriesWatched: false) ?? 0, 0.8, accuracy: 0.001)
        XCTAssertTrue(DetailSeasonsSectionView.isSeasonFullyWatched(for: watched, selectedSeasonNumber: 28, loadedEpisodes: seasonEps, seriesWatched: false))
        XCTAssertNil(DetailSeasonPickerSheetView.scrollIndicatorThumbMetrics(viewportHeight: 600, contentHeight: 400, offsetY: 0, trackHeight: 560))
        let thumb = try XCTUnwrap(DetailSeasonPickerSheetView.scrollIndicatorThumbMetrics(viewportHeight: 600, contentHeight: 1200, offsetY: 300, trackHeight: 500))
        XCTAssertEqual(thumb.height, 250, accuracy: 1.0)
        XCTAssertEqual(thumb.offsetY, 125, accuracy: 1.0)

        XCTAssertEqual(SourceCandidateRowView.checkmarkColumnWidth, 30.0, accuracy: 0.1)
        XCTAssertEqual(SourceCandidateRowView.minWidth(for: .language), 82.0, accuracy: 0.1)
        XCTAssertEqual(SourceCandidateRowView.minWidth(for: .nvme), 122.0, accuracy: 0.1)
        XCTAssertEqual(SourcePickerSheetView.roomTargetHeaderLabel(roomName: "Stua", hardwareProfile: "hdr10-512"), "Stua\u{00A0}· 4K HDR / Atmos")
        XCTAssertEqual(SourcePickerSheetView.roomTargetHeaderLabel(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714"), "Kjellerstua\u{00A0}· DV FEL / Atmos")

        XCTAssertEqual(DetailMoreSheetView.headerSubtitle(for: inProgressMovie), "2024\u{00A0}· 2 t 46 min")
        XCTAssertEqual(DetailMoreSheetView.defaultAction(canReadOverview: true, canRestartFromBeginning: true), .restartFromBeginning)
        XCTAssertEqual(DetailOverviewSheetView.editorialCreditsFooter(for: inProgressMovie), "Regi: Regissør Eksempel\u{00A0}· Sci-Fi, Eventyr\u{00A0}· 2024")
        XCTAssertEqual(DetailDeleteSheetView.buttonRowTopPadding, 14.0, accuracy: 0.1)
    }

    private func assertRGB(_ color: Color, r: Double, g: Double, b: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var cr: CGFloat = 0, cg: CGFloat = 0, cb: CGFloat = 0, ca: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&cr, green: &cg, blue: &cb, alpha: &ca), file: file, line: line)
        XCTAssertEqual(Double(cr), r / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cg), g / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cb), b / 255.0, accuracy: 0.01, file: file, line: line)
    }
}
