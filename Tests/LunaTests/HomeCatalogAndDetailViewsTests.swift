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
    func awaitPlaybackStopReceipt(for itemId: String, timeout: Duration) async -> PlaybackStopReceipt? {
        await stopReceiptStore.awaitReceipt(for: itemId, timeout: timeout)
    }
    func awaitPlaybackStopReceipt(
        for itemId: String, timeout: Duration, recordedAfter: Date?, excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        await stopReceiptStore.awaitReceipt(for: itemId, timeout: timeout, recordedAfter: recordedAfter, excluding: preLaunchReceipt)
    }
}

private final class ZeroRTTSourcePickerClient: SourcePickerSessionClient, @unchecked Sendable {
    let preparedSession: TvPlaybackSession
    let prepareToken: String
    let stoppedSessions = TestLockedBox<[String]>([])

    init(preparedSession: TvPlaybackSession, prepareToken: String) {
        self.preparedSession = preparedSession
        self.prepareToken = prepareToken
    }

    func preparePlayback(itemId: String, title: String, seriesTitle: String?, startPositionSeconds: Double?, prepareToken: String?) async throws -> TvPrepareResponse {
        TvPrepareResponse(ok: true, prepareToken: self.prepareToken, playbackSession: preparedSession)
    }
    func cancelInflightPlayback(sessionId: String?, resolveId: String?, itemId: String?, prepareToken: String?) async throws {}
    func fetchAlternatives(sessionId: String) async throws -> TvAlternativesResponse {
        TvAlternativesResponse(ok: true, sessionId: sessionId, roomName: "Stua", hardwareProfile: "hdr10-512", activeCandidateId: preparedSession.selectedCandidate.candidateId, alternatives: [preparedSession.selectedCandidate])
    }
    func sendHeartbeat(sessionId: String, state: String, positionSeconds: Double, durationSeconds: Double, completed: Bool?) async throws -> TvHeartbeatResponse {
        if state == "stopped" { stoppedSessions.withLock { $0.append(sessionId) } }
        return TvHeartbeatResponse(ok: true, sessionId: sessionId, state: state)
    }
}

final class HomeCatalogAndDetailViewsTests: XCTestCase {
    // MARK: - HomeView Dynamic Rows, Catalog Filter Bar & MediaCardMutator

    @MainActor
    func testHomeViewDynamicRowsTonightSpotlightCatalogFilterAndMediaCardMutator() throws {
        let basePayload = PreviewMockFixtures.homeResponse
        let rows = HomeView.prepareVisibleRows(from: basePayload)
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

        let filtered = HomeView.filterVisibleRows([
            TvShelfRow(rowId: "empty", title: "Tom", rowStyle: "poster", items: []),
            TvShelfRow(rowId: "upcoming-episodes", title: "Kommende", rowStyle: "upcoming_backdrop", sourceKind: "system_upcoming", items: [spotlightCard]),
        ])
        XCTAssertEqual(filtered.map(\.rowId), ["upcoming-episodes"])

        let chip = try JSONDecoder().decode(
            TvGenreChip.self,
            from: Data(#"{"slug":"drama","label":"Drama","browsePath":"/api/tv/v2/catalog/movie?genre=drama"}"#.utf8)
        )
        let filterBar = CatalogFilterBarView(
            categoryTitle: "Filmer", availableGenres: [chip],
            selectedSort: .constant("popular"), localOnly: .constant(false), unwatchedOnly: .constant(false),
            selectedGenreSlug: .constant(nil), selectedGenreLabel: .constant(nil),
            entryFocusNonce: 0, isEntryActive: true, onScrollToTop: {}, onMoveDown: {}
        )
        XCTAssertEqual(filterBar.categoryTitle, "Filmer")
        XCTAssertEqual(CatalogFilterBarView.trailingMaskFadeWidth, 56)

        let scope = try IsolatedDefaultsScope(prefix: "luna.test.mutator")
        defer { scope.cleanup() }
        let store = AppSessionStore(defaults: scope.defaults)

        let upcomingCard = TvMediaCard(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
            title: "Severance", availability: TvAvailabilityInfo(state: "upcoming", tier: "usenet")
        )
        XCTAssertFalse(MediaCardMutator.canLaunchPlayback(for: upcomingCard))
        MediaCardMutator.launchPlayback(for: upcomingCard, sessionStore: store)
        XCTAssertNil(store.activePlaybackTarget)

        let readyCard = TvMediaCard(
            itemId: "movie:tmdb:693134", mediaType: "movie", ids: TvMediaIds(tmdb: 693134),
            title: "Dune: Part Two", availability: TvAvailabilityInfo(state: "instant", tier: "nvme")
        )
        XCTAssertTrue(MediaCardMutator.canLaunchPlayback(for: readyCard))
        MediaCardMutator.launchPlayback(for: readyCard, sessionStore: store)
        XCTAssertEqual(store.activePlaybackTarget?.itemId, "movie:tmdb:693134")

        let continueSeriesCard = TvMediaCard(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
            title: "Severance", episodeCode: "S01E04", episodeTitle: nil,
            directPlayTarget: TvDirectPlayTarget(
                itemId: "episode:tmdb:95396:s1:e4", mediaType: "episode", tmdbId: 95396,
                season: 1, episode: 4, startPositionSeconds: 120, mode: "resume"
            ),
            nextUp: TvNextUpPointer(season: 1, episode: 4)
        )
        let resolvedTarget = MediaCardMutator.resolvePlayTarget(for: continueSeriesCard)
        XCTAssertEqual(resolvedTarget.itemId, "episode:tmdb:95396:s1:e4")
        XCTAssertEqual(resolvedTarget.seriesTitle, "Severance")

        let base = try XCTUnwrap(URL(string: "http://lunacore.local:8090"))
        let client = LunaCoreClient(
            baseURL: base, deviceID: "tv-card-test", deviceToken: "tok",
            roomName: "Stua", hardwareProfile: "hdr10-512", allowSelfSignedLanTLS: false
        )
        let poster = PosterCardView(card: readyCard, client: client, showRestingTitle: true, onSelect: {})
        let backdrop = BackdropCardView(card: readyCard, client: client, variant: .continueWatching, onPrimaryAction: {})
        let episodeCard = EpisodeCardView(
            episode: TvEpisodeCard(itemId: "episode:tmdb:95396:s1:e1", seasonNumber: 1, episodeNumber: 1, title: "Good News About Hell", runtimeSeconds: 3420, watched: false),
            seriesTitle: "Severance", client: client, onPlay: {}, onPickSource: {}, onToggleWatched: {}
        )
        let shelf = ShelfRowView(
            row: augmented[0], tonightReasonLabel: coldTonight.reasonLabel, isDefaultFocusRow: true,
            mountedTracker: MountedEntryCardTracker(), entryCardKey: nil, entryFocusNonce: 0,
            focusNamespace: Namespace().wrappedValue, client: client,
            onSelectCard: { _ in }, onPlayContinueCard: { _ in }, onPickSourceForCard: { _ in },
            onToggleWatchlist: { _ in }, onMarkWatched: { _ in }, onRemoveFromOngoing: { _ in },
            onRemoveFromList: { _, _ in }, onSeeAllRow: { _ in }
        )
        let libHub = LibraryHubView(viewModel: LibraryViewModel(), isActiveTab: true)
        let searchView = SearchView(viewModel: SearchViewModel(initialQuery: "Dune", isRootTab: true), initialQuery: "Dune", isRootTab: true)
        var selectedCast: TvCastMember?
        let castMember = TvCastMember(personId: 1190668, name: "Timothée Chalamet", character: "Paul Atreides", profileUrl: "/preview-art/sand-poster.png")
        let castSection = DetailCastSectionView(
            castMembers: [castMember],
            client: client, detailGutter: LunaTheme.horizontalGutter, onSelectCastMember: { selectedCast = $0 }
        )
        castSection.onSelectCastMember?(castMember)
        XCTAssertEqual(selectedCast, castMember)
        XCTAssertEqual(castMember.filmographyRowPath, "person:1190668")
        let personRowView = CustomRowBrowseView(title: castMember.name, pathOrRowId: castMember.filmographyRowPath)
        XCTAssertEqual(personRowView.pathOrRowId, "person:1190668")
        let candRow = SourceCandidateRowView(
            candidate: makeCandidate(id: "cand-row-1", isActive: true), isRecommended: true, isSelected: true,
            activeStatusLabel: "Spilles nå", isFocused: true, compactForQuickPanel: false
        ) {}
        XCTAssertEqual(poster.card.itemId, readyCard.itemId)
        XCTAssertEqual(backdrop.variant, .continueWatching)
        XCTAssertEqual(episodeCard.episode.episodeNumber, 1)
        XCTAssertEqual(shelf.tonightReasonLabel, coldTonight.reasonLabel)
        XCTAssertTrue(searchView.isRootTab)
        XCTAssertEqual(castSection.castMembers.count, 1)
        XCTAssertEqual(candRow.candidate.candidateId, "cand-row-1")
        _ = libHub
    }

    // MARK: - Detail Hero, More/Overview Sheets, Seasons Section & SourcePickerSheetView

    @MainActor
    func testDetailHeroMoreOverviewSeasonsAndSourcePickerSheetPolicies() {
        XCTAssertEqual(DetailHeroHeaderView.heroMinHeight(for: "movie"), 760)
        XCTAssertEqual(DetailHeroHeaderView.heroMinHeight(for: "series"), 500)

        let richSeries = TvItemDetail(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
            title: "Skille", originalTitle: "Severance", year: 2022, genres: ["Sci-Fi", "Drama"],
            imdbRating: 8.7, imdbVotes: 340_000, rottenTomatoesScore: 97, metacriticScore: 83,
            badges: ["På NVMe", " 4K HDR10+ ", "4k hdr10+", "TrueHD Atmos", "DV"],
            inWatchlist: true, watched: false,
            nextEpisode: TvNextEpisodeSummary(itemId: "episode:tmdb:95396:s2:e4", season: 2, episode: 4, title: "Woe's Hollow", runtimeSeconds: 3180)
        )
        XCTAssertEqual(DetailHeroHeaderView.displayedBadges(for: richSeries), ["4K HDR10+", "TrueHD Atmos", "DV"])
        XCTAssertEqual(DetailHeroHeaderView.distinctOriginalTitle(for: richSeries), "Severance")
        XCTAssertEqual(DetailHeroHeaderView.detailRatingsLine(for: richSeries), "RT 97 % · MC 83 · IMDb 340k stemmer")
        XCTAssertEqual(DetailHeroHeaderView.nextEpisodeCue(for: richSeries), "Neste episode: S2 · E4 · Woe's Hollow · 53 min")

        // 4 atomic AV badges + long Norwegian ÆØÅ title / overview / runtime resilience
        let kjellerstuaBadgesSeries = TvItemDetail(
            itemId: "series:tmdb:95397", mediaType: "series", ids: TvMediaIds(tmdb: 95397),
            title: "Fortellinger om den blåfjellgrønne øygruppen i Nord-Norge og det forsvunne fyrtårnet",
            originalTitle: "Tales of the Arctic Archipelago and the Vanished Lighthouse",
            tagline: "Når tåken legger seg over sundet på yttersiden av Vesterålen",
            overviewNo: "Langt nordpå samler fiskere og forskere spor etter gamle sjøkart og uforklarlige lysfenomener.",
            year: 2024, genres: ["Drama", "Spenning"],
            badges: ["På NVMe", "4K", "Dolby Vision", "Atmos", "7.1", "HEVC"],
            inWatchlist: true, watched: true,
            nextEpisode: TvNextEpisodeSummary(
                itemId: "episode:tmdb:95397:s4:e9", season: 4, episode: 9,
                title: "Gjensynet ved den frosne bryggen i Øygarden", runtimeSeconds: 3420
            )
        )
        XCTAssertEqual(DetailHeroHeaderView.displayedBadges(for: kjellerstuaBadgesSeries), ["4K", "Dolby Vision", "Atmos", "7.1"])
        let stuaBadgesSeries = TvItemDetail(
            itemId: "series:tmdb:95398", mediaType: "series", ids: TvMediaIds(tmdb: 95398),
            title: "Øygarden", badges: ["4K", "HDR10+", "Atmos", "5.1.2", "I Arkiv"],
            inWatchlist: false, watched: false
        )
        XCTAssertEqual(DetailHeroHeaderView.displayedBadges(for: stuaBadgesSeries), ["4K", "HDR10+", "Atmos", "5.1.2"])
        XCTAssertEqual(
            DetailHeroHeaderView.nextEpisodeCue(for: kjellerstuaBadgesSeries),
            "Neste episode: S4 · E9 · Gjensynet ved den frosne bryggen i Øygarden · 57 min"
        )
        let longHero = DetailHeroHeaderView(
            item: kjellerstuaBadgesSeries,
            client: nil,
            primaryPlayTitle: "Fortsett S4 · E9",
            focusNamespace: Namespace().wrappedValue,
            onPlay: {},
            onToggleWatchlist: {}
        )
        let longEpisodeCard = EpisodeCardView(
            episode: TvEpisodeCard(
                itemId: "episode:tmdb:95397:s4:e9", seasonNumber: 4, episodeNumber: 9,
                title: "Gjensynet ved den frosne bryggen i Øygarden",
                overview: "Etter uværet oppdager mannskapet gamle loggbøker på loftet som knytter fyrvokteren til forliset i Vesterålen.",
                runtimeSeconds: 3420, watched: false
            ),
            seriesTitle: kjellerstuaBadgesSeries.title,
            client: nil,
            onPlay: {},
            onPickSource: {},
            onToggleWatched: {}
        )
        XCTAssertEqual(longHero.item.itemId, kjellerstuaBadgesSeries.itemId)
        XCTAssertEqual(longEpisodeCard.episode.formattedRuntime, "57 min")

        // DetailMoreSheetView & DetailOverviewSheetView
        let localMovie = makeDetail(mediaType: "movie", monitored: false, availability: TvAvailabilityInfo(state: "instant", tier: "nvme"))
        let remoteMovie = makeDetail(mediaType: "movie", monitored: true, availability: TvAvailabilityInfo(state: "remote", tier: "vfs"))
        let unmonitoredSeries = makeDetail(mediaType: "series", monitored: false)
        XCTAssertFalse(DetailMoreSheetView.shouldShowMonitorButton(item: localMovie))
        XCTAssertTrue(DetailMoreSheetView.shouldShowMonitorButton(item: remoteMovie))
        XCTAssertTrue(DetailMoreSheetView.shouldShowDeleteButton(item: localMovie, hasLocalEpisodes: false))
        XCTAssertFalse(DetailMoreSheetView.shouldShowDeleteButton(item: unmonitoredSeries, hasLocalEpisodes: false))
        XCTAssertTrue(DetailMoreSheetView.shouldShowDeleteButton(item: unmonitoredSeries, hasLocalEpisodes: true))

        let sentenceA = String(repeating: "a", count: 160)
        let sentenceB = String(repeating: "b", count: 160)
        XCTAssertEqual(DetailOverviewSheetView.makeFocusableChunks(from: "\(sentenceA). \(sentenceB)"), ["\(sentenceA).", sentenceB])
        XCTAssertEqual(DetailOverviewSheetView.resolvedScrollHeight(contentHeight: 24), 96)
        XCTAssertEqual(DetailOverviewSheetView.resolvedScrollHeight(contentHeight: 980), 620)

        // DetailSeasonsSectionView: Specials (Season 0) ordering & next-episode scroll target
        XCTAssertFalse(DetailSeasonsSectionView.usesSeasonPickerSheet(seasonCount: 6))
        XCTAssertTrue(DetailSeasonsSectionView.usesSeasonPickerSheet(seasonCount: 7))
        let specialsFirst = [
            TvSeasonSummary(seasonNumber: 0, name: "Specials", episodeCount: 2, posterUrl: nil, airDate: nil),
            TvSeasonSummary(seasonNumber: 1, name: "Season 1", episodeCount: 9, posterUrl: nil, airDate: nil),
            TvSeasonSummary(seasonNumber: 2, name: "Season 2", episodeCount: 10, posterUrl: nil, airDate: nil),
        ]
        XCTAssertEqual(DetailSeasonsSectionView.orderedSeasons(specialsFirst).map(\.seasonNumber), [1, 2, 0])
        XCTAssertEqual(DetailSeasonsSectionView.selectedSeasonSummary(seasons: specialsFirst, selectedSeasonNumber: 99)?.seasonNumber, 1)
        XCTAssertEqual(DetailSeasonsSectionView.selectedSeasonSummary(seasons: specialsFirst, selectedSeasonNumber: 0)?.seasonNumber, 0)

        let episodes = [
            TvEpisodeCard(itemId: "ep-1", seasonNumber: 2, episodeNumber: 1, title: "E1", watched: true),
            TvEpisodeCard(itemId: "ep-2", seasonNumber: 2, episodeNumber: 2, title: "E2", isUpcoming: true, watched: false),
            TvEpisodeCard(itemId: "ep-3", seasonNumber: 2, episodeNumber: 3, title: "E3", isUpcoming: false, watched: false),
        ]
        let detailWithNextUp = makeDetail(mediaType: "series", nextUp: TvNextUpPointer(season: 2, episode: 3))
        XCTAssertEqual(DetailSeasonsSectionView.scrollTargetEpisodeID(overrideID: nil, detail: detailWithNextUp, episodes: episodes), "ep-3")
        XCTAssertNil(DetailSeasonsSectionView.scrollTargetEpisodeID(overrideID: "ep-1", detail: detailWithNextUp, episodes: episodes))
        XCTAssertEqual(DetailSeasonsSectionView.scrollTargetEpisodeID(overrideID: "ep-2", detail: detailWithNextUp, episodes: episodes), "ep-2")

        // SourcePickerSheetView focus & default candidate selection
        let c1 = makeCandidate(id: "cand-1", isActive: false)
        let c2 = makeCandidate(id: "cand-2", isActive: true)
        XCTAssertEqual(SourcePickerSheetView.preferredDefaultCandidateID(candidates: [c1, c2], activeCandidateId: nil), "cand-2")
        XCTAssertEqual(SourcePickerSheetView.preferredDefaultCandidateID(candidates: [c1], activeCandidateId: "missing"), "cand-1")
        XCTAssertTrue(SourcePickerSheetView.shouldTriggerDefaultFocus(wasLoading: true, isLoading: false, errorMessage: nil, candidates: [c1]))
        XCTAssertFalse(SourcePickerSheetView.shouldTriggerDefaultFocus(wasLoading: true, isLoading: false, errorMessage: "Nettverksfeil", candidates: [c1]))
    }

    // MARK: - Detail Zero-RTT Pre-Resolve Handoff, Early Click & SourcePicker Adoption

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
        let prepareRespData = try JSONEncoder().encode(
            TvPrepareResponse(ok: true, prepareToken: "tvs_interstellar_1", playbackSession: preparedSession)
        )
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

        // SourcePicker zero-RTT adoption preserves prepared session without sending stopped heartbeat
        let sampleSession = PreviewMockFixtures.playerSession
        let mockZeroRTT = ZeroRTTSourcePickerClient(preparedSession: sampleSession, prepareToken: "prep-tok-0rtt")
        let pickerContext = SourcePickerContext(itemId: sampleSession.item.itemId, title: sampleSession.item.title, startPositionSeconds: 0, existingPrepareToken: nil)
        let pickerVM = SourcePickerViewModel()
        await pickerVM.loadCandidates(context: pickerContext, client: mockZeroRTT, onUnauthorized: {})

        let detailCtx = DetailZeroRTTSessionContext()
        let detailVM = MediaDetailViewModel(mediaType: "movie", itemId: sampleSession.item.itemId, initialTitle: sampleSession.item.title)
        detailVM.bind(sessionContext: detailCtx)
        pickerVM.selectCandidate(sampleSession.selectedCandidate, isCurrent: true, context: pickerContext, client: mockZeroRTT) { picked, reusedToken, createdSession in
            detailVM.launchSelectedSource(picked, reusedToken: reusedToken, createdPreparedSession: createdSession, context: pickerContext)
        }
        pickerVM.handleDisappear(context: pickerContext, client: mockZeroRTT)
        XCTAssertEqual(detailCtx.activePlaybackTarget?.prepareToken, "prep-tok-0rtt")
        XCTAssertEqual(detailCtx.activePlaybackTarget?.preparedSession?.sessionId, sampleSession.sessionId)
        XCTAssertTrue(mockZeroRTT.stoppedSessions.withLock { $0 }.isEmpty)
    }

    // MARK: - Storage Poster Labels, Catalog Filter Bar No-Jump & Search Inline Keyboard UI

    @MainActor
    func testStoragePosterLabelsCatalogFilterBarLayoutAndSearchInlineKeyboardUI() async throws {
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.ui.m4b")
        defer { scope.cleanup() }
        let store = AppSessionStore(defaults: scope.defaults)

        let windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = windowScene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        // 1. PosterCardView(showStorageLabel: true) + LunaTierDotView across SSD / Arkiv / SSD/Arkiv
        let ssdAvail = TvAvailabilityInfo(state: "instant", tier: "ssd")
        let archiveAvail = TvAvailabilityInfo(state: "instant", tier: "archive")
        let splitAvail = TvAvailabilityInfo(state: "instant", tier: "ssd_archive")
        XCTAssertEqual(LunaTierDotView.resolveIndicatorStyle(for: ssdAvail), .nvme)
        XCTAssertEqual(LunaTierDotView.resolveIndicatorStyle(for: archiveAvail), .archive)
        XCTAssertEqual(LunaTierDotView.resolveIndicatorStyle(for: splitAvail), .split)
        XCTAssertEqual(LunaTierDotView.resolveIndicatorStyle(for: TvAvailabilityInfo(state: "remote", tier: "vfs")), .none)

        let ssdCard = TvMediaCard(itemId: "movie:tmdb:101", mediaType: "movie", ids: TvMediaIds(tmdb: 101), title: "SSD Film", year: 2024, imdbRating: 8.5, availability: ssdAvail)
        let archiveCard = TvMediaCard(itemId: "movie:tmdb:102", mediaType: "movie", ids: TvMediaIds(tmdb: 102), title: "Arkiv Film", year: 2017, imdbRating: 8.0, availability: archiveAvail)
        let splitCard = TvMediaCard(itemId: "series:tmdb:103", mediaType: "series", ids: TvMediaIds(tmdb: 103), title: "Split Serie", year: 2008, imdbRating: 7.8, availability: splitAvail)

        let defaultPoster = PosterCardView(card: ssdCard, client: nil, onSelect: {})
        XCTAssertFalse(defaultPoster.showStorageLabel)

        let ssdPoster = PosterCardView(card: ssdCard, client: nil, width: LunaTokens.Layout.gridPosterW, showStorageBadge: true, showStorageLabel: true, showRestingTitle: true, onSelect: {})
        let archivePoster = PosterCardView(card: archiveCard, client: nil, width: LunaTokens.Layout.gridPosterW, showStorageBadge: true, showStorageLabel: true, showRestingTitle: true, onSelect: {})
        let splitPoster = PosterCardView(card: splitCard, client: nil, width: LunaTokens.Layout.gridPosterW, showStorageBadge: true, showStorageLabel: true, showRestingTitle: true, onSelect: {})
        XCTAssertTrue(ssdPoster.showStorageLabel && archivePoster.showStorageLabel && splitPoster.showStorageLabel)

        let posterRowHost = UIHostingController(
            rootView: HStack(spacing: LunaTokens.Layout.gridCardGap) {
                ssdPoster
                archivePoster
                splitPoster
            }
            .environment(store.comfort)
        )
        let posterRowSize = posterRowHost.sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertGreaterThan(posterRowSize.width, LunaTokens.Layout.gridPosterW * 3)
        XCTAssertGreaterThan(posterRowSize.height, (LunaTokens.Layout.gridPosterW * 1.5).rounded())

        // 2. CatalogFilterBarView no-jump vertical height parity & callback wiring
        let chip = try JSONDecoder().decode(
            TvGenreChip.self,
            from: Data(#"{"slug":"drama","label":"Drama","browsePath":"/api/tv/v2/catalog/movie?genre=drama"}"#.utf8)
        )
        var focusEvents: [Bool] = []
        var scrollTopCount = 0
        var moveDownCount = 0
        let emptyGenresBar = CatalogFilterBarView(
            categoryTitle: "Filmer", availableGenres: [],
            selectedSort: .constant("popular"), localOnly: .constant(false), unwatchedOnly: .constant(false),
            selectedGenreSlug: .constant(nil), selectedGenreLabel: .constant(nil),
            entryFocusNonce: 0, isEntryActive: true,
            onScrollToTop: { scrollTopCount += 1 },
            onMoveDown: { moveDownCount += 1 },
            onFocusPresenceChanged: { focusEvents.append($0) }
        )
        let withGenresBar = CatalogFilterBarView(
            categoryTitle: "Filmer", availableGenres: [chip],
            selectedSort: .constant("popular"), localOnly: .constant(false), unwatchedOnly: .constant(false),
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

        // 3. LunaTextField & TVSearchContainerHost never auto-trigger modal system keyboard on appear/focus
        let textFieldHost = UIHostingController(
            rootView: LunaTextField(
                LunaCopy.searchPlaceholder,
                text: .constant(""),
                leadingSystemImage: "magnifyingglass"
            )
            .environment(store.comfort)
        )
        let textFieldFit = textFieldHost.sizeThatFits(in: CGSize(width: 680, height: 120))
        XCTAssertGreaterThanOrEqual(textFieldFit.height, LunaTokens.Layout.controlH)
        window.rootViewController = textFieldHost
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 40_000_000)
        for tf in collectTextFields(in: window) {
            XCTAssertFalse(tf.canBecomeFocused)
            XCTAssertFalse(tf.isFirstResponder)
        }

        let searchVM = SearchViewModel(initialQuery: "", isRootTab: true)
        let searchHost = UIHostingController(
            rootView: SearchView(
                viewModel: searchVM,
                initialQuery: "",
                isRootTab: true,
                isActiveTab: true,
                previewFocusSearchField: true
            )
            .environment(store)
            .environment(store.comfort)
        )
        window.rootViewController = searchHost
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(searchHost.view.bounds.size, CGSize(width: 1920, height: 1080))
        let searchContainers = collectViewControllers(of: searchHost).compactMap { $0 as? UISearchContainerViewController }
        XCTAssertEqual(searchContainers.count, 1)
        if let container = searchContainers.first {
            XCTAssertEqual(container.overrideUserInterfaceStyle, .dark)
            XCTAssertEqual(container.view.backgroundColor, .clear)
            XCTAssertFalse(container.searchController.obscuresBackgroundDuringPresentation)
            XCTAssertNotNil(container.searchController.searchResultsController)
            XCTAssertEqual(container.searchController.searchResultsController?.edgesForExtendedLayout, [])
            XCTAssertFalse(container.searchController.searchResultsController?.view.isHidden ?? true)
            container.searchController.searchBar.text = "Severance"
            container.searchController.searchResultsUpdater?.updateSearchResults(for: container.searchController)
            XCTAssertEqual(container.searchController.searchBar.text, "Severance")
            XCTAssertEqual(searchVM.query, "Severance")
        }
        XCTAssertNil(searchHost.presentedViewController)

        let duneSearchVM = SearchViewModel(initialQuery: "Dune", isRootTab: false)
        let duneSearchHost = UIHostingController(
            rootView: SearchView(
                viewModel: duneSearchVM,
                initialQuery: "Dune",
                isRootTab: false,
                isActiveTab: true,
                previewFocusSearchField: false
            )
            .environment(store)
            .environment(store.comfort)
        )
        window.rootViewController = duneSearchHost
        window.layoutIfNeeded()
        var duneContainers: [UISearchContainerViewController] = []
        for _ in 0..<25 {
            try? await Task.sleep(nanoseconds: 20_000_000)
            window.layoutIfNeeded()
            duneContainers = collectViewControllers(of: duneSearchHost).compactMap { $0 as? UISearchContainerViewController }
            if duneContainers.first?.searchController.viewIfLoaded?.window != nil,
               duneContainers.first?.searchController.searchBar.text == "Dune" {
                break
            }
        }
        XCTAssertEqual(duneSearchHost.view.bounds.size, CGSize(width: 1920, height: 1080))
        XCTAssertNotNil(duneContainers.first?.searchController.viewIfLoaded?.window)
        XCTAssertEqual(duneContainers.first?.searchController.searchBar.text, "Dune")
        XCTAssertFalse(duneContainers.first?.searchController.searchResultsController?.view.isHidden ?? true)
        XCTAssertNil(duneSearchHost.presentedViewController)

        // 4. EpisodeCardView(hideSpoilers:) & CustomRowBrowseView person filmography host
        let unwatchedSpoilerCard = EpisodeCardView(
            episode: TvEpisodeCard(itemId: "episode:tmdb:246810:s28:e1", seasonNumber: 28, episodeNumber: 1, title: "Ny start i Drammen", overview: "Skjult handling for usett episode", runtimeSeconds: 2700, watched: false),
            seriesTitle: "Luksusfellen", hideSpoilers: true, client: nil, onPlay: {}, onPickSource: {}, onToggleWatched: {}
        )
        let watchedSpoilerCard = EpisodeCardView(
            episode: TvEpisodeCard(itemId: "episode:tmdb:246810:s28:e2", seasonNumber: 28, episodeNumber: 2, title: "Drømmebilen som sprakk", overview: "Synlig handling for sett episode", runtimeSeconds: 2640, watched: true),
            seriesTitle: "Luksusfellen", hideSpoilers: true, client: nil, onPlay: {}, onPickSource: {}, onToggleWatched: {}
        )
        XCTAssertTrue(unwatchedSpoilerCard.hideSpoilers)
        XCTAssertTrue(watchedSpoilerCard.episode.watched)
        XCTAssertEqual(LunaCopy.episodeSpoilerHiddenCopy, "Handling skjult for usett episode")

        let spoilerFit = UIHostingController(
            rootView: HStack(spacing: 24) { unwatchedSpoilerCard; watchedSpoilerCard }.environment(store.comfort)
        ).sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertGreaterThan(spoilerFit.width, LunaTokens.Layout.episodeW * 2)
        XCTAssertGreaterThan(spoilerFit.height, LunaTokens.Layout.episodeH)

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
    }

    @MainActor
    private func collectViewControllers(of controller: UIViewController) -> [UIViewController] {
        var result: [UIViewController] = [controller]
        for child in controller.children {
            result.append(contentsOf: collectViewControllers(of: child))
        }
        return result
    }

    @MainActor
    private func collectTextFields(in view: UIView) -> [UITextField] {
        var result: [UITextField] = []
        if let tf = view as? UITextField {
            result.append(tf)
        }
        for subview in view.subviews {
            result.append(contentsOf: collectTextFields(in: subview))
        }
        return result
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
        TvItemDetail(
            itemId: "\(mediaType):tmdb:100",
            mediaType: mediaType,
            ids: TvMediaIds(tmdb: 100),
            title: "Eksempeltittel",
            inWatchlist: false,
            watched: false,
            monitored: monitored,
            availability: availability,
            nextUp: nextUp
        )
    }
}
