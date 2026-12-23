import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

@MainActor
private final class DetailZeroRTTSessionContext: MediaDetailSessionContext {
    var roomName: String = "Kjellerstua"
    var hardwareProfile: String = "dv-fel-714"
    var homeRefreshNonce: Int = 1
    var activePlaybackTarget: PlaybackLaunchRequest?
    var keepDisplayModeInMenuAfterPlayback: Bool = false
    var client: LunaCoreClient?
    let stopReceiptStore = PlaybackStopReceiptStore()

    var lastPlaybackStopReceipt: PlaybackStopReceipt? { stopReceiptStore.lastReceipt }
    func makeClient() -> LunaCoreClient? { client }
    func notifyContentMutated() { homeRefreshNonce &+= 1 }
    func unpairDevice() {}
    func awaitPlaybackStopReceipt(
        for itemId: String, timeout: Duration, recordedAfter: Date?, excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        await stopReceiptStore.awaitReceipt(for: itemId, timeout: timeout, recordedAfter: recordedAfter, excluding: preLaunchReceipt)
    }
}

private final class ZeroRTTSourcePickerClient: SourcePickerSessionClient, @unchecked Sendable {
    let preparedSession: TvPlaybackSession

    init(preparedSession: TvPlaybackSession) {
        self.preparedSession = preparedSession
    }

    func fetchAlternatives(sessionId: String) async throws -> TvAlternativesResponse {
        TvAlternativesResponse(ok: true, sessionId: sessionId, roomName: "Stua", hardwareProfile: "hdr10-512", activeCandidateId: preparedSession.selectedCandidate.candidateId, alternatives: [preparedSession.selectedCandidate])
    }

    func fetchItemCandidates(itemId: String, title: String, seriesTitle: String?) async throws -> TvAlternativesResponse {
        TvAlternativesResponse(ok: true, sessionId: "", roomName: "Stua", hardwareProfile: "hdr10-512", activeCandidateId: preparedSession.selectedCandidate.candidateId, alternatives: [preparedSession.selectedCandidate])
    }
}

final class DetailAndSheetsViewsTests: XCTestCase {
    @MainActor
    func testDetailHeroButtonParityMoreOverviewSeasonsAndSourcePickerPolicies() throws {
        XCTAssertEqual(DetailHeroHeaderView.heroMinHeight(for: "movie"), 1080)
        XCTAssertEqual(DetailHeroHeaderView.heroMinHeight(for: "series"), 648)
        XCTAssertEqual(DetailHeroHeaderView.heroBackdropHeight(for: "series", contentHeight: 648), 800)
        XCTAssertEqual(DetailHeroHeaderView.heroBackdropHeight(for: "movie", contentHeight: 1080), 1080)
        XCTAssertEqual(DetailHeroHeaderView.formattedBadgeLabel("4K"), "4K UHD")
        XCTAssertEqual(DetailHeroHeaderView.heroActionHeight, LunaTokens.Layout.controlH, accuracy: 0.1)
        try assertRGB(DetailHeroHeaderView.watchlistSavedIconColor, r: 223, g: 194, b: 140)
        XCTAssertEqual(DetailHeroHeaderView.heroActionOrder, [.play, .edition, .watchlist, .watched, .more])
        XCTAssertEqual(DetailHeroHeaderView.editionButtonTitle(sourceCount: 6), "Utgave\u{00A0}· 6")
        XCTAssertEqual(DetailHeroHeaderView.editionButtonTitle(sourceCount: 1), "Utgave")
        XCTAssertEqual(DetailHeroHeaderView.synopsisMaxCharacters(isMovie: true), 192)
        XCTAssertEqual(DetailHeroHeaderView.synopsisMaxCharacters(isMovie: false), 128)
        let attr = DetailHeroHeaderView.formattedSynopsisAttributedText(previewText: "Kort tekst…", isTruncated: true, canOpenOverview: true)
        XCTAssertTrue(String(attr.characters).hasSuffix("… Mer"))

        // Exact 56 pt height parity between pill buttons and circular hero icon buttons
        let pillFit = UIHostingController(rootView: LunaPillButton("Fortsett", systemImage: "play.fill", prominence: .primary, action: {})).sizeThatFits(in: CGSize(width: 600, height: 120))
        let editionFit = UIHostingController(rootView: LunaPillButton("Utgave", systemImage: "film.stack", prominence: .glassPill, action: {})).sizeThatFits(in: CGSize(width: 600, height: 120))
        let iconFit = UIHostingController(rootView: LunaIconButton(systemImage: "checkmark", isSelected: true, diameter: DetailHeroHeaderView.heroActionHeight, accessibilityLabel: "Huskeliste", action: {})).sizeThatFits(in: CGSize(width: 200, height: 120))
        XCTAssertEqual(pillFit.height, 56.0, accuracy: 0.5)
        XCTAssertEqual(editionFit.height, 56.0, accuracy: 0.5)
        XCTAssertEqual(iconFit.height, 56.0, accuracy: 0.5)

        let richSeries = TvItemDetail(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
            title: "Skille", originalTitle: "Severance", year: 2022, genres: ["Sci-Fi & Fantasy", "Drama"],
            imdbRating: 8.7, imdbVotes: 340_000,
            badges: ["På NVMe", " 4K HDR10+ ", "4k hdr10+", "TrueHD Atmos", "DV"],
            inWatchlist: true, watched: false,
            availability: TvAvailabilityInfo(state: "instant", tier: "nvme"),
            nextEpisode: TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow", runtimeSeconds: 3180)
        )
        XCTAssertEqual(DetailHeroHeaderView.displayedBadges(for: richSeries), ["4K HDR10+", "TrueHD Atmos", "DV"])
        XCTAssertEqual(DetailHeroHeaderView.distinctOriginalTitle(for: richSeries), "Severance")
        XCTAssertEqual(DetailHeroHeaderView.detailLeadingMetadataParts(for: richSeries), ["2022", "Sci-Fi og fantasy, Drama"])
        XCTAssertEqual(DetailHeroHeaderView.watchlistIconName(inWatchlist: false), "bookmark")
        XCTAssertEqual(DetailHeroHeaderView.watchlistIconName(inWatchlist: true), "bookmark.fill")
        XCTAssertEqual(DetailHeroHeaderView.watchedIconName(watched: false), "eye")
        XCTAssertEqual(DetailHeroHeaderView.watchedIconName(watched: true), "eye.fill")
        XCTAssertEqual(DetailHeroHeaderView.iconHelperText(for: .watchlist, item: richSeries), "I huskeliste")
        XCTAssertEqual(DetailHeroHeaderView.iconHelperText(for: .watched, item: richSeries), "Marker som sett")
        XCTAssertEqual(DetailHeroHeaderView.iconHelperText(for: .more, item: richSeries), "Flere valg")
        XCTAssertNil(DetailHeroHeaderView.iconHelperText(for: .play, item: richSeries))
        XCTAssertTrue(DetailHeroHeaderView.isAccentFormatBadge("Dolby Vision"))
        XCTAssertFalse(DetailHeroHeaderView.isAccentFormatBadge("Atmos"))
        XCTAssertEqual(DetailMoreSheetView.watchedIcon(isWatched: false), "eye")
        XCTAssertEqual(DetailMoreSheetView.watchedIcon(isWatched: true), "eye.slash")
        XCTAssertEqual(LunaIconButton.resolveIconForeground(isFocused: false, isSelected: true), LunaTheme.primaryRestingIconColor)
        XCTAssertEqual(LunaIconButton.resolveIconForeground(isFocused: true, isSelected: true), LunaTheme.linenPrimary)
        XCTAssertEqual(LunaPillButton.resolveLabelForeground(isFocused: false, isSelected: false, prominence: .glassPill, accent: .coral), LunaTheme.terracottaAlert)
        XCTAssertEqual(LunaPillButton.resolveLabelForeground(isFocused: true, isSelected: false, prominence: .glassPill, accent: .coral), LunaTheme.linenPrimary)
        XCTAssertEqual(LunaPillButton.resolveIconForeground(isFocused: true, isSelected: false, prominence: .glassPill, accent: .coral), LunaTheme.linenPrimary)
        XCTAssertEqual(LunaSheetContainer<Text>.resolveTitleFont(usesSerif: true), LunaTheme.Font.modalTitleSerif)
        XCTAssertEqual(LunaSheetContainer<Text>.resolveTitleFont(usesSerif: false), LunaTheme.Font.pageTitle)

        // In-progress trailing metadata, badge dedup & clearlogo luminance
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
        let dedupDvDetail = TvItemDetail(itemId: "movie:tmdb:693134", mediaType: "movie", ids: TvMediaIds(tmdb: 693134), title: "Dune", badges: ["4K", "Dolby Vision", "HDR10+", "HDR10", "Atmos"], inWatchlist: false, watched: false)
        XCTAssertEqual(DetailHeroHeaderView.displayedBadges(for: dedupDvDetail), ["4K", "Dolby Vision", "Atmos"])
        let dedupHdrDetail = TvItemDetail(itemId: "series:tmdb:246810", mediaType: "series", ids: TvMediaIds(tmdb: 246810), title: "Luksusfellen", badges: ["4K", "HDR10+", "HDR10", "Atmos"], nextAirDateBadge: "På søndag · S28E05", inWatchlist: false, watched: false)
        XCTAssertEqual(DetailHeroHeaderView.displayedBadges(for: dedupHdrDetail), ["4K", "HDR10+", "Atmos"])
        XCTAssertEqual(DetailHeroHeaderView.detailTrailingMetadataParts(for: dedupHdrDetail), ["Ny episode på søndag"])
        XCTAssertFalse(HeroLogoLuminancePolicy.shouldTintToLinen(cgImage: try XCTUnwrap(PreviewMockArtworkRenderer.renderLogoCGImage(slug: "dune-logo-light"))))
        XCTAssertTrue(HeroLogoLuminancePolicy.shouldTintToLinen(cgImage: try XCTUnwrap(PreviewMockArtworkRenderer.renderLogoCGImage(slug: "luksusfellen-logo-dark"))))

        // Seasons, progress, watched subtitles, scroll indicator & EpisodeCardView contrast/spoilers
        try assertRGB(EpisodeCardView.focusedTitleColor, r: 244, g: 235, b: 221)
        try assertRGB(EpisodeCardView.restingTitleColor, r: 207, g: 195, b: 180)
        XCTAssertGreaterThan(EpisodeCardView.captionFocusedZIndex, EpisodeCardView.artworkFocusedZIndex)
        XCTAssertEqual(EpisodeCardView.progressScrimStartLocation, 0.76, accuracy: 0.001)
        XCTAssertTrue(EpisodeCardView.showsNextForYouRestingContour(isNextForYou: true, isFocused: false))
        XCTAssertFalse(EpisodeCardView.showsNextForYouRestingContour(isNextForYou: true, isFocused: true))
        XCTAssertEqual(EpisodeCardView.spoilerBlurRadius, 24)
        XCTAssertEqual(EpisodeCardView.spoilerOverlayOpacity, 0.30, accuracy: 0.001)
        XCTAssertEqual(EpisodeCardView.captionSpacing, 10)

        let seasonEps = [
            TvEpisodeCard(itemId: "e1", seasonNumber: 2, episodeNumber: 1, title: "E1", overview: "Synlig tekst", runtimeSeconds: 2700, watched: true),
            TvEpisodeCard(itemId: "e2", seasonNumber: 2, episodeNumber: 2, title: "E2", overview: "Hemmelig tekst", runtimeSeconds: 2700, watched: false),
        ]
        XCTAssertEqual(DetailSeasonsSectionView.episodesMetaText(episodes: seasonEps, selectedSeasonSummary: nil), "1 av 2 sett\u{00A0}· Ca. 45 min")
        XCTAssertEqual(DetailSeasonsSectionView.focusedEpisodeSynopsisText(for: seasonEps[0], hideSpoilers: true), "Synlig tekst")
        XCTAssertEqual(DetailSeasonsSectionView.focusedEpisodeSynopsisText(for: seasonEps[1], hideSpoilers: true), LunaCopy.episodeSpoilerHiddenCopy)

        let watchedSeason = TvSeasonSummary(seasonNumber: 1, name: "Season 1", episodeCount: 10, watchedCount: 10, watched: true)
        let partialSeason = TvSeasonSummary(seasonNumber: 2, name: "Season 2", episodeCount: 10, watchedCount: 7, watched: false)
        let activeSeason = TvSeasonSummary(seasonNumber: 3, name: "Season 3", episodeCount: 10)
        let loaded = [
            TvEpisodeCard(itemId: "e1", seasonNumber: 3, episodeNumber: 1, title: "E1", watched: true),
            TvEpisodeCard(itemId: "e2", seasonNumber: 3, episodeNumber: 2, title: "E2", watched: false),
        ]
        XCTAssertEqual(DetailSeasonsSectionView.seasonPickerCardSubtitle(for: watchedSeason, selectedSeasonNumber: 3, loadedEpisodes: loaded, seriesWatched: false), "10 episoder\u{00A0}· ✓")
        XCTAssertEqual(DetailSeasonsSectionView.seasonPickerCardSubtitle(for: partialSeason, selectedSeasonNumber: 3, loadedEpisodes: loaded, seriesWatched: false), "10 episoder\u{00A0}· 7 sett")
        XCTAssertEqual(DetailSeasonsSectionView.seasonPickerCardSubtitle(for: activeSeason, selectedSeasonNumber: 3, loadedEpisodes: loaded, seriesWatched: false), "10 episoder\u{00A0}· 1 sett")
        XCTAssertEqual(DetailSeasonsSectionView.seasonProgressFraction(for: partialSeason, selectedSeasonNumber: 3, loadedEpisodes: loaded, seriesWatched: false) ?? 0, 0.7, accuracy: 0.001)
        XCTAssertTrue(DetailSeasonsSectionView.isSeasonFullyWatched(for: watchedSeason, selectedSeasonNumber: 3, loadedEpisodes: loaded, seriesWatched: false))
        XCTAssertNil(DetailSeasonPickerSheetView.scrollIndicatorThumbMetrics(viewportHeight: 600, contentHeight: 400, offsetY: 0, trackHeight: 560))
        let thumb = try XCTUnwrap(DetailSeasonPickerSheetView.scrollIndicatorThumbMetrics(viewportHeight: 600, contentHeight: 1200, offsetY: 300, trackHeight: 500))
        XCTAssertEqual(thumb.height, 250, accuracy: 1.0)
        XCTAssertEqual(thumb.offsetY, 125, accuracy: 1.0)

        XCTAssertFalse(DetailSeasonsSectionView.usesSeasonPickerSheet(seasonCount: 6))
        XCTAssertTrue(DetailSeasonsSectionView.usesSeasonPickerSheet(seasonCount: 7))
        XCTAssertTrue(DetailSeasonsSectionView.isSeasonTabFocusable(seasonNumber: 2, selectedSeasonNumber: 2, isSeasonBarFocused: false))
        XCTAssertFalse(DetailSeasonsSectionView.isSeasonTabFocusable(seasonNumber: 1, selectedSeasonNumber: 2, isSeasonBarFocused: false))
        XCTAssertTrue(DetailSeasonsSectionView.isSeasonTabFocusable(seasonNumber: 1, selectedSeasonNumber: 2, isSeasonBarFocused: true))
        let specialsFirst = [
            TvSeasonSummary(seasonNumber: 0, name: "Specials", episodeCount: 2, posterUrl: nil, airDate: nil),
            TvSeasonSummary(seasonNumber: 1, name: "Season 1", episodeCount: 9, posterUrl: nil, airDate: nil),
            TvSeasonSummary(seasonNumber: 2, name: "Season 2", episodeCount: 10, posterUrl: nil, airDate: nil),
        ]
        XCTAssertEqual(DetailSeasonsSectionView.orderedSeasons(specialsFirst).map(\.seasonNumber), [1, 2, 0])
        XCTAssertEqual(DetailSeasonsSectionView.selectedSeasonSummary(seasons: specialsFirst, selectedSeasonNumber: 99)?.seasonNumber, 1)
        XCTAssertEqual(DetailSeasonsSectionView.selectedSeasonSummary(seasons: specialsFirst, selectedSeasonNumber: 0)?.seasonNumber, 0)
        let scrollEpisodes = [
            TvEpisodeCard(itemId: "ep-1", seasonNumber: 2, episodeNumber: 1, title: "E1", watched: true),
            TvEpisodeCard(itemId: "ep-2", seasonNumber: 2, episodeNumber: 2, title: "E2", isUpcoming: true, watched: false),
            TvEpisodeCard(itemId: "ep-3", seasonNumber: 2, episodeNumber: 3, title: "E3", isUpcoming: false, watched: false),
        ]
        let detailWithNextUp = makeDetail(mediaType: "series", nextUp: TvNextUpPointer(season: 2, episode: 3))
        XCTAssertEqual(DetailSeasonsSectionView.scrollTargetEpisodeID(overrideID: nil, detail: detailWithNextUp, episodes: scrollEpisodes), "ep-3")
        XCTAssertNil(DetailSeasonsSectionView.scrollTargetEpisodeID(overrideID: "ep-1", detail: detailWithNextUp, episodes: scrollEpisodes))
        XCTAssertEqual(DetailSeasonsSectionView.scrollTargetEpisodeID(overrideID: "ep-2", detail: detailWithNextUp, episodes: scrollEpisodes), "ep-2")

        // DetailMoreSheetView, DetailOverviewSheetView, DetailDeleteSheetView & SourcePickerSheetView
        let localMovie = makeDetail(mediaType: "movie", monitored: false, availability: TvAvailabilityInfo(state: "instant", tier: "nvme"))
        let unmonitoredVfsMovie = makeDetail(mediaType: "movie", monitored: false, availability: TvAvailabilityInfo(state: "remote", tier: "vfs"))
        let remoteMovie = makeDetail(mediaType: "movie", monitored: true, availability: TvAvailabilityInfo(state: "remote", tier: "vfs"))
        let unmonitoredSeries = makeDetail(mediaType: "series", monitored: false)
        let monitoredSeries = makeDetail(mediaType: "series", monitored: true)
        XCTAssertFalse(DetailMoreSheetView.shouldShowMonitorButton(item: localMovie))
        XCTAssertTrue(DetailMoreSheetView.shouldShowMonitorButton(item: remoteMovie))
        XCTAssertTrue(DetailMoreSheetView.shouldShowDeleteButton(item: localMovie, hasLocalEpisodes: false))
        XCTAssertFalse(DetailMoreSheetView.shouldShowDeleteButton(item: unmonitoredVfsMovie, hasLocalEpisodes: false))
        XCTAssertTrue(DetailMoreSheetView.shouldShowDeleteButton(item: remoteMovie, hasLocalEpisodes: false))
        XCTAssertFalse(DetailMoreSheetView.shouldShowDeleteButton(item: unmonitoredSeries, hasLocalEpisodes: false))
        XCTAssertTrue(DetailMoreSheetView.shouldShowDeleteButton(item: unmonitoredSeries, hasLocalEpisodes: true))
        XCTAssertEqual(DetailMoreSheetView.monitorTitle(item: unmonitoredVfsMovie), "Hent")
        XCTAssertEqual(DetailMoreSheetView.monitorTitle(item: remoteMovie), "Avbryt henting")
        XCTAssertEqual(DetailMoreSheetView.monitorTitle(item: unmonitoredSeries), "Auto-hent nye episoder")
        XCTAssertEqual(DetailMoreSheetView.monitorStatusLabel(item: unmonitoredSeries), "Av")
        XCTAssertEqual(DetailMoreSheetView.monitorStatusLabel(item: monitoredSeries), "Aktiv")
        XCTAssertNil(DetailMoreSheetView.monitorStatusLabel(item: remoteMovie))
        XCTAssertEqual(DetailMoreSheetView.monitorIcon(item: unmonitoredSeries), "arrow.down.circle")
        XCTAssertEqual(DetailMoreSheetView.monitorIcon(item: monitoredSeries), "arrow.down.circle.fill")
        XCTAssertEqual(DetailMoreSheetView.deleteTitle(mediaType: "movie"), "Slett fra bibliotek…")
        XCTAssertEqual(DetailMoreSheetView.headerSubtitle(for: inProgressMovie), "2024\u{00A0}· 2 t 46 min")
        XCTAssertEqual(DetailMoreSheetView.defaultAction(canReadOverview: true, canRestartFromBeginning: true), .restartFromBeginning)
        let stageVM = MediaDetailViewModel(mediaType: "movie", itemId: unmonitoredVfsMovie.itemId, initialTitle: unmonitoredVfsMovie.title)
        stageVM.detail = unmonitoredVfsMovie
        XCTAssertTrue(stageVM.canStageOnNvme)
        stageVM.detail = localMovie
        XCTAssertFalse(stageVM.canStageOnNvme)
        XCTAssertEqual(DetailOverviewSheetView.editorialCreditsFooter(for: inProgressMovie), "Regi: Regissør Eksempel\u{00A0}· Sci-Fi, Eventyr\u{00A0}· 2024")
        XCTAssertEqual(DetailDeleteSheetView.buttonRowTopPadding, 14.0, accuracy: 0.1)

        let sentenceA = String(repeating: "a", count: 160)
        let sentenceB = String(repeating: "b", count: 160)
        XCTAssertEqual(DetailOverviewSheetView.makeFocusableChunks(from: "\(sentenceA). \(sentenceB)"), ["\(sentenceA).", sentenceB])
        XCTAssertEqual(DetailOverviewSheetView.resolvedScrollHeight(contentHeight: 24), 96)
        XCTAssertEqual(DetailOverviewSheetView.resolvedScrollHeight(contentHeight: 980), 620)

        let c1 = makeCandidate(id: "cand-1", isActive: false)
        let c2 = makeCandidate(id: "cand-2", isActive: true)
        XCTAssertEqual(SourcePickerSheetView.preferredDefaultCandidateID(candidates: [c1, c2], activeCandidateId: nil), "cand-2")
        XCTAssertEqual(SourcePickerSheetView.preferredDefaultCandidateID(candidates: [c1], activeCandidateId: "missing"), "cand-1")
        XCTAssertTrue(SourcePickerSheetView.shouldTriggerDefaultFocus(wasLoading: true, isLoading: false, errorMessage: nil, candidates: [c1]))
        XCTAssertFalse(SourcePickerSheetView.shouldTriggerDefaultFocus(wasLoading: true, isLoading: false, errorMessage: "Nettverksfeil", candidates: [c1]))
        XCTAssertEqual(SourceCandidateRowView.checkmarkColumnWidth, 30.0, accuracy: 0.1)
        XCTAssertEqual(SourceCandidateRowView.minWidth(for: .language), 82.0, accuracy: 0.1)
        XCTAssertEqual(SourceCandidateRowView.minWidth(for: .nvme), 122.0, accuracy: 0.1)
        XCTAssertEqual(SourcePickerSheetView.roomTargetHeaderLabel(roomName: "Stua", hardwareProfile: "hdr10-512"), "Stua\u{00A0}· 4K HDR / Atmos")
        XCTAssertEqual(SourcePickerSheetView.roomTargetHeaderLabel(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714"), "Kjellerstua\u{00A0}· DV FEL / Atmos")

        // Cast section callback & spoiler episode sizing
        var selectedCast: TvCastMember?
        let castMember = TvCastMember(personId: 1190668, name: "Timothée Chalamet", character: "Paul Atreides", profileUrl: "/preview-art/sand-poster.png")
        let castSection = DetailCastSectionView(castMembers: [castMember], client: nil, detailGutter: LunaTheme.horizontalGutter, onSelectCastMember: { selectedCast = $0 })
        castSection.onSelectCastMember?(castMember)
        XCTAssertEqual(selectedCast, castMember)
        XCTAssertEqual(castMember.filmographyRowPath, "person:1190668")

        let spoilerFit = UIHostingController(
            rootView: HStack(spacing: 24) {
                EpisodeCardView(episode: seasonEps[1], seriesTitle: "Test", hideSpoilers: true, client: nil, onPlay: {}, onPickSource: {}, onToggleWatched: {})
                EpisodeCardView(episode: seasonEps[0], seriesTitle: "Test", hideSpoilers: true, client: nil, onPlay: {}, onPickSource: {}, onToggleWatched: {})
            }
        ).sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertGreaterThan(spoilerFit.width, LunaTokens.Layout.episodeW * 2)
        XCTAssertGreaterThan(spoilerFit.height, LunaTokens.Layout.episodeH)
    }

    @MainActor
    func testDetailZeroRTTHandoffEarlyClickInflightPreservationAndSourcePickerAdoption() async throws {
        let host = "detail-0rtt-\(UUID().uuidString.lowercased()).local"
        defer {
            MockURLProtocol.unregister(host: host)
            ItemDetailMemoryCache.shared.clear()
        }
        ItemDetailMemoryCache.shared.clear()

        let preparedSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "tvs_interstellar_1",
            streamToken: "secret_stream_token_1234",
            roomName: "Stua",
            hardwareProfile: "hdr10-512",
            itemId: "movie:tmdb:157336",
            tmdbId: 157336,
            title: "Interstellar",
            canClientPrewarmBytes: false
        )
        let prepareRespData = try JSONEncoder().encode(TvPrepareResponse(ok: true, prepareToken: "tvs_interstellar_1", playbackSession: preparedSession))
        let detailFetches = TestLockedBox(0)

        MockURLProtocol.register(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path.contains("/items/movie/") {
                detailFetches.withLock { $0 += 1 }
                return (resp, Data(#"{"ok":true,"item":{"itemId":"movie:tmdb:157336","mediaType":"movie","ids":{"tmdb":157336},"title":"Interstellar","year":2014,"inWatchlist":false,"watched":false}}"#.utf8))
            }
            if url.path == "/api/tv/v2/playback/prepare" { return (resp, prepareRespData) }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let context = DetailZeroRTTSessionContext()
        context.roomName = "Stua"
        context.hardwareProfile = "hdr10-512"
        context.client = try MockURLProtocol.makeClient(host: host)
        let scopeKey = "movie#movie:tmdb:157336#Stua#hdr10-512"

        let vm1 = MediaDetailViewModel(mediaType: "movie", itemId: "movie:tmdb:157336", initialTitle: "Interstellar")
        await vm1.handleTaskAppearance(scopeKey: scopeKey, sessionContext: context)
        for _ in 0..<40 where !vm1.preResolve.isPreResolvedReady { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(vm1.preResolve.isPreResolvedReady)

        let vm2 = MediaDetailViewModel(mediaType: "movie", itemId: "movie:tmdb:157336", initialTitle: "Interstellar")
        await vm2.handleTaskAppearance(scopeKey: scopeKey, sessionContext: context)
        XCTAssertEqual(detailFetches.withLock { $0 }, 1)

        vm1.launchPrimaryPlayback()
        XCTAssertEqual(context.activePlaybackTarget?.prepareToken, "tvs_interstellar_1")
        XCTAssertEqual(context.activePlaybackTarget?.preparedSession?.sessionId, "tvs_interstellar_1")

        // Early click preserves matching in-flight prepare task without cancelling it
        let earlyHost = "detail-early-\(UUID().uuidString.lowercased()).local"
        defer { MockURLProtocol.unregister(host: earlyHost) }
        let prepareGate = TestStepGate()
        let gateLog = TestLockedBox<[String]>([])
        let prepareCancelled = TestLockedBox(false)
        MockURLProtocol.registerAsync(host: earlyHost) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path.contains("/items/movie/") {
                return (resp, Data(#"{"ok":true,"item":{"itemId":"movie:tmdb:603","mediaType":"movie","ids":{"tmdb":603},"title":"The Matrix","inWatchlist":false,"watched":false}}"#.utf8))
            }
            if url.path == "/api/tv/v2/playback/prepare" {
                await prepareGate.wait(label: "prep", log: gateLog)
                if Task.isCancelled { prepareCancelled.withLock { $0 = true } }
                return (resp, Data(#"{"ok":true,"status":"prepared","prepareToken":"tvs_matrix_inflight"}"#.utf8))
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let earlyCtx = DetailZeroRTTSessionContext()
        earlyCtx.client = try MockURLProtocol.makeClient(host: earlyHost)
        let earlyVM = MediaDetailViewModel(mediaType: "movie", itemId: "movie:tmdb:603", initialTitle: "The Matrix")
        await earlyVM.handleTaskAppearance(scopeKey: "movie#movie:tmdb:603#Kjellerstua#dv-fel-714", sessionContext: earlyCtx)
        await prepareGate.waitUntilStarted()
        earlyVM.launchPrimaryPlayback()
        let handedTask = try XCTUnwrap(earlyCtx.activePlaybackTarget?.inflightPrepareTask)
        XCTAssertFalse(prepareCancelled.withLock { $0 })
        await prepareGate.finish()
        let completedPrep = await handedTask.value
        XCTAssertEqual(completedPrep?.prepareToken, "tvs_matrix_inflight")

        // SourcePicker zero-RTT adoption preserves pre-resolved session without sending stopped heartbeat
        let sampleSession = PreviewMockFixtures.playerSession
        let pickerZeroHost = "detail-picker-0rtt-\(UUID().uuidString.lowercased()).local"
        defer { MockURLProtocol.unregister(host: pickerZeroHost) }
        let stoppedHeartbeats = TestLockedBox(0)
        let pickerPrepData = try JSONEncoder().encode(TvPrepareResponse(ok: true, prepareToken: sampleSession.sessionId, playbackSession: sampleSession))
        MockURLProtocol.register(host: pickerZeroHost) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path.contains("/items/movie/") {
                return (resp, Data(#"{"ok":true,"item":{"itemId":"episode:tmdb:95396:s2:e4","mediaType":"movie","ids":{"tmdb":95396},"title":"Woe's Hollow","inWatchlist":false,"watched":false}}"#.utf8))
            }
            if url.path == "/api/tv/v2/playback/prepare" { return (resp, pickerPrepData) }
            if url.path == "/api/tv/v2/playback/heartbeat" {
                stoppedHeartbeats.withLock { $0 += 1 }
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let detailCtx = DetailZeroRTTSessionContext()
        detailCtx.roomName = "Stua"
        detailCtx.hardwareProfile = "hdr10-512"
        detailCtx.client = try MockURLProtocol.makeClient(host: pickerZeroHost)
        let detailVM = MediaDetailViewModel(mediaType: "movie", itemId: sampleSession.item.itemId, initialTitle: sampleSession.item.title)
        await detailVM.handleTaskAppearance(scopeKey: "movie#\(sampleSession.item.itemId)#Stua#hdr10-512", sessionContext: detailCtx)
        for _ in 0..<40 where !detailVM.preResolve.isPreResolvedReady { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(detailVM.preResolve.isPreResolvedReady)

        let mockZeroRTT = ZeroRTTSourcePickerClient(preparedSession: sampleSession)
        let pickerContext = SourcePickerContext(itemId: sampleSession.item.itemId, title: sampleSession.item.title, startPositionSeconds: nil, existingPrepareToken: sampleSession.sessionId)
        let pickerVM = SourcePickerViewModel()
        await pickerVM.loadCandidates(context: pickerContext, client: mockZeroRTT, onUnauthorized: {})
        pickerVM.selectCandidate(sampleSession.selectedCandidate, isCurrent: true) { picked, reusedToken in
            detailVM.launchSelectedSource(picked, reusedToken: reusedToken, context: pickerContext)
        }
        pickerVM.handleDisappear()
        XCTAssertEqual(detailCtx.activePlaybackTarget?.prepareToken, sampleSession.sessionId)
        XCTAssertEqual(detailCtx.activePlaybackTarget?.preparedSession?.sessionId, sampleSession.sessionId)
        XCTAssertEqual(stoppedHeartbeats.withLock { $0 }, 0)
    }

    private func makeCandidate(id: String, isActive: Bool?) -> TvCandidateInfo {
        TvCandidateInfo(
            candidateId: id, displayHeadline: "4K HDR10", releaseTitle: "Example.2024.2160p",
            source: "nvme", tier: "nvme", resolution: "2160p", videoRangeType: "HDR10",
            dvProfile: nil, dvEnhancementLayer: nil, audioCodec: "Atmos", sizeBytes: 10_000_000_000,
            tvScore: 950, isActive: isActive, explanationChips: nil, releaseGroup: nil, isNorwegian: false
        )
    }

    private func makeDetail(
        mediaType: String,
        monitored: Bool? = nil,
        availability: TvAvailabilityInfo? = nil,
        nextUp: TvNextUpPointer? = nil
    ) -> TvItemDetail {
        TvItemDetail(itemId: "\(mediaType):tmdb:100", mediaType: mediaType, ids: TvMediaIds(tmdb: 100), title: "Eksempeltittel", inWatchlist: false, watched: false, monitored: monitored, availability: availability, nextUp: nextUp)
    }

    // MARK: - End time before starting a movie (C2)

    @MainActor
    func testUnstartedMovieShowsWhenItWouldEnd() throws {
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = Date(timeIntervalSince1970: 1_795_211_880)
        let movie = TvItemDetail(
            itemId: "movie:tmdb:1", mediaType: "movie", ids: TvMediaIds(tmdb: 1),
            title: "Eksempelfilm", runtimeSeconds: 5640, inWatchlist: false, watched: false
        )
        XCTAssertNotNil(DetailHeroHeaderView.unstartedMovieEndTime(for: movie, referenceDate: now, timeZone: utc))
        XCTAssertNil(DetailHeroHeaderView.unstartedMovieEndTime(for: movie, referenceDate: nil, timeZone: utc))
        let series = TvItemDetail(
            itemId: "series:tmdb:2", mediaType: "series", ids: TvMediaIds(tmdb: 2),
            title: "Eksempelserie", runtimeSeconds: 2700, inWatchlist: false, watched: false
        )
        XCTAssertNil(DetailHeroHeaderView.unstartedMovieEndTime(for: series, referenceDate: now, timeZone: utc))
    }
}
