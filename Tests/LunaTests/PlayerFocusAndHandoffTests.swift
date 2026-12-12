import AetherBridge
import Foundation
import XCTest
@testable import Luna

final class PlayerFocusAndHandoffTests: XCTestCase {
    @MainActor
    func testQuickPanelPlayPauseSeriesPromptFocusAndAutoAlignIsolation() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "focus-qp", scopePrefix: "luna.v1.test.focusqp", currentTime: 240)
        defer { h.cleanup() }
        let transport = h.transport, client = h.client, vm = h.vm

        MockURLProtocol.register(host: h.host) { request in
            let url = try XCTUnwrap(request.url)
            if url.path.hasSuffix("/subtitles/auto-align") {
                let body = """
                {
                  "ok": true,
                  "sessionId": "sess-fq-1",
                  "applied": true,
                  "mode": "reference_srt",
                  "offsetMs": 340,
                  "scale": 1.0,
                  "subtitleDelayMs": 0,
                  "appliedToFile": true,
                  "subtitle": {
                    "id": "ext-nob-1",
                    "url": "/api/tv/v2/subtitles/sess-fq-1/0/nob.srt",
                    "format": "srt",
                    "language": "nob",
                    "name": "Norsk (SubDL)",
                    "isDefault": true
                  },
                  "externalSubtitles": [
                    {
                      "id": "ext-nob-1",
                      "url": "/api/tv/v2/subtitles/sess-fq-1/0/nob.srt",
                      "format": "srt",
                      "language": "nob",
                      "name": "Norsk (SubDL)",
                      "isDefault": true
                    }
                  ]
                }
                """
                return try MockURLProtocol.okResponse(url, Data(body.utf8))
            }
            return try MockURLProtocol.okResponse(url)
        }

        vm.activeSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-fq-1", candidateId: "cand-1")
        vm.isResolving = false
        vm.isSwitchingSource = false
        vm.sessionController.isReplacingSourceItem = false
        vm.playbackPhase = .playing
        transport.state = .playing
        transport.playbackPhase = .playing

        // 1. Play/Pause keeps activeQuickPanel open instead of dismissing track adjustment panel
        let osd = PlayerOSDCoordinator()
        osd.activeQuickPanel = .subtitles
        osd.handlePlayPauseCommand(viewModel: vm)
        XCTAssertEqual(osd.activeQuickPanel, .subtitles)
        XCTAssertEqual(transport.playbackPhase, .paused)
        XCTAssertTrue(transport.events.contains("pause"))

        // 2. Pausing while SeriesFlow prompt has focus drops prompt focus and bumps clear nonce
        osd.activeQuickPanel = nil
        vm.playbackPhase = .playing
        transport.state = .playing
        transport.playbackPhase = .playing
        osd.isSeriesPromptFocused = true
        let clear0 = osd.seriesPromptClearFocusNonce
        osd.handlePlayPauseCommand(viewModel: vm)
        XCTAssertFalse(osd.isSeriesPromptFocused)
        XCTAssertEqual(osd.seriesPromptClearFocusNonce, clear0 + 1)

        // 3. Remote pause transition (via handlePlaybackPhaseChange) also clears prompt focus
        osd.isSeriesPromptFocused = true
        let clear1 = osd.seriesPromptClearFocusNonce
        osd.handlePlaybackPhaseChange(
            oldPhase: .playing,
            newPhase: .paused,
            viewModel: vm,
            autoPlayNextEpisode: true,
            onClosePlayer: {}
        )
        XCTAssertFalse(osd.isSeriesPromptFocused)
        XCTAssertEqual(osd.seriesPromptClearFocusNonce, clear1 + 1)

        // 4. Empty Source & Chapter quick-panel tabs expose focusable src-empty / ch-empty IDs
        vm.sessionController.alternatives = []
        vm.trackController.chapters = []
        let emptySourcePanel = PlayerQuickPanelView(viewModel: vm, comfort: h.comfort, tab: .source, onClose: { _ in })
        let emptyChaptersPanel = PlayerQuickPanelView(viewModel: vm, comfort: h.comfort, tab: .chapters, onClose: { _ in })
        XCTAssertEqual(emptySourcePanel.preferredActiveItemID(at: 0), "src-empty")
        XCTAssertEqual(emptyChaptersPanel.preferredActiveItemID(at: 0), "ch-empty")

        // 5. Auto-align guards nil track, shows actual offsetMs despite 0 resulting delay, keeps search status nil, and re-selects track
        vm.trackController.activeSubtitleTrackIndex = nil
        let guardedResult = await vm.trackController.performAutoAlignActiveSubtitle()
        XCTAssertFalse(guardedResult)
        XCTAssertEqual(vm.trackController.subtitleAutoAlignStatusMessage, LunaCopy.autoAlignSelectTrackFirst)
        XCTAssertNil(vm.trackController.subtitleSearchStatusMessage)

        transport.subtitleTrackDescriptors = [
            SmartTrackDescriptor(id: 0, name: "Norsk (SubDL)", language: "nob", isForced: false, isExternal: true, isDefault: true),
            SmartTrackDescriptor(id: 1, name: "English", language: "eng", isForced: false, isExternal: false, isDefault: false),
        ]
        vm.trackController.activeSubtitleTrackIndex = 0
        transport.activeSubtitleTrackIndex = 0
        let reloadsBefore = transport.reloadCallCount
        let aligned = await vm.trackController.performAutoAlignActiveSubtitle()
        XCTAssertTrue(aligned)
        XCTAssertEqual(transport.reloadCallCount, reloadsBefore + 1)
        XCTAssertEqual(vm.trackController.activeSubtitleTrackIndex, 0)
        XCTAssertTrue(transport.events.contains("selectSubtitle(0)"))
        XCTAssertTrue(vm.trackController.subtitleAutoAlignStatusMessage?.contains("+340 ms") == true)
        XCTAssertNil(vm.trackController.subtitleSearchStatusMessage)
        _ = client
    }

    @MainActor
    func testRemoteCommandBufferingAndHandedOffSessionNoResurrection() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "remote-handoff", scopePrefix: "luna.v1.test.rh", currentTime: 400)
        defer { h.cleanup() }
        let transport = h.transport, client = h.client, vm = h.vm

        let heartbeatMode = TestLockedBox("handoff200")
        MockURLProtocol.register(host: h.host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path.hasSuffix("/heartbeat") {
                if heartbeatMode.withLock({ $0 }) == "handoff200" {
                    let body = """
                    {
                      "ok": true,
                      "sessionId": "sess-rh-1",
                      "state": "stopped",
                      "handedOff": true,
                      "stopReason": "room_handoff",
                      "pendingCommand": {
                        "type": "stop_for_handoff",
                        "commandId": "cmd-ho-stop",
                        "targetRoomName": "Stua"
                      }
                    }
                    """
                    return try MockURLProtocol.okResponse(url, Data(body.utf8))
                }
                return try MockURLProtocol.okResponse(url, Data(#"{"error":"session_not_found"}"#.utf8), status: 410)
            }
            return try MockURLProtocol.okResponse(url)
        }

        var claimedCommands: [String] = []
        var acknowledged: [String] = []
        var dismissCount = 0
        vm.remoteCommandHandler.shouldExecuteCommand = { commandId in
            if let commandId { claimedCommands.append(commandId) }
            return true
        }
        vm.remoteCommandHandler.onAcknowledgeCommand = { sid, cid in
            acknowledged.append("\(sid ?? "")#\(cid ?? "")")
        }
        vm.remoteCommandHandler.onRemoteDismissRequested = {
            dismissCount += 1
        }

        // 1. Socket command during isResolving buffers latest command without ACK or execution
        vm.isResolving = true
        vm.activeSession = nil
        let pauseCmd = TvPendingCommand(type: "pause", commandId: "cmd-buf-1")
        let handledEarly = vm.handleDeviceSocketEvent(
            .playbackCommand(sessionId: "sess-rh-1", commandId: "cmd-buf-1", command: pauseCmd, serverTime: nil),
            alreadyClaimed: true
        )
        XCTAssertFalse(handledEarly)
        XCTAssertTrue(claimedCommands.isEmpty)
        XCTAssertTrue(acknowledged.isEmpty)
        XCTAssertEqual(vm.remoteCommandHandler.bufferedCommand?.commandId, "cmd-buf-1")
        XCTAssertFalse(transport.events.contains("pause"))

        // 2. Flushing after mount executes buffered command, claims it, and sends ACK
        vm.activeSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-rh-1", candidateId: "cand-1")
        vm.isResolving = false
        vm.isSwitchingSource = false
        vm.sessionController.isReplacingSourceItem = false
        await vm.remoteCommandHandler.flushBufferedCommandIfReady(client: client)
        XCTAssertNil(vm.remoteCommandHandler.bufferedCommand)
        XCTAssertTrue(transport.events.contains("pause"))
        XCTAssertEqual(claimedCommands, ["cmd-buf-1"])
        XCTAssertEqual(acknowledged, ["sess-rh-1#cmd-buf-1"])

        // 3. Handed-off heartbeat marks session handedOff and blocks expiry renewal / teardown stop heartbeat
        vm.playbackPhase = .playing
        transport.state = .playing
        transport.playbackPhase = .playing
        let keepPlaying = await vm.qosReporter.sendHeartbeatOnce(overrideState: nil)
        XCTAssertFalse(keepPlaying)
        XCTAssertTrue(vm.sessionController.wasStoppedForHandoff)
        XCTAssertTrue(vm.sessionController.handedOffSessionIDs.contains("sess-rh-1"))
        XCTAssertEqual(dismissCount, 1)
        XCTAssertTrue(vm.sessionController.captureStopSnapshot().wasStoppedForHandoff)

        vm.sessionController.triggerExpiredSessionRenewal(atPositionSeconds: 400, preferredCandidateId: nil, autoplay: true)
        XCTAssertNil(vm.sessionController.renewSessionTask)
        let didRenew = await vm.sessionController.renewExpiredSession(
            atPositionSeconds: 400,
            preferredCandidateId: nil,
            autoplay: true
        )
        XCTAssertFalse(didRenew)

        // Even a subsequent 410 heartbeat must never renew once session was handed off
        heartbeatMode.withLock { $0 = "expired410" }
        vm.qosReporter.didObserveEndedSessionOnServer = false
        let after410 = await vm.qosReporter.sendHeartbeatOnce(overrideState: nil)
        XCTAssertFalse(after410)
        XCTAssertNil(vm.sessionController.renewSessionTask)
    }

    @MainActor
    func testHeldStillTransitionSuppressesOSDAndReleasesOnDisplaySwitchOrWatchdog() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "held-still", scopePrefix: "luna.v1.test.hs", currentTime: 100)
        defer { h.cleanup() }
        let transport = h.transport, vm = h.vm
        let osd = PlayerOSDCoordinator()

        vm.activeSession = PlayerTestFixtures.makeEpisodeSession(sessionId: "sess-hs-1", itemId: "ep-1", episode: 1)
        vm.isResolving = false
        vm.isSwitchingSource = false
        vm.sessionController.isReplacingSourceItem = false
        vm.sessionController.hasFirstFrameReadyForDisplay = true
        vm.isAwaitingDisplaySwitch = false
        vm.playbackPhase = .paused
        transport.state = .paused
        transport.playbackPhase = .paused

        XCTAssertTrue(vm.isPictureReadyForReveal)
        XCTAssertFalse(vm.isItemTransitionInFlight)
        XCTAssertTrue(osd.isBottomBarShown(viewModel: vm))
        XCTAssertTrue(osd.shouldEnableCanvasAnchor(viewModel: vm))

        // 1. Active outgoing still hold suppresses bottom bar & touch canvas, and releases on isAwaitingDisplaySwitch
        vm.sessionController.heldStillWatchdogTimeoutNanoseconds = 400_000_000
        let token1 = await vm.sessionController.beginOutgoingPictureHold()
        XCTAssertNotNil(token1)
        XCTAssertTrue(vm.sessionController.isHoldingOutgoingPicture)
        XCTAssertTrue(vm.isItemTransitionInFlight)
        XCTAssertFalse(osd.isBottomBarShown(viewModel: vm))
        XCTAssertFalse(osd.shouldEnableCanvasAnchor(viewModel: vm))

        vm.isAwaitingDisplaySwitch = true
        XCTAssertFalse(vm.sessionController.isHoldingOutgoingPicture)
        XCTAssertFalse(transport.isHoldingOutgoingPicture)

        // 2. Held-still watchdog forces release after timeout even when display switch and first frame haven't cleared
        vm.isAwaitingDisplaySwitch = false
        vm.sessionController.hasFirstFrameReadyForDisplay = false
        vm.sessionController.isReplacingSourceItem = true
        vm.sessionController.heldStillWatchdogTimeoutNanoseconds = 60_000_000
        let token2 = await vm.sessionController.beginOutgoingPictureHold()
        XCTAssertNotNil(token2)
        XCTAssertTrue(vm.sessionController.isHoldingOutgoingPicture)
        for _ in 0..<60 where vm.sessionController.isHoldingOutgoingPicture {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(vm.sessionController.isHoldingOutgoingPicture)
        XCTAssertFalse(transport.isHoldingOutgoingPicture)

        vm.sessionController.isReplacingSourceItem = false
        vm.sessionController.hasFirstFrameReadyForDisplay = true
        XCTAssertFalse(vm.isItemTransitionInFlight)
        XCTAssertTrue(osd.shouldEnableCanvasAnchor(viewModel: vm))
    }

    @MainActor
    func testSprint3CompositorScrubViewIdentitySafeDetachAndBubbleState() async throws {
        let engineScope = try SharedTestEngineScope()
        defer { engineScope.stop() }
        let h = PlayerTestFixtures.makePlayerHarness(engine: engineScope.engine)
        defer { h.cleanup() }

        let oldView = AetherScrubPreviewView()
        let newView = AetherScrubPreviewView()
        h.vm.scrubController.attachCompositorPreviewView(oldView)
        XCTAssertTrue(h.vm.scrubController.compositorPreviewView === oldView)
        h.vm.scrubController.attachCompositorPreviewView(newView)
        h.vm.scrubController.detachCompositorPreviewView(oldView)
        XCTAssertTrue(h.vm.scrubController.compositorPreviewView === newView)
        h.vm.scrubController.detachCompositorPreviewView(newView)
        XCTAssertNil(h.vm.scrubController.compositorPreviewView)

        let hiddenCompositorBubble = ScrubPreviewBubbleView(
            targetSeconds: 420,
            originSeconds: 120,
            chapterTitle: "Kapittel 1",
            previewImage: nil,
            drawsInCompositorView: false,
            supportsCompositorView: true,
            onMountCompositorView: { _ in },
            onUnmountCompositorView: { _ in }
        )
        XCTAssertFalse(hiddenCompositorBubble.hasVisualFrame)
        XCTAssertEqual(hiddenCompositorBubble.preferredWidth, ScrubPreviewBubbleView.compactWidth)
    }
}
