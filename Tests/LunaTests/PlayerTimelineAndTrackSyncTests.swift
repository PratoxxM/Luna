import AetherBridge
import CoreGraphics
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class PlayerTimelineAndTrackSyncTests: XCTestCase {
    // MARK: - Scrub Commit Ordering, Paused Commit, Ring-Hold & OSD OLED Rest

    @MainActor
    func testTouchScrubCommitOrderingPausedScrubRingHoldAndOSDOledRest() async throws {
        let h = try PlayerVMTestHarness(
            hostPrefix: "scrub", scopePrefix: "luna.test.scrub",
            configured: false, bindOnInit: true,
            transportState: .paused, transportPhase: .paused
        )
        defer { h.cleanup() }
        let engine = h.engine
        let comfort = h.comfort
        let transport = h.transport

        let log = TestLockedBox<[String]>([])
        let seekGate = TestStepGate()
        transport.onSeek = { target, _ in await seekGate.wait(label: "seek(\(Int(target)))", log: log) }
        transport.onPlay = { log.withLock { $0.append("play") } }

        let vm = h.vm
        vm.isResolving = false
        vm.durationSeconds = 3600

        vm.beginTouchScrub()
        vm.stepTouchScrub(by: 42)
        vm.commitTouchScrub()
        await seekGate.waitUntilStarted()
        let task1 = vm.scrubCommitTask
        await seekGate.finish()
        await task1?.value
        XCTAssertEqual(log.withLock { $0 }, ["seek(42)_start", "seek(42)_end", "play"])

        // TogglePlayPause while seek is in flight cancels commit before play
        log.withLock { $0.removeAll() }
        await seekGate.reset()
        transport.state = .paused; transport.playbackPhase = .paused; transport.currentTime = 0
        vm.beginTouchScrub()
        vm.stepTouchScrub(by: 15)
        vm.commitTouchScrub()
        await seekGate.waitUntilStarted()
        let task2 = vm.scrubCommitTask
        vm.togglePlayPause()
        await seekGate.finish()
        await task2?.value
        XCTAssertEqual(log.withLock { $0 }, ["seek(15)_start", "seek(15)_end"])
        vm.teardownAndStop()

        // Chapter seek, paused scrub commit via Down, ring-hold fast seek & OSD OLED rest
        let seeks = TestLockedBox<[(Double, Bool)]>([])
        let t2 = MockPlayerTransport(state: .playing, playbackPhase: .playing, currentTime: 100)
        t2.onSeek = { pos, exact in seeks.withLock { $0.append((pos, exact)) } }
        let vm2 = PlayerViewModel(engine: engine, comfort: comfort, transport: t2)
        vm2.isResolving = false
        vm2.hasFirstFrameReadyForDisplay = true
        vm2.playbackPhase = .playing
        vm2.durationSeconds = 3600

        vm2.coalesceRelativeSeek(delta: 30)
        vm2.seekToChapter(PlaybackChapter(id: "ch-2", index: 1, title: "Act II", startSeconds: 320, endSeconds: 480, kind: .chapter))
        XCTAssertNil(vm2.scrubController.coalescedSeekTask)
        await vm2.scrubController.chapterSeekTask?.value
        XCTAssertEqual(seeks.withLock { $0 }.first?.0, 320)
        XCTAssertEqual(seeks.withLock { $0 }.first?.1, true)

        t2.pause(); t2.currentTime = 120; vm2.playbackPhase = .paused
        vm2.beginTouchScrub()
        vm2.updateTouchScrub(deltaSeconds: 185)
        vm2.commitTouchScrubPaused()
        await vm2.scrubCommitTask?.value
        XCTAssertEqual(t2.state, .paused)
        XCTAssertEqual(seeks.withLock { $0 }.last?.0 ?? -1, 305, accuracy: 0.01)

        t2.state = .playing; t2.playbackPhase = .playing; vm2.playbackPhase = .playing
        vm2.beginRingHoldScrub(direction: 1)
        XCTAssertEqual(t2.state, .paused)
        vm2.updateTouchScrub(deltaSeconds: 420)
        vm2.endRingHoldScrub(cancelled: false)
        await vm2.scrubCommitTask?.value
        XCTAssertEqual(t2.state, .playing)
        XCTAssertEqual(seeks.withLock { $0 }.last?.1, false)

        let compositor = ScrubPreviewBubbleView(
            targetSeconds: 10_110, originSeconds: 5_590, chapterTitle: "Kapittel 4",
            previewImage: nil, drawsInCompositorView: true, onMountCompositorView: { _ in }
        )
        XCTAssertTrue(compositor.hasVisualFrame)
        XCTAssertEqual(compositor.preferredWidth, 284)
        XCTAssertEqual(ScrubPreviewBubbleView.compactWidth, 252)

        let osd = PlayerOSDCoordinator()
        osd.revealBottomBarAndFocusQuickActions(target: .panel(.subtitles), viewModel: vm2)
        osd.handlePlayPauseCommand(viewModel: vm2)
        vm2.playbackPhase = .paused
        XCTAssertFalse(osd.isQuickActionsModeActive)
        osd.enterPausedIdleRest()
        XCTAssertTrue(osd.isPausedOSDResting && !osd.isBottomBarShown(viewModel: vm2))
        osd.revealBottomBarTemporarily(viewModel: vm2)
        XCTAssertFalse(osd.isPausedOSDResting)

        t2.currentTime = 1840
        vm2.beginTouchScrub()
        vm2.updateTouchScrub(deltaSeconds: 920)
        var didClose = false
        osd.handleExitCommand(viewModel: vm2) { didClose = true }
        XCTAssertFalse(didClose || vm2.isScrubbing)
        XCTAssertEqual(vm2.scrubState.targetSeconds, 1840, accuracy: 0.01)

        let touchView = TouchCaptureUIView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        touchView.applyCancelHoldNonce(osd.ringHoldCancelNonce)
        XCTAssertTrue(touchView.gestureRecognizer(UIPanGestureRecognizer(), shouldRecognizeSimultaneouslyWith: UIPanGestureRecognizer()))
        vm2.teardownAndStop()
    }

    // MARK: - Server Trickplay Fallback & Negative Spindown Caching

    @MainActor
    func testServerTrickplayFallbackBucketCachingAndArchiveSpindownProtection() async throws {
        let h = try PlayerVMTestHarness(
            hostPrefix: "trickplay", scopePrefix: "luna.v1.test.trickplay",
            currentTime: 100, transportState: .paused, transportPhase: .paused
        )
        let host = h.host
        defer { h.cleanup() }

        let jpegBytes = try PlayerTestFixtures.makeImageData(utType: "public.jpeg", width: 32, height: 18)
        let requestedBuckets = TestLockedBox<[String]>([])
        MockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let t = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "t" })?.value ?? ""
            if url.path.hasSuffix("/scrub-frame") {
                requestedBuckets.withLock { $0.append(t) }
                if t == "120" {
                    return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)), Data(#"{"ok":false,"code":"scrub_frame_unavailable","error":"Mangler bilde"}"#.utf8))
                }
                if t == "240" {
                    return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)), Data(#"{"ok":false,"code":"archive_spindown_protected","error":"Arkiv"}"#.utf8))
                }
                return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/jpeg"])), jpegBytes)
            }
            return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), Data(#"{"ok":true}"#.utf8))
        }

        let vm = h.vm
        vm.activeSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-tp-1", source: "infinidysk", tier: "vfs", declaredDurationSeconds: 7200
        )
        vm.isResolving = false
        vm.durationSeconds = 7200

        vm.beginTouchScrub()
        for _ in 0..<25 where vm.scrubState.previewImage == nil { try await Task.sleep(nanoseconds: 25_000_000) }
        XCTAssertNotNil(vm.scrubState.previewImage)
        XCTAssertEqual(requestedBuckets.withLock { $0 }, ["100"])

        vm.updateTouchScrub(deltaSeconds: 20)
        for _ in 0..<25 where requestedBuckets.withLock({ $0.count }) < 2 { try await Task.sleep(nanoseconds: 25_000_000) }
        try await Task.sleep(nanoseconds: 35_000_000)
        XCTAssertNil(vm.scrubState.previewImage)

        // Cached bucket 100 hits memory without re-requesting; 240 disables further archive scrub requests
        vm.updateTouchScrub(deltaSeconds: -18)
        for _ in 0..<15 where vm.scrubState.previewImage == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(requestedBuckets.withLock { $0 }, ["100", "120"])

        vm.updateTouchScrub(deltaSeconds: 138)
        for _ in 0..<25 where requestedBuckets.withLock({ $0.count }) < 3 { try await Task.sleep(nanoseconds: 25_000_000) }
        try await Task.sleep(nanoseconds: 35_000_000)
        vm.updateTouchScrub(deltaSeconds: 60)
        try await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(requestedBuckets.withLock { $0 }, ["100", "120", "240"])
        vm.cancelTouchScrub()
    }

    // MARK: - Stream Secret Ownership, Serialized Reloads & Embedded MKV Auto-Align

    @MainActor
    func testStreamSecretOwnershipDebouncedLiveReloadsAndSerializedReloadGuards() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "track-sync", scopePrefix: "luna.v1.test.tracksync")
        let host = h.host
        defer { h.cleanup() }

        let token = "stream_secret_ownership_1234"
        let extSub = TvExternalSubtitle(id: "ext-nob-1", url: "/api/tv/v2/subtitles/sess-secret-1/0/nob.srt", format: "srt", language: "nob", name: "Norsk", isDefault: true)
        let session = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-secret-1", streamToken: token, canClientPrewarmBytes: false,
            tracks: TvSessionTracks(externalSubtitles: [extSub]),
            preferDualLayerDolbyVision: true, foldsDolbyVisionFEL: true
        )
        let prepRespData = try JSONEncoder().encode(TvPrepareResponse(ok: true, prepareToken: "prep-secret-1", playbackSession: session))
        let resRespData = try JSONEncoder().encode(TvResolveStartResponse(ok: true, resolveId: "res-secret-1", playbackSession: session))

        MockURLProtocol.register(host: host) { request in
            let url = try XCTUnwrap(request.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/prepare" { return (resp, prepRespData) }
            if url.path == "/api/tv/v2/playback/resolve" { return (resp, resRespData) }
            if url.path.hasSuffix("/subtitles/auto-align") {
                return (resp, Data(#"{"ok":true,"sessionId":"sess-secret-1","applied":true,"mode":"reference_srt","offsetMs":-150,"subtitleDelayMs":-150,"subtitle":{"id":"ext-nob-1","url":"/api/tv/v2/subtitles/sess-secret-1/0/nob.srt","format":"srt","language":"nob","name":"Norsk","isDefault":true}}"#.utf8))
            }
            return (resp, Data(#"{"ok":true,"sessionId":"sess-secret-1","attached":true,"status":"attached","subtitle":{"id":"ext-nob-2","url":"/api/tv/v2/subtitles/sess-secret-1/1/nob.srt","format":"srt","language":"nob","name":"Norsk (Ny)"},"subtitleDelayMs":0}"#.utf8))
        }

        let client = h.client
        let spyPrewarmer = TrackTestSpyPrewarmer()
        let preResolve = DetailPreResolveController(prewarmer: spyPrewarmer)
        preResolve.schedule(targetItemId: session.item.itemId, title: session.item.title, seriesTitle: nil, startPos: 0, immediate: true, client: client)
        for _ in 0..<50 where !preResolve.isPreResolvedReady { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(spyPrewarmer.state.withLock { $0.registered }, [token])

        let handoff = preResolve.consumeHandoffForPlayback(itemId: session.item.itemId, startPosition: 0, client: client)
        XCTAssertTrue(handoff.preparedStreamSecretRegistered)

        let comfort = h.comfort
        let transport = h.transport
        transport.subtitleTrackDescriptors = [SmartTrackDescriptor(id: 10, name: "Norsk", codec: "srt", language: "nob", isExternal: true)]
        let vm = h.vm
        vm.sessionController.start(
            request: PlaybackLaunchRequest(
                itemId: session.item.itemId, title: session.item.title, startPositionSeconds: 0,
                prepareToken: handoff.prepareToken, preparedSession: handoff.preparedSession,
                preparedStreamSecretRegistered: handoff.preparedStreamSecretRegistered
            ),
            client: client
        )
        await vm.sessionController.resolveTask?.value
        XCTAssertEqual(vm.sessionController.registeredStreamToken, token)

        // Rapid live toggles coalesce into 1 reload preserving externalSubtitles; HDR10 reload error rolls back dualLayerOverride
        vm.trackController.activeSubtitleTrackIndex = 10
        vm.trackController.setMetalFXModeLive(.off)
        vm.trackController.setSpeakerLayoutLive(.atmos512)
        try? await Task.sleep(nanoseconds: 240_000_000)
        XCTAssertEqual(transport.reloadCallCount, 1)
        XCTAssertEqual(transport.lastReloadedOptions?.upscalesFullHDVideo, false)
        XCTAssertNil(transport.lastReloadedOptions?.ewaLanczos)
        XCTAssertEqual(transport.lastReloadedOptions?.objectAudioRendering, .render(.l512))
        XCTAssertEqual(transport.lastReloadedOptions?.externalSubtitles.count, 1)

        // AE#1141: Refused native subtitle selection resyncs activeSubtitleTrackIndex and shows banner
        vm.trackController.handleNativeSubtitleSelectionState(.refused(ordinal: 0))
        XCTAssertNil(vm.trackController.activeSubtitleTrackIndex)
        XCTAssertEqual(vm.qosReporter.transientBannerMessage, "Kunne ikke aktivere valgt undertekstspor.")

        comfort.dualLayerOverride = .auto
        vm.videoFormat = .dolbyVision
        vm.qosReporter.sourceDVProfile = 7
        vm.qosReporter.recordDolbyVisionTelemetrySample(droppedFrameCount: 30)
        transport.onReloadAtCurrentPosition = { _ in throw LunaCoreError.serverMessage(500, "Reload feilet") }
        await vm.trackController.performSwitchToHDR10BaseLayer()
        XCTAssertEqual(comfort.dualLayerOverride, .auto)
        XCTAssertEqual(vm.qosReporter.transientBannerMessage, "Reload feilet")

        vm.sessionController.teardownAndStop()
        XCTAssertNil(vm.sessionController.registeredStreamToken)

        // Serialized async reloads: searchAndAttach superseded by autoAlign never deadlocks or overlaps
        let serialTransport = AsyncCancellingReloadTransport()
        let serialVM = PlayerViewModel(
            engine: h.engine, comfort: comfort, transport: serialTransport,
            preferenceStore: h.prefStore, bindOnInit: false
        )
        serialVM.activeClient = client; serialVM.activeSession = session; serialVM.isResolving = false
        serialVM.trackController.activeAudioTrackIndex = 0; serialVM.trackController.activeSubtitleTrackIndex = 10
        serialVM.trackController.searchAndAttachSubtitles()
        await serialTransport.waitUntilFirstReloadStarts()
        serialVM.trackController.autoAlignActiveSubtitle()
        await serialVM.trackController.subtitleActionTask?.value
        XCTAssertEqual(serialTransport.maxConcurrentReloads, 1)
        XCTAssertEqual(serialVM.trackController.subtitleDelayMs, -150)
        XCTAssertFalse(serialVM.trackController.isSearchingSubtitles || serialVM.trackController.isAutoAligningSubtitles)
    }

    @MainActor
    func testEmbeddedMKVSubtitleAutoAlignAndBitmapErrorMapping() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "embalign", scopePrefix: "luna.v1.test.embalign")
        let host = h.host
        defer { h.cleanup() }

        let capturedBodies = TestLockedBox<[Data]>([])
        let modeBox = TestLockedBox("success")
        MockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path.hasSuffix("/subtitles/auto-align") {
                capturedBodies.withLock { $0.append(MockURLProtocol.bodyData(for: req)) }
                switch modeBox.withLock({ $0 }) {
                case "bitmap":
                    return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 422, httpVersion: nil, headerFields: nil)), Data(#"{"ok":false,"code":"bitmap_subtitle_not_supported","error":"Bitmap"}"#.utf8))
                case "unaligned":
                    return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), Data(#"{"ok":true,"sessionId":"sess-emb-1","applied":false,"appliedToFile":false,"reason":"invalid_extracted_srt"}"#.utf8))
                default:
                    return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), Data(#"{"ok":true,"sessionId":"sess-emb-1","applied":true,"appliedToFile":false,"mode":"embedded_ffmpeg_silencedetect","offsetMs":950,"subtitleDelayMs":950,"embeddedTrack":{"streamIndex":2,"codec":"subrip","language":"nob"}}"#.utf8))
                }
            }
            return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)), Data(#"{"ok":true}"#.utf8))
        }

        let transport = h.transport
        transport.subtitleTrackDescriptors = [
            SmartTrackDescriptor(id: 0, name: "Norsk (MKV)", codec: "subrip", language: "nob", isExternal: false),
            SmartTrackDescriptor(id: 1, name: "English PGS", codec: "hdmv_pgs_subtitle", language: "eng", isExternal: false),
        ]
        transport.activeSubtitleTrackIndex = 0

        let prefStore = h.prefStore
        let vm = h.vm
        vm.activeSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-emb-1", candidateId: "cand-vfs-1", source: "infinidysk", tier: "vfs",
            tracks: TvSessionTracks(embeddedSubtitles: [
                TvSessionEmbeddedSubtitleTrack(streamIndex: 2, codec: "subrip", language: "nob", displayTitle: "Norsk (MKV)"),
                TvSessionEmbeddedSubtitleTrack(streamIndex: 3, codec: "hdmv_pgs_subtitle", language: "eng", displayTitle: "English PGS"),
            ])
        )
        vm.trackController.activeSubtitleTrackIndex = 0

        let aligned = await vm.trackController.performAutoAlignActiveSubtitle()
        XCTAssertTrue(aligned)
        XCTAssertEqual(transport.reloadCallCount, 0)
        XCTAssertEqual(vm.trackController.subtitleDelayMs, 950)
        XCTAssertEqual(prefStore.subtitleDelayMs(forCandidateId: "cand-vfs-1"), 950)
        let body0 = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(capturedBodies.withLock { $0.first })) as? [String: Any])
        XCTAssertNil(body0["subtitleId"])
        XCTAssertEqual(body0["trackIndex"] as? Int, 2)
        XCTAssertEqual(body0["applyToFile"] as? Bool, false)

        modeBox.withLock { $0 = "unaligned" }
        let unaligned = await vm.trackController.performAutoAlignActiveSubtitle()
        XCTAssertFalse(unaligned)
        XCTAssertEqual(vm.trackController.subtitleActionStatusMessage, "Kunne ikke lese innebygd undertekst")

        modeBox.withLock { $0 = "bitmap" }
        vm.trackController.activeSubtitleTrackIndex = 1
        let bitmap = await vm.trackController.performAutoAlignActiveSubtitle()
        XCTAssertFalse(bitmap)
        XCTAssertEqual(vm.trackController.subtitleActionStatusMessage, "Bildebaserte undertekster (PGS/DVD/DVB) støttes ikke for auto-synk")
    }

    // MARK: - Surgical Seek Serialization, Clamping, Delay Reset 0 & HDR Subtitle Calibration

    @MainActor
    func testSurgicalSeekSerializationClampDelayResetZeroAndHDRSubtitleCalibration() async throws {
        let h = try PlayerVMTestHarness(
            hostPrefix: "surgicalseek", scopePrefix: "luna.v1.test.surgicalseek",
            currentTime: 120, configured: false
        )
        defer { h.cleanup() }

        let seekGate = TestStepGate()
        let seekLog = TestLockedBox<[String]>([])
        let transport = h.transport
        transport.onSeek = { target, _ in
            await seekGate.wait(label: "seek(\(Int((target * 10).rounded())))", log: seekLog)
        }

        let vm = h.vm
        vm.activeSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-seek-1")
        vm.isResolving = false
        vm.durationSeconds = 3600

        // 1. activeSeekTargetSeconds, seekGeneration, upper clamp (duration - 0.5) & post-seek delay sync
        vm.trackController.applyAndPersistSubtitleDelayMs(300)
        let gen0 = vm.seekGeneration
        vm.seekToPosition(5000, exact: true)
        await seekGate.waitUntilStarted()
        XCTAssertEqual(vm.seekGeneration, gen0 + 1)
        XCTAssertEqual(try XCTUnwrap(vm.activeSeekTargetSeconds), 3599.5, accuracy: 0.001)
        XCTAssertTrue(vm.scrubController.hasInFlightSeek)
        XCTAssertTrue(SubtitleOverlayView.shouldSuppressCueUpdate(activeTrackID: nil, sourceTime: 3599.5, activeSeekTargetSeconds: nil))
        XCTAssertTrue(SubtitleOverlayView.shouldSuppressCueUpdate(activeTrackID: 10, sourceTime: 120, activeSeekTargetSeconds: vm.activeSeekTargetSeconds))
        XCTAssertFalse(SubtitleOverlayView.shouldSuppressCueUpdate(activeTrackID: 10, sourceTime: 3599.5, activeSeekTargetSeconds: vm.activeSeekTargetSeconds))

        // Two-pass subtitle styling: positive stroke-only outline pass behind clean solid fill (no negative fillStroke seams)
        let outlinedPair = SubtitleOverlayView.makePlainStyledPair(
            "ekmnrbpg", pointSize: 48, preset: .warm75, rangeMode: .hdr10, applyOutline: true
        )
        let fillAttrs = outlinedPair.fill.attributes(at: 0, effectiveRange: nil)
        XCTAssertNil(fillAttrs[.strokeWidth])
        XCTAssertNil(fillAttrs[.strokeColor])
        XCTAssertNil(fillAttrs[.shadow])
        let outlineAttrs = try XCTUnwrap(outlinedPair.outline).attributes(at: 0, effectiveRange: nil)
        XCTAssertGreaterThan((outlineAttrs[.strokeWidth] as? NSNumber)?.doubleValue ?? 0, 0)
        XCTAssertNotNil(outlineAttrs[.strokeColor])
        XCTAssertNotNil(outlineAttrs[.shadow])
        XCTAssertEqual(outlineAttrs[.foregroundColor] as? UIColor, .clear)
        let boxedPair = SubtitleOverlayView.makePlainStyledPair(
            "ekmnrbpg", pointSize: 48, preset: .warm75, rangeMode: .hdr10, applyOutline: false
        )
        XCTAssertNil(boxedPair.outline)
        XCTAssertNil(boxedPair.fill.attributes(at: 0, effectiveRange: nil)[.strokeWidth])

        await seekGate.finish()
        await vm.scrubController.chapterSeekTask?.value
        XCTAssertNil(vm.activeSeekTargetSeconds)
        XCTAssertFalse(vm.scrubController.hasInFlightSeek)
        XCTAssertEqual(try XCTUnwrap(transport.lastSubtitleDelaySeconds), 0.3, accuracy: 0.0001)

        // 2. Delay reset to 0 syncs deterministically after seek & live reload (no != 0 guard)
        vm.trackController.resetSubtitleDelay()
        XCTAssertEqual(try XCTUnwrap(transport.lastSubtitleDelaySeconds), 0.0, accuracy: 0.0001)
        XCTAssertEqual(SubtitleOverlayView.effectiveSubtitleTime(sourceTime: 45.0, subtitleDelaySeconds: 0.0), 45.0, accuracy: 0.0001)
        transport.setSoftwareSubtitleDelay(0.9)
        await seekGate.reset()
        vm.seekToPosition(100, exact: false)
        await seekGate.waitUntilStarted()
        await seekGate.finish()
        await vm.scrubController.chapterSeekTask?.value
        XCTAssertEqual(try XCTUnwrap(transport.lastSubtitleDelaySeconds), 0.0, accuracy: 0.0001)
        transport.setSoftwareSubtitleDelay(0.9)
        await vm.trackController.performLiveEngineOptionsReload()
        XCTAssertEqual(try XCTUnwrap(transport.lastSubtitleDelaySeconds), 0.0, accuracy: 0.0001)

        // 3. Competing coalesceRelativeSeek cancelled by seekToPosition
        transport.onSeek = nil
        vm.coalesceRelativeSeek(delta: 20)
        XCTAssertNotNil(vm.scrubController.coalescedSeekTask)
        vm.seekToPosition(600, exact: true)
        XCTAssertNil(vm.scrubController.coalescedSeekTask)
        await vm.scrubController.chapterSeekTask?.value
        XCTAssertEqual(transport.currentTime, 600, accuracy: 0.01)

        // 3b. Coalesced seek interrupting an in-flight seek preserves activeSeekTargetSeconds
        //     when the cancelled prior task resumes before the 150 ms debounce fires.
        await seekGate.reset()
        transport.onSeek = { target, _ in
            await seekGate.wait(label: "interrupt(\(Int(target)))", log: seekLog)
        }
        vm.seekToPosition(700, exact: true)
        await seekGate.waitUntilStarted()
        vm.coalesceRelativeSeek(delta: 30)
        XCTAssertNil(vm.scrubController.chapterSeekTask)
        XCTAssertEqual(try XCTUnwrap(vm.activeSeekTargetSeconds), 730, accuracy: 0.01)
        transport.onSeek = nil
        await seekGate.finish()
        await Task.yield()
        XCTAssertEqual(try XCTUnwrap(vm.activeSeekTargetSeconds), 730, accuracy: 0.01)
        XCTAssertTrue(vm.scrubController.hasInFlightSeek)
        for _ in 0..<40 where vm.activeSeekTargetSeconds != nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNil(vm.activeSeekTargetSeconds)
        XCTAssertEqual(transport.currentTime, 730, accuracy: 0.01)

        // 3c. coalescedSeekTask early-return cleanup & restore background/foreground cancelAllSeekTasks
        vm.coalesceRelativeSeek(delta: 20)
        vm.isResolving = true
        await vm.scrubController.coalescedSeekTask?.value
        XCTAssertNil(vm.scrubController.coalescedSeekTask)
        XCTAssertNil(vm.activeSeekTargetSeconds)
        XCTAssertNil(vm.coalescedSeekPreviewTarget)
        XCTAssertEqual(vm.coalescedSeekDelta, 0, accuracy: 0.001)
        XCTAssertFalse(vm.scrubController.hasInFlightSeek)
        vm.isResolving = false

        vm.coalesceRelativeSeek(delta: 20)
        XCTAssertNotNil(vm.scrubController.coalescedSeekTask)
        vm.restoreController.handleScenePhaseChange(.background)
        XCTAssertNil(vm.scrubController.coalescedSeekTask)
        XCTAssertNil(vm.activeSeekTargetSeconds)
        XCTAssertFalse(vm.scrubController.hasInFlightSeek)

        vm.restoreController.isForegroundActive = true
        transport.needsForegroundVideoRestore = true
        vm.coalesceRelativeSeek(delta: 15)
        XCTAssertNotNil(vm.scrubController.coalescedSeekTask)
        vm.restoreController.attemptForegroundRecoveryIfNeeded()
        XCTAssertNil(vm.scrubController.coalescedSeekTask)
        XCTAssertNil(vm.activeSeekTargetSeconds)
        vm.restoreController.cancelTasks()

        // 4. SubtitleDynamicRangeMode video-format mapping
        XCTAssertEqual(SubtitleDynamicRangeMode(videoFormat: .sdr), .sdr)
        XCTAssertEqual(SubtitleDynamicRangeMode(videoFormat: .hdr10Plus), .hdr10)
        XCTAssertEqual(SubtitleDynamicRangeMode(videoFormat: .hlg), .hdr10)
        XCTAssertEqual(SubtitleDynamicRangeMode(videoFormat: .dolbyVision), .dolbyVision)
    }

    // MARK: - Subtitle Delay Reset-to-0 Sync & Already-Switched Reload Dedup

    @MainActor
    func testSubtitleDelayResetSyncAndAlreadySwitchedReloadDedup() async throws {
        let h = try PlayerVMTestHarness(
            hostPrefix: "subsync-switch", scopePrefix: "luna.v1.test.subsync",
            currentTime: 100, configured: false
        )
        let host = h.host
        let transport = h.transport
        let vm = h.vm
        defer { vm.cancelAllSessionTasks(); h.cleanup() }

        let initialSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-sub-1", streamToken: "tok-1-secret-1234",
            streamURL: "/api/tv/v2/stream/sess-sub-1/tok-1/movie.mkv", candidateId: "cand-1"
        )
        let switchedSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-sub-1", streamToken: "tok-2-secret-1234",
            streamURL: "/api/tv/v2/stream/sess-sub-1/tok-2/rev-aaaa1111__movie.mkv", candidateId: "cand-2"
        )
        let switchPayload = try JSONSerialization.data(withJSONObject: [
            "ok": true, "switched": false, "alreadySwitched": true,
            "playbackSession": try PlayerTestFixtures.sessionJSONObject(switchedSession),
        ])
        let hbBodies = TestLockedBox<[Data]>([])
        MockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let okResp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/tv/v2/playback/heartbeat" {
                hbBodies.withLock { $0.append(MockURLProtocol.bodyData(for: req)) }
                return (okResp, Data(#"{"ok":true,"state":"playing"}"#.utf8))
            }
            return url.path == "/api/tv/v2/playback/sess-sub-1/switch" ? (okResp, switchPayload) : (okResp, Data(#"{"ok":true,"state":"playing"}"#.utf8))
        }

        vm.activeSession = initialSession; vm.isResolving = false
        vm.qosReporter.playbackPhase = .playing; vm.qosReporter.seedServerSubtitleDelayMs(0)
        vm.qosReporter.subtitleDelaySyncDebounceNs = 5_000_000

        // 1. Subtitle delay diverging from 0 syncs +400, reset to 0 explicitly sends 0, follow-up omits key
        vm.trackController.adjustSubtitleDelay(byMs: 400); await vm.qosReporter.subtitleDelaySyncTask?.value
        vm.trackController.resetSubtitleDelay(); await vm.qosReporter.subtitleDelaySyncTask?.value
        _ = await vm.qosReporter.sendHeartbeatOnce(overrideState: nil)
        let hbJSONs = try hbBodies.withLock { $0 }.map { try XCTUnwrap(try JSONSerialization.jsonObject(with: $0) as? [String: Any]) }
        XCTAssertEqual(hbJSONs.count, 3)
        XCTAssertEqual(hbJSONs[0]["subtitleDelayMs"] as? Int, 400)
        XCTAssertTrue(hbJSONs[1].keys.contains("subtitleDelayMs") && (hbJSONs[1]["subtitleDelayMs"] as? Int) == 0)
        XCTAssertFalse(hbJSONs[2].keys.contains("subtitleDelayMs"))

        // 2. alreadySwitched failover refunds automaticAttemptCount & duplicate reload_switched_stream is skipped
        vm.sessionController.handleObservedPlaybackPhaseChange(.error("HTTP 503 Service Unavailable"), errorInfo: nil)
        await vm.sessionController.failoverTask?.value
        XCTAssertEqual(vm.activeSession?.selectedCandidate.candidateId, "cand-2")
        XCTAssertEqual(vm.activeSession?.stream.url, switchedSession.stream.url)
        XCTAssertEqual(vm.sessionController.failoverPolicy.automaticAttemptCount, 0)

        let loadsBefore = transport.events.filter { $0.hasPrefix("loadStream") }.count
        await vm.remoteCommandHandler.handleRemoteCommand(TvPendingCommand(type: "reload_switched_stream", playbackSession: switchedSession), expectedSessionId: vm.activeSession?.sessionId, client: h.client, currentPosition: 100, alreadyClaimed: false)
        await vm.sessionController.switchSourceTask?.value
        XCTAssertNil(vm.remoteCommandToastMessage)
        XCTAssertEqual(transport.events.filter { $0.hasPrefix("loadStream") }.count, loadsBefore)

        let newerRevSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-sub-1", streamToken: "tok-2-secret-1234",
            streamURL: "/api/tv/v2/stream/sess-sub-1/tok-2/rev-bbbb2222__movie.mkv", candidateId: "cand-2"
        )
        await vm.remoteCommandHandler.handleRemoteCommand(TvPendingCommand(type: "reload_switched_stream", playbackSession: newerRevSession), expectedSessionId: vm.activeSession?.sessionId, client: h.client, currentPosition: 100, alreadyClaimed: false)
        await vm.sessionController.switchSourceTask?.value
        XCTAssertEqual(vm.remoteCommandToastMessage, "Byttet utgave fra iPhone")
        XCTAssertEqual(vm.activeSession?.stream.url, newerRevSession.stream.url)
        XCTAssertEqual(transport.events.filter { $0.hasPrefix("loadStream") }.count, loadsBefore + 1)
    }

    @MainActor
    func testPreloadAudioStreamColdStartFailoverAndPausedLiveReloads() async throws {
        let h = try PlayerVMTestHarness(hostPrefix: "sprint1", scopePrefix: "luna.v1.test.sprint1", currentTime: 222)
        defer { h.cleanup() }
        let vm = h.vm, transport = h.transport, comfort = h.comfort, host = h.host
        comfort.smartNordicSubtitleRule = true
        vm.sessionController.coldStartRetryBackoffOverrideNanoseconds = 0

        let probedSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-p1", originalLanguage: "ja", candidateId: "cand-1", startPositionSeconds: 321,
            tracks: TvSessionTracks(probeConfidence: "cached_ffprobe", audio: [
                TvSessionAudioTrack(streamIndex: 0, codec: "aac", channels: 2, language: "eng", displayTitle: "English", isDefault: true),
                TvSessionAudioTrack(streamIndex: 2, codec: "truehd", profile: "TrueHD Atmos", spatialFormat: "DolbyAtmos", channels: 8, language: "jpn", displayTitle: "Japanese Atmos"),
            ])
        )
        let backupSession = PlayerTestFixtures.makeMovieSession(sessionId: "sess-p1", candidateId: "cand-2", startPositionSeconds: 321)
        let backup3Session = PlayerTestFixtures.makeMovieSession(sessionId: "sess-p1", candidateId: "cand-3", startPositionSeconds: 321)
        let syntheticSession = PlayerTestFixtures.makeMovieSession(
            sessionId: "sess-syn", originalLanguage: "ja", candidateId: "cand-syn",
            tracks: TvSessionTracks(probeConfidence: "release_parser", audio: probedSession.tracks?.audio)
        )
        let switchIdx = TestLockedBox(0), switchCalls = TestLockedBox(0), modeBox = TestLockedBox("probed")
        let p1Data = try PlayerTestFixtures.sessionPayload(probedSession, status: "ready", resolveId: "r-p1")
        let synData = try PlayerTestFixtures.sessionPayload(syntheticSession, status: "ready", resolveId: "r-syn")
        let b2Data = try PlayerTestFixtures.sessionPayload(backupSession)
        let b3Data = try PlayerTestFixtures.sessionPayload(backup3Session)
        MockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            if url.path == "/api/tv/v2/playback/resolve" {
                return try MockURLProtocol.okResponse(url, modeBox.withLock { $0 } == "syn" ? synData : p1Data)
            }
            if url.path.hasSuffix("/switch") {
                switchCalls.withLock { $0 += 1 }
                let idx = switchIdx.withLock { let cur = $0; $0 += 1; return cur }
                return try MockURLProtocol.okResponse(url, idx == 0 ? b2Data : b3Data)
            }
            if url.path.hasSuffix("/subtitles/auto-align") {
                return try MockURLProtocol.okResponse(url, Data(#"{"ok":true,"sessionId":"sess-p1","applied":true,"offsetMs":-100,"subtitleDelayMs":-100,"subtitle":{"id":"ext-1","url":"/sub/1.srt","format":"srt","language":"nob","name":"Norsk"}}"#.utf8))
            }
            if url.path.hasSuffix("/subtitles/search-and-attach") {
                return try MockURLProtocol.okResponse(url, Data(#"{"ok":true,"sessionId":"sess-p1","attached":true,"status":"attached","subtitle":{"id":"ext-1","url":"/sub/1.srt","format":"srt","language":"nob","name":"Norsk"},"subtitleDelayMs":0}"#.utf8))
            }
            return try MockURLProtocol.okResponse(url, Data(#"{"ok":true,"state":"playing"}"#.utf8))
        }

        // 1. Preloaded audioSourceStreamIndex + frame-0 subtitle rule suppression during resolving / warm mount
        transport.audioTrackDescriptors = [PlaybackAudioTrackDescriptor(id: 0, name: "English", codec: "eac3", language: "eng", channels: 6)]
        transport.activeAudioTrackIndex = 0
        let sub9 = [TrackInfo(id: 9, name: "Norsk", codec: "srt", language: "nob", channels: 0, isDefault: false)]
        vm.handlePublishedSubtitleTracks(sub9)
        XCTAssertNil(transport.activeSubtitleTrackIndex)
        vm.isResolving = false
        vm.sessionController.isSpeculativeWarmMountInFlight = true
        vm.handlePublishedSubtitleTracks(sub9)
        XCTAssertNil(transport.activeSubtitleTrackIndex)
        vm.sessionController.isSpeculativeWarmMountInFlight = false
        vm.handlePublishedSubtitleTracks(sub9)
        XCTAssertEqual(transport.activeSubtitleTrackIndex, 9)
        transport.audioTrackDescriptors = []; transport.activeAudioTrackIndex = nil; transport.activeSubtitleTrackIndex = nil

        vm.start(request: PlaybackLaunchRequest(itemId: probedSession.item.itemId, title: probedSession.item.title, startPositionSeconds: 321), client: h.client)
        await vm.sessionController.resolveTask?.value
        XCTAssertEqual(transport.lastLoadedAudioSourceStreamIndex, 2)

        modeBox.withLock { $0 = "syn" }
        vm.start(request: PlaybackLaunchRequest(itemId: syntheticSession.item.itemId, title: syntheticSession.item.title), client: h.client)
        await vm.sessionController.resolveTask?.value
        XCTAssertNil(transport.lastLoadedAudioSourceStreamIndex)

        // 2. Cold-start failover on recoverable error + maxAutomaticRetries=0 in failover + candidateId opt-out
        modeBox.withLock { $0 = "probed" }
        var loadCalls = 0
        transport.onLoadStream = { _, _, _ in
            loadCalls += 1
            if loadCalls <= 2 { throw URLError(.timedOut) } // 2 retries for cand-1 -> cold failover to cand-2
        }
        vm.start(request: PlaybackLaunchRequest(itemId: probedSession.item.itemId, title: probedSession.item.title, startPositionSeconds: 321), client: h.client)
        await vm.sessionController.resolveTask?.value
        XCTAssertNil(vm.fatalError)
        XCTAssertEqual(vm.activeSession?.selectedCandidate.candidateId, "cand-2")
        XCTAssertEqual(try XCTUnwrap(transport.lastLoadedStartPosition), 321, accuracy: 0.5)
        XCTAssertEqual(loadCalls, 3)

        loadCalls = 0; switchIdx.withLock { $0 = 0 }; switchCalls.withLock { $0 = 0 }
        transport.onLoadStream = { _, _, _ in loadCalls += 1; throw URLError(.timedOut) }
        vm.start(request: PlaybackLaunchRequest(itemId: probedSession.item.itemId, title: probedSession.item.title, startPositionSeconds: 321), client: h.client)
        await vm.sessionController.resolveTask?.value
        XCTAssertNotNil(vm.fatalError)
        XCTAssertEqual(loadCalls, 4) // 2 attempts on cand-1 + 1 each on cand-2 & cand-3 (maxAutomaticRetries=0)

        loadCalls = 0; switchCalls.withLock { $0 = 0 }
        vm.start(request: PlaybackLaunchRequest(itemId: probedSession.item.itemId, title: probedSession.item.title, candidateId: "cand-1"), client: h.client)
        await vm.sessionController.resolveTask?.value
        XCTAssertNotNil(vm.fatalError)
        XCTAssertEqual(switchCalls.withLock { $0 }, 0)

        // 3. Paused live reloads preserve autoplay == false across all 5 actions; playing preserves true
        transport.onLoadStream = nil
        vm.activeSession = probedSession; vm.isResolving = false; vm.fatalError = nil
        transport.state = .paused; vm.qosReporter.playbackPhase = .paused
        transport.subtitleTrackDescriptors = [SmartTrackDescriptor(id: 10, name: "Norsk", codec: "srt", language: "nob", isExternal: true)]
        vm.trackController.activeSubtitleTrackIndex = 10
        vm.trackController.setMetalFXModeLive(.off)
        await vm.trackController.upscaleReloadTask?.value
        XCTAssertEqual(transport.lastReloadedOptions?.autoplay, false)
        vm.trackController.setSpeakerLayoutLive(.atmos512)
        await vm.trackController.upscaleReloadTask?.value
        XCTAssertEqual(transport.lastReloadedOptions?.autoplay, false)
        await vm.trackController.performSwitchToHDR10BaseLayer()
        XCTAssertEqual(transport.lastReloadedOptions?.autoplay, false)
        let didSearchSub = await vm.trackController.performSearchAndAttachSubtitles()
        XCTAssertTrue(didSearchSub)
        XCTAssertEqual(transport.lastReloadedOptions?.autoplay, false)
        let didAlignSub = await vm.trackController.performAutoAlignActiveSubtitle()
        XCTAssertTrue(didAlignSub)
        XCTAssertEqual(transport.lastReloadedOptions?.autoplay, false)

        transport.state = .playing; vm.qosReporter.playbackPhase = .playing
        comfort.dualLayerOverride = .auto
        await vm.trackController.performSwitchToHDR10BaseLayer()
        XCTAssertEqual(transport.lastReloadedOptions?.autoplay, true)
        vm.teardownAndStop()
    }
}
