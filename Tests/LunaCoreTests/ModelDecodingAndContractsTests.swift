import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LunaCore

final class ModelDecodingAndContractsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    // MARK: - Home, Tonight, Front-Page Cards & Availability

    func testDecodeHomeResponseTonightHandoffAndFrontPageCardFormatting() throws {
        let json = #"""
        {
          "ok": true, "layout": "rows_first",
          "roomName": "Kjellerstua", "hardwareProfile": "dv-fel-714",
          "equipmentLabel": "LG OLED · Dolby Vision · 7.1.4", "atmosphere": "cinema",
          "tonight": {
            "ok": true, "reason": "next_episode", "reasonLabel": "Neste klare episode",
            "preparedFromPhone": {
              "itemId": "series:tmdb:95396", "mediaType": "series", "ids": { "tmdb": 95396 },
              "title": "Severance", "origin": "phone", "originLabel": "Fra iPhone", "preparedSessionId": "prep-phone-42",
              "availability": { "state": "instant", "tier": "ssd", "benefitLabel": "Starter umiddelbart" },
              "directPlayTarget": {
                "itemId": "episode:tmdb:95396:s2:e4", "mediaType": "episode",
                "season": 2, "episode": 4, "startPositionSeconds": 1390, "mode": "resume", "prepareToken": "prep-phone-42"
              }
            }
          },
          "rows": [{
            "rowId": "continue_watching", "title": "Fortsett å se", "rowStyle": "landscape", "hasMore": false,
            "items": [{
              "itemId": "tmdb:movie:550", "mediaType": "movie", "ids": { "tmdb": 550, "imdb": "tt0137523" },
              "title": "Eksempelfilm", "year": 2024, "availability": { "state": "instant", "tier": "vfs" },
              "progress": { "positionSeconds": 1200, "durationSeconds": 7200, "percent": 16.6, "watched": false }
            }]
          }]
        }
        """#

        let decoded = try decode(TvHomeResponse.self, json)
        XCTAssertTrue(decoded.ok)
        XCTAssertEqual(decoded.layout, "rows_first")
        XCTAssertEqual(decoded.atmosphere, "cinema")
        XCTAssertEqual(decoded.equipmentLabel, "LG OLED · Dolby Vision · 7.1.4")

        let phoneCard = try XCTUnwrap(decoded.tonight?.preparedFromPhone)
        XCTAssertEqual(phoneCard.origin, "phone")
        XCTAssertEqual(phoneCard.originLabel, "Fra iPhone")
        XCTAssertEqual(phoneCard.directPlayTarget?.prepareToken, "prep-phone-42")
        XCTAssertEqual(phoneCard.availability?.resolvedBenefitLabel, "Starter umiddelbart")

        let vfsCard = try XCTUnwrap(decoded.rows.first?.items.first)
        XCTAssertEqual(vfsCard.availability?.isLocalVfs, true)
        XCTAssertEqual(vfsCard.availability?.isPhysicalLocal, false)
        XCTAssertEqual(vfsCard.availability?.householdBadgeLabel, "Strømmes ved start")
        XCTAssertEqual(vfsCard.progress?.percent ?? 0, 16.6, accuracy: 0.01)

        let nvmeAvail = TvAvailabilityInfo(state: "instant", tier: "nvme")
        XCTAssertTrue(nvmeAvail.isPhysicalLocal)
        XCTAssertFalse(nvmeAvail.isLocalSplit)
        XCTAssertEqual(nvmeAvail.compactStorageLabel, "NVMe")
        XCTAssertEqual(nvmeAvail.householdBadgeLabel, "På NVMe")

        let ssdAvail = TvAvailabilityInfo(state: "instant", tier: "ssd")
        XCTAssertEqual(ssdAvail.compactStorageLabel, "NVMe")
        XCTAssertTrue(ssdAvail.isPhysicalLocal)

        let archiveAvail = TvAvailabilityInfo(state: "instant", tier: "archive")
        XCTAssertTrue(archiveAvail.isPhysicalLocal)
        XCTAssertFalse(archiveAvail.isLocalSplit)
        XCTAssertEqual(archiveAvail.compactStorageLabel, "Arkiv")
        XCTAssertEqual(archiveAvail.householdBadgeLabel, "I Arkiv")

        for splitTier in ["ssd_archive", "nvme_archive", "split"] {
            let splitAvail = TvAvailabilityInfo(state: "instant", tier: splitTier)
            XCTAssertTrue(splitAvail.isLocalSplit)
            XCTAssertTrue(splitAvail.isPhysicalLocal)
            XCTAssertEqual(splitAvail.compactStorageLabel, "NVMe/Arkiv")
            XCTAssertEqual(splitAvail.householdBadgeLabel, "NVMe/Arkiv")
            XCTAssertEqual(LunaCopy.tierBenefitLabel(tier: splitTier), "Starter umiddelbart")
        }
        let upcomingSplit = TvAvailabilityInfo(state: "upcoming", tier: "ssd_archive")
        XCTAssertFalse(upcomingSplit.isLocalSplit)
        XCTAssertFalse(upcomingSplit.isPhysicalLocal)
        XCTAssertNil(upcomingSplit.compactStorageLabel)
        XCTAssertEqual(upcomingSplit.householdBadgeLabel, "Kommer")
        XCTAssertEqual(LunaCopy.tierBenefitLabel(tier: "ssd_archive", state: "upcoming"), "Kommer")

        // Front-page continue & upcoming subtitle formatting
        let genericContinue = TvMediaCard(itemId: "series:tmdb:100", mediaType: "series", ids: TvMediaIds(tmdb: 100), title: "Kompani Lauritzen", episodeCode: "S05E13", episodeTitle: "Episode 13", nextUp: TvNextUpPointer(season: 5, episode: 13))
        XCTAssertNil(genericContinue.nonGenericEpisodeTitle)
        XCTAssertEqual(genericContinue.cleanContinueSubtitle, "S5 · E13\u{00A0}· Neste episode")
        XCTAssertEqual(genericContinue.continueTopBadge?.label, "Neste episode")
        XCTAssertEqual(genericContinue.continueTopBadge?.showsAmberDot, false)

        let tonightContinue = TvMediaCard(itemId: "series:tmdb:103", mediaType: "series", ids: TvMediaIds(tmdb: 103), title: "Kompani Lauritzen", episodeCode: "S05E13", episodeTitle: "Finaleuke", origin: "tonight", originLabel: "I kveld", nextUp: TvNextUpPointer(season: 5, episode: 13), progress: TvWatchProgress(positionSeconds: 600, durationSeconds: 2700, percent: 22.0, season: 5, episode: 13, watched: false))
        XCTAssertEqual(tonightContinue.continueTopBadge?.label, "I kveld")
        XCTAssertEqual(tonightContinue.continueTopBadge?.showsAmberDot, false)

        let phoneContinue = TvMediaCard(itemId: "series:tmdb:107", mediaType: "series", ids: TvMediaIds(tmdb: 107), title: "Eksempelserie", episodeCode: "S01E02", origin: "phone", originLabel: "Fra iPhone", nextUp: TvNextUpPointer(season: 1, episode: 2))
        XCTAssertEqual(phoneContinue.continueTopBadge?.label, "Fra iPhone")
        XCTAssertEqual(phoneContinue.continueTopBadge?.showsAmberDot, false)

        let namedContinue = TvMediaCard(itemId: "series:tmdb:103", mediaType: "series", ids: TvMediaIds(tmdb: 103), title: "Kompani Lauritzen", episodeCode: "S05E13", episodeTitle: "Finaleuke", nextUp: TvNextUpPointer(season: 5, episode: 13))
        XCTAssertEqual(namedContinue.cleanContinueSubtitle, "S5 · E13\u{00A0}· Neste episode")

        let inProgressSeries = TvMediaCard(itemId: "series:tmdb:104", mediaType: "series", ids: TvMediaIds(tmdb: 104), title: "Luksusfellen", episodeCode: "S28E05", episodeTitle: "Episode 5", nextUp: TvNextUpPointer(season: 28, episode: 5), progress: TvWatchProgress(positionSeconds: 900, durationSeconds: 2700, percent: 33.3, season: 28, episode: 5, watched: false))
        XCTAssertEqual(inProgressSeries.cleanContinueSubtitle, "S28 · E5\u{00A0}· 30 min igjen")

        let upcomingGeneric = TvMediaCard(itemId: "series:tmdb:105", mediaType: "series", ids: TvMediaIds(tmdb: 105), title: "Dexter: Resurrection", daysUntil: 2, episodeCode: "S02E03", episodeTitle: "Episode 3", airDateBadge: "På søndag · S02E03", nextUp: TvNextUpPointer(season: 2, episode: 3))
        XCTAssertEqual(upcomingGeneric.upcomingPillText, "På søndag")
        XCTAssertFalse(upcomingGeneric.isUrgentUpcoming)
        XCTAssertEqual(upcomingGeneric.cleanUpcomingSubtitle, "S2 · E3\u{00A0}· Neste episode")

        let upcomingUrgent = TvMediaCard(itemId: "series:tmdb:106", mediaType: "series", ids: TvMediaIds(tmdb: 106), title: "Dexter: Resurrection", daysUntil: 1, episodeCode: "S02E06", episodeTitle: "Finaleuke", airDateBadge: "I morgen · S02E06", nextUp: TvNextUpPointer(season: 2, episode: 6))
        XCTAssertEqual(upcomingUrgent.upcomingPillText, "I morgen")
        XCTAssertTrue(upcomingUrgent.isUrgentUpcoming)
        XCTAssertEqual(upcomingUrgent.cleanUpcomingSubtitle, "S2 · E6\u{00A0}· Finaleuke")

        let specialUpcoming = TvMediaCard(itemId: "series:tmdb:100", mediaType: "series", ids: TvMediaIds(tmdb: 100), title: "Show", nextUp: TvNextUpPointer(season: 0, episode: 2))
        XCTAssertEqual(specialUpcoming.cleanUpcomingSubtitle, "S0 · E2\u{00A0}· Neste episode")
    }

    // MARK: - Detail, Cast, Ratings, Heartbeat, Library & Delete Models

    @MainActor
    func testDecodeItemDetailHeartbeatLibraryAlternativesAndDeleteModels() throws {
        let detailJSON = #"""
        {
          "itemId": "series:tmdb:95396", "mediaType": "series", "ids": { "tmdb": 95396, "imdb": "tt11280740" },
          "title": "Severance", "originalTitle": "Severance", "tagline": "We're all different people.",
          "logoUrl": "/img/sev-logo.png",
          "overview": "Fallback overview", "overviewNo": "Norsk beskrivelse først", "overviewEn": "English overview",
          "voteAverage": 8.3, "imdbRating": 8.7, "imdbVotes": 340000,
          "cast": ["Adam Scott"],
          "castMembers": [
            { "personId": 101, "name": "Adam Scott", "character": "Mark Scout", "profileUrl": "/img/adam.jpg" },
            { "name": "Britt Lower", "character": "Helly Riggs", "profileUrl": null }
          ],
          "creators": ["Dan Erickson"],
          "inWatchlist": true, "watched": false, "monitored": true, "monitorMode": "all",
          "nextUp": { "season": 1, "episode": 1 },
          "nextEpisode": { "itemId": "episode:tmdb:95396:s1:e2", "season": 1, "episode": 2, "title": "Half Loop", "runtimeSeconds": 3300 }
        }
        """#
        let detail = try decode(TvItemDetail.self, detailJSON)
        XCTAssertEqual(detail.logoUrl, "/img/sev-logo.png")
        XCTAssertEqual(detail.creators, ["Dan Erickson"])
        XCTAssertEqual(detail.compactCreditsLine, "Skapt av: Dan Erickson")
        let movieCredits = TvItemDetail(
            itemId: "movie:tmdb:693134", mediaType: "movie", ids: TvMediaIds(tmdb: 693134), title: "Dune: Part Two",
            castMembers: [TvCastMember(name: "Timothée Chalamet"), TvCastMember(name: "Zendaya")],
            directors: ["Denis Villeneuve", "Christopher Nolan", "Joachim Trier"], inWatchlist: false, watched: false
        )
        XCTAssertEqual(movieCredits.compactCreditsLine, "Regi: Denis Villeneuve, Christopher Nolan")
        XCTAssertEqual(detail.preferredOverview, "Norsk beskrivelse først")
        XCTAssertTrue(detail.inWatchlist)
        XCTAssertTrue(detail.isMonitoredFlag)
        XCTAssertEqual(detail.displayRating?.value, 8.7)
        XCTAssertEqual(detail.displayRating?.isImdb, true)
        XCTAssertEqual(detail.castMembers?.count, 2)
        XCTAssertEqual(detail.castMembers?[0].personId, 101)
        XCTAssertEqual(detail.castMembers?[0].id, "person:101#Mark Scout")
        XCTAssertEqual(detail.castMembers?[0].filmographyRowPath, "person:101")
        XCTAssertNil(detail.castMembers?[1].personId)
        XCTAssertEqual(detail.castMembers?[1].id, "Britt Lower#Helly Riggs")
        XCTAssertEqual(detail.castMembers?[1].filmographyRowPath, "person:name:Britt Lower")
        XCTAssertNil(detail.castMembers?[1].profileUrl)
        XCTAssertEqual(TvCastMember(personId: 0, name: "Jane/Doe").filmographyRowPath, "person:name:Jane/Doe")

        let searchWithPeople = try decode(TvSearchResponse.self, #"{"ok":true,"query":"Zendaya","kind":"all","localCount":1,"items":[],"people":[{"personId":505710,"name":"Zendaya","character":"Dune, Euphoria","profileUrl":"/img/z.jpg"}]}"#)
        XCTAssertEqual(searchWithPeople.people?.first?.personId, 505710)
        XCTAssertEqual(searchWithPeople.people?.first?.filmographyRowPath, "person:505710")
        let searchLegacy = try decode(TvSearchResponse.self, #"{"ok":true,"query":"Dune","localCount":0,"items":[]}"#)
        XCTAssertNil(searchLegacy.people)
        XCTAssertEqual(detail.imdbVotes, 340000)
        XCTAssertEqual(detail.tagline, "We're all different people.")
        XCTAssertEqual(detail.nextEpisode?.runtimeSeconds, 3300)

        let hbJSON = #"""
        {
          "ok": true, "sessionId": "tvs_active", "state": "playing",
          "nextEpisodePrewarm": {
            "itemId": "episode:tmdb:95396:s1:e2", "sessionId": "tvs_next85",
            "streamToken": "0123456789abcdef0123456789abcdef", "streamUrl": "/api/tv/v2/stream/tvs_next85/sig/Severance.S01E02.mkv",
            "canClientPrewarmBytes": true,
            "nextEpisode": { "itemId": "episode:tmdb:95396:s1:e2", "season": 1, "episode": 2, "title": "Half Loop" }
          }
        }
        """#
        let hb = try decode(TvHeartbeatResponse.self, hbJSON)
        XCTAssertEqual(hb.nextEpisodePrewarm?.sessionId, "tvs_next85")
        XCTAssertEqual(hb.nextEpisodePrewarm?.canClientPrewarmBytes, true)
        XCTAssertEqual(hb.nextEpisodePrewarm?.nextEpisode?.title, "Half Loop")

        let nextCmd = try decode(TvPendingCommand.self, #"{"type":"next_episode","issuedAt":"2026-11-19T19:00:00Z"}"#)
        let subsCmd = try decode(TvPendingCommand.self, #"{"type":"subtitles_on","language":"no"}"#)
        XCTAssertEqual(nextCmd.type, "next_episode")
        XCTAssertEqual(subsCmd.language, "no")

        let libJSON = #"{"ok":true,"section":"lists","storage":{"nvme":{"usedBytes":1400000000000,"totalBytes":2000000000000,"freeBytes":600000000000,"usedPct":70.0},"archive":{"usedBytes":12800000000000,"totalBytes":20000000000000,"freeBytes":7200000000000,"usedPct":64.0,"source":"nvme-cache"}},"counts":{"watchlist":2,"localTotal":396,"localMovies":312,"localSeries":84,"nvme":350,"archive":46,"vfs":0,"customListsCount":1},"watchlist":[],"localItems":[{"itemId":"movie:tmdb:426063","mediaType":"movie","ids":{"tmdb":426063},"title":"Nosferatu","year":2024,"fileSizeBytes":44000000000,"formatLabel":"4K DV","hasNewEpisode":true}],"customLists":[{"id":"custom:nordic","name":"Nordisk","itemCount":5,"browsePath":"/api/tv/v2/rows/custom:nordic"}]}"#
        let lib = try decode(TvLibraryResponse.self, libJSON)
        XCTAssertEqual(lib.storage?.nvme?.totalBytes, 2_000_000_000_000)
        XCTAssertEqual(lib.storage?.archive?.source, "nvme-cache")
        XCTAssertEqual(lib.localItems.first?.formatLabel, "4K DV")
        XCTAssertEqual(lib.localItems.first?.fileSizeBytes, 44_000_000_000)
        XCTAssertEqual(lib.localItems.first?.hasNewEpisode, true)
        XCTAssertEqual(lib.localItems.first?.libraryTechnicalMetaLine, "4K DV\u{00A0}· 44 GB")
        XCTAssertEqual(lib.counts.localMovies, 312)
        XCTAssertEqual(lib.counts.localSeries, 84)
        XCTAssertEqual(lib.counts.resolvedCustomListsCount, 1)
        XCTAssertEqual(lib.resolvedCustomLists.first?.name, "Nordisk")
        XCTAssertNil(lib.counts.localMoviesNvme)
        XCTAssertNil(lib.counts.localSeriesArchive)

        let legacyCountsNoVfs = try decode(
            TvLibraryCounts.self,
            #"{"watchlist":1,"localTotal":10,"localMovies":6,"localSeries":4,"nvme":7,"archive":3}"#
        )
        XCTAssertEqual(legacyCountsNoVfs.vfs, 0)
        XCTAssertEqual(legacyCountsNoVfs.customLists, 0)
        XCTAssertNil(legacyCountsNoVfs.localMoviesNvme)
        XCTAssertNil(legacyCountsNoVfs.localMoviesArchive)
        XCTAssertNil(legacyCountsNoVfs.localSeriesNvme)
        XCTAssertNil(legacyCountsNoVfs.localSeriesArchive)

        let fullCountsJSON = #"{"watchlist":3,"localTotal":15,"localMovies":9,"localSeries":6,"nvme":10,"archive":5,"vfs":0,"customLists":2,"customListsCount":2,"localMoviesNvme":6,"localMoviesArchive":3,"localSeriesNvme":4,"localSeriesArchive":2,"monitored":8,"monitoredMovies":2,"monitoredSeries":6,"watched":19,"watchedMovies":11,"watchedSeries":8}"#
        let fullCounts = try decode(TvLibraryCounts.self, fullCountsJSON)
        XCTAssertEqual(fullCounts.localMoviesNvme, 6)
        XCTAssertEqual(fullCounts.localMoviesArchive, 3)
        XCTAssertEqual(fullCounts.localSeriesNvme, 4)
        XCTAssertEqual(fullCounts.localSeriesArchive, 2)
        XCTAssertEqual(fullCounts.monitored, 8)
        XCTAssertEqual(fullCounts.monitoredSeries, 6)
        XCTAssertEqual(fullCounts.watched, 19)
        XCTAssertEqual(fullCounts.watchedMovies, 11)
        let roundTrippedCounts = try JSONDecoder().decode(TvLibraryCounts.self, from: JSONEncoder().encode(fullCounts))
        XCTAssertEqual(roundTrippedCounts, fullCounts)

        let monitoredLibJSON = #"{"ok":true,"section":"monitored","counts":{"watchlist":1,"localTotal":0,"nvme":0,"archive":0,"vfs":0,"monitored":1,"watched":1},"watchlist":[],"localItems":[],"monitoredItems":[{"itemId":"series:tmdb:10","mediaType":"series","ids":{"tmdb":10},"title":"Andor","isMonitored":true}],"monitoredHasMore":true,"watchedItems":[],"watchedHasMore":false}"#
        let monitoredLib = try decode(TvLibraryResponse.self, monitoredLibJSON)
        XCTAssertEqual(monitoredLib.section, "monitored")
        XCTAssertEqual(monitoredLib.monitoredItems?.map(\.title), ["Andor"])
        XCTAssertEqual(monitoredLib.monitoredHasMore, true)
        XCTAssertEqual(monitoredLib.watchedHasMore, false)

        let altNullSession = try decode(TvAlternativesResponse.self, #"{"ok":true,"sessionId":null,"roomName":"Stua","hardwareProfile":"hdr10-512","activeCandidateId":"cand-1","alternatives":[]}"#)
        XCTAssertEqual(altNullSession.sessionId, "")
        XCTAssertEqual(altNullSession.activeCandidateId, "cand-1")

        let unassigned = try decode(TvPairedDeviceInfo.self, #"{"deviceId":"d1","deviceName":"TV","roomName":"Stua","roomUnassigned":true,"hardwareProfile":"hdr10-512"}"#)
        XCTAssertEqual(unassigned.roomUnassigned, true)

        let rowPage = try decode(TvRowPageResponse.self, #"{"ok":true,"rowId":"custom:mine-pagaende-serier","sourceKind":"active_series","title":"Mine pågående serier","offset":0,"limit":36,"hasMore":false,"items":[]}"#)
        XCTAssertEqual(rowPage.sourceKind, "active_series")

        // Delete preflight & target headings
        let preflightJSON = #"""
        {
          "preflightId": "pf_abc123456789",
          "target": { "kind": "series", "scope": "season", "season": 2, "title": "Severance", "monitored": true },
          "files": { "count": 10, "logicalBytes": 53687091200, "physicalBytes": 53687091200 },
          "blockers": [{ "code": "active_playback", "message": "Opptatt i Stua", "sessionId": "sess-9", "roomName": "Stua" }]
        }
        """#
        let preflight = try decode(TvDeletePreflightResponse.self, preflightJSON)
        XCTAssertEqual(preflight.preflightId, "pf_abc123456789")
        XCTAssertEqual(preflight.files.freedDisplayBytes, 53_687_091_200)
        XCTAssertEqual(TvDeleteFilesSummary.formatGigabytesOrMegabytes(bytes: preflight.files.freedDisplayBytes), "50 GB")
        XCTAssertEqual(TvDeleteFilesSummary.formatGigabytesOrMegabytes(bytes: Int64((14.2 * 1_073_741_824.0).rounded())), "14,2 GB")
        XCTAssertEqual(TvDeleteFilesSummary.formatGigabytesOrMegabytes(bytes: 42 * 1_048_576), "42 MB")
        XCTAssertEqual(TvDeleteFilesSummary.formatGigabytesOrMegabytes(bytes: 0), "0 GB")
        XCTAssertEqual(preflight.blockers.first?.code, "active_playback")

        XCTAssertEqual(TvDeleteRequestTarget(kind: "movie", itemId: "m1", tmdbId: 550, title: "Fight Club", scope: .title).dialogHeading, "Slett filmen")
        XCTAssertEqual(TvDeleteRequestTarget(kind: "series", itemId: "e1", tmdbId: 1399, title: "GoT", scope: .episode, season: 1, episode: 2).dialogHeading, "Slett episode")
        XCTAssertEqual(TvDeleteRequestTarget(kind: "series", itemId: "s1", tmdbId: 1399, title: "GoT", scope: .season, season: 3).dialogHeading, "Slett sesong 3")
        XCTAssertEqual(TvDeleteRequestTarget(kind: "series", itemId: "s1", tmdbId: 1399, title: "GoT", scope: .series).dialogHeading, "Slett hele serien")

        // Clean word-boundary synopsis truncation without double punctuation
        let dottedSynopsis = "Paul forener krefter med Chani og fremenerne på Arrakis..."
        XCTAssertEqual(TvItemDetail.cleanSynopsisPreview(dottedSynopsis, maxCharacters: 42), "Paul forener krefter med Chani og…")
        let commaSynopsis = "Første linje, videre forklaring som fortsetter langt utover grensen."
        XCTAssertEqual(TvItemDetail.cleanSynopsisPreview(commaSynopsis, maxCharacters: 14), "Første linje…")

        // VFS-only episodes are not counted as local physical files
        let detailVM = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:95396", initialTitle: "Severance")
        detailVM.episodes = [TvEpisodeCard(itemId: "ep:s1:e1", seasonNumber: 1, episodeNumber: 1, title: "E1", runtimeSeconds: 3000, watched: false, availability: TvAvailabilityInfo(state: "on_demand", tier: "vfs"))]
        XCTAssertFalse(detailVM.hasLocalEpisodes)
        let unstartedMovie = TvItemDetail(itemId: "movie:tmdb:550", mediaType: "movie", ids: TvMediaIds(tmdb: 550), title: "Fight Club", runtimeSeconds: 8340, inWatchlist: false, watched: false)
        XCTAssertEqual(detailVM.primaryPlayLabel(unstartedMovie), "Spill av")
        let nextEpSeries = TvItemDetail(
            itemId: "series:tmdb:95396", mediaType: "series", ids: TvMediaIds(tmdb: 95396),
            title: "Severance", cast: ["Adam Scott (Mark)", "Britt Lower"], inWatchlist: false, watched: false,
            progress: TvWatchProgress(positionSeconds: 60, durationSeconds: 3480, percent: 2, season: 2, episode: 2, watched: false),
            nextUp: TvNextUpPointer(season: 2, episode: 2)
        )
        XCTAssertEqual(detailVM.primaryPlayLabel(nextEpSeries), "Fortsett S2E2")
        XCTAssertNil(nextEpSeries.compactCreditsLine)
        let bootJSON = #"{"ok":true,"device":{"deviceId":"tv-1","deviceName":"Stua","roomName":"Stua","hardwareProfile":"hdr10-512"},"storage":{"nvme":{"usedBytes":1400000000000,"totalBytes":2000000000000,"freeBytes":600000000000,"usedPct":70.0},"archive":{"usedBytes":12800000000000,"totalBytes":20000000000000,"freeBytes":7200000000000,"usedPct":64.0}}}"#
        let boot = try decode(TvBootstrapResponse.self, bootJSON)
        XCTAssertEqual(boot.storage?.nvme?.formattedCapacityRange, "1,4 / 2,0 TB")
        XCTAssertEqual(boot.storage?.archive?.formattedCapacityRange, "12,8 / 20 TB")
    }

    // MARK: - Playback Session, Candidate Badges, Hardware Routing & Extreme Numeric Bounds

    func testCandidateBadgesHardwareRoutingSessionTracksAndExtremeNumericBounds() throws {
        let sessionJSON = #"""
        {
          "sessionId": "sess-1", "streamToken": "stream-placeholder-token", "roomName": "Kjellerstua", "hardwareProfile": "dv-fel-714",
          "item": { "itemId": "tmdb:movie:550", "mediaType": "movie", "ids": { "tmdb": 550 }, "title": "Eksempelfilm" },
          "selectedCandidate": {
            "candidateId": "cand-1", "displayHeadline": "4K Remux DV FEL", "releaseTitle": "Eksempelfilm.2024.2160p.UHD.BluRay.REMUX",
            "source": "nvme", "tier": "nvme", "resolution": "2160p", "videoCodec": "hevc", "dvProfile": 7, "dvEnhancementLayer": "fel",
            "audioCodec": "TrueHD Atmos", "sizeBytes": 53687091200, "explanationChips": ["På NVMe", "Dolby Vision"], "releaseGroup": "FraMeSToR"
          },
          "stream": { "url": "/api/tv/v2/streams/sess-1/master", "supportsByteRanges": true, "canClientPrewarmBytes": true },
          "tracks": {
            "probeConfidence": "cached_ffprobe", "subtitleDelayMs": 0,
            "video": { "streamIndex": 0, "codec": "hevc", "width": 3840, "height": 2160, "frameRate": 23.976, "videoRangeType": "HDR10Plus", "hdr10Plus": true },
            "audio": [{ "streamIndex": 1, "codec": "truehd", "spatialFormat": "DolbyAtmos", "channels": 8, "channelLayout": "7.1", "language": "eng", "displayTitle": "Atmos", "isDefault": true }],
            "embeddedSubtitles": [{ "streamIndex": 2, "codec": "subrip", "language": "nob", "displayTitle": "Norsk", "isForced": false, "isDefault": true }]
          },
          "aetherConfig": { "preferDualLayerDolbyVision": true, "dolbyVisionHandling": "fel", "matchContentEnabled": true, "audioBridgeMode": "objectAudio" }
        }
        """#
        let session = try decode(TvPlaybackSession.self, sessionJSON)
        XCTAssertEqual(session.stream.canClientPrewarmBytes, true)
        XCTAssertEqual(session.tracks?.video?.hdr10Plus, true)
        XCTAssertEqual(session.tracks?.audio?.first?.spatialFormat, "DolbyAtmos")
        XCTAssertEqual(session.tracks?.embeddedSubtitles?.first?.streamIndex, 2)
        XCTAssertEqual(session.selectedCandidate.quickRowTitle(isRecommended: true), "4K Remux\u{00A0}· DV P7 FEL\u{00A0}· TrueHD Atmos")
        XCTAssertEqual(session.selectedCandidate.quickRowMetadata(activeLabel: nil), "50,0 GB\u{00A0}· FraMeSToR\u{00A0}· HEVC\u{00A0}· På NVMe")
        XCTAssertTrue(session.selectedCandidate.deduplicatedExplanationChips(excluding: ["på nvme"], maxCount: 2).isEmpty)
        XCTAssertEqual(session.selectedCandidate.richRowSubtitle(isRecommended: true, activeLabel: "Spilles nå", compactForQuickPanel: false), "50,0 GB\u{00A0}· FraMeSToR\u{00A0}· HEVC\u{00A0}· På NVMe\u{00A0}· Spilles nå")

        // L5: richRowSubtitle deduplicates 4K UHD & title format tokens while keeping size/group first and unique chips
        let l5Candidate = TvCandidateInfo(
            candidateId: "cand-l5", displayHeadline: "4K DV P7 FEL TrueHD Atmos", releaseTitle: "Eksempelfilm.2024.2160p.UHD.BluRay.REMUX",
            source: "nvme", tier: "nvme", resolution: "2160p", videoRangeType: "DolbyVision", dvProfile: 7, dvEnhancementLayer: "fel",
            audioCodec: "TrueHD Atmos", sizeBytes: 53_687_091_200, tvScore: 1000, isActive: true,
            explanationChips: ["På NVMe", "4K UHD", "DV P7 FEL", "Dolby Vision", "TrueHD Atmos", "Norsk tekst"],
            releaseGroup: "FraMeSToR", isNorwegian: false, videoCodec: "hevc", sourceQuality: "4K UHD"
        )
        let detailSubtitle = l5Candidate.richRowSubtitle(isRecommended: true, activeLabel: "Spilles nå", compactForQuickPanel: false)
        XCTAssertTrue(detailSubtitle.hasPrefix("50,0 GB\u{00A0}· FraMeSToR\u{00A0}· HEVC\u{00A0}· På NVMe"))
        XCTAssertTrue(detailSubtitle.contains("Norsk tekst"))
        XCTAssertFalse(detailSubtitle.contains("4K UHD"))
        XCTAssertFalse(detailSubtitle.contains("Dolby Vision"))
        XCTAssertFalse(detailSubtitle.contains("TrueHD Atmos"))
        XCTAssertFalse(detailSubtitle.contains("DV P7 FEL"))

        let quickPanelSubtitle = l5Candidate.richRowSubtitle(isRecommended: false, activeLabel: nil, compactForQuickPanel: true)
        XCTAssertEqual(l5Candidate.formattedSourceHeadline, "4K Remux\u{00A0}· DV P7 FEL\u{00A0}· TrueHD Atmos")
        XCTAssertTrue(quickPanelSubtitle.hasPrefix("50,0 GB\u{00A0}· FraMeSToR\u{00A0}· HEVC\u{00A0}· På NVMe"))
        XCTAssertTrue(quickPanelSubtitle.contains("Norsk tekst"))
        XCTAssertFalse(quickPanelSubtitle.contains("4K UHD"))
        XCTAssertFalse(quickPanelSubtitle.contains("Dolby Vision"))
        XCTAssertFalse(quickPanelSubtitle.contains("TrueHD Atmos"))
        XCTAssertFalse(quickPanelSubtitle.contains("DV P7 FEL"))
        XCTAssertTrue(session.selectedCandidate.canCarryDualLayerDolbyVision)
        XCTAssertTrue(session.selectedCandidate.allowsDualLayerDolbyVisionWhenForced)
        XCTAssertFalse(session.selectedCandidate.requiresSoftwareVideoDecode(supportsHardwareAV1: true))

        // Source badges & strict 4.0.0 canonical candidate contract
        let tiersJSON = #"""
        [
          { "candidateId": "v1", "displayHeadline": "4K HDR10", "releaseTitle": "Film.VFS", "source": "infinidysk", "tier": "vfs" },
          { "candidateId": "u1", "displayHeadline": "4K HDR10", "releaseTitle": "Film.NZB", "source": "usenet", "tier": "usenet" },
          { "candidateId": "e1", "displayHeadline": "1080p", "releaseTitle": "Film.EN", "source": "easynews", "tier": "ssd" },
          { "candidateId": "n2", "displayHeadline": "1080p SDR", "releaseTitle": "Film.1080p.AV1", "source": "nvme", "tier": "nvme", "resolution": "1080p", "videoRangeType": "SDR", "videoCodec": "av1", "channels": "2.0", "sizeBytes": 3221225472, "tvScore": 910, "isNorwegian": true },
          { "candidateId": "n6", "displayHeadline": "4K HDR10+ Dolby Digital+ 5.1", "releaseTitle": "Film.2160p.VP9", "source": "ssd", "tier": "nvme", "resolution": "2160p", "videoRangeType": "HDR10Plus", "videoCodec": "vp9", "audioCodec": "EAC3", "channels": "5.1", "tvScore": 980 }
        ]
        """#
        let cands = try decode([TvCandidateInfo].self, tiersJSON)
        XCTAssertEqual(cands[0].sourceBadgeLabel, "Strømmes ved start")
        XCTAssertEqual(cands[0].compactSourceStorageLabel, "Strømmes")
        XCTAssertEqual(cands[1].sourceBadgeLabel, "Strømmes ved start")
        XCTAssertEqual(cands[2].sourceBadgeLabel, "Arkiv-strøm (HTTPS)")
        XCTAssertEqual(cands[3].channels, "2.0")
        XCTAssertEqual(cands[3].sizeBytes, 3_221_225_472)
        XCTAssertEqual(cands[3].tvScore, 910)
        XCTAssertEqual(cands[3].isNorwegian, true)
        XCTAssertFalse(cands[3].requiresSoftwareVideoDecode(supportsHardwareAV1: true))
        XCTAssertTrue(cands[3].requiresSoftwareVideoDecode(supportsHardwareAV1: false))
        XCTAssertEqual(cands[4].channels, "5.1")
        XCTAssertEqual(cands[4].tvScore, 980)
        XCTAssertEqual(cands[4].quickRowTitle(isRecommended: true), "4K\u{00A0}· HDR10+\u{00A0}· Dolby Digital+ 5.1")
        XCTAssertTrue(cands[4].requiresSoftwareVideoDecode(supportsHardwareAV1: true))

        // Structured Velg utgave subtitle & trailing micro-tags (generic placeholder release names)
        let structuredNvme = TvCandidateInfo(
            candidateId: "cand-struct-nvme", displayHeadline: "4K DV P7 FEL TrueHD Atmos", releaseTitle: "Eksempelfilm.2026.2160p.UHD.BluRay.REMUX",
            source: "nvme", tier: "nvme", resolution: "2160p", videoRangeType: "DolbyVision", dvProfile: 7, dvEnhancementLayer: "fel",
            audioCodec: "TrueHD Atmos", sizeBytes: 53_687_091_200, tvScore: 1000, isActive: true,
            explanationChips: ["På NVMe", "Norsk", "4K UHD"], releaseGroup: "FraMeSToR", isNorwegian: true, videoCodec: "hevc", sourceQuality: "Remux"
        )
        let structSub = structuredNvme.technicalSubtitle()
        XCTAssertEqual(structSub, "50,0 GB\u{00A0}· HEVC\u{00A0}· FraMeSToR")
        XCTAssertFalse(structSub.contains("På NVMe"))
        XCTAssertFalse(structSub.contains("Norsk"))
        XCTAssertEqual(structuredNvme.structuredTrailingTags(), [TvCandidateMicroTag(label: "Norsk", tone: .language), TvCandidateMicroTag(label: "På NVMe", tone: .nvme)])
        let structArchive = TvCandidateInfo(candidateId: "cand-struct-arch", displayHeadline: "4K HDR10", releaseTitle: "Eksempel.Arkiv", source: "archive", tier: "archive", resolution: "2160p", videoRangeType: "HDR10", dvProfile: nil, dvEnhancementLayer: nil, audioCodec: nil, sizeBytes: nil, tvScore: 800, isActive: false, explanationChips: nil, releaseGroup: "GruppeA", isNorwegian: false, videoCodec: "hevc")
        XCTAssertEqual(structArchive.structuredTrailingTags(), [TvCandidateMicroTag(label: "I Arkiv", tone: .archive)])
        let structStream = TvCandidateInfo(candidateId: "cand-struct-vfs", displayHeadline: "4K HDR10", releaseTitle: "Eksempel.VFS", source: "infinidysk", tier: "vfs", resolution: "2160p", videoRangeType: "HDR10", dvProfile: nil, dvEnhancementLayer: nil, audioCodec: nil, sizeBytes: nil, tvScore: 780, isActive: false, explanationChips: nil, releaseGroup: "GruppeB", isNorwegian: true, videoCodec: "hevc")
        XCTAssertEqual(structStream.structuredTrailingTags(), [TvCandidateMicroTag(label: "Norsk", tone: .language), TvCandidateMicroTag(label: "Strømmes", tone: .stream)])
        let structLossless = TvCandidateInfo(
            candidateId: "cand-struct-lossless", displayHeadline: "1080p BluRay DTS-HD MA 5.1", releaseTitle: "Eksempel.BluRay.DTS-HD",
            source: "archive", tier: "archive", resolution: "1080p", videoRangeType: "SDR", dvProfile: nil, dvEnhancementLayer: nil,
            audioCodec: "DTS-HD MA", sizeBytes: 15_247_133_900, tvScore: 890, isActive: false,
            explanationChips: ["I arkiv", "Tapsfri lyd"], releaseGroup: "GruppeC", isNorwegian: true, videoCodec: "h.264", sourceQuality: "BluRay"
        )
        XCTAssertTrue(structLossless.hasLosslessAudioInHeadline)
        XCTAssertFalse(structLossless.technicalSubtitle().contains("Tapsfri lyd"))

        // Strict 4.0.0 decoding rejects missing required fields and legacy flex types
        for malformed in [
            #"{"candidateId":"c1","source":"nvme"}"#,
            #"{"candidateId":"c1","displayHeadline":"4K","releaseTitle":"R","source":"nvme","channels":6}"#,
            #"{"candidateId":"c1","displayHeadline":"4K","releaseTitle":"R","source":"nvme","tvScore":"980"}"#,
            #"{"candidateId":"c1","displayHeadline":"4K","releaseTitle":"R","source":"nvme","tvScore":910.4}"#,
            #"{"candidateId":"c1","displayHeadline":"4K","releaseTitle":"R","source":"nvme","isNorwegian":1}"#,
            #"{"candidateId":"c1","displayHeadline":"4K","releaseTitle":"R","source":"nvme","sizeBytes":1e30}"#,
        ] {
            XCTAssertThrowsError(try decode(TvCandidateInfo.self, malformed))
        }
        let epExtreme = TvEpisodeCard(itemId: "ep1", seasonNumber: 1, episodeNumber: 1, title: "T", runtimeSeconds: 1e30, watched: false)
        XCTAssertNil(epExtreme.formattedRuntime)
        let cardExtreme = TvMediaCard(itemId: "m1", mediaType: "movie", ids: TvMediaIds(tmdb: 1), title: "T", progress: TvWatchProgress(positionSeconds: 20, durationSeconds: 1e30, percent: 1))
        XCTAssertEqual(cardExtreme.cleanContinueSubtitle, "Film")
    }

    // MARK: - LunaCopy, DeviceHardwareCapabilities & PreviewLaunchConfiguration

    func testLunaCopyLocalizationHardwareCapabilitiesAndPreviewCLI() {
        XCTAssertEqual(LunaCopy.plural(0, "mediefil", "mediefiler"), "0 mediefiler")
        XCTAssertEqual(LunaCopy.plural(1, "mediefil", "mediefiler"), "1 mediefil")
        XCTAssertEqual(LunaCopy.plural(3, "mediefil", "mediefiler"), "3 mediefiler")
        XCTAssertEqual(LunaCopy.plural(Int.min, "treff", "treff"), "\(Int.min) treff")
        XCTAssertEqual(LunaCopy.plural(-1, "treff", "treff"), "-1 treff")
        XCTAssertTrue(LunaCopy.searchHits(Int.min).contains("\(Int.min)"))
        XCTAssertTrue(LunaCopy.episodesCount(Int.min).contains("\(Int.min)"))
        XCTAssertTrue(LunaCopy.seasonsCount(Int.min).contains("\(Int.min)"))
        XCTAssertTrue(LunaCopy.mediaFilesCount(Int.min).contains("\(Int.min)"))

        XCTAssertEqual(LunaCopy.searchHits(1), "1 treff")
        XCTAssertEqual(LunaCopy.episodesCount(6), "6 episoder")
        XCTAssertEqual(LunaCopy.seasonsCount(3), "3 sesonger")
        XCTAssertEqual(LunaCopy.formatListEpisodeCode("S28E06"), "S28 · E6")
        XCTAssertEqual(LunaCopy.formatListEpisodeCode(season: 0, episode: 2), "S0 · E2")
        XCTAssertEqual(LunaCopy.formatCompactEpisodeCode("S28E06"), "S28E6")
        XCTAssertEqual(LunaCopy.formatCompactEpisodeCode(season: 0, episode: 2), "S0E2")
        XCTAssertEqual(LunaCopy.formatShortNorwegianDate("14. des. · S04E12"), "14. des.")
        XCTAssertEqual(LunaCopy.formatShortNorwegianDate("20. desember"), "20. des.")
        XCTAssertEqual(LunaCopy.formatShortNorwegianDate("I dag"), "I dag")
        XCTAssertEqual(LunaCopy.localizedGenreLabel("Thriller & Spenning"), "Thriller og spenning")
        XCTAssertEqual(LunaCopy.localizedGenreLabel("Sci-Fi & Fantasy"), "Sci-Fi og fantasy")
        XCTAssertEqual(LunaCopy.localizedGenreLabel("Krim & Mysterier"), "Krim og mysterier")
        XCTAssertEqual(LunaCopy.localizedGenreLabel("Crime"), "Krim")
        XCTAssertEqual(LunaCopy.localizedGenres(["Crime", "Drama", "Sci-Fi & Fantasy"]), ["Krim", "Drama", "Sci-Fi og fantasy"])
        XCTAssertEqual(LunaCopy.formatDecimal(7.9), "7,9")
        XCTAssertEqual(LunaCopy.formatRating(8.4), "★ 8,4")
        XCTAssertEqual(LunaCopy.formatGigabytes(64.25, decimals: 1), "64,2 GB")
        XCTAssertEqual(LunaCopy.formatMegabytes(12.3), "12,3 MB")
        XCTAssertEqual(LunaCopy.localizedSeasonTitle("Season 28", seasonNumber: 28), "Sesong 28")
        XCTAssertEqual(LunaCopy.localizedSeasonTitle("Specials", seasonNumber: 0), "Spesialer")
        XCTAssertEqual(LunaCopy.localizedLanguageName("swe"), "Svensk")
        XCTAssertEqual(LunaCopy.localizedLanguageName("nob"), "Norsk")
        XCTAssertEqual(LunaCopy.localizedLanguageName("ara"), "Arabisk")

        XCTAssertEqual(LunaCopy.tierBenefitLabel(tier: "nvme"), "Starter umiddelbart")
        XCTAssertEqual(LunaCopy.tierBenefitLabel(tier: "archive"), "Fra arkivet")
        XCTAssertEqual(LunaCopy.tierBenefitLabel(tier: "vfs"), "Strømmes ved start")
        XCTAssertEqual(LunaCopy.tierBenefitLabel(tier: "usenet", state: "upcoming"), "Kommer")
        XCTAssertEqual(LunaCopy.roomEquipmentLabel(hardwareProfile: "dv-fel-714"), "LG OLED · Dolby Vision · Sonos 7.1.4")
        XCTAssertEqual(LunaCopy.roomEquipmentLabel(hardwareProfile: "hdr10-512"), "Samsung Frame Pro · HDR10+ · Sonos 5.1.2")
        XCTAssertEqual(LunaCopy.roomEquipmentLabel(hardwareProfile: "custom", roomName: "Gjestestue"), "Apple TV 4K · Direkte avspilling")
        XCTAssertEqual(LunaCopy.roomEquipmentLabel(hardwareProfile: "dv-fel-714", roomName: "Kjellerstua", serverLabel: "Egen kino"), "Egen kino")

        XCTAssertEqual(LunaCopy.friendlyErrorMessage(LunaCoreError.serverMessage(503, "Database opptatt")), "Database opptatt")
        XCTAssertEqual(LunaCopy.friendlyErrorMessage(URLError(.timedOut)), "LunaCore svarte ikke i tide. Prøv igjen om et øyeblikk.")
        XCTAssertEqual(LunaCopy.friendlyEngineErrorMessage("Source refused the session's credentials (HTTP 401) (code 401)"), "Strømmen utløp eller ble avvist (HTTP 401). Prøv igjen eller velg en annen utgave.")
        XCTAssertEqual(LunaCopy.friendlyEngineErrorMessage("HTTP 404 Not Found"), "Fant ikke videostrømmen på serveren (HTTP 404). Prøv en annen utgave.")
        XCTAssertEqual(LunaCopy.friendlyEngineErrorMessage("Request timed out"), "Tidsavbrudd mot videokilden. Prøv igjen eller velg en annen utgave.")
        XCTAssertEqual(LunaCopy.friendlyEngineErrorMessage("   "), "Avspillingsfeil i strømmen.")

        XCTAssertEqual(DeviceHardwareCapabilities.roundedGigabytes(for: 4 * 1_073_741_824), 4)
        XCTAssertEqual(DeviceHardwareCapabilities.roundedGigabytes(for: 8 * 1_073_741_824), 8)
        XCTAssertEqual(DeviceHardwareCapabilities.memoryProfile.sessionCacheByteBudget, 4 * 1_073_741_824)
        XCTAssertEqual(TabContentFreshnessPolicy.effectiveFreshnessInterval, 600)
        XCTAssertEqual(LunaCopy.episodeSpoilerHiddenCopy, "Handling skjult for usett episode")
        XCTAssertEqual(LunaCopy.searchPeopleSectionTitle, "Personer")
        XCTAssertEqual(LunaCopy.titlesCount(1), "1 tittel")
        XCTAssertEqual(LunaCopy.titlesCount(4), "4 titler")
        XCTAssertEqual(LunaCopy.settingsTabAudioAndVideoTitle, "Lyd og bilde")
        XCTAssertEqual(LunaCopy.playerDiagnosticsHUDTitle, "Spillerdiagnostikk (HUD)")

        // Backward-compatible TvDeviceCapabilities & TvDeviceOverrides JSON contracts + LunaCopy room summaries
        let legacyCaps = try? decode(TvDeviceCapabilities.self, #"{"supportsHardwareAv1":true,"physicalMemoryGB":8}"#)
        XCTAssertEqual(legacyCaps?.supportsHardwareAv1, true)
        XCTAssertEqual(legacyCaps?.physicalMemoryGB, 8)
        XCTAssertNil(legacyCaps?.supportsDolbyVision)
        XCTAssertNil(legacyCaps?.maxAudioChannels)

        let fullCapsJSON = #"{"supportsHardwareAv1":true,"physicalMemoryGB":8,"supportsHdr":true,"supportsDolbyVision":false,"supportsHdr10":true,"supportsHdr10Plus":true,"supportsHlg":true,"supportsAtmos":true,"maxAudioChannels":6}"#
        let fullCaps = try? decode(TvDeviceCapabilities.self, fullCapsJSON)
        XCTAssertEqual(fullCaps?.supportsHdr, true)
        XCTAssertEqual(fullCaps?.supportsDolbyVision, false)
        XCTAssertEqual(fullCaps?.supportsHdr10Plus, true)
        XCTAssertEqual(fullCaps?.supportsAtmos, true)
        XCTAssertEqual(fullCaps?.maxAudioChannels, 6)

        let legacyOverrides = try? decode(TvDeviceOverrides.self, #"{"audioEnhancement":"reference"}"#)
        XCTAssertNil(legacyOverrides?.roomProfileLock)
        let lockOverrides = try? decode(TvDeviceOverrides.self, #"{"roomProfileLock":"stua"}"#)
        XCTAssertEqual(lockOverrides?.roomProfileLock, "stua")

        XCTAssertEqual(LunaCopy.a19HardwareSummary(physicalMemoryGB: 8, supportsHardwareAV1: true), "Apple TV 4K (A19) · 8 GB RAM · Maskinvare-AV1")
        XCTAssertEqual(LunaCopy.activeAVChainSummary(roomName: "Stua", hardwareProfile: "hdr10-512", speakerLayout: "5.1.2", supportsDolbyVision: false, supportsHDR10: true, supportsAtmos: true, maxAudioChannels: 6), "Stua · HDR10+ · 5.1.2 · Atmos (6 kan.)")
        XCTAssertEqual(LunaCopy.activeAVChainSummary(roomName: "Stua", hardwareProfile: "hdr10-512", speakerLayout: "5.1.2", supportsDolbyVision: false, supportsHDR10: false, supportsHLG: true, supportsAtmos: false, maxAudioChannels: 2), "Stua · HDR10+ · 5.1.2 · HLG · 2 kan.")
        XCTAssertEqual(LunaCopy.activeAVChainSummary(roomName: "Stua", hardwareProfile: "hdr10-512", speakerLayout: "5.1.2", supportsDolbyVision: false, supportsHDR10: false, supportsHLG: false, supportsAtmos: nil, maxAudioChannels: nil), "Stua · HDR10+ · 5.1.2 · SDR · Auto lyd")

        // L9: LowResUpscaleMode.shortDescription has no trailing period
        for mode in LowResUpscaleMode.allCases {
            XCTAssertFalse(mode.shortDescription.isEmpty)
            XCTAssertFalse(mode.shortDescription.hasSuffix("."))
        }
    }

    // MARK: - Cross-Repo LunaCore 8.0.0 + AetherEngine 7.83.0 Contracts

    func testCrossRepoLunaCoreAndAetherEngineContracts() async throws {
        // 1. TvSubtitleAutoAlignResponse.embeddedTrack decoding (present vs omitted)
        let alignWithEmbedded = try decode(
            TvSubtitleAutoAlignResponse.self,
            #"{"ok":true,"sessionId":"s1","applied":true,"offsetMs":420,"subtitleDelayMs":420,"embeddedTrack":{"streamIndex":2,"codec":"subrip","language":"nob"}}"#
        )
        XCTAssertEqual(alignWithEmbedded.embeddedTrack?.streamIndex, 2)
        XCTAssertEqual(alignWithEmbedded.embeddedTrack?.codec, "subrip")
        XCTAssertEqual(alignWithEmbedded.embeddedTrack?.language, "nob")

        let alignWithoutEmbedded = try decode(TvSubtitleAutoAlignResponse.self, #"{"ok":true,"sessionId":"s1","applied":false,"offsetMs":0,"subtitleDelayMs":0}"#)
        XCTAssertNil(alignWithoutEmbedded.embeddedTrack)

        // 2. TvPlaybackSession decodes null or omitted roomName/hardwareProfile to ""
        let sessionNullRoomJSON = #"{"sessionId":"s-null","streamToken":"tok-12345678","roomName":null,"hardwareProfile":null,"item":{"itemId":"m:1","mediaType":"movie","ids":{"tmdb":1},"title":"T"},"selectedCandidate":{"candidateId":"c1","displayHeadline":"4K","releaseTitle":"R","source":"nvme"},"stream":{"url":"/api/tv/v2/stream/s-null/tok/v.mkv"},"aetherConfig":{"preferDualLayerDolbyVision":false,"dolbyVisionHandling":"automatic","matchContentEnabled":true,"audioBridgeMode":"lossless"}}"#
        let sessionOmittedRoomJSON = #"{"sessionId":"s-omit","streamToken":"tok-12345678","item":{"itemId":"m:1","mediaType":"movie","ids":{"tmdb":1},"title":"T"},"selectedCandidate":{"candidateId":"c1","displayHeadline":"4K","releaseTitle":"R","source":"nvme"},"stream":{"url":"/api/tv/v2/stream/s-omit/tok/v.mkv"},"aetherConfig":{"preferDualLayerDolbyVision":false,"dolbyVisionHandling":"automatic","matchContentEnabled":true,"audioBridgeMode":"lossless"}}"#
        let decodedNull = try decode(TvPlaybackSession.self, sessionNullRoomJSON)
        let decodedOmitted = try decode(TvPlaybackSession.self, sessionOmittedRoomJSON)
        XCTAssertEqual(decodedNull.roomName, "")
        XCTAssertEqual(decodedNull.hardwareProfile, "")
        XCTAssertEqual(decodedOmitted.roomName, "")
        XCTAssertEqual(decodedOmitted.hardwareProfile, "")

        let switchAlreadyJSON = #"{"ok":true,"switched":false,"alreadySwitched":true,"playbackSession":{"sessionId":"s-sw","streamToken":"tok-12345678","item":{"itemId":"m:1","mediaType":"movie","ids":{"tmdb":1},"title":"T"},"selectedCandidate":{"candidateId":"c2","displayHeadline":"4K","releaseTitle":"R","source":"nvme"},"stream":{"url":"/api/tv/v2/stream/s-sw/tok/rev-deadbeef__movie.mkv"},"aetherConfig":{"preferDualLayerDolbyVision":false,"dolbyVisionHandling":"automatic","matchContentEnabled":true,"audioBridgeMode":"lossless"}}}"#
        let decodedSwitch = try decode(TvSwitchResponse.self, switchAlreadyJSON)
        XCTAssertEqual(decodedSwitch.switched, false)
        XCTAssertEqual(decodedSwitch.alreadySwitched, true)
        XCTAssertTrue(decodedSwitch.playbackSession.stream.url.contains("/rev-deadbeef__movie.mkv"))

        // 3. /api/tv/v2/ws/playback/ route + 304 / 410 HTTP contracts
        let resolveStart = try decode(TvResolveStartResponse.self, #"{"ok":true,"resolveId":"res-778","wsPath":"/api/tv/v2/ws/playback/res-778"}"#)
        let baseURL = try XCTUnwrap(URL(string: "https://lunacore.example.test:8920"))
        XCTAssertEqual(
            PlaybackResolveSocket.makeWebSocketURL(baseURL: baseURL, wsPath: try XCTUnwrap(resolveStart.wsPath))?.absoluteString,
            "wss://lunacore.example.test:8920/api/tv/v2/ws/playback/res-778"
        )

        let host = "contracts-778-\(UUID().uuidString.lowercased()).invalid"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }
        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path == "/api/tv/v2/home" {
                let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 304, httpVersion: nil, headerFields: nil))
                return (resp, Data())
            }
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 410, httpVersion: nil, headerFields: nil))
            return (resp, Data(#"{"error":"session_ended"}"#.utf8))
        }
        let client = LunaCoreMockURLProtocol.makeClient(host: host)
        if case .notModified = try await client.fetchHomeConditional(ifNoneMatch: "\"etag-1\"") {} else {
            XCTFail("Expected 304 Not Modified")
        }
        do {
            _ = try await client.sendHeartbeat(sessionId: "s-expired", state: "playing", positionSeconds: 10, durationSeconds: 100)
            XCTFail("Expected 410")
        } catch let LunaCoreError.serverMessage(status, msg) {
            XCTAssertEqual(status, 410)
            XCTAssertEqual(msg, "session_ended")
        }
        XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, underlyingCode: 410))

        // 4. SW-AV1 decode gating & BackgroundScrubPreviewPolicy parity
        let av1Cand = TvCandidateInfo(
            candidateId: "c-av1", displayHeadline: "4K AV1", releaseTitle: "Film.2160p.AV1",
            source: "nvme", tier: "nvme", resolution: "2160p", videoRangeType: "DOVI",
            dvProfile: 10, dvEnhancementLayer: nil, audioCodec: "EAC3", sizeBytes: nil,
            tvScore: 900, isActive: false, explanationChips: nil, releaseGroup: nil,
            isNorwegian: false, videoCodec: "av1"
        )
        XCTAssertTrue(av1Cand.requiresSoftwareVideoDecode(supportsHardwareAV1: false))
        XCTAssertFalse(av1Cand.requiresSoftwareVideoDecode(supportsHardwareAV1: true))
        XCTAssertFalse(BackgroundScrubPreviewPolicy.shouldGenerate(
            availableMemoryBytes: 6 * 1_073_741_824, playbackMemoryShedFloorBytes: 900 * 1_048_576,
            source: av1Cand.source, tier: av1Cand.tier, supportsByteRanges: true,
            preferDualLayerDolbyVision: false, dvProfile: 10, dvEnhancementLayer: nil,
            requiresSoftwareVideoDecode: av1Cand.requiresSoftwareVideoDecode(supportsHardwareAV1: false),
            serverConfigured: true
        ))
        XCTAssertTrue(BackgroundScrubPreviewPolicy.shouldGenerate(
            availableMemoryBytes: 6 * 1_073_741_824, playbackMemoryShedFloorBytes: 900 * 1_048_576,
            source: av1Cand.source, tier: av1Cand.tier, supportsByteRanges: true,
            preferDualLayerDolbyVision: false, dvProfile: nil, dvEnhancementLayer: nil,
            requiresSoftwareVideoDecode: av1Cand.requiresSoftwareVideoDecode(supportsHardwareAV1: true),
            serverConfigured: true
        ))

        // 5. Strict 4.0.0 TvAetherConfig & TvBootstrapResponse.server ignore retired server metadata keys
        let legacyAetherJSON = #"{"preferDualLayerDolbyVision":true,"dolbyVisionHandling":"fel","matchContentEnabled":true,"audioBridgeMode":"lossless","attemptsHDRMasterOnUnprovenPanel":false,"skipsContainerAttachments":true,"serveIFramePlaylist":true,"confirmAtmos":false}"#
        let decodedCfg = try decode(TvAetherConfig.self, legacyAetherJSON)
        XCTAssertTrue(decodedCfg.preferDualLayerDolbyVision)
        XCTAssertTrue(decodedCfg.matchContentEnabled)
        XCTAssertEqual(decodedCfg.audioBridgeMode, "lossless")
        XCTAssertNil(decodedCfg.preferHDR10PlusOverForcedDolbyVision)

        let parityCfg = try decode(TvAetherConfig.self, #"{"preferDualLayerDolbyVision":false,"dolbyVisionHandling":"baseLayerOnly","preferHDR10PlusOverForcedDolbyVision":true,"matchContentEnabled":true,"audioBridgeMode":"lossless"}"#)
        XCTAssertEqual(parityCfg.preferHDR10PlusOverForcedDolbyVision, true)
        let ovWithAv1 = try decode(TvDeviceOverrides.self, #"{"hardwareAv1Override":"force_off"}"#)
        let ovEmpty = try decode(TvDeviceOverrides.self, #"{}"#)
        XCTAssertEqual(ovWithAv1.hardwareAv1Override, "force_off")
        XCTAssertNil(ovEmpty.hardwareAv1Override)

        let bootstrapJSON = #"{"ok":true,"device":{"deviceId":"d1","deviceName":"TV","roomName":"Kjellerstua","hardwareProfile":"dv-fel-714"},"server":{"name":"LunaCore","version":"8.0.0","deviceWebsocketPath":"/api/tv/v2/ws/device","capabilities":{"deviceRealtimeWs":true}}}"#
        let bootstrap = try decode(TvBootstrapResponse.self, bootstrapJSON)
        XCTAssertEqual(bootstrap.server?.deviceWebsocketPath, "/api/tv/v2/ws/device")
        XCTAssertEqual(bootstrap.server?.capabilities?.deviceRealtimeWs, true)
    }

    func testLunaByteFormatterBinaryAndDecimalContracts() {
        XCTAssertNil(LunaByteFormatter.formatBinarySize(bytes: 0, gbDecimals: 1))
        XCTAssertEqual(LunaByteFormatter.formatBinarySize(bytes: 0, gbDecimals: 1, zeroLabel: "0 MB"), "0 MB")
        XCTAssertEqual(LunaByteFormatter.formatBinarySize(bytes: 512 * 1_048_576, gbDecimals: 1), "512 MB")
        XCTAssertEqual(LunaByteFormatter.formatBinarySize(bytes: 53_687_091_200, gbDecimals: 1), "50,0 GB")
        XCTAssertEqual(LunaByteFormatter.formatBinaryMegabytes(bytes: 0), "0 MB")
        XCTAssertEqual(LunaByteFormatter.formatBinaryMegabytes(bytes: 1_572_864, decimals: 1), "1,5 MB")
        XCTAssertEqual(LunaByteFormatter.formatBinaryMebibytes(bytes: 0), "0 MiB")
        XCTAssertEqual(LunaByteFormatter.formatBinaryMebibytes(bytes: 2_621_440, decimals: 1), "2,5 MiB")
        let sizeCand = TvCandidateInfo(candidateId: "c-sz", displayHeadline: "4K", releaseTitle: "X", source: "nvme", tier: "nvme", resolution: "2160p", videoRangeType: nil, dvProfile: nil, dvEnhancementLayer: nil, audioCodec: nil, sizeBytes: 53_687_091_200, tvScore: nil, isActive: nil, explanationChips: nil, releaseGroup: nil, isNorwegian: nil)
        XCTAssertEqual(sizeCand.formattedSize, "50,0 GB")
        XCTAssertNil(LunaByteFormatter.formatDecimalCompactSize(bytes: -1))
        XCTAssertEqual(LunaByteFormatter.formatDecimalCompactSize(bytes: 25_000_000_000), "25 GB")
        XCTAssertEqual(LunaByteFormatter.formatDecimalCompactSize(bytes: 1_500_000_000_000), "1,5 TB")
        XCTAssertEqual(LunaByteFormatter.formatDecimalCapacityRange(usedBytes: 500_000_000_000, totalBytes: 0), "–")
        XCTAssertEqual(LunaByteFormatter.formatDecimalCapacityRange(usedBytes: 500_000_000_000, totalBytes: 900_000_000_000), "500 / 900 GB")
        XCTAssertEqual(LunaByteFormatter.formatDecimalCapacityRange(usedBytes: 12_800_000_000_000, totalBytes: 20_000_000_000_000), "12,8 / 20 TB")
    }

    func testSynopsisPreviewResultAndSeasonWatchedDecoding() throws {
        let shortRes = TvItemDetail.synopsisPreviewResult("Kort sammendrag.", maxCharacters: 128)
        XCTAssertEqual(shortRes.text, "Kort sammendrag.")
        XCTAssertFalse(shortRes.isTruncated)

        let seriesOverview = "Erfarne eksperter hjelper familier med å ta tilbake styringen over hverdagsliv før problemene vokser over hodet på dem."
        let longRes = TvItemDetail.synopsisPreviewResult(seriesOverview, maxCharacters: 112)
        XCTAssertTrue(longRes.isTruncated)
        XCTAssertTrue(longRes.text.hasSuffix("…"))
        XCTAssertFalse(longRes.text.contains("hode…"))

        let seasonWithProgress = try decode(
            TvSeasonSummary.self,
            #"{"seasonNumber":3,"name":"Season 3","episodeCount":10,"watchedCount":8,"watched":false}"#
        )
        XCTAssertEqual(seasonWithProgress.watchedCount, 8)
        XCTAssertEqual(seasonWithProgress.watched, false)

        let seasonMinimal = try decode(
            TvSeasonSummary.self,
            #"{"seasonNumber":1,"name":"Season 1","episodeCount":6}"#
        )
        XCTAssertNil(seasonMinimal.watchedCount)
        XCTAssertNil(seasonMinimal.watched)
    }
}
