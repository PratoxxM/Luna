import XCTest
@testable import LunaCore

final class PreviewFixturesAndRoutesTests: XCTestCase {
    func testPreviewLaunchConfigurationParsingAcrossTargetsAndAliases() {
        XCTAssertNil(PreviewLaunchConfiguration.parse(arguments: ["Luna"]))
        let homeCfg = PreviewLaunchConfiguration.parse(
            arguments: ["Luna", "--preview-screen", "home", "--preview-focus", "right"]
        )
        XCTAssertEqual(homeCfg?.screen, .home)
        XCTAssertEqual(homeCfg?.focusDirection, .right)
        XCTAssertEqual(
            PreviewLaunchConfiguration.parse(arguments: ["Luna", "--preview-screen=player", "--preview-focus=down"])?.screen,
            .playerSubtitles
        )
        XCTAssertEqual(
            PreviewLaunchConfiguration.parse(arguments: ["Luna", "--preview-screen", "settings-advanced"])?.screen,
            .settingsAudio
        )
        XCTAssertEqual(
            PreviewLaunchConfiguration.parse(arguments: ["Luna", "--preview-screen", "settings-system"])?.screen,
            .settingsDiagnostics
        )
        XCTAssertEqual(
            PreviewLaunchConfiguration.parse(arguments: ["Luna", "--preview-screen", "person"])?.screen,
            .person
        )
        XCTAssertFalse(PreviewScreenTarget.person.isPlayerScreen)
        for target in PreviewScreenTarget.allCases {
            XCTAssertEqual(
                PreviewLaunchConfiguration.parse(arguments: ["Luna", "--preview-screen", target.rawValue])?.screen,
                target
            )
        }
    }

    func testSnapshotStateMapsToDeterministicPreviewScreens() {
        XCTAssertEqual(PreviewLaunchConfiguration.snapshot(state: "home")?.screen, .home)
        XCTAssertEqual(PreviewLaunchConfiguration.snapshot(state: "detail")?.screen, .detailMovie)
        XCTAssertEqual(PreviewLaunchConfiguration.snapshot(state: "playback503")?.screen, .playback503)
        XCTAssertEqual(PreviewLaunchConfiguration.snapshot(state: "downloads")?.snapshotState, "downloads")
        XCTAssertEqual(PreviewLaunchConfiguration.snapshot(state: "player-osd")?.screen, .playerOsd)
        XCTAssertEqual(PreviewLaunchConfiguration.snapshot(state: "handoff")?.screen, .detailMovie)
        XCTAssertNil(PreviewLaunchConfiguration.snapshot(state: nil))
        XCTAssertNil(PreviewLaunchConfiguration.snapshot(state: "tull"))
    }

    func testPreviewMockURLProtocolHandlesExpandedOfflineRoutesAndRichP32Fixtures() async throws {
        let client = PreviewMockFixtures.makeClient()

        let tvs = try await client.fetchHandoffTargets()
        XCTAssertEqual(tvs.map(\.roomName), ["Stua", "Kjellerstua"])

        let rowPage = try await client.fetchRow(pathOrRowId: "/api/tv/v2/rows/custom%3Anordic-noir", offset: 0, limit: 36)
        XCTAssertTrue(rowPage.ok)
        XCTAssertFalse(rowPage.items.isEmpty)

        let preflight = try await client.deletePreflight(
            target: TvDeleteRequestTarget(
                kind: "movie",
                itemId: "movie:tmdb:693134",
                tmdbId: 693134,
                title: "Dune: Part Two",
                scope: .title
            )
        )
        XCTAssertEqual(preflight.preflightId, "preview-pf-1")
        XCTAssertEqual(preflight.files.count, 1)

        let pairReq = try await client.requestPairingCode(
            model: "AppleTV14,1",
            osVersion: "tvOS 26.0",
            appVersion: "4.7.0",
            capabilities: DeviceHardwareCapabilities.asTvCapabilities
        )
        XCTAssertEqual(pairReq.displayCode, "482 917")

        let (pollStatus, pollRes) = try await client.pollPairingCode(pairReq.pairingCode)
        XCTAssertEqual(pollStatus, 200)
        XCTAssertEqual(pollRes.status, "pending")

        let season0 = try await client.fetchSeasonEpisodes(tmdbId: 246810, seasonNumber: 0)
        XCTAssertEqual(season0.seasonNumber, 0)
        XCTAssertEqual(season0.title, "Spesialer")
        XCTAssertFalse(season0.episodes.isEmpty)

        let movieDetail = try await client.fetchItemDetail(mediaType: "movie", itemId: "movie:tmdb:693134")
        XCTAssertFalse(movieDetail.castMembers?.isEmpty ?? true)
        XCTAssertNotNil(movieDetail.castMembers?.first?.personId)
        XCTAssertEqual(movieDetail.imdbVotes, 580_000)

        let duneSearch = try await client.searchFull(query: "Dune", limit: 30, kind: "all")
        XCTAssertFalse(duneSearch.items.isEmpty)
        XCTAssertFalse(duneSearch.people?.isEmpty ?? true)
        XCTAssertNotNil(duneSearch.people?.first?.personId)

        let personAll = try await client.fetchRow(pathOrRowId: "person:1190668", offset: 0, limit: 80, kind: "all")
        XCTAssertEqual(personAll.sourceKind, "person")
        XCTAssertFalse(personAll.items.isEmpty)
        let personMovies = try await client.fetchRow(pathOrRowId: "person:1190668", offset: 0, limit: 80, kind: "movie")
        XCTAssertTrue(personMovies.items.allSatisfy { $0.mediaType == "movie" })
        let personSeries = try await client.fetchRow(pathOrRowId: "person:1190668", offset: 0, limit: 80, kind: "series")
        XCTAssertFalse(personSeries.items.isEmpty)
        XCTAssertTrue(personSeries.items.allSatisfy { $0.mediaType == "series" })
    }
}
