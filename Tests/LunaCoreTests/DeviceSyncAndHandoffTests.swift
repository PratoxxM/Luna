import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation
import Synchronization
import XCTest
@testable import LunaCore

private final class DeviceSyncTestPlatformAdapter: SessionPlatformAdapting {
    let session: URLSession

    init(session: URLSession = LunaCoreMockURLProtocol.makeSession()) {
        self.session = session
    }

    func registerSecret(_ secret: String) {}
    func unregisterSecret(_ secret: String) {}
    func discardEngineSessionCaches() {}
    func flushDeferredDisplayCriteriaResetIfIdle() {}
    func applyLANServerTrustPolicy(configuredHost: String?, allowSelfSignedLanTLS: Bool) {}
    func appVersionString() -> String { SideloadSafeStorage.appMarketingVersion }
    func systemVersionString() -> String { "tvOS 26.0" }
    func hardwareModelString() -> String { "AppleTV14,1" }
    @MainActor func currentDeviceCapabilities() -> TvDeviceCapabilities { DeviceHardwareCapabilities.asTvCapabilities }
    func logNonFatalWarning(_ message: String) {}

    func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String
    ) -> LunaCoreClient {
        LunaCoreClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: appVersion,
            osVersion: osVersion,
            session: session,
            imageSession: session,
            externalImageSession: session
        )
    }
}

final class DeviceSyncAndHandoffTests: XCTestCase {
    func testBootstrapPendingHandoffServerRevAndHeartbeatHandedOffStop() throws {
        let bootJSON = """
        {
          "ok": true,
          "serverRev": 42,
          "pendingHandoff": {
            "type": "start_handoff",
            "commandId": "cmd-boot-1",
            "itemId": "movie:tmdb:693134",
            "title": "Dune: Part Two",
            "positionSeconds": 1820.5,
            "prepareToken": "prep-abc",
            "sourceRoomName": "Stua"
          },
          "server": {
            "deviceWebsocketPath": "/api/tv/v2/ws/device",
            "serverRev": 41
          },
          "device": {
            "deviceId": "tv-kjeller",
            "deviceName": "Kjellerstua TV",
            "roomName": "Kjellerstua",
            "hardwareProfile": "dv-fel-714"
          }
        }
        """
        let boot = try JSONDecoder().decode(TvBootstrapResponse.self, from: Data(bootJSON.utf8))
        XCTAssertEqual(boot.resolvedServerRev, 42)
        XCTAssertEqual(boot.pendingHandoff?.type, "start_handoff")
        XCTAssertEqual(boot.pendingHandoff?.commandId, "cmd-boot-1")
        XCTAssertEqual(boot.pendingHandoff?.resolvedStartPositionSeconds, 1820.5)

        let minimalBootJSON = """
        {
          "ok": true,
          "server": { "serverRev": 17 },
          "device": { "deviceId": "tv-stua", "deviceName": "Stua TV", "roomName": "Stua", "hardwareProfile": "hdr10-512" }
        }
        """
        let minimalBoot = try JSONDecoder().decode(TvBootstrapResponse.self, from: Data(minimalBootJSON.utf8))
        XCTAssertEqual(minimalBoot.resolvedServerRev, 17)
        XCTAssertNil(minimalBoot.pendingHandoff)

        let hbHandedOffFlag = try JSONDecoder().decode(
            TvHeartbeatResponse.self,
            from: Data(#"{"ok":true,"sessionId":"s1","state":"stopped","handedOff":true}"#.utf8)
        )
        XCTAssertTrue(hbHandedOffFlag.isHandedOffStop)

        let hbRoomReason = try JSONDecoder().decode(
            TvHeartbeatResponse.self,
            from: Data(#"{"ok":true,"sessionId":"s1","state":"stopped","stopReason":"room_handoff"}"#.utf8)
        )
        XCTAssertTrue(hbRoomReason.isHandedOffStop)

        let hbNormal = try JSONDecoder().decode(
            TvHeartbeatResponse.self,
            from: Data(#"{"ok":true,"sessionId":"s1","state":"playing"}"#.utf8)
        )
        XCTAssertFalse(hbNormal.isHandedOffStop)
    }

    func testDeviceEventSocketDecodingAndContentInvalidationMatching() throws {
        let helloJSON = #"{"type":"device.hello","deviceId":"dev-1","roomName":"Kjellerstua","serverRev":99,"pingIntervalMs":30000}"#
        let helloEvent = try DeviceEventSocket.decodeEventData(Data(helloJSON.utf8))
        if case .hello(let deviceId, let roomName, let serverRev, _, let pingMs) = helloEvent {
            XCTAssertEqual(deviceId, "dev-1")
            XCTAssertEqual(roomName, "Kjellerstua")
            XCTAssertEqual(serverRev, 99)
            XCTAssertEqual(pingMs, 30000)
        } else {
            XCTFail("Expected hello event")
        }

        let invJSON = """
        {
          "type": "content.invalidated",
          "domains": ["progress", "custom_lists"],
          "itemId": "episode:tmdb:95396:s2:e4",
          "tmdbId": 95396,
          "mediaType": "episode",
          "originDeviceId": "iphone-pwa",
          "serverRev": 100
        }
        """
        let invEvent = try DeviceEventSocket.decodeEventData(Data(invJSON.utf8))
        guard case .contentInvalidated(let parsed) = invEvent else {
            XCTFail("Expected contentInvalidated event")
            return
        }
        XCTAssertEqual(parsed.serverRev, 100)
        XCTAssertEqual(parsed.originDeviceId, "iphone-pwa")
        XCTAssertTrue(parsed.affectsHome)
        XCTAssertFalse(parsed.affectsCatalog)
        XCTAssertTrue(parsed.affectsLibrary)
        XCTAssertTrue(parsed.affectsDetail)
        XCTAssertTrue(parsed.matches(mediaType: "series", itemId: "series:tmdb:95396", tmdbId: 95396))
        XCTAssertFalse(parsed.matches(mediaType: "series", itemId: "series:tmdb:11111", tmdbId: 11111))
        XCTAssertFalse(parsed.matches(mediaType: "movie", itemId: "movie:tmdb:95396", tmdbId: 95396))
    }

    @MainActor
    func testServerSessionCoreSyncInvalidationPendingHandoffAndDeferredCommandBinding() async throws {
        try await DiskSWRTestGate.shared.withLock { @MainActor in
            await DiskSWRStore.clearAllAsync()
            CatalogBrowseMemoryCache.shared.clear()
            LibraryBrowseMemoryCache.shared.clear()
            ItemDetailMemoryCache.shared.clear()

            let suite = "luna.v1.test.sync.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            let host = "sync-\(UUID().uuidString.lowercased()).invalid"
            LunaCoreMockURLProtocol.register(host: host) { req in
                let url = try XCTUnwrap(req.url)
                let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                return (resp, Data(#"{"ok":true}"#.utf8))
            }
            defer {
                DiskSWRStore.clearMemory()
                CatalogBrowseMemoryCache.shared.clear()
                LibraryBrowseMemoryCache.shared.clear()
                ItemDetailMemoryCache.shared.clear()
                LunaCoreMockURLProtocol.unregister(host: host)
                defaults.removePersistentDomain(forName: suite)
            }

            let conn = MockDeviceWSConnection()
            conn.pushText(#"{"type":"device.hello","deviceId":"dev-sync","roomName":"Kjellerstua","serverRev":10,"pingIntervalMs":60000}"#)
            let transport = MockDeviceWSTransport { _, _ in conn }
            let core = ServerSessionCore(
                defaults: defaults,
                platform: DeviceSyncTestPlatformAdapter(),
                deviceEventTransport: transport
            )
            let baseURL = try XCTUnwrap(URL(string: "https://\(host):8920"))
            core.completePairing(
                baseURL: baseURL,
                token: "tok-sync-12345678",
                pairedDevice: TvPairedDeviceInfo(
                    deviceId: core.deviceID, deviceName: "Kjeller TV",
                    roomName: "Kjellerstua", hardwareProfile: "dv-fel-714"
                )
            )
            core.setAppForegroundActive(true)
            defer {
                core.setAppForegroundActive(false)
                core.unpairDevice()
            }

            // Wait for device.hello (initial serverRev=10 should not falsely invalidate caches)
            for _ in 0..<100 where !(core.deviceEventSocket?.isConnected == true && core.lastKnownServerRev == 10) {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            XCTAssertTrue(core.deviceEventSocket?.isConnected == true)
            XCTAssertEqual(core.lastKnownServerRev, 10)
            let h0 = core.homeRefreshNonce
            let c0 = core.catalogRefreshNonce
            let l0 = core.libraryRefreshNonce
            let d0 = core.detailRefreshNonce

            // Self-originated invalidation must be ignored
            core.applyContentInvalidation(TvContentInvalidationEvent(domains: ["all"], originDeviceId: core.deviceID, serverRev: 10))
            XCTAssertEqual(core.homeRefreshNonce, h0)

            // Same serverRev on observeServerRev is a no-op; incremented serverRev invalidates all domains
            core.observeServerRev(10)
            XCTAssertEqual(core.homeRefreshNonce, h0)
            core.observeServerRev(11)
            XCTAssertEqual(core.lastKnownServerRev, 11)
            XCTAssertEqual(core.homeRefreshNonce, h0 + 1)
            XCTAssertEqual(core.catalogRefreshNonce, c0 + 1)
            XCTAssertEqual(core.libraryRefreshNonce, l0 + 1)
            XCTAssertEqual(core.detailRefreshNonce, d0 + 1)

            // Scoped domain invalidation ("detail" only) must not bump Home/Catalog/Library nonces
            let h1 = core.homeRefreshNonce
            let c1 = core.catalogRefreshNonce
            let l1 = core.libraryRefreshNonce
            let d1 = core.detailRefreshNonce
            core.applyContentInvalidation(
                TvContentInvalidationEvent(
                    domains: ["detail"], itemId: "movie:tmdb:550", tmdbId: 550,
                    mediaType: "movie", originDeviceId: "other-device", serverRev: 12
                )
            )
            XCTAssertEqual(core.homeRefreshNonce, h1)
            XCTAssertEqual(core.catalogRefreshNonce, c1)
            XCTAssertEqual(core.libraryRefreshNonce, l1)
            XCTAssertEqual(core.detailRefreshNonce, d1 + 1)

            // Bootstrap pendingHandoff deduplicates by commandId and bumps handoffDismissNonce once
            let dismissBefore = core.handoffDismissNonce
            let handoffCmd = TvPendingCommand(
                type: "start_handoff", commandId: "cmd-h1", itemId: "movie:tmdb:693134",
                title: "Dune", positionSeconds: 450, prepareToken: "prep-1", sourceRoomName: "Stua"
            )
            XCTAssertTrue(core.handlePendingHandoffCommand(handoffCmd, sessionId: "prep-1"))
            XCTAssertEqual(core.handoffDismissNonce, dismissBefore + 1)
            XCTAssertEqual(core.pendingHandoffPlaybackTarget?.itemId, "movie:tmdb:693134")
            XCTAssertFalse(core.handlePendingHandoffCommand(handoffCmd, sessionId: "prep-1"))
            XCTAssertEqual(core.handoffDismissNonce, dismissBefore + 1)

            // Playback command is queued while unbound and NOT ACKed until handler returns true
            let handlerToken = UUID()
            let cmd = TvPendingCommand(type: "pause", commandId: "cmd-pause-deferred")
            core.handleIncomingDeviceEvent(.playbackCommand(sessionId: "sess-p1", commandId: "cmd-pause-deferred", command: cmd, serverTime: nil))
            XCTAssertFalse(core.commandDeduplicator.hasClaimed(commandId: "cmd-pause-deferred"))

            var deliveredCount = 0
            core.registerActivePlayerEventHandler(token: handlerToken) { event in
                if case .playbackCommand(_, let cid, _, _) = event, cid == "cmd-pause-deferred" {
                    deliveredCount += 1
                    return true
                }
                return false
            }
            XCTAssertEqual(deliveredCount, 1)
            XCTAssertTrue(core.commandDeduplicator.hasClaimed(commandId: "cmd-pause-deferred"))
            for _ in 0..<50 where !conn.state.withLock({ $0.sentTexts.contains(where: { $0.contains("cmd-pause-deferred") }) }) {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            let sentTexts = conn.state.withLock { $0.sentTexts }
            XCTAssertTrue(sentTexts.contains(where: { $0.contains("command.ack") && $0.contains("cmd-pause-deferred") }))
            core.unregisterActivePlayerEventHandler(token: handlerToken)
        }
    }

    @MainActor
    func testSubtitleAlignPolicyEquatableClientAndNavigationVisibilityStability() throws {
        XCTAssertEqual(PlaybackSubtitleSyncActionPolicy.formatAlignedOffsetMs(offsetMs: 420.4, resultingDelayMs: 0), "+420 ms")
        XCTAssertEqual(PlaybackSubtitleSyncActionPolicy.formatAlignedOffsetMs(offsetMs: -150.2, resultingDelayMs: 0), "−150 ms")
        XCTAssertEqual(PlaybackSubtitleSyncActionPolicy.formatAlignedOffsetMs(offsetMs: 0, resultingDelayMs: 250), "+250 ms")

        let descriptors = [
            SmartTrackDescriptor(id: 0, name: "English [Embedded]", language: "eng", isForced: false, isExternal: false, isDefault: true),
            SmartTrackDescriptor(id: 1, name: "Norsk [OpenSubtitles]", language: "nob", isForced: false, isExternal: true, isDefault: false),
        ]
        let updatedSub = TvExternalSubtitle(id: "ext-1", url: "/sub/1.srt", format: "srt", language: "nob", name: "Norsk [OpenSubtitles]")
        XCTAssertEqual(
            PlaybackSubtitleSyncActionPolicy.resolveReSelectionSubtitleID(
                updatedSubtitle: updatedSub,
                previousActiveTrack: descriptors[1],
                in: descriptors
            ),
            1
        )

        let urlA = try XCTUnwrap(URL(string: "http://192.0.2.10:8090"))
        let urlB = try XCTUnwrap(URL(string: "http://192.0.2.11:8090"))
        let session = LunaCoreMockURLProtocol.makeSession()
        let c1 = LunaCoreClient(baseURL: urlA, deviceID: "d1", deviceToken: "t1", allowSelfSignedLanTLS: false, appVersion: "4.0", osVersion: "26.0", session: session, imageSession: session, externalImageSession: session)
        let c2 = LunaCoreClient(baseURL: urlA, deviceID: "d1", deviceToken: "t1", allowSelfSignedLanTLS: false, appVersion: "4.0", osVersion: "26.0", session: session, imageSession: session, externalImageSession: session)
        let c3 = LunaCoreClient(baseURL: urlB, deviceID: "d1", deviceToken: "t1", allowSelfSignedLanTLS: false, appVersion: "4.0", osVersion: "26.0", session: session, imageSession: session, externalImageSession: session)
        XCTAssertEqual(c1, c2)
        XCTAssertNotEqual(c1, c3)

        let vis = LunaNavigationBarVisibility()
        XCTAssertEqual(vis.sink, vis.sink)
        vis.syncActiveTab(.home)
        vis.updateTopBarFocused(false)
        let subTok = UUID()
        let invalidated = CoreLockedBox(false)
        withObservationTracking {
            _ = vis.isCollapsedByScroll
            _ = vis.isTopBarFocused
            _ = vis.isSearchTopBarRevealed
            _ = vis.pendingMenuBypassExit
        } onChange: {
            invalidated.set(true)
        }
        vis.syncActiveTab(.home)
        vis.updateTopBarFocused(false)
        vis.enterSubpage(subTok)
        vis.enterSubpage(subTok)
        XCTAssertFalse(invalidated.get(), "Repeated navigation visibility no-op writes must not invalidate @Observable observers")
    }

    func testSprint3CoalescerMutationEpochAndProfileScopeIsolation() async throws {
        let host = "sprint3-coalesce-\(UUID().uuidString.lowercased()).invalid"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }
        let baseURL = try XCTUnwrap(URL(string: "http://\(host):8090"))
        let urlSession = LunaCoreMockURLProtocol.makeSession()

        let cStua = LunaCoreClient(baseURL: baseURL, deviceID: "d1", deviceToken: "t1", allowSelfSignedLanTLS: false, profileScope: "Stua#hdr10-512", session: urlSession)
        let cKjeller = LunaCoreClient(baseURL: baseURL, deviceID: "d1", deviceToken: "t1", allowSelfSignedLanTLS: false, profileScope: "Kjellerstua#dv-fel-714", session: urlSession)
        XCTAssertNotEqual(cStua, cKjeller)

        let getCount = CoreLockedBox(0)
        let firstGetStarted = DispatchSemaphore(value: 0)
        let releaseFirstGet = DispatchSemaphore(value: 0)
        let emptyHome = TvHomeResponse(ok: true, roomName: "Stua", hardwareProfile: "hdr10-512", rows: [])
        let emptyHomeData = try JSONEncoder().encode(emptyHome)

        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "\"v1\""]))
            if url.path == "/api/tv/v2/home" {
                let n = getCount.withLock { c -> Int in c += 1; return c }
                if n == 1 {
                    firstGetStarted.signal()
                    _ = releaseFirstGet.wait(timeout: .now() + 2)
                }
                return (resp, emptyHomeData)
            }
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let task1 = Task { try await cStua.fetchHomeConditional(ifNoneMatch: nil) }
        XCTAssertEqual(firstGetStarted.wait(timeout: .now() + 2), .success)

        // Mutating POST while GET #1 is in flight bumps mutationEpoch so GET #2 must not coalesce onto GET #1
        try await cStua.setWatchlist(listed: true, mediaType: "movie", ids: TvMediaIds(tmdb: 550), title: "Fight Club", year: 1999)
        let task2 = Task { try await cStua.fetchHomeConditional(ifNoneMatch: nil) }
        _ = try await task2.value
        releaseFirstGet.signal()
        _ = try await task1.value
        XCTAssertEqual(getCount.withLock { $0 }, 2)
    }
}
