import Foundation
import Synchronization
import XCTest
@testable import LunaMobile

private final class MobileDetailStubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let handlers = Mutex<[String: Handler]>([:])

    static func register(host: String, handler: @escaping Handler) {
        handlers.withLock { $0[host.lowercased()] = handler }
    }

    static func unregister(host: String) {
        handlers.withLock { _ = $0.removeValue(forKey: host.lowercased()) }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host?.lowercased() else { return false }
        return handlers.withLock { $0[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let host = request.url?.host?.lowercased(),
              let handler = Self.handlers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@MainActor
private final class MobileMockDetailSessionContext: MediaDetailSessionContext {
    let roomName = "iPhone"
    let hardwareProfile = "mobile-oled-binaural"
    var homeRefreshNonce = 0
    var activePlaybackTarget: PlaybackLaunchRequest?
    var keepDisplayModeInMenuAfterPlayback = false
    var client: LunaCoreClient?

    func makeClient() -> LunaCoreClient? { client }
    func notifyContentMutated() { homeRefreshNonce &+= 1 }
    func unpairDevice() {}
}

@MainActor
final class MobileShellAndAudioRouteTests: XCTestCase {
    func testMobileTypographyRespectsMinimumFloor() {
        for entry in LunaTheme.Font.allFixedPointSizes {
            XCTAssertGreaterThanOrEqual(
                entry.size,
                11.0,
                "Mobile font role '\(entry.role)' must be >= 11 pt"
            )
        }
    }

    func testMobileTabsAndPlatformIdentity() {
        XCTAssertEqual(MobileTab.allCases.map(\.title), ["Hjem", "Utforsk", "Huskeliste", "Nedlastinger", "Søk", "Innstillinger"])
        XCTAssertEqual(MobileTab.iPhoneTabs.count, 5)
        XCTAssertEqual(DeviceHardwareCapabilities.clientPlatform, "ios")
        XCTAssertEqual(DeviceHardwareCapabilities.clientDeviceKind, "mobile")
    }

    func testEachTabKeepsItsOwnPathUntilTheOpenTabIsTappedAgain() {
        let dune = MobileRouteItem(mediaType: "movie", itemId: "movie:tmdb:438631", title: "Dune")
        var paths = MobileTabPaths()
        paths[.home] = [dune]
        paths.select(.library, current: .home)
        XCTAssertEqual(paths[.home], [dune], "Switching tab keeps the page that was open")
        XCTAssertTrue(paths[.library].isEmpty)
        paths.select(.home, current: .home)
        XCTAssertTrue(paths[.home].isEmpty)
    }

    func testCoordinatorClassifiesCurrentRouteAndPreservesOverrideStore() {
        let store = PlayerAudioSessionCoordinator.shared.binauralPreferenceStore
        let uid = "test-sonos-ace-uid"
        defer { store.setOverride(.auto, forPortUID: uid) }

        store.setOverride(.alwaysOn, forPortUID: uid)
        XCTAssertEqual(store.override(forPortUID: uid), .alwaysOn)
        let summary = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        XCTAssertFalse(summary.shortBadgeLabel.isEmpty)
    }

    func testMobileDetailScopeKeyMatchesViewModelAndLoadsMovieAndSeries() async throws {
        let host = "mobile-detail-\(UUID().uuidString.lowercased()).local"
        ItemDetailMemoryCache.shared.clear()
        defer {
            MobileDetailStubURLProtocol.unregister(host: host)
            ItemDetailMemoryCache.shared.clear()
        }

        let movieJSON = #"{"ok":true,"item":{"itemId":"movie:tmdb:603","mediaType":"movie","ids":{"tmdb":603},"title":"The Matrix","inWatchlist":false,"watched":false}}"#
        let seriesJSON = #"{"ok":true,"item":{"itemId":"series:tmdb:95396","mediaType":"series","ids":{"tmdb":95396},"title":"Severance","inWatchlist":false,"watched":false,"selectedSeason":1,"nextUp":{"season":1,"episode":1},"seasons":[{"seasonNumber":1,"name":"Sesong 1","episodeCount":2}],"episodes":[{"itemId":"episode:tmdb:95396:s1:e1","seasonNumber":1,"episodeNumber":1,"title":"Good News About Hell","watched":false},{"itemId":"episode:tmdb:95396:s1:e2","seasonNumber":1,"episodeNumber":2,"title":"Half Loop","watched":false}]}}"#

        MobileDetailStubURLProtocol.register(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path.contains("/items/movie/") {
                return (response, Data(movieJSON.utf8))
            }
            if url.path.contains("/items/series/") {
                return (response, Data(seriesJSON.utf8))
            }
            return (response, Data(#"{"ok":true}"#.utf8))
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MobileDetailStubURLProtocol.self]
        let urlSession = URLSession(configuration: config)
        let baseURL = try XCTUnwrap(URL(string: "http://\(host):8090"))
        let context = MobileMockDetailSessionContext()
        context.client = LunaCoreClient(
            baseURL: baseURL,
            deviceID: "ios-sim-test",
            deviceToken: "tok",
            allowSelfSignedLanTLS: false,
            session: urlSession
        )

        let movieScopeKey = MobileDetailView.makeScopeKey(
            mediaType: "movie",
            itemId: "movie:tmdb:603",
            roomName: context.roomName,
            hardwareProfile: context.hardwareProfile
        )
        let movieVM = MediaDetailViewModel(mediaType: "movie", itemId: "movie:tmdb:603", initialTitle: "The Matrix")
        movieVM.bind(sessionContext: context)
        XCTAssertEqual(movieScopeKey, movieVM.currentScopeKey)

        await movieVM.handleTaskAppearance(scopeKey: movieScopeKey, sessionContext: context)
        let movieDetail = try XCTUnwrap(movieVM.detail)
        XCTAssertEqual(movieDetail.title, "The Matrix")
        XCTAssertFalse(movieVM.isLoading)
        XCTAssertNil(movieVM.errorMessage)
        XCTAssertEqual(movieVM.primaryPlayLabel(movieDetail), "Spill av")

        let seriesScopeKey = MobileDetailView.makeScopeKey(
            mediaType: "series",
            itemId: "series:tmdb:95396",
            roomName: context.roomName,
            hardwareProfile: context.hardwareProfile
        )
        let seriesVM = MediaDetailViewModel(mediaType: "series", itemId: "series:tmdb:95396", initialTitle: "Severance")
        seriesVM.bind(sessionContext: context)
        XCTAssertEqual(seriesScopeKey, seriesVM.currentScopeKey)

        await seriesVM.handleTaskAppearance(scopeKey: seriesScopeKey, sessionContext: context)
        XCTAssertEqual(seriesVM.detail?.title, "Severance")
        XCTAssertEqual(seriesVM.episodes.count, 2)
        XCTAssertFalse(seriesVM.isLoading)
        XCTAssertNil(seriesVM.errorMessage)
    }
}
