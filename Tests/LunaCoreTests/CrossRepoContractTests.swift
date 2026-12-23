import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LunaCore

final class CrossRepoContractTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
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

    func testAetherConfigByteSharingFlagIsOptional() throws {
        let base = #""preferDualLayerDolbyVision":true,"dolbyVisionHandling":"auto","matchContentEnabled":true,"audioBridgeMode":"lossless""#
        let without = try JSONDecoder().decode(TvAetherConfig.self, from: Data("{\(base)}".utf8))
        let with = try JSONDecoder().decode(TvAetherConfig.self, from: Data(#"{\#(base),"sharesSourceBytes":true}"#.utf8))
        XCTAssertNil(without.sharesSourceBytes)
        XCTAssertEqual(with.sharesSourceBytes, true)
    }
}
