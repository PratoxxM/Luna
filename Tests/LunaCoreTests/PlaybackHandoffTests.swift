import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import LunaCore

private final class FakeHandoffTransport: TVHandoffTransport, Sendable {
    let targets: [TvHandoffTarget]
    let isUnreachable = CoreLockedBox(false)
    let response: TvPlaybackHandoffResponse?
    let sent = CoreLockedBox<[TvPlaybackHandoffRequest]>([])

    init(targets: [TvHandoffTarget] = [], response: TvPlaybackHandoffResponse?) {
        self.targets = targets
        self.response = response
    }

    func fetchHandoffTargets() async throws -> [TvHandoffTarget] {
        if isUnreachable.get() { throw URLError(.cannotConnectToHost) }
        return targets
    }

    func handoffPlayback(_ request: TvPlaybackHandoffRequest) async throws -> TvPlaybackHandoffResponse {
        sent.withLock { $0.append(request) }
        guard let response else { throw URLError(.timedOut) }
        return response
    }
}

final class PlaybackHandoffTests: XCTestCase {
    private let stua = TvHandoffTarget(deviceId: "tv-1", roomName: "Stua", online: true, playing: false)

    @MainActor
    func testHandoffPausesFirstStripsOfflineSessionAndReportsOutcome() async {
        let cases: [(TvPlaybackHandoffResponse?, TVHandoffState?)] = [
            (TvPlaybackHandoffResponse(ok: true, handedOff: true, mode: "started", targetRoomName: "Stua"),
             .finished("Fortsetter i Stua")),
            (TvPlaybackHandoffResponse(ok: true, handedOff: true, mode: "prepared"),
             .finished("Klart i Stua når TV-en slås på")),
            (TvPlaybackHandoffResponse(ok: false, handedOff: false, message: "Fant ikke TV-en"),
             .failed("Fant ikke TV-en")),
            (nil, nil)
        ]
        for (response, expected) in cases {
            let transport = FakeHandoffTransport(targets: [stua], response: response)
            let prepared = CoreLockedBox(0)
            let handedOff = CoreLockedBox(0)
            let controller = TVHandoffController(
                transport: { transport },
                prepare: {
                    prepared.withLock { $0 += 1 }
                    return TVHandoffSubject(
                        itemId: "movie:tmdb:1",
                        sessionId: "offline:abc",
                        tmdbId: 1,
                        positionSeconds: 42
                    )
                },
                onHandedOff: { _, _ in handedOff.withLock { $0 += 1 } }
            )
            XCTAssertFalse(controller.isAvailable)
            await controller.refreshTargets()
            XCTAssertTrue(controller.isAvailable)
            await controller.send(to: stua)

            XCTAssertEqual(prepared.withLock { $0 }, 1)
            let request = transport.sent.withLock { $0.first }
            XCTAssertNil(request?.sessionId)
            XCTAssertEqual(request?.positionSeconds, 42)
            XCTAssertEqual(request?.targetDeviceId, "tv-1")
            XCTAssertNil(request?.durationSeconds)
            if let expected {
                XCTAssertEqual(controller.state, expected)
            } else if case .failed = controller.state {
                // A timeout keeps the sheet on retry.
            } else {
                XCTFail("expected failure, got \(controller.state)")
            }
            let succeeded = response?.ok == true
            XCTAssertEqual(handedOff.withLock { $0 }, succeeded ? 1 : 0)
            controller.reset()
            XCTAssertEqual(controller.state, .choosing)
        }
    }

    @MainActor
    func testUnreachableServerIsNotReportedAsNoPairedTVs() async {
        let transport = FakeHandoffTransport(targets: [stua], response: nil)
        let controller = TVHandoffController(transport: { transport }, prepare: { nil }, onHandedOff: { _, _ in })
        transport.isUnreachable.withLock { $0 = true }
        await controller.refreshTargets()
        XCTAssertTrue(controller.didFailToLoadTargets)
        XCTAssertFalse(controller.isAvailable)

        transport.isUnreachable.withLock { $0 = false }
        await controller.refreshTargets()
        XCTAssertFalse(controller.didFailToLoadTargets)

        transport.isUnreachable.withLock { $0 = true }
        await controller.refreshTargets()
        XCTAssertEqual(controller.targets, [stua], "A short outage keeps the known TVs")
    }

    func testHandoffWirePayloads() async throws {
        let host = "handoff-\(UUID().uuidString.lowercased()).local"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }
        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = req.url!
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            if url.path == "/api/tv/v2/playback/targets" {
                let json = #"{"ok":true,"targets":[{"deviceId":"tv-1","roomName":"Stua","online":false,"playing":false}]}"#
                return (resp, Data(json.utf8))
            }
            XCTAssertEqual(url.path, "/api/tv/v2/playback/handoff")
            let body = LunaCoreMockURLProtocol.bodyString(for: req)
            XCTAssertTrue(body.contains("\"targetDeviceId\":\"tv-1\""))
            XCTAssertTrue(body.contains("\"positionSeconds\":90"))
            XCTAssertFalse(body.contains("sessionId"))
            return (resp, Data(#"{"ok":true,"handedOff":true,"mode":"prepared","targetRoomName":"Stua"}"#.utf8))
        }
        let client = LunaCoreMockURLProtocol.makeClient(host: host)
        let targets = try await client.fetchHandoffTargets()
        XCTAssertEqual(targets.first?.statusLabel, "Avslått · starter når TV-en våkner")
        let subject = TVHandoffSubject(itemId: "movie:tmdb:1", positionSeconds: 90, durationSeconds: 5400)
        let response = try await client.handoffPlayback(subject.request(targetDeviceId: "tv-1"))
        XCTAssertEqual(response.mode, "prepared")
    }
}
