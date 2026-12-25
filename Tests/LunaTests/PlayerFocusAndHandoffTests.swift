import LunaEngine
import Foundation
import SwiftUI
import UIKit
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

        // 4. Empty Source & Picture quick-panel tabs expose focusable default IDs
        vm.sessionController.alternatives = []
        let emptySourcePanel = PlayerQuickPanelView(viewModel: vm, comfort: h.comfort, tab: .source, onClose: { _ in })
        XCTAssertEqual(emptySourcePanel.preferredActiveItemID, "src-empty")
        let picturePanel = PlayerQuickPanelView(viewModel: vm, comfort: h.comfort, tab: .picture, onClose: { _ in })
        XCTAssertEqual(picturePanel.preferredActiveItemID, "pic-upscale-\(h.comfort.lowResUpscaleMode.rawValue)")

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
    func testCompositorScrubViewIdentitySafeDetachAndBubbleState() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "comp-scrub", scopePrefix: "luna.v1.test.cs", currentTime: 120)
        defer { h.cleanup() }

        let oldView = LunaScrubPreviewView()
        let newView = LunaScrubPreviewView()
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
            previewImage: nil,
            drawsInCompositorView: false,
            supportsCompositorView: true,
            onMountCompositorView: { _ in },
            onUnmountCompositorView: { _ in }
        )
        XCTAssertFalse(hiddenCompositorBubble.hasVisualFrame)
        XCTAssertEqual(hiddenCompositorBubble.preferredWidth, ScrubPreviewBubbleView.compactWidth)
        XCTAssertEqual(ScrubPreviewBubbleView.bezelPadding, 5)
        XCTAssertEqual(ScrubPreviewBubbleView.cardCornerRadius - ScrubPreviewBubbleView.bezelPadding, ScrubPreviewBubbleView.imageCornerRadius)
        XCTAssertEqual(ScrubPreviewBubbleView.imageWidth, 274)
        XCTAssertEqual(ScrubPreviewBubbleView.imageHeight, 154)

        let hdrFocusedTitle = UIColor(LunaSelectableRow.resolveTitleColor(isFocused: true, isSelected: false, isDestructive: false, hdrSafe: true))
        let hdrRestingTitle = UIColor(LunaSelectableRow.resolveTitleColor(isFocused: false, isSelected: false, isDestructive: false, hdrSafe: true))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(hdrFocusedTitle.getRed(&r, green: &g, blue: &b, alpha: &a))
        XCTAssertLessThanOrEqual(a, 0.861)
        XCTAssertTrue(hdrRestingTitle.getRed(&r, green: &g, blue: &b, alpha: &a))
        XCTAssertLessThanOrEqual(a, 0.861)

        let kveldslysOsd = PlayerOSDCoordinator()
        kveldslysOsd.openQuickPanel(.audio)
        kveldslysOsd.triggerKveldslysPreview()
        XCTAssertFalse(kveldslysOsd.isKveldslysPreviewVisible)
        kveldslysOsd.openQuickPanel(.subtitles)
        kveldslysOsd.triggerKveldslysPreview()
        XCTAssertTrue(kveldslysOsd.isKveldslysPreviewVisible)
        kveldslysOsd.switchQuickPanelTab(direction: .right)
        XCTAssertFalse(kveldslysOsd.isKveldslysPreviewVisible)
        kveldslysOsd.openQuickPanel(.subtitles)
        kveldslysOsd.triggerKveldslysPreview()
        kveldslysOsd.closeQuickPanel(viewModel: h.vm, returnFocusToPill: false)
        XCTAssertFalse(kveldslysOsd.isKveldslysPreviewVisible)
        kveldslysOsd.openQuickPanel(.subtitles)
        kveldslysOsd.triggerKveldslysPreview()
        kveldslysOsd.disarmAllTimers()
        XCTAssertFalse(kveldslysOsd.isKveldslysPreviewVisible)
    }

    @MainActor
    func testProfile7FELActiveAudioSummaryPreTelemetryMountAndOSDContinuityState() throws {
        let h = try PlayerVMTestHarness(scopePrefix: "luna.v1.test.etappe1")
        defer { h.cleanup() }

        // 1. isProfile7FELActive recognizes active P7 -> P8.1 fold and stops when fold is inactive
        h.vm.qosReporter.dynamicRangeState = .confirmed(.dolbyVision)
        h.vm.qosReporter.sourceDVProfile = 7
        h.vm.qosReporter.dolbyVisionConversion = .profile7ToProfile81
        h.vm.qosReporter.dolbyVisionFoldState = .active
        XCTAssertTrue(h.vm.qosReporter.isProfile7FELActive)
        h.vm.qosReporter.dolbyVisionFoldState = .notApplicable
        XCTAssertFalse(h.vm.qosReporter.isProfile7FELActive)

        // 2. Audio format badge keeps Atmos under Dialogue Lift when no downmix/binaural is active,
        // and only drops to LPCM when maxChannels or binaural disables object audio without activity.
        XCTAssertEqual(
            PlayerQoSReporter.audioFormatSummary(
                speakerLayoutOverride: .auto,
                configuredLayout: "7.1.4",
                isAtmos: true,
                isDTSX: false,
                codec: "truehd",
                profile: nil,
                channelLayout: "7.1",
                audioDelivery: .bridged,
                audioEnhancement: .dialogueLift,
                shapingMaxChannels: nil,
                isBinauralActive: false,
                hasObjectAudioActivity: false
            ),
            "7.1.4 Atmos"
        )
        XCTAssertEqual(
            PlayerQoSReporter.audioFormatSummary(
                speakerLayoutOverride: .auto,
                configuredLayout: "7.1.4",
                isAtmos: true,
                isDTSX: false,
                codec: "truehd",
                profile: nil,
                channelLayout: "7.1",
                audioDelivery: .bridged,
                audioEnhancement: .dialogueLift,
                shapingMaxChannels: 6,
                isBinauralActive: false,
                hasObjectAudioActivity: false
            ),
            "LPCM 7.1"
        )
        XCTAssertEqual(
            PlayerQoSReporter.audioFormatSummary(
                speakerLayoutOverride: .auto,
                configuredLayout: "7.1.4",
                isAtmos: true,
                isDTSX: false,
                codec: "truehd",
                profile: nil,
                channelLayout: "7.1",
                audioDelivery: .bridged,
                audioEnhancement: .dialogueLift,
                shapingMaxChannels: nil,
                isBinauralActive: true,
                hasObjectAudioActivity: false
            ),
            "LPCM 7.1"
        )

        // 3. completeEngineMount syncs engine chapters & applies audio shaping on mid-load binaural change
        let session = PlayerTestFixtures.makeMovieSession()
        h.vm.trackController.completeEngineMount(
            session: session,
            initialAudioDelayMs: 0,
            initialWirelessRoute: false,
            initialBinauralRoute: !PlayerAudioSessionCoordinator.currentRouteClassification().effectiveBinauralEnabled,
            trackIntent: nil
        )
        XCTAssertEqual(h.vm.trackController.engineChapters, h.engine.mediaChapters)
        XCTAssertTrue(h.transport.events.contains(where: { $0.hasPrefix("audioShaping(") }))

        // 4. Cancelling pending HDR base-layer switch restores dualLayerOverride
        h.comfort.dualLayerOverride = .auto
        h.vm.trackController.hdrBaseLayerPreSwitchOverride = .auto
        h.comfort.dualLayerOverride = .forceOff
        h.vm.trackController.hdrBaseLayerSwitchTask = Task {}
        _ = h.vm.trackController.takeAndCancelPendingHDRSwitchTask(clearPreSwitchOverride: true)
        XCTAssertEqual(h.comfort.dualLayerOverride, .auto)

        // 5. PlayerOSDCoordinator preserves series continuity state across SeriesFlowOverlays unmount/remount
        let coordinator = PlayerOSDCoordinator()
        coordinator.syncSeriesSessionChangeIfNeeded(sessionID: "s1")
        coordinator.handledResumeSessionID = "s1"
        coordinator.dismissedStingerChapterIDs.insert("pc-1")
        var countdown = coordinator.loadSeriesCountdownState(for: "s1")
        countdown.beginIfNeeded(autoPlayEnabled: true, startSeconds: 4)
        coordinator.saveSeriesCountdownState(countdown, for: "s1")
        coordinator.syncSeriesSessionChangeIfNeeded(sessionID: "s1")
        XCTAssertEqual(coordinator.handledResumeSessionID, "s1")
        XCTAssertEqual(coordinator.dismissedStingerChapterIDs, ["pc-1"])
        XCTAssertEqual(coordinator.loadSeriesCountdownState(for: "s1").remainingSeconds, 4)
        coordinator.syncSeriesSessionChangeIfNeeded(sessionID: "s2")
        XCTAssertNil(coordinator.handledResumeSessionID)
        XCTAssertTrue(coordinator.dismissedStingerChapterIDs.isEmpty)
        XCTAssertNil(coordinator.loadSeriesCountdownState(for: "s2").remainingSeconds)
    }

    @MainActor
    func testPlayerCurtainScrubberBucketsDrawersNextEpisodeOutlineAndHUDFormatting() throws {
        // Opaque OLED curtain & bottom bar overlay visibility policies
        try assertRGB(PlayerCurtainBackdropView.opaqueCinemaBlack, r: 5, g: 4, b: 3)
        XCTAssertEqual(PlayerCurtainBackdropView.backdropBaseOpacity, 1.0, accuracy: 0.001)
        XCTAssertFalse(PlayerBottomBarView.shouldHideHeaderForOverlay(isScrubbing: false, activeQuickPanel: nil))
        XCTAssertTrue(PlayerBottomBarView.shouldHideHeaderForOverlay(isScrubbing: true, activeQuickPanel: nil))
        XCTAssertFalse(PlayerBottomBarView.shouldSuppressFloatingNextPill(activeSeriesOverlay: .none))
        XCTAssertFalse(PlayerBottomBarView.shouldSuppressFloatingNextPill(activeSeriesOverlay: .skipPrompt))
        XCTAssertTrue(PlayerBottomBarView.shouldSuppressFloatingNextPill(activeSeriesOverlay: .nextEpisodeCard))
        XCTAssertTrue(PlayerBottomBarView.shouldShowEndsAtLabel(activeQuickPanel: nil))
        XCTAssertFalse(PlayerBottomBarView.shouldShowEndsAtLabel(activeQuickPanel: .subtitles))
        XCTAssertTrue(PlayerBottomBarView.showsActiveIndicatorDot(for: .subtitles, isOpenPopover: true, hasActiveSubtitle: true, hasCustomAudioAdjustment: false))
        XCTAssertFalse(PlayerBottomBarView.showsActiveIndicatorDot(for: .subtitles, isOpenPopover: true, hasActiveSubtitle: false, hasCustomAudioAdjustment: false))
        try assertRGB(LunaPillButton.resolveRestingFill(isSelected: true, emphasizedSelection: true, prominence: .glassPill), r: 54, g: 41, b: 28)

        // Drawer geometry, labels & resume header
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
        XCTAssertEqual(PlayerQuickPanelView.upscaleRowTitle(for: .off), "Av")
        XCTAssertEqual(PlayerQuickPanelView.upscaleRowTitle(for: .auto), "Automatisk")
        XCTAssertEqual(PlayerQuickPanelView.upscaleRowTitle(for: .animeLineArt), "Animasjon")
        XCTAssertEqual(PlayerQuickPanelView.sourceHeaderResumeLabel(currentSeconds: 1122), "Fortsetter ved 18:42")
        XCTAssertNil(PlayerQuickPanelView.sourceHeaderResumeLabel(currentSeconds: 0))
        XCTAssertTrue(PlayerQuickPanelView.hdr10SwitchRowShowsChevron)

        // Scrubber delta track, 10 s finish-time bucketing & focus knob sizing
        let scrubState = PlayerScrubState()
        scrubState.targetSeconds = 121
        XCTAssertEqual(scrubState.bucketedFinishSeconds, 121)
        scrubState.targetSeconds = 125
        XCTAssertEqual(scrubState.bucketedFinishSeconds, 121)
        scrubState.targetSeconds = 130
        XCTAssertEqual(scrubState.bucketedFinishSeconds, 130)

        XCTAssertEqual(TimelineScrubberLeafView.scrubDeltaFillOpacity, 0.42, accuracy: 0.001)
        let fwd = TimelineScrubberLeafView.scrubTrackSegments(originRatio: 0.35, targetRatio: 0.67)
        XCTAssertEqual(fwd.solidEndRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(fwd.deltaStartRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(fwd.deltaEndRatio, 0.67, accuracy: 0.001)
        let back = TimelineScrubberLeafView.scrubTrackSegments(originRatio: 0.67, targetRatio: 0.35)
        XCTAssertEqual(back.solidEndRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(back.deltaStartRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(back.deltaEndRatio, 0.67, accuracy: 0.001)
        XCTAssertEqual(TimelineScrubberLeafView.barHeight(isScrubbing: false, isTimelineFocused: true), 6.0, accuracy: 0.01)
        XCTAssertLessThan(TimelineScrubberLeafView.barHeight(isScrubbing: false, isTimelineFocused: false), TimelineScrubberLeafView.barHeight(isScrubbing: false, isTimelineFocused: true))
        XCTAssertTrue(TimelineScrubberLeafView.showsKnobFocusHalo(isScrubbing: false, isTimelineFocused: true))
        XCTAssertFalse(TimelineScrubberLeafView.showsKnobFocusHalo(isScrubbing: false, isTimelineFocused: false))
        XCTAssertGreaterThan(ScrubPreviewBubbleView.thumbnailInnerBorderWidth, 0)

        // Kveldslys outline width scaling
        let p100 = try XCTUnwrap(SubtitleOverlayView.makePlainStyledPair("Test", pointSize: 42, preset: .white100, rangeMode: .hdr10, applyOutline: true).outline)
        let p50 = try XCTUnwrap(SubtitleOverlayView.makePlainStyledPair("Test", pointSize: 42, preset: .soft50, rangeMode: .hdr10, applyOutline: true).outline)
        let w100 = (p100.attribute(.strokeWidth, at: 0, effectiveRange: nil) as? NSNumber)?.doubleValue ?? 0
        let w50 = (p50.attribute(.strokeWidth, at: 0, effectiveRange: nil) as? NSNumber)?.doubleValue ?? 0
        XCTAssertGreaterThan(w100, w50)

        // Balanced 2-column Next Episode card geometry
        let nextEp = TvNextEpisodeSummary(itemId: "episode:test:5", season: 2, episode: 5, title: "Eksempel", stillUrl: "/preview-art/teal-backdrop.png", runtimeSeconds: 2880)
        XCTAssertEqual(SeriesNextEpisodeCardView.headerMetadataLabel(for: nextEp), "Neste episode\u{00A0}· S2 E5\u{00A0}· 48 min")
        struct NextCardHost: View {
            let nextEp: TvNextEpisodeSummary
            @FocusState var prompt: SeriesPromptControl?
            var body: some View {
                SeriesNextEpisodeCardView(next: nextEp, seriesTitle: "Testserie", client: nil, autoPlayEnabled: true, remainingCountdownSeconds: 7, focusBinding: $prompt, onPlayNow: {}, onDismiss: {})
            }
        }
        let nextFit = UIHostingController(rootView: NextCardHost(nextEp: nextEp)).sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(nextFit.width, 672, accuracy: 1.0)
        XCTAssertLessThanOrEqual(nextFit.height, 200)

        // NerdHUD formatting via LunaByteFormatter MiB helper
        XCTAssertEqual(NerdHUDView.formatBitrateSummary(instantMbps: nil, averageMbps: nil), "Måler…")
        XCTAssertEqual(NerdHUDView.formatBitrateSummary(instantMbps: 42.5, averageMbps: 38.0), "42,5 Mbps (snitt 38,0 Mbps)")
        XCTAssertEqual(NerdHUDView.formatBufferAndNetworkSummary(throughputMbps: nil, forwardBufferSeconds: 0, readerWindowAheadBytes: nil, sessionCacheForwardBytes: 0), "Måler…")
        XCTAssertEqual(NerdHUDView.formatBufferAndNetworkSummary(throughputMbps: 120, forwardBufferSeconds: 12.5, readerWindowAheadBytes: 2_621_440, sessionCacheForwardBytes: 0), "120 Mbps · 12,5 s buffer · +2,5 MiB vindu")
        XCTAssertEqual(NerdHUDView.formatSessionCacheBytes(2_621_440), "+2,5 MiB RAM-buffer")
        XCTAssertEqual(NerdHUDView.formatEditionAndMemorySummary(tierLabel: "På NVMe", rssMb: nil, sessionCacheLabel: nil), "På NVMe")
        XCTAssertEqual(NerdHUDView.formatEditionAndMemorySummary(tierLabel: "På NVMe", rssMb: 412, sessionCacheLabel: "+2,5 MiB RAM-buffer"), "På NVMe · 412 MB RAM · +2,5 MiB RAM-buffer")
    }
}
