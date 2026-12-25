import XCTest
@testable import LunaEngineCore

final class LunaEngineCoreTypesTests: XCTestCase {
    func testDisplayCapabilitiesAndDynamicRangeHelpers() {
        XCTAssertEqual(
            LunaDisplayCapabilities.sdrOnly,
            LunaDisplayCapabilities(
                supportsHDR: false,
                supportsDolbyVision: false,
                supportsHDR10: false,
                supportsHLG: false
            )
        )

        let confirmed = LunaDynamicRangeState.confirmed(.dolbyVision)
        XCTAssertEqual(confirmed.videoFormat, .dolbyVision)
        XCTAssertTrue(confirmed.isConfirmed)

        let unconfirmed = LunaDynamicRangeState.unconfirmedSent(.hdr10Plus)
        XCTAssertEqual(unconfirmed.videoFormat, .hdr10Plus)
        XCTAssertFalse(unconfirmed.isConfirmed)
    }

    func testNativeSubtitleSelectionStateAndRecognizedLines() {
        XCTAssertNil(LunaNativeSubtitleSelectionState.idle.ordinal)
        XCTAssertEqual(LunaNativeSubtitleSelectionState.preparing(ordinal: 1).ordinal, 1)

        let ocrLine = LunaSubtitleRecognizedLine(
            text: "Test",
            confidence: 0.94,
            minX: 0.1,
            minY: 0.8,
            width: 0.8,
            height: 0.1
        )
        let recognized = LunaSubtitleRecognizedText(text: "Test", lines: [ocrLine])
        XCTAssertEqual(recognized.lines.count, 1)
    }

    func testTelemetrySessionCacheAndLoadConfigurationDefaults() {
        XCTAssertFalse(LunaSessionCacheSnapshot.inactive.isActive)
        XCTAssertEqual(LunaSessionCacheSnapshot.inactive.currentForwardBytes, 0)

        let hugeWindow: Int64 = 5_368_709_120
        let telemetry = LunaTelemetrySnapshot(
            observedFps: 23.976,
            droppedFrameCount: 0,
            instantBitrateMbps: 64.2,
            averageBitrateMbps: 58.1,
            networkThroughputMbps: 420.0,
            forwardBufferSeconds: 24.5,
            readerWindowAheadBytes: hugeWindow,
            rssMb: 512,
            objectAudio: LunaObjectAudioActivity(
                layout: .l714,
                objects: 16,
                activeObjects: 9,
                elevatedObjects: 4
            )
        )
        XCTAssertEqual(telemetry.readerWindowAheadBytes, hugeWindow)
        XCTAssertEqual(telemetry.objectAudio?.layout, .l714)

        let config = LunaLoadConfiguration()
        XCTAssertTrue(config.autoplay)
        XCTAssertTrue(config.progressiveSegmentDelivery)
        XCTAssertEqual(config.dolbyVisionHandling, .automatic)
        XCTAssertNil(config.sourceTailPrefetchBytes)
        XCTAssertFalse(config.boundsResumedHeadFetch)
        XCTAssertNil(config.sessionCacheHardLimitBytes)
        XCTAssertEqual(config.sourceOpenPolicy, LunaSourceOpenPolicy(firstByteTimeout: 15, sizeProbeTimeout: 25))

        var profile7Config = config
        profile7Config.dolbyVisionHandling = .baseLayerOnlyForProfile7
        XCTAssertEqual(profile7Config.dolbyVisionHandling, .baseLayerOnlyForProfile7)

    }
}
