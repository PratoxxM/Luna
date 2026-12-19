import CoreGraphics
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class NordicLoungePolishTests: XCTestCase {
    @MainActor
    func testHomeGridDescenderClearanceSixColumnPosterRowAndRestingCaptions() throws {
        // Exact 6-column poster row geometry inside 80 pt margins matches 3-column Continue row (1840 pt right edge)
        let gutter = LunaTheme.horizontalGutter
        let rowWidth = 2 * gutter + 6 * ShelfRowView.posterCardWidth + 5 * ShelfRowView.posterCardSpacing
        XCTAssertEqual(rowWidth, 1920.0, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.posterCardWidth, LunaTokens.Layout.gridPosterW, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.posterCardHeight, LunaTokens.Layout.gridPosterH, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.posterTrailingClearTailWidth, 50.0, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.posterTrailingFadeWidth, 14.0, accuracy: 0.1)

        // Descender clearance tokens across Home, Custom rows & Top bar
        XCTAssertEqual(ShelfRowView.headerToShelfSpacing, 17.0, accuracy: 0.1)
        XCTAssertEqual(HomeView.contentTopPadding, 130.0, accuracy: 0.1)
        XCTAssertEqual(HomeView.rowStackSpacing, 12.0, accuracy: 0.1)
        XCTAssertEqual(CustomRowBrowseView.headerToGridSpacing, 26.0, accuracy: 0.1)
        XCTAssertEqual(TopBarTabPillButton.restingIndicatorBottomPadding, 1.0, accuracy: 0.1)

        // Resting poster title ink (#CFC3B4) & episode secondary metadata prefix
        try assertRGB(PosterCardView.restingTitleColor, r: 207, g: 195, b: 180)
        let newSeriesCard = TvMediaCard(
            itemId: "series:tmdb:1001",
            mediaType: "series",
            ids: TvMediaIds(tmdb: 1001),
            title: "Eksempelserie",
            year: 2024,
            imdbRating: 8.2,
            hasNewEpisode: true
        )
        XCTAssertEqual(
            PosterCardView.resolvedLeadingMetaPrefix(for: newSeriesCard, showTechnicalMeta: false, preferEpisodeMeta: true),
            "Ny episode"
        )
        let newEpWithCode = TvMediaCard(
            itemId: "series:tmdb:1002",
            mediaType: "series",
            ids: TvMediaIds(tmdb: 1002),
            title: "Eksempelserie 2",
            episodeCode: "S02E05",
            hasNewEpisode: true
        )
        XCTAssertEqual(
            PosterCardView.resolvedLeadingMetaPrefix(for: newEpWithCode, showTechnicalMeta: false, preferEpisodeMeta: true),
            "Ny · S2E5"
        )
        let movieCard = TvMediaCard(
            itemId: "movie:tmdb:2001",
            mediaType: "movie",
            ids: TvMediaIds(tmdb: 2001),
            title: "Eksempelfilm",
            year: 2025,
            imdbRating: 8.0
        )
        XCTAssertNil(
            PosterCardView.resolvedLeadingMetaPrefix(for: movieCard, showTechnicalMeta: false, preferEpisodeMeta: true)
        )
    }

    @MainActor
    func testCrescentShapeDitherTileAndUtilityActiveState() throws {
        // Geometric vector Shape crescent produces slender closed path with sharp upper horn clearance
        let shape = LunaCrescentShape()
        let path = shape.path(in: CGRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertFalse(path.isEmpty)
        let pts = LunaCrescentGeometry.crescentPoints(side: 100, center: CGPoint(x: 50, y: 50))
        XCTAssertGreaterThan(pts.count, 100)
        XCTAssertFalse(pts.contains(where: { $0.x > 64 && $0.y < 33 }))

        // Static deterministic 128×128 anti-banding dither tile
        XCTAssertEqual(AmbientBackdropView.ditherTileSize, 128)
        XCTAssertEqual(AmbientBackdropView.ditherTileOpacity, 0.015, accuracy: 0.001)
        let tileA = try XCTUnwrap(AmbientBackdropView.makeDeterministicDitherCGImage())
        let tileB = try XCTUnwrap(AmbientBackdropView.makeDeterministicDitherCGImage())
        XCTAssertEqual(tileA.width, 128)
        XCTAssertEqual(tileA.height, 128)
        let bytesA = try XCTUnwrap(tileA.dataProvider?.data as Data?)
        let bytesB = try XCTUnwrap(tileB.dataProvider?.data as Data?)
        XCTAssertEqual(bytesA, bytesB)
        XCTAssertGreaterThan(Set(bytesA).count, 200)

        // Utility buttons mark active state internally without a floating underline
        XCTAssertFalse(TopBarTabPillButton.shouldShowUtilityActiveUnderline(isActive: true, isFocused: false, isBarFocused: false))
        XCTAssertTrue(TopBarTabPillButton.isUtilityActiveResting(isActive: true, isFocused: false, isBarFocused: false))
        XCTAssertFalse(TopBarTabPillButton.isUtilityActiveResting(isActive: true, isFocused: true, isBarFocused: true))
        try assertRGB(TopBarTabPillButton.utilityActiveRestingFill, r: 40, g: 31, b: 23)
        try assertRGB(TopBarTabPillButton.utilityActiveRestingIconColor, r: 223, g: 194, b: 140)
        XCTAssertEqual(TopBarTabPillButton.utilityActiveRestingBorderOpacity, 0.34, accuracy: 0.001)
    }

    @MainActor
    func testDetailButtonParitySeasonChipSynopsisAndUnifiedFilterRails() throws {
        // Exact 56 pt height parity between pill buttons and circular hero icon buttons
        XCTAssertEqual(DetailHeroHeaderView.heroActionHeight, LunaTokens.Layout.controlH, accuracy: 0.1)
        let pillFit = UIHostingController(
            rootView: LunaPillButton("Fortsett", systemImage: "play.fill", prominence: .primary, action: {})
        ).sizeThatFits(in: CGSize(width: 600, height: 120))
        let editionFit = UIHostingController(
            rootView: LunaPillButton("Utgave", systemImage: "film.stack", prominence: .glassPill, action: {})
        ).sizeThatFits(in: CGSize(width: 600, height: 120))
        let iconFit = UIHostingController(
            rootView: LunaIconButton(
                systemImage: "checkmark",
                isSelected: true,
                diameter: DetailHeroHeaderView.heroActionHeight,
                accessibilityLabel: "Huskeliste",
                action: {}
            )
        ).sizeThatFits(in: CGSize(width: 200, height: 120))
        XCTAssertEqual(pillFit.height, 56.0, accuracy: 0.5)
        XCTAssertEqual(editionFit.height, 56.0, accuracy: 0.5)
        XCTAssertEqual(iconFit.height, 56.0, accuracy: 0.5)

        // Tactile dropdown chip for Sesong X ⌄ vs lowered inline underline
        XCTAssertTrue(LunaUnderlineTabButton.usesDropdownChipStyle(trailingSystemImage: "chevron.down"))
        XCTAssertFalse(LunaUnderlineTabButton.usesDropdownChipStyle(trailingSystemImage: nil))
        XCTAssertFalse(LunaUnderlineTabButton.showsRestingUnderline(isActive: true, isFocused: false, trailingSystemImage: "chevron.down"))
        XCTAssertTrue(LunaUnderlineTabButton.showsRestingUnderline(isActive: true, isFocused: false, trailingSystemImage: nil))
        try assertRGB(LunaUnderlineTabButton.dropdownChipRestingFill, r: 34, g: 26, b: 19)
        XCTAssertGreaterThanOrEqual(LunaUnderlineTabButton.restingUnderlineOffsetY, 9.0)

        // Word-safe synopsis character caps fit comfortably inside 3 / 2 lines
        XCTAssertEqual(DetailHeroHeaderView.synopsisMaxCharacters(isMovie: true), 192)
        XCTAssertEqual(DetailHeroHeaderView.synopsisMaxCharacters(isMovie: false), 128)

        // Season picker watched / partial progress subtitles
        let watchedSeason = TvSeasonSummary(seasonNumber: 1, name: "Season 1", episodeCount: 10, watchedCount: 10, watched: true)
        let partialSeason = TvSeasonSummary(seasonNumber: 2, name: "Season 2", episodeCount: 10, watchedCount: 7, watched: false)
        let activeSeason = TvSeasonSummary(seasonNumber: 3, name: "Season 3", episodeCount: 10)
        let loaded = [
            TvEpisodeCard(itemId: "e1", seasonNumber: 3, episodeNumber: 1, title: "E1", watched: true),
            TvEpisodeCard(itemId: "e2", seasonNumber: 3, episodeNumber: 2, title: "E2", watched: false),
        ]
        XCTAssertEqual(
            DetailSeasonsSectionView.seasonPickerCardSubtitle(for: watchedSeason, selectedSeasonNumber: 3, loadedEpisodes: loaded, seriesWatched: false),
            "10 episoder\u{00A0}· ✓"
        )
        XCTAssertEqual(
            DetailSeasonsSectionView.seasonPickerCardSubtitle(for: partialSeason, selectedSeasonNumber: 3, loadedEpisodes: loaded, seriesWatched: false),
            "10 episoder\u{00A0}· 7 sett"
        )
        XCTAssertEqual(
            DetailSeasonsSectionView.seasonPickerCardSubtitle(for: activeSeason, selectedSeasonNumber: 3, loadedEpisodes: loaded, seriesWatched: false),
            "10 episoder\u{00A0}· 1 sett"
        )

        // Catalog filter bar consistency: no Lokalt bullet dot, eye.slash icon on Skjul sette
        XCTAssertFalse(CatalogFilterBarView.showsLocalBulletDot)
        XCTAssertEqual(CatalogFilterBarView.hideWatchedIconName(unwatchedOnly: false), "eye.slash")
        XCTAssertEqual(CatalogFilterBarView.hideWatchedIconName(unwatchedOnly: true), "eye.slash.fill")

        // Unified recessed capsule filter rail matches compact 48 pt pill height
        struct RailHost: View {
            @FocusState var focused: TvSearchKindFilter?
            @Namespace var ns
            var body: some View {
                LunaFilterSegmentedRail(
                    options: TvSearchKindFilter.mediaOnlyCases.map { LunaSegmentedOption($0, title: $0.label) },
                    selection: .all,
                    focused: $focused,
                    focusValue: { $0 },
                    defaultFocusValue: .all,
                    focusNamespace: ns,
                    onSelect: { _ in }
                )
            }
        }
        let railFit = UIHostingController(rootView: RailHost()).sizeThatFits(in: CGSize(width: 900, height: 120))
        XCTAssertEqual(railFit.height, 48.0, accuracy: 0.5)
    }

    @MainActor
    func testPlayerDrawerPolishAndTwoColumnNextEpisodeCard() throws {
        // Drawer hides bottom title/badges header row underneath
        XCTAssertFalse(PlayerBottomBarView.shouldHideHeaderForOverlay(isScrubbing: false, activeQuickPanel: nil))
        XCTAssertTrue(PlayerBottomBarView.shouldHideHeaderForOverlay(isScrubbing: true, activeQuickPanel: nil))
        for tab in PlayerQuickPanelTab.allCases {
            XCTAssertTrue(PlayerBottomBarView.shouldHideHeaderForOverlay(isScrubbing: false, activeQuickPanel: tab))
            XCTAssertEqual(
                PlayerQuickPanelView.resolvedPanelLeadingX(triggerFrame: CGRect(x: 420, y: 950, width: 120, height: 48), tab: tab),
                LunaTheme.horizontalGutter,
                accuracy: 0.1
            )
        }
        XCTAssertEqual(PlayerQuickPanelView.bottomPaddingAboveProgressBar, 232, accuracy: 0.1)
        XCTAssertEqual(PlayerQuickPanelView.maxScrollAreaHeight(for: .subtitles), 684, accuracy: 0.1)

        // Active open-drawer bottom pill uses emphasized warm bronze fill
        try assertRGB(
            LunaPillButton.resolveRestingFill(isSelected: true, emphasizedSelection: true, prominence: .glassPill),
            r: 54, g: 41, b: 28
        )

        // Picture upscale labels drop repeated "Oppskalering: " prefix
        XCTAssertEqual(PlayerQuickPanelView.upscaleRowTitle(for: .off), "Av")
        XCTAssertEqual(PlayerQuickPanelView.upscaleRowTitle(for: .auto), "Automatisk")
        XCTAssertEqual(PlayerQuickPanelView.upscaleRowTitle(for: .animeLineArt), "Animasjon")

        // Balanced 2-column Next Episode card renders within bounds
        XCTAssertEqual(SeriesNextEpisodeCardView.cardWidth, 672, accuracy: 0.1)
        XCTAssertEqual(SeriesNextEpisodeCardView.thumbnailWidth, 236, accuracy: 0.1)
        XCTAssertEqual(SeriesNextEpisodeCardView.thumbnailHeight, 133, accuracy: 0.1)
        let nextEp = TvNextEpisodeSummary(
            itemId: "episode:test:5",
            season: 2,
            episode: 5,
            title: "Eksempelepisode",
            stillUrl: "/preview-art/teal-backdrop.png"
        )
        struct NextCardHost: View {
            let nextEp: TvNextEpisodeSummary
            @FocusState var prompt: SeriesPromptControl?
            var body: some View {
                SeriesNextEpisodeCardView(
                    next: nextEp,
                    seriesTitle: "Testserie",
                    client: nil,
                    autoPlayEnabled: true,
                    remainingCountdownSeconds: 7,
                    focusBinding: $prompt,
                    onPlayNow: {},
                    onDismiss: {}
                )
            }
        }
        let nextFit = UIHostingController(rootView: NextCardHost(nextEp: nextEp)).sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(nextFit.width, 672, accuracy: 1.0)
        XCTAssertLessThanOrEqual(nextFit.height, 200)
    }

    @MainActor
    func testPersonFocusSearchRestingContourAndSettingsMaintenancePolish() throws {
        // Person pill matches card-level 2.0 pt specular rim & warm halo glow
        XCTAssertEqual(PersonPillButton.focusedBorderWidth, 2.0, accuracy: 0.01)
        XCTAssertEqual(PersonPillButton.focusedGlowOpacity, LunaFocusStyle.cardGlowOpacity, accuracy: 0.001)

        // Search resting field surface (#1B1510) & warm contour (#3D2E20)
        try assertUIRGB(NativeTVSearchChromeStyler.searchFieldBaseUIColor, r: 27, g: 21, b: 16)
        try assertUIRGB(NativeTVSearchChromeStyler.searchFieldRestingRimUIColor, r: 61, g: 46, b: 32)
        XCTAssertEqual(NativeTVSearchChromeStyler.restingRimBorderWidth, 1.0, accuracy: 0.01)

        // Settings maintenance actions are non-destructive & fallback row sits at the bottom of the info card
        XCTAssertFalse(SettingsServerDiagnosticsSectionView.maintenanceRowsAreDestructive)
        XCTAssertEqual(SettingsServerDiagnosticsSectionView.infoSectionRowOrder.last, "fallbackServer")

        // Romprofil inline status line joins HDMI & active room with middle dot
        let badges = SettingsAudioVideoSectionView.roomProfileBadgeLabels(
            lockMode: .auto,
            supportsDolbyVision: false,
            supportsHDR10: false,
            supportsHLG: false,
            activeRoomName: "Stua",
            speakerLayout: "5.1.2"
        )
        XCTAssertEqual(
            SettingsAudioVideoSectionView.roomProfileStatusLine(badges: badges),
            "HDMI: SDR\u{00A0}· Aktiv: Stua 5.1.2"
        )
    }

    private func assertRGB(_ color: Color, r: Double, g: Double, b: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        try assertUIRGB(UIColor(color), r: r, g: g, b: b, file: file, line: line)
    }

    private func assertUIRGB(_ color: UIColor, r: Double, g: Double, b: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var cr: CGFloat = 0, cg: CGFloat = 0, cb: CGFloat = 0, ca: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&cr, green: &cg, blue: &cb, alpha: &ca), file: file, line: line)
        XCTAssertEqual(Double(cr), r / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cg), g / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cb), b / 255.0, accuracy: 0.01, file: file, line: line)
    }
}
