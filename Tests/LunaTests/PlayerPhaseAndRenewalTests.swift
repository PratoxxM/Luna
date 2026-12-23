import LunaEngine
import AVFoundation
import Foundation
import MediaPlayer
import UIKit
import XCTest
@testable import Luna

private func readyResolveJSON(_ session: TvPlaybackSession, resolveId: String) throws -> Data {
    try PlayerTestFixtures.sessionPayload(session, status: "ready", resolveId: resolveId)
}

final class PlayerPhaseAndRenewalTests: XCTestCase {
    @MainActor
    func testResolvingErrorIsolationFallbackToggleAndLongPause410Renewal() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "restore-410", scopePrefix: "luna.v1.test.r410")
        defer { h.cleanup() }
        let comfort = h.comfort, client = try MockURLProtocol.makeClient(host: h.host)
        let sOld = PlayerTestFixtures.makeMovieSession(sessionId: "sess-expired")
        let sNew = PlayerTestFixtures.makeMovieSession(sessionId: "sess-renewed")
        let resolveData = try readyResolveJSON(sNew, resolveId: "r-new")
        let resolveGate = TestStepGate(), gateLog = TestLockedBox<[String]>([])
        MockURLProtocol.registerAsync(host: h.host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path == "/api/tv/v2/playback/heartbeat" {
                let code = String(decoding: MockURLProtocol.bodyData(for: req), as: UTF8.self).contains("sess-expired") ? 410 : 200
                return try MockURLProtocol.okResponse(url, Data(#"{"error":"session_ended"}"#.utf8), status: code)
            }
            if url.path == "/api/tv/v2/playback/resolve" {
                await resolveGate.wait(label: "resolve", log: gateLog)
                return try MockURLProtocol.okResponse(url, resolveData)
            }
            return try MockURLProtocol.okResponse(url)
        }

        // 1. .error during isResolving (502 on stop()) is ignored; 2. Play/Pause preserved during isFallbackRestoreInFlight
        let fbT = MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 240, needsForegroundVideoRestore: true)
        fbT.onReloadAtCurrentPosition = { _ in throw URLError(.cannotConnectToHost) }
        let fbVM = PlayerViewModel(engine: h.engine, comfort: comfort, transport: fbT, bindOnInit: false)
        fbVM.activeClient = client; fbVM.activeSession = sOld; fbVM.isResolving = true
        fbVM.sessionController.handleObservedPlaybackPhaseChange(.error("HTTP 502 Bad Gateway"), errorInfo: nil)
        XCTAssertNil(fbVM.fatalError); XCTAssertFalse(fbVM.isAutomaticFailoverInProgress)
        fbVM.isResolving = false; fbVM.restoreController.lastForegroundPlaybackWasPlaying = true; fbVM.handleScenePhaseChange(.active)
        await resolveGate.waitUntilStarted(); XCTAssertTrue(fbVM.restoreController.isFallbackRestoreInFlight)
        XCTAssertEqual(fbT.lastDiscardPreservePrewarmedSources, false)
        XCTAssertTrue(fbT.events.contains("prepareForItemReplacement"))
        fbVM.togglePlayPause(); await resolveGate.finish(); await fbVM.restoreController.foregroundRestoreTask?.value
        XCTAssertFalse(fbVM.restoreController.isFallbackRestoreInFlight); XCTAssertEqual(fbT.state, .paused); XCTAssertFalse(fbVM.restoreController.lastForegroundPlaybackWasPlaying)
        fbVM.teardownAndStop()

        // 3. Long pause (>= 120s) observes 410 heartbeat and renews via /resolve without reloadAtCurrentPosition
        await resolveGate.reset()
        let lpT = MockPlayerTransport(state: .paused, playbackPhase: .paused, currentTime: 300, needsForegroundVideoRestore: true)
        let lpVM = PlayerViewModel(engine: h.engine, comfort: comfort, transport: lpT, bindOnInit: false)
        lpVM.activeClient = client; lpVM.activeSession = sOld; lpVM.isResolving = false; lpVM.restoreController.lastForegroundPlaybackWasPlaying = false
        lpVM.handleScenePhaseChange(.background); lpVM.restoreController.lastBackgroundedAt = Date().addingTimeInterval(-180)
        lpVM.handleScenePhaseChange(.active); await resolveGate.waitUntilStarted(); await resolveGate.finish()
        await lpVM.restoreController.foregroundRestoreTask?.value
        XCTAssertEqual(lpT.reloadCallCount, 0); XCTAssertEqual(lpVM.activeSession?.sessionId, "sess-renewed"); XCTAssertEqual(lpT.state, .paused)
        lpVM.teardownAndStop()
    }

    @MainActor
    func testExpiredSessionRenewalDeduplicationAndPhaseHeartbeats() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "renew-hb", scopePrefix: "luna.test.renewhb")
        defer { h.cleanup() }
        let client = try MockURLProtocol.makeClient(host: h.host)
        let s1 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-hb-1")
        let s2 = PlayerTestFixtures.makeMovieSession(sessionId: "sess-hb-2")
        let resolveData = try readyResolveJSON(s2, resolveId: "res-hb-2")

        let resolveGate = TestStepGate(), gateLog = TestLockedBox<[String]>([])
        let gateResolve = TestLockedBox(true)
        let hbStatus = TestLockedBox(200), resolveCount = TestLockedBox(0)
        let hbStates = TestLockedBox<[(state: String, completed: Bool)]>([])

        MockURLProtocol.registerAsync(host: h.host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path == "/api/tv/v2/playback/resolve" {
                resolveCount.withLock { $0 += 1 }
                if gateResolve.withLock({ $0 }) { await resolveGate.wait(label: "resolve", log: gateLog) }
                return try MockURLProtocol.okResponse(url, resolveData)
            }
            if url.path == "/api/tv/v2/playback/heartbeat" {
                let body = try? JSONSerialization.jsonObject(with: MockURLProtocol.bodyData(for: req)) as? [String: Any]
                let st = body?["state"] as? String ?? ""
                let comp = (body?["completed"] as? Bool) ?? false
                hbStates.withLock { $0.append((st, comp)) }
                let respJSON = Data(#"{"ok":true,"sessionId":"sess-hb-2","state":"\#(st.isEmpty ? "playing" : st)"}"#.utf8)
                return try MockURLProtocol.okResponse(url, respJSON, status: hbStatus.withLock { $0 })
            }
            return try MockURLProtocol.okResponse(url)
        }

        let transport = MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 120)
        let vm = PlayerViewModel(engine: h.engine, comfort: h.comfort, transport: transport, bindOnInit: false)
        vm.activeClient = client; vm.activeSession = s1; vm.isResolving = false

        // 1. triggerExpiredSessionRenewal deduplicates concurrent calls while renewSessionTask is in flight
        vm.sessionController.triggerExpiredSessionRenewal(atPositionSeconds: 120, preferredCandidateId: nil, autoplay: true)
        let firstRenewTask = try XCTUnwrap(vm.sessionController.renewSessionTask)
        vm.sessionController.triggerExpiredSessionRenewal(atPositionSeconds: 120, preferredCandidateId: nil, autoplay: true)
        await resolveGate.waitUntilStarted()
        await resolveGate.finish()
        await firstRenewTask.value
        XCTAssertEqual(resolveCount.withLock { $0 }, 1)
        XCTAssertEqual(vm.activeSession?.sessionId, "sess-hb-2")
        XCTAssertNil(vm.sessionController.renewSessionTask)

        // 2. togglePlayPause() triggers renewal when server session ended
        gateResolve.withLock { $0 = false }
        vm.sessionController.didRenewExpiredSession = false
        vm.qosReporter.didObserveEndedSessionOnServer = true
        transport.state = .playing; transport.playbackPhase = .playing
        vm.togglePlayPause()
        await vm.sessionController.renewSessionTask?.value
        XCTAssertEqual(resolveCount.withLock { $0 }, 2)
        XCTAssertEqual(transport.state, .paused)

        // 3. Heartbeat 410 during .playing renews with autoplay: true
        vm.sessionController.didRenewExpiredSession = false
        vm.qosReporter.playbackPhase = .playing
        hbStatus.withLock { $0 = 410 }
        _ = await vm.qosReporter.sendHeartbeatOnce(overrideState: nil)
        XCTAssertTrue(vm.qosReporter.didObserveEndedSessionOnServer)
        await vm.sessionController.renewSessionTask?.value
        XCTAssertTrue(vm.sessionController.didRenewExpiredSession)
        XCTAssertFalse(vm.qosReporter.didObserveEndedSessionOnServer)
        XCTAssertEqual(resolveCount.withLock { $0 }, 3)
        XCTAssertEqual(transport.state, .playing)

        // 4. schedulePhaseHeartbeat / phaseHeartbeatTask: suppression, paused, rapid cancel -> playing, ended
        hbStatus.withLock { $0 = 200 }
        hbStates.withLock { $0.removeAll() }
        vm.isSwitchingSource = true
        vm.qosReporter.lastObservedPhase = .playing
        vm.sessionController.handleObservedPlaybackPhaseChange(.paused, errorInfo: nil)
        XCTAssertNil(vm.sessionController.phaseHeartbeatTask)
        vm.isSwitchingSource = false

        vm.qosReporter.lastObservedPhase = .playing
        vm.sessionController.handleObservedPlaybackPhaseChange(.paused, errorInfo: nil)
        await vm.sessionController.phaseHeartbeatTask?.value
        XCTAssertEqual(vm.qosReporter.lastReportedServerState, "paused")

        vm.qosReporter.lastObservedPhase = .playing
        vm.sessionController.handleObservedPlaybackPhaseChange(.paused, errorInfo: nil)
        let cancelledHbTask = try XCTUnwrap(vm.sessionController.phaseHeartbeatTask)
        vm.sessionController.handleObservedPlaybackPhaseChange(.playing, errorInfo: nil)
        XCTAssertTrue(cancelledHbTask.isCancelled)
        await vm.sessionController.phaseHeartbeatTask?.value
        XCTAssertEqual(vm.qosReporter.lastReportedServerState, "playing")
        XCTAssertEqual(hbStates.withLock { $0.last?.state }, "playing")

        // Ending at the end of the file reports the episode as watched.
        let activeId = try XCTUnwrap(vm.sessionController.activeSession?.sessionId)
        vm.sessionController.lastObservedPosition = (activeId, 99_999)
        vm.sessionController.handleObservedPlaybackPhaseChange(.ended, errorInfo: nil)
        await vm.sessionController.phaseHeartbeatTask?.value
        XCTAssertFalse(vm.didPlaybackEndPrematurely)
        XCTAssertEqual(hbStates.withLock { $0.last?.state }, "stopped")
        XCTAssertEqual(hbStates.withLock { $0.last?.completed }, true)
        vm.teardownAndStop()
    }
}
