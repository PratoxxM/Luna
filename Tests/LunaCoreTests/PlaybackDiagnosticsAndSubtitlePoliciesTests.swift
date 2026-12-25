import Foundation
import LunaEngineCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LunaCore

final class PlaybackDiagnosticsAndSubtitlePoliciesTests: XCTestCase {
    // MARK: - EmbeddedFontNamePolicy & SubtitleOCRPolicy

    func testEmbeddedFontNameAndSubtitleOCRPolicies() {
        XCTAssertTrue(EmbeddedFontNamePolicy.isSupportedFontAttachment(filename: "Font.TTF", mimeType: ""))
        XCTAssertTrue(EmbeddedFontNamePolicy.isSupportedFontAttachment(filename: "Custom.otf", mimeType: "application/octet-stream"))
        XCTAssertTrue(EmbeddedFontNamePolicy.isSupportedFontAttachment(filename: "CJK.ttc", mimeType: ""))
        XCTAssertTrue(EmbeddedFontNamePolicy.isSupportedFontAttachment(filename: "Open.otc", mimeType: ""))
        XCTAssertTrue(EmbeddedFontNamePolicy.isSupportedFontAttachment(filename: "blob", mimeType: "font/ttf; charset=utf-8"))
        XCTAssertFalse(EmbeddedFontNamePolicy.isSupportedFontAttachment(filename: "poster.png", mimeType: "image/png"))
        XCTAssertFalse(EmbeddedFontNamePolicy.isSupportedFontAttachment(filename: "", mimeType: ""))

        XCTAssertEqual(EmbeddedFontNamePolicy.preferredFontExtension(filename: "blob", mimeType: "font/otf"), "otf")
        XCTAssertEqual(EmbeddedFontNamePolicy.preferredFontExtension(filename: "blob", mimeType: "font/collection"), "ttc")
        XCTAssertEqual(EmbeddedFontNamePolicy.stripAssVerticalPrefix("  \"@@Noto Sans CJK JP\" "), "Noto Sans CJK JP")
        XCTAssertEqual(EmbeddedFontNamePolicy.normalizedLookupKeys(for: "@DFKai-SB"), ["dfkai-sb", "dfkaisb"])
        XCTAssertEqual(EmbeddedFontNamePolicy.sha256Hex(for: Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

        let bottomRect = SubtitleOCRRectInput(minX: 0.25, minY: 0.80, width: 0.50, height: 0.10)
        let topRect = SubtitleOCRRectInput(minX: 0.25, minY: 0.08, width: 0.50, height: 0.08)
        let midSignRect = SubtitleOCRRectInput(minX: 0.30, minY: 0.40, width: 0.40, height: 0.08)
        let sideSignRect = SubtitleOCRRectInput(minX: 0.04, minY: 0.78, width: 0.20, height: 0.08)
        let goodLines = [
            SubtitleOCRLineInput(text: "  Hei på deg! ", confidence: 0.92),
            SubtitleOCRLineInput(text: "Hvordan går det?", confidence: 0.88),
        ]

        XCTAssertNil(SubtitleOCRPolicy.resolveTextCue(recognizedText: "Hei", lines: goodLines, imagePosition: bottomRect, isOCRPrompted: false))
        XCTAssertEqual(
            SubtitleOCRPolicy.resolveTextCue(recognizedText: "Hei på deg!\nHvordan går det?", lines: goodLines, imagePosition: bottomRect, isOCRPrompted: true),
            "Hei på deg!\nHvordan går det?"
        )
        XCTAssertEqual(
            SubtitleOCRPolicy.resolveTextCue(recognizedText: "Topptekst", lines: [SubtitleOCRLineInput(text: "Topptekst", confidence: 0.90)], imagePosition: topRect, isOCRPrompted: true),
            "Topptekst"
        )
        XCTAssertNil(SubtitleOCRPolicy.resolveTextCue(recognizedText: "| ... -", lines: [SubtitleOCRLineInput(text: "| ... -", confidence: 0.95)], imagePosition: bottomRect, isOCRPrompted: true))
        XCTAssertNil(SubtitleOCRPolicy.resolveTextCue(recognizedText: "Lav", lines: [SubtitleOCRLineInput(text: "Lav", confidence: 0.40)], imagePosition: bottomRect, isOCRPrompted: true))
        XCTAssertNil(SubtitleOCRPolicy.resolveTextCue(recognizedText: "CAFE TOKYO", lines: [SubtitleOCRLineInput(text: "CAFE TOKYO", confidence: 0.96)], imagePosition: midSignRect, isOCRPrompted: true))
        XCTAssertNil(SubtitleOCRPolicy.resolveTextCue(recognizedText: "Skilt", lines: [SubtitleOCRLineInput(text: "Skilt", confidence: 0.96)], imagePosition: sideSignRect, isOCRPrompted: true))
    }

    // MARK: - AudioBinauralPolicy, AudioChainSummaryFormatter & PlaybackStallCounter

    func testAudioBinauralSummaryFormatterAndPlaybackStallCounter() {
        XCTAssertEqual(AudioBinauralPolicy.resolveStatus(isBinauralRouteActive: false, effectiveSpeakerLayout: "7.1.4"), .inactive)
        XCTAssertEqual(AudioBinauralPolicy.resolveStatus(isBinauralRouteActive: true, effectiveSpeakerLayout: "7.1.4"), .active)
        XCTAssertEqual(AudioBinauralPolicy.resolveStatus(isBinauralRouteActive: true, effectiveSpeakerLayout: "2.0"), .suppressedByStereo)
        XCTAssertEqual(AudioBinauralPolicy.quickPanelNotice(for: .active), "Hodetelefoner · Binaural romlyd aktiv")
        XCTAssertEqual(AudioBinauralPolicy.quickPanelNotice(for: .suppressedByStereo), "Hodetelefoner · Binaural av (Stereo 2.0 valgt)")

        XCTAssertEqual(
            AudioChainSummaryFormatter.summary(
                speakerLayoutOverride: .auto, sessionRoomAutoLayout: "7.1.4", audioFormatBadge: "7.1.4 Atmos",
                audioDecoderLabel: "bridged", audioEnhancement: .dialogueLift, audioDelayDisplay: "-50 ms", binauralStatus: .active
            ),
            "Auto 7.1.4 Atmos (bridged) · Binaural · Dialogløft · -50 ms"
        )
        XCTAssertEqual(
            AudioChainSummaryFormatter.summary(
                speakerLayoutOverride: .stereo, sessionRoomAutoLayout: "7.1.4", audioFormatBadge: "Stereo 2.0",
                audioDecoderLabel: "decoded", audioEnhancement: .reference, audioDelayDisplay: nil, binauralStatus: .suppressedByStereo
            ),
            "Stereo 2.0 (decoded) · Binaural av (2.0)"
        )

        XCTAssertEqual(
            AudioRouteDiagnosticFormatter.summary(
                portLabels: ["HDMI"], outputChannels: 32, maxChannels: 32,
                renderingModeLabel: "Dolby Atmos", isMultichannelReady: true
            ),
            "HDMI · 32 ch · Dolby Atmos"
        )
        XCTAssertEqual(
            AudioRouteDiagnosticFormatter.summary(
                portLabels: ["HDMI"], outputChannels: 2, maxChannels: 32,
                renderingModeLabel: "Stereo", isMultichannelReady: true
            ),
            "HDMI · 2/32 ch · Stereo"
        )
        XCTAssertEqual(
            AudioRouteDiagnosticFormatter.summary(
                portLabels: ["HDMI", "AirPlay", "HDMI"], outputChannels: 2, maxChannels: 2,
                renderingModeLabel: "Stereo", isMultichannelReady: true
            ),
            "HDMI + AirPlay · 2 ch · Stereo"
        )
        XCTAssertEqual(
            AudioRouteDiagnosticFormatter.summary(
                portLabels: ["HDMI"], outputChannels: 2, maxChannels: 2,
                renderingModeLabel: nil, isMultichannelReady: false
            ),
            "HDMI · 2 ch · ikke flerkanal"
        )
        XCTAssertNil(
            AudioRouteDiagnosticFormatter.summary(
                portLabels: [], outputChannels: 2, maxChannels: 2,
                renderingModeLabel: nil, isMultichannelReady: true
            )
        )

        var counter = PlaybackStallCounter()
        counter.recordTransition(from: .normal, to: .loadingOrSeeking, suppressCounting: false)
        counter.recordTransition(from: .loadingOrSeeking, to: .rebuffering, suppressCounting: false)
        counter.recordTransition(from: .rebuffering, to: .normal, suppressCounting: false)
        XCTAssertEqual(counter.stallCount, 0)

        counter.recordTransition(from: .normal, to: .loadingOrSeeking, suppressCounting: false)
        counter.recordTransition(from: .loadingOrSeeking, to: .rebuffering, suppressCounting: false)
        counter.recordTransition(from: .rebuffering, to: .stalled, suppressCounting: false)
        counter.recordTransition(from: .stalled, to: .stalled, suppressCounting: false)
        XCTAssertEqual(counter.stallCount, 1)

        counter.recordTransition(from: .stalled, to: .normal, suppressCounting: false)
        counter.recordTransition(from: .normal, to: .rebuffering, suppressCounting: false)
        counter.recordTransition(from: .rebuffering, to: .stalled, suppressCounting: false)
        XCTAssertEqual(counter.stallCount, 2)

        counter.recordTransition(from: .stalled, to: .loadingOrSeeking, suppressCounting: true)
        counter.recordTransition(from: .loadingOrSeeking, to: .stalled, suppressCounting: true)
        counter.recordTransition(from: .stalled, to: .normal, suppressCounting: true)
        XCTAssertEqual(counter.stallCount, 2)

        counter.reset()
        XCTAssertEqual(counter.stallCount, 0)
    }

    // MARK: - DolbyVisionFallbackPolicy, UpscaleSummaryFormatter & PlaybackErrorGuidancePolicy

    func testDolbyVisionFallbackUpscaleSummaryAndErrorGuidancePolicies() {
        var dv = DolbyVisionFallbackPolicy()
        XCTAssertFalse(dv.recordTelemetrySample(droppedFrames: 50, isProfile7FEL: false, isBaseLayerForced: false))
        XCTAssertFalse(dv.recordTelemetrySample(droppedFrames: 4, isProfile7FEL: true, isBaseLayerForced: false))
        XCTAssertFalse(dv.recordTelemetrySample(droppedFrames: 14, isProfile7FEL: true, isBaseLayerForced: false))
        XCTAssertTrue(dv.recordTelemetrySample(droppedFrames: 20, isProfile7FEL: true, isBaseLayerForced: false))
        XCTAssertFalse(dv.recordTelemetrySample(droppedFrames: 45, isProfile7FEL: true, isBaseLayerForced: true))
        XCTAssertFalse(dv.shouldSuggestBaseLayer)
        XCTAssertTrue(dv.recordTelemetrySample(droppedFrames: 28, isProfile7FEL: true, isBaseLayerForced: false))
        dv.reset()
        XCTAssertFalse(dv.shouldSuggestBaseLayer)

        XCTAssertEqual(
            UpscaleSummaryFormatter.summary(
                activeUpscale: LunaUpscaleStatus(sourceWidth: 1920, sourceHeight: 1080, targetWidth: 3840, targetHeight: 2160, scaler: .lanczos, usesEWA: true),
                disabledReason: nil, lowResUpscaleMode: .auto, upscalesFullHDVideo: true, isSDR: true, sourceVideoWidth: 1920, sourceVideoHeight: 1080
            ),
            "1920×1080 → 3840×2160 (EWA Lanczos)"
        )
        XCTAssertEqual(
            UpscaleSummaryFormatter.summary(
                activeUpscale: LunaUpscaleStatus(sourceWidth: 1920, sourceHeight: 1080, targetWidth: 3840, targetHeight: 2160, scaler: .lanczos, usesEWA: false),
                disabledReason: nil, lowResUpscaleMode: .auto, upscalesFullHDVideo: true, isSDR: true, sourceVideoWidth: 1920, sourceVideoHeight: 1080
            ),
            "1920×1080 → 3840×2160 (Lanczos-3)"
        )
        XCTAssertEqual(
            UpscaleSummaryFormatter.summary(
                activeUpscale: LunaUpscaleStatus(sourceWidth: 720, sourceHeight: 576, targetWidth: 3840, targetHeight: 2160, mlScale: 1.5, isDegraded: false, scaler: .automatic),
                disabledReason: nil, lowResUpscaleMode: .auto, upscalesFullHDVideo: false, isSDR: true, sourceVideoWidth: 720, sourceVideoHeight: 576
            ),
            "720×576 → 3840×2160 (ANE 1,5× + Lanczos-3)"
        )
        XCTAssertEqual(
            UpscaleSummaryFormatter.summary(
                activeUpscale: LunaUpscaleStatus(sourceWidth: 1280, sourceHeight: 720, targetWidth: 3840, targetHeight: 2160, mlScale: 2.0, isDegraded: false, scaler: .automatic, usesEWA: true),
                disabledReason: nil, lowResUpscaleMode: .auto, upscalesFullHDVideo: true, isSDR: true, sourceVideoWidth: 1280, sourceVideoHeight: 720
            ),
            "1280×720 → 3840×2160 (ANE 2× + EWA Lanczos)"
        )
        XCTAssertEqual(
            UpscaleSummaryFormatter.summary(
                activeUpscale: LunaUpscaleStatus(sourceWidth: 1920, sourceHeight: 1080, targetWidth: 3840, targetHeight: 2160, mlScale: nil, isDegraded: false, scaler: .automatic, usesEWA: true),
                disabledReason: nil, lowResUpscaleMode: .auto, upscalesFullHDVideo: true, isSDR: true, sourceVideoWidth: 1920, sourceVideoHeight: 1080
            ),
            "1920×1080 → 3840×2160 (EWA Lanczos)"
        )
        XCTAssertEqual(
            UpscaleSummaryFormatter.summary(
                activeUpscale: nil, disabledReason: nil, lowResUpscaleMode: .auto, upscalesFullHDVideo: true, isSDR: false, sourceVideoWidth: 1920, sourceVideoHeight: 1080
            ),
            "Nativ (HDR-fallback)"
        )
        XCTAssertEqual(
            UpscaleSummaryFormatter.summary(
                activeUpscale: nil, disabledReason: nil, lowResUpscaleMode: .auto, upscalesFullHDVideo: false, isSDR: true, sourceVideoWidth: 1920, sourceVideoHeight: 1080
            ),
            "Nativ (1080p-oppskalering av)"
        )

        XCTAssertTrue(PlaybackErrorGuidancePolicy.userMessage(category: .sourceOpenFailed, underlyingCode: 401, rawMessage: "err").contains("HTTP 401"))
        XCTAssertTrue(PlaybackErrorGuidancePolicy.userMessage(category: .sourceRefused, underlyingCode: 403, rawMessage: "err").contains("HTTP 403"))
        XCTAssertTrue(PlaybackErrorGuidancePolicy.userMessage(category: .sourceOpenFailed, ffmpegErrorCode: -541478725, rawMessage: "err").contains("-541478725"))
        for category in LunaPlaybackErrorKind.allCases where category != .unknown {
            let msg = PlaybackErrorGuidancePolicy.userMessage(category: category, rawMessage: "raw error")
            XCTAssertFalse(msg.isEmpty)
            XCTAssertNotEqual(msg, "raw error")
        }
        XCTAssertEqual(
            PlaybackErrorGuidancePolicy.userMessage(category: .unknown, rawMessage: "404 Not Found"),
            LunaCopy.friendlyEngineErrorMessage("404 Not Found")
        )
        let dvGuidance = PlaybackErrorGuidancePolicy.userMessage(category: .dolbyVisionRequiresHardware, rawMessage: "dv")
        XCTAssertTrue(dvGuidance.contains("Dolby Vision") && dvGuidance.contains("maskinvaredekoding"))
    }

    // MARK: - PlaybackResolveSocket

    func testPlaybackResolveSocketURLConversionEventDecodingAndMockStream() async throws {
        let httpBase = try XCTUnwrap(URL(string: "http://lunacore.local:8090/"))
        let httpsBase = try XCTUnwrap(URL(string: "https://lunacore.example.test:8920"))
        XCTAssertEqual(
            PlaybackResolveSocket.makeWebSocketURL(baseURL: httpBase, wsPath: "/api/tv/v2/ws/playback/abc")?.absoluteString,
            "ws://lunacore.local:8090/api/tv/v2/ws/playback/abc"
        )
        XCTAssertEqual(
            PlaybackResolveSocket.makeWebSocketURL(baseURL: httpsBase, wsPath: "api/tv/v2/ws/playback/abc?token=1")?.absoluteString,
            "wss://lunacore.example.test:8920/api/tv/v2/ws/playback/abc?token=1"
        )
        XCTAssertEqual(
            PlaybackResolveSocket.makeWebSocketURL(baseURL: httpBase, wsPath: "https://direct.example.test:8920/ws")?.absoluteString,
            "wss://direct.example.test:8920/ws"
        )
        XCTAssertNil(PlaybackResolveSocket.makeWebSocketURL(baseURL: httpBase, wsPath: "   "))
        XCTAssertNil(PlaybackResolveSocket.makeWebSocketURL(baseURL: httpBase, wsPath: "/bad path with spaces"))
        XCTAssertNil(PlaybackResolveSocket.makeWebSocketURL(baseURL: httpBase, wsPath: "ws://"))
        XCTAssertNil(PlaybackResolveSocket.makeWebSocketURL(baseURL: try XCTUnwrap(URL(string: "http:///")), wsPath: "/api/tv/v2/ws/playback/abc"))

        // effectiveHeaders preserves auth on :8090 <-> :8920 same-host listener pairs and strips cross-origin / rogue ports
        let rawHeaders = ["Authorization": "Bearer secret-tok", "X-Device-Id": "atv-1", "Accept": "application/json"]
        let lan8090WS = try XCTUnwrap(PlaybackResolveSocket.makeWebSocketURL(baseURL: httpBase, wsPath: "/api/tv/v2/ws/playback/abc"))
        let lan8920WSS = try XCTUnwrap(URL(string: "wss://lunacore.local:8920/api/tv/v2/ws/playback/abc"))
        let lanRoguePortWS = try XCTUnwrap(URL(string: "ws://lunacore.local:9999/api/tv/v2/ws/playback/abc"))
        let crossOriginWSS = try XCTUnwrap(URL(string: "wss://other.example.test:8920/api/tv/v2/ws/playback/abc"))
        XCTAssertEqual(PlaybackResolveSocket.effectiveHeaders(for: lan8090WS, baseURL: httpBase, headers: rawHeaders), rawHeaders)
        XCTAssertEqual(PlaybackResolveSocket.effectiveHeaders(for: lan8920WSS, baseURL: httpBase, headers: rawHeaders), rawHeaders)
        let httpsLocalBase = try XCTUnwrap(URL(string: "https://lunacore.local:8920"))
        XCTAssertEqual(PlaybackResolveSocket.effectiveHeaders(for: lan8090WS, baseURL: httpsLocalBase, headers: rawHeaders), rawHeaders)
        XCTAssertEqual(PlaybackResolveSocket.effectiveHeaders(for: lanRoguePortWS, baseURL: httpBase, headers: rawHeaders), ["Accept": "application/json"])
        XCTAssertEqual(
            PlaybackResolveSocket.effectiveHeaders(
                for: crossOriginWSS,
                baseURL: httpBase,
                headers: ["authorization": "Bearer s", "x-device-id": "atv-1", "Accept": "application/json"]
            ),
            ["Accept": "application/json"]
        )

        let progressEvt = try PlaybackResolveSocket.decodeEventData(
            Data(#"{"type":"resolve.progress","resolveId":"res-1","stage":"searching","percent":45,"winnerHeadline":"4K Remux"}"#.utf8)
        )
        XCTAssertEqual(progressEvt.percent, 45)
        XCTAssertFalse(PlaybackResolveSocket.isTerminalEvent(progressEvt))

        let failedEvt = try PlaybackResolveSocket.decodeEventData(
            Data(#"{"type":"resolve.failed","resolveId":"res-1","error":"Ingen kilder funnet"}"#.utf8)
        )
        XCTAssertTrue(PlaybackResolveSocket.isTerminalEvent(failedEvt))

        let cancelledEvt = try PlaybackResolveSocket.decodeEventData(
            Data(#"{"type":"resolve.failed","resolveId":"res-1","status":"cancelled","error":"superseded"}"#.utf8)
        )
        XCTAssertTrue(PlaybackResolveSocket.isTerminalEvent(cancelledEvt))
        let cancelledError = PlaybackFailureKind.error(forResolveFailure: cancelledEvt)
        XCTAssertEqual(PlaybackFailureKind(error: cancelledError), .cancelled)
        XCTAssertFalse(LunaCopy.friendlyErrorMessage(cancelledError).contains("superseded"))
        XCTAssertFalse(LunaCopy.friendlyErrorMessage(cancelledError).contains("502"))
        XCTAssertTrue(PlaybackFailureKind.isFinalResolveStatus(PlaybackFailureKind.cancelledStatus))
        XCTAssertFalse(PlaybackFailureKind.isFinalResolveStatus(504))

        let readyEvt = try PlaybackResolveSocket.decodeEventData(
            Data(#"{"type":"resolve.ready","resolveId":"res-1","percent":100}"#.utf8)
        )
        XCTAssertTrue(PlaybackResolveSocket.isTerminalEvent(readyEvt))
        XCTAssertThrowsError(try PlaybackResolveSocket.decodeEventData(Data("{not json".utf8)))

        let blankSocket = PlaybackResolveSocket(baseURL: httpBase, wsPath: "  ", headers: [:], allowSelfSignedLanTLS: true)
        do {
            for try await _ in blankSocket.events() { XCTFail("Expected invalidURL") }
            XCTFail("Expected throw")
        } catch LunaCoreError.invalidURL {}
    }

    func testRetryStartsFromTheObservedPositionWithoutTheFailedPreparation() {
        let request = PlaybackLaunchRequest(
            itemId: "episode:tmdb:95396:s2:e5", title: "Trojas hest", seriesTitle: "Severance", season: 2, episode: 5,
            startPositionSeconds: 120, candidateId: "cand-1", prepareToken: "used", backdropUrl: "/b", logoUrl: "/l"
        )
        let retry = request.retrying(fromObservedPosition: 1840)
        XCTAssertEqual(retry.startPositionSeconds, 1840)
        XCTAssertNil(retry.prepareToken)
        XCTAssertEqual([retry.itemId, retry.title, retry.seriesTitle, retry.candidateId, retry.backdropUrl, retry.logoUrl],
                       [request.itemId, request.title, "Severance", "cand-1", "/b", "/l"])
        XCTAssertEqual([retry.season, retry.episode], [2, 5])
        for unknown in [nil, 0, Double.nan] {
            XCTAssertEqual(request.retrying(fromObservedPosition: unknown).startPositionSeconds, 120)
        }
    }

    // MARK: - PlaybackFailoverPolicy & Failover Switch HTTP Contract

    func testPlaybackFailoverPolicyClassificationWatchdogAndSwitchClient() async throws {
        let recoverable: [LunaPlaybackErrorKind] = [
            .sourceOpenFailed, .sourceRefused, .sourceFabricatesRanges,
            .noPlayableTrackWithinBudget, .vodSourceFailed, .sourceRateLimited,
            .dolbyVisionRequiresHardware, .softwarePipelineFailed,
        ]
        for category in recoverable {
            XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: category))
        }
        // A decoder that gave up says something about the file, so it is no delivery hiccup.
        let softwareReason = PlaybackFailoverPolicy.serverReason(for: .softwarePipelineFailed)
        XCTAssertEqual(softwareReason, "playback_error")
        XCTAssertFalse(PlaybackFailoverPolicy.isTransientDeliveryReason(softwareReason))
        let nonRecoverable: [LunaPlaybackErrorKind] = [
            .sourceCertificateRejected, .audioBridgeProducedNoOutput, .storageExhausted,
        ]
        for category in nonRecoverable {
            XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: category))
        }

        XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, underlyingCode: 503))
        XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, underlyingCode: -1001))
        XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, ffmpegErrorCode: -5, rawMessage: "read error"))
        XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, rawMessage: "Connection reset by peer"))
        XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(
            category: .unknown,
            underlyingCode: 503,
            ffmpegErrorCode: -5,
            rawMessage: "Audio lossless stream HTTP 503 timed out"
        ))
        XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(
            category: .unknown,
            underlyingCode: nil,
            ffmpegErrorCode: -5,
            rawMessage: "Audio lossless stream HTTP 503 timed out"
        ))
        XCTAssertTrue(PlaybackFailoverPolicy.isRecoverableMidStreamError(
            category: .unknown,
            underlyingCode: 503,
            ffmpegErrorCode: -5,
            rawMessage: "SSL metadata hint"
        ))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(
            category: .unknown,
            underlyingCode: -1202,
            ffmpegErrorCode: -5,
            rawMessage: "HTTP 503 timed out"
        ))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, rawMessage: "Audio lossless stream error"))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, rawMessage: "Orange buffer"))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, ffmpegErrorCode: -5, rawMessage: "SSL handshake failed"))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, ffmpegErrorCode: -5, rawMessage: "Disk space exhausted"))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, underlyingCode: -1009))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, underlyingCode: -1202))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, rawMessage: "TLS certificate untrusted"))
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .unknown, rawMessage: "No space left on device"))
        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(for: .vodSourceFailed), "vod_source_failed")
        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(for: .dolbyVisionRequiresHardware), "dolby_vision_requires_hardware")
        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(forWatchdog: .stalled), "stall_timeout")
        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(forWatchdog: .rebuffering), "rebuffering_timeout")

        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(for: .sourceOpenFailed, underlyingCode: 503), "http_503")
        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(for: .vodSourceFailed, underlyingCode: -1005), "network_error")
        XCTAssertEqual(PlaybackFailoverPolicy.serverReason(for: .vodSourceFailed, underlyingCode: 404), "vod_source_failed")

        var retry = PlaybackFailoverPolicy()
        XCTAssertFalse(retry.claimSameSourceRetry(reason: "vod_source_failed"))
        XCTAssertTrue(retry.claimSameSourceRetry(reason: "early_eof"))
        XCTAssertFalse(retry.claimSameSourceRetry(reason: "http_503"))
        XCTAssertTrue(retry.canAttemptAutomaticFailover)
        retry.reset()
        XCTAssertTrue(retry.claimSameSourceRetry(reason: "network_error"))

        var policy = PlaybackFailoverPolicy()
        XCTAssertTrue(policy.canAttemptAutomaticFailover)
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 120, nowSeconds: 10.0, isBlocked: false))
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 120, nowSeconds: 19.9, isBlocked: false))
        XCTAssertEqual(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 120.01, nowSeconds: 20.0, isBlocked: false), .stalled)

        // Clock progression resets stall anchor; blocked state clears anchor
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .rebuffering, clockSeconds: 120, nowSeconds: 30.0, isBlocked: false))
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .rebuffering, clockSeconds: 121, nowSeconds: 43.5, isBlocked: false))
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .rebuffering, clockSeconds: 121, nowSeconds: 57.4, isBlocked: false))
        XCTAssertEqual(policy.evaluateStallWatchdog(kind: .rebuffering, clockSeconds: 121, nowSeconds: 57.6, isBlocked: false), .rebuffering)
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 121, nowSeconds: 70.0, isBlocked: true))
        XCTAssertNil(policy.stallStartedAtSeconds)

        // Rebuffering -> stalled without clock progression keeps earliest anchor (10 s total)
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .rebuffering, clockSeconds: 200, nowSeconds: 100.0, isBlocked: false))
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 200, nowSeconds: 107.0, isBlocked: false))
        XCTAssertEqual(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 200, nowSeconds: 110.0, isBlocked: false), .stalled)

        XCTAssertEqual(policy.registerAttempt(failedCandidateId: "cand-1"), ["cand-1"])
        policy.recordExcludedCandidateIds(["cand-1", "cand-srv-1", " "])
        XCTAssertEqual(policy.triedCandidateIds, ["cand-1", "cand-srv-1"])
        XCTAssertTrue(policy.canAttemptAutomaticFailover)
        XCTAssertEqual(policy.registerAttempt(failedCandidateId: "cand-2"), ["cand-1", "cand-srv-1", "cand-2"])
        XCTAssertFalse(policy.canAttemptAutomaticFailover)
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 300, nowSeconds: 400.0, isBlocked: false))
        policy.reset()
        XCTAssertTrue(policy.canAttemptAutomaticFailover)
        XCTAssertTrue(policy.triedCandidateIds.isEmpty)

        var refundPolicy = PlaybackFailoverPolicy()
        _ = refundPolicy.registerAttempt(failedCandidateId: "cand-old")
        XCTAssertEqual(refundPolicy.automaticAttemptCount, 1)
        refundPolicy.refundAttemptIfAlreadySwitched()
        XCTAssertEqual(refundPolicy.automaticAttemptCount, 0)
        XCTAssertEqual(refundPolicy.triedCandidateIds, ["cand-old"])

        // TvSwitchResponse + TvFailoverInfo decoding & LunaCoreClient.switchPlaybackSource
        let host = "failover-client-\(UUID().uuidString.lowercased()).local"
        defer { LunaCoreMockURLProtocol.unregister(host: host) }
        let modeBox = CoreLockedBox("success")
        let capturedBodies = CoreLockedBox<[Data]>([])
        let switchJSONPayload = Data(
            #"{"ok":true,"playbackSession":{"sessionId":"sess-fo-1","streamToken":"tok-fo-12345678","roomName":"Stua","hardwareProfile":"hdr10-512","item":{"itemId":"movie:tmdb:550","mediaType":"movie","ids":{"tmdb":550},"title":"Fight Club"},"selectedCandidate":{"candidateId":"cand-2","displayHeadline":"4K HDR10","releaseTitle":"Rel.2","source":"infinidysk","tier":"vfs"},"stream":{"url":"/api/tv/v2/stream/sess-fo-1/tok-fo-12345678/video.mkv"},"aetherConfig":{"preferDualLayerDolbyVision":false,"dolbyVisionHandling":"automatic","matchContentEnabled":true,"audioBridgeMode":"lossless"}},"failoverInfo":{"mode":"failover","reason":"vod_source_failed","failedCandidateId":"cand-1","excludedCandidateIds":["cand-1"],"selectedCandidateId":"cand-2","blacklistedCandidateId":"cand-1"}}"#
                .utf8
        )
        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            capturedBodies.withLock { $0.append(LunaCoreMockURLProtocol.bodyData(for: req)) }
            switch modeBox.get() {
            case "conflict":
                return (
                    try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: nil)),
                    Data(#"{"ok":false,"code":"no_failover_candidate","error":"No compatible candidate"}"#.utf8)
                )
            case "unavailable":
                return (
                    try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)),
                    Data(#"{"ok":false,"code":"no_failover_candidate"}"#.utf8)
                )
            default:
                return (
                    try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)),
                    switchJSONPayload
                )
            }
        }

        let client = LunaCoreMockURLProtocol.makeClient(host: host)
        let response = try await client.switchPlaybackSource(
            sessionId: "sess-fo-1",
            candidateId: nil,
            positionSeconds: 1842.5,
            mode: "failover",
            failedCandidateId: "cand-1",
            excludeCandidateIds: ["cand-1"],
            reason: "vod_source_failed"
        )
        XCTAssertEqual(response.playbackSession.selectedCandidate.candidateId, "cand-2")
        XCTAssertEqual(response.failoverInfo?.mode, "failover")
        XCTAssertEqual(response.failoverInfo?.blacklistedCandidateId, "cand-1")

        let reqJSON = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try XCTUnwrap(capturedBodies.get().first)) as? [String: Any]
        )
        XCTAssertNil(reqJSON["candidateId"])
        XCTAssertEqual(reqJSON["mode"] as? String, "failover")
        XCTAssertEqual(reqJSON["failedCandidateId"] as? String, "cand-1")
        XCTAssertEqual(reqJSON["excludeCandidateIds"] as? [String], ["cand-1"])
        XCTAssertEqual(reqJSON["reason"] as? String, "vod_source_failed")
        XCTAssertEqual(try XCTUnwrap(reqJSON["positionSeconds"] as? Double), 1842.5, accuracy: 0.01)

        // Backwards-compatible switchCandidate
        _ = try await client.switchCandidate(sessionId: "sess-fo-1", candidateId: "cand-2", positionSeconds: 100)
        let compatJSON = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try XCTUnwrap(capturedBodies.get().last)) as? [String: Any]
        )
        XCTAssertEqual(compatJSON["candidateId"] as? String, "cand-2")
        XCTAssertNil(compatJSON["mode"])

        for mode in ["conflict", "unavailable"] {
            modeBox.set(mode)
            do {
                _ = try await client.switchPlaybackSource(
                    sessionId: "sess-fo-1", positionSeconds: 100, mode: "failover",
                    failedCandidateId: "cand-2", excludeCandidateIds: ["cand-1", "cand-2"], reason: "stall_timeout"
                )
                XCTFail("Expected no_failover_candidate error")
            } catch let lcError as LunaCoreError {
                guard case .serverMessage(let status, _) = lcError else {
                    return XCTFail("Unexpected LunaCoreError: \(lcError)")
                }
                XCTAssertTrue(status == 409 || status == 503)
            } catch {
                XCTFail("Expected LunaCoreError, got \(error)")
            }
        }
    }

    // MARK: - DeviceEventSocket Wire Contracts, Reconnect Backoff, Dedup & Late Subtitle Merge

    @MainActor
    func testDeviceEventSocketWireContractsLifecycleAndLateSubtitleMerge() async throws {
        // 1. Decode every WS envelope type + encodePing/encodeCommandAck
        let hello = try DeviceEventSocket.decodeEventData(Data(#"{"type":"device.hello","deviceId":"dev-1","roomName":"Kjellerstua","pingIntervalMs":25000,"serverTime":"2026-12-12T10:00:00Z"}"#.utf8))
        guard case .hello(let devId, let room, _, _, let pingMs) = hello else { return XCTFail("Expected hello") }
        XCTAssertEqual(devId, "dev-1"); XCTAssertEqual(room, "Kjellerstua"); XCTAssertEqual(pingMs, 25000)

        let pong = try DeviceEventSocket.decodeEventData(Data(#"{"type":"pong","serverTime":"2026-12-12T10:00:01Z"}"#.utf8))
        guard case .pong = pong else { return XCTFail("Expected pong") }

        let prof = try DeviceEventSocket.decodeEventData(Data(#"{"type":"device.profile_updated","deviceId":"dev-1","device":{"deviceId":"dev-1","deviceName":"TV","roomName":"Stua","hardwareProfile":"hdr10-512"}}"#.utf8))
        guard case .profileUpdated(_, let updDev, _) = prof else { return XCTFail("Expected profileUpdated") }
        XCTAssertEqual(updDev?.roomName, "Stua")

        let handoff = try DeviceEventSocket.decodeEventData(Data(#"{"type":"playback.command","sessionId":"","commandId":"c-ho-1","command":{"type":"start_handoff","commandId":"c-ho-1","itemId":"movie:tmdb:550","title":"Fight Club","startPositionSeconds":915.5,"candidateId":"cand-2","prepareToken":"prep-9"}}"#.utf8))
        guard case .playbackCommand(_, let hoId, let hoCmd, _) = handoff else { return XCTFail("Expected playbackCommand") }
        XCTAssertEqual(hoId, "c-ho-1"); XCTAssertEqual(hoCmd.type, "start_handoff"); XCTAssertEqual(hoCmd.resolvedStartPositionSeconds, 915.5)

        let acked = try DeviceEventSocket.decodeEventData(Data(#"{"type":"command.acked","sessionId":"s1","commandId":"c1","cleared":true}"#.utf8))
        XCTAssertEqual(acked, .commandAcked(sessionId: "s1", commandId: "c1", cleared: true))

        let subsEvt = try DeviceEventSocket.decodeEventData(Data(#"{"type":"playback.subtitles_attached","sessionId":"s1","externalSubtitles":[{"id":"e1","url":"/s/1.srt","language":"nob","name":"Norsk"}]}"#.utf8))
        guard case .subtitlesAttached(let subSid, let subList, _) = subsEvt else { return XCTFail("Expected subtitlesAttached") }
        XCTAssertEqual(subSid, "s1"); XCTAssertEqual(subList.count, 1)

        let pwEvt = try DeviceEventSocket.decodeEventData(Data(#"{"type":"prewarm.ready","sessionId":"s1","parentSessionId":"s1","refreshed":true,"nextEpisodePrewarm":{"itemId":"ep:2","sessionId":"s2","streamToken":"tok_12345678","streamUrl":"/s2.mkv","canClientPrewarmBytes":true,"source":"nvme","tier":"nvme"}}"#.utf8))
        guard case .prewarmReady(_, let pSid, let refreshed, let pwInfo, _) = pwEvt else { return XCTFail("Expected prewarmReady") }
        XCTAssertEqual(pSid, "s1"); XCTAssertTrue(refreshed); XCTAssertEqual(pwInfo.sessionId, "s2")
        XCTAssertEqual(try DeviceEventSocket.decodeEventData(Data(#"{"type":"future.event"}"#.utf8)), .unknown(type: "future.event"))
        XCTAssertTrue(DeviceEventSocket.encodePingJSON().contains(#""type":"ping""#))
        XCTAssertTrue(DeviceEventSocket.encodeCommandAckJSON(sessionId: "s1", commandId: "c1").contains(#""commandId":"c1""#))

        // 2. Exponential backoff + 20% jitter & Command Deduplicator LRU
        XCTAssertEqual(DeviceSocketReconnectPolicy.delaySeconds(attempt: 0, jitterUnit: 0.5), 1.0, accuracy: 0.001)
        XCTAssertEqual(DeviceSocketReconnectPolicy.delaySeconds(attempt: 2, jitterUnit: 0.0), 3.2, accuracy: 0.001)
        XCTAssertEqual(DeviceSocketReconnectPolicy.delaySeconds(attempt: 10, jitterUnit: 1.0), 36.0, accuracy: 0.001)

        var dedup = DeviceCommandDeduplicator(maxEntries: 2)
        XCTAssertTrue(dedup.claim(commandId: nil)); XCTAssertTrue(dedup.claim(commandId: " "))
        XCTAssertTrue(dedup.claim(commandId: "c1")); XCTAssertFalse(dedup.claim(commandId: "c1"))
        XCTAssertTrue(dedup.claim(commandId: "c2")); XCTAssertTrue(dedup.claim(commandId: "c3"))
        XCTAssertTrue(dedup.claim(commandId: "c1"))
        dedup.reset(); XCTAssertTrue(dedup.claim(commandId: "c3"))

        // 3. DeviceEventSocket lifecycle: hello -> command.ack -> disconnect + failover probe -> unauthorized stop
        let conn1 = MockDeviceWSConnection(), conn2 = MockDeviceWSConnection(), conn3 = MockDeviceWSConnection()
        conn1.pushText(#"{"type":"device.hello","deviceId":"dev-1","roomName":"Kjellerstua","pingIntervalMs":120000}"#)
        conn2.pushText(#"{"type":"device.hello","deviceId":"dev-1","roomName":"Stua","pingIntervalMs":120000}"#)
        conn3.pushError(DeviceEventSocketDisconnectReason.revoked)
        let received = CoreLockedBox<[TvDeviceSocketEvent]>([])
        let unauthCount = CoreLockedBox(0), failoverCount = CoreLockedBox(0), sleepLog = CoreLockedBox<[UInt64]>([])
        let transport = MockDeviceWSTransport { _, idx in idx == 1 ? conn1 : (idx == 2 ? conn2 : conn3) }
        let baseURL = try XCTUnwrap(URL(string: "https://lunacore.example.test:8920"))
        let socket = DeviceEventSocket(
            transport: transport, defaultPingIntervalSeconds: 120, pongTimeoutSeconds: 120,
            jitterProvider: { 0.5 },
            sleepNanoseconds: { ns in
                if ns >= 100_000_000_000 { try await Task.sleep(nanoseconds: ns) }
                else { sleepLog.withLock { $0.append(ns) } }
            },
            connectionProvider: { DeviceEventSocketConnectionConfig(baseURL: baseURL, headers: ["Authorization": "Bearer t"], allowSelfSignedLanTLS: true) },
            onEvent: { evt in received.withLock { $0.append(evt) } },
            onUnauthorized: { unauthCount.withLock { $0 += 1 } },
            onFailoverProbe: { failoverCount.withLock { $0 += 1; return $0 == 1 } }
        )
        socket.start()
        for _ in 0..<80 where received.withLock({ $0.isEmpty }) || !socket.isConnected { try? await Task.sleep(nanoseconds: 5_000_000) }
        socket.sendCommandAck(sessionId: "s1", commandId: "cmd-7")
        for _ in 0..<50 where conn1.state.withLock({ $0.sentTexts.isEmpty }) { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(conn1.state.withLock { $0.sentTexts.first ?? "" }.contains("cmd-7"))
        conn1.pushError(URLError(.networkConnectionLost))
        for _ in 0..<80 where received.withLock({ $0.count }) < 2 { try? await Task.sleep(nanoseconds: 5_000_000) }
        conn2.pushError(URLError(.networkConnectionLost))
        for _ in 0..<80 where unauthCount.withLock({ $0 }) == 0 { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(failoverCount.withLock { $0 }, 2); XCTAssertEqual(unauthCount.withLock { $0 }, 1); XCTAssertFalse(socket.isRunning)
        XCTAssertTrue(sleepLog.withLock { $0.contains(1_000_000_000) })

        // 4. Late .srt subtitle deduplication/merging preserves order and replaces updates by id/url
        let merged = PlaybackSubtitleSyncActionPolicy.mergedExternalSubtitles(
            existing: [TvExternalSubtitle(id: "e1", url: "/s/1.srt", language: "nob", name: "Old")],
            incoming: [
                TvExternalSubtitle(id: "e1", url: "/s/1b.srt", language: "nob", name: "New"),
                TvExternalSubtitle(id: "e2", url: "/s/2.srt", language: "eng", name: "English"),
            ]
        )
        XCTAssertEqual(merged.map(\.name), ["New", "English"])
    }

    func testTrackScoringIntentFallbackSyncGuardsFailoverOfflineAndHDRBadge() {
        // 1. 5.1.2 layout ranks eac3 (420) strictly ahead of ac3 (400) for stereo/unspecified fallback
        let eac3 = PlaybackAudioTrackDescriptor(id: 0, name: "DD+", codec: "eac-3", language: "eng", channels: 2)
        let ac3 = PlaybackAudioTrackDescriptor(id: 1, name: "DD", codec: "ac-3", language: "eng", channels: 2)
        XCTAssertGreaterThan(
            OriginalLanguageTrackSelector.qualityScore(eac3, effectiveSpeakerLayout: "5.1.2"),
            OriginalLanguageTrackSelector.qualityScore(ac3, effectiveSpeakerLayout: "5.1.2")
        )
        XCTAssertTrue(PlayerDrawerSubtitleOption.isBitmapCodec("vobsub"))

        // 2. PlaybackTrackIntent picks best quality non-commentary track when requested audio language is absent
        let intent = PlaybackTrackIntent(
            audioIntent: .matching(languageCode: "jpn", isCommentary: false, prefersObjectAudio: false, preferredChannels: 6),
            subtitleIntent: .off
        )
        let resolved = intent.resolve(
            audioTracks: [
                PlaybackAudioTrackDescriptor(id: 0, name: "English AAC", codec: "aac", language: "eng", channels: 2),
                PlaybackAudioTrackDescriptor(id: 1, name: "Commentary", codec: "truehd", language: "eng", channels: 8, isCommentary: true),
                PlaybackAudioTrackDescriptor(id: 2, name: "English TrueHD", codec: "truehd", language: "eng", channels: 8),
            ],
            currentActiveAudioID: nil, subtitleTracks: [], smartNordicRuleEnabled: false
        )
        XCTAssertEqual(resolved.selectedAudioTrackID, 2)

        // 3. Empty track.name does not blindly match empty ext.name; primary subtitle deduplicates on URL; non-finite clamp
        let emptyNamed = SmartTrackDescriptor(id: 0, name: "", codec: "srt", language: "nob", isExternal: true)
        let matched = PlaybackSubtitleSyncActionPolicy.matchingExternalSubtitle(
            for: emptyNamed,
            in: [
                TvExternalSubtitle(id: "eng", url: "/s/eng.srt", language: "eng", name: ""),
                TvExternalSubtitle(id: "nob", url: "/s/nob.srt", language: "nob", name: "Norsk"),
            ]
        )
        XCTAssertEqual(matched?.id, "nob")
        let attachResp = TvSubtitleSearchAttachResponse(
            sessionId: "s1", attached: true, status: "ok", provider: nil, written: nil,
            alignedNorwegian: nil, downloadedCount: nil,
            subtitle: TvExternalSubtitle(id: "primary-id", url: "/s/same.srt", language: "nob", name: "Primary"),
            externalSubtitles: [TvExternalSubtitle(id: "other-id", url: "/s/same.srt", language: "nob", name: "Same")]
        )
        XCTAssertEqual(PlaybackSubtitleSyncActionPolicy.mergedExternalSubtitles(existing: [], response: attachResp).count, 1)
        XCTAssertEqual(PlaybackSubtitleSyncActionPolicy.formatAlignedOffsetMs(offsetMs: .infinity, resultingDelayMs: 250), "+250 ms")

        // 4. Offline code (-1009) is non-recoverable even for sourceOpenFailed, and backward seek re-anchors stall clock
        XCTAssertFalse(PlaybackFailoverPolicy.isRecoverableMidStreamError(category: .sourceOpenFailed, underlyingCode: -1009))
        var policy = PlaybackFailoverPolicy()
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 100, nowSeconds: 10, isBlocked: false))
        XCTAssertNil(policy.evaluateStallWatchdog(kind: .stalled, clockSeconds: 40, nowSeconds: 21, isBlocked: false))
        XCTAssertEqual(policy.stallStartedAtSeconds, 21)

        // 5. Source HDR10/HLG preserved when output falls back to SDR
        XCTAssertEqual(
            VideoDynamicRangeFormatter.sourceProfileBadge(for: .init(
                sourceDVProfile: nil, sourceVideoRangeType: "HDR10", dynamicRangeState: .confirmed(.sdr)
            )),
            "HDR10"
        )
        XCTAssertEqual(
            VideoDynamicRangeFormatter.sourceProfileBadge(for: .init(
                sourceDVProfile: nil, sourceVideoRangeType: "HLG", dynamicRangeState: .confirmed(.sdr)
            )),
            "HLG"
        )
    }
}
