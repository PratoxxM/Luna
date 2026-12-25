import XCTest
@testable import LunaEngineCore

final class LunaSubtitleLuminanceTests: XCTestCase {
    func testCurvesDifferentiateRoomsAndDynamicRangesWithoutPureWhite() {
        let rooms: [LunaRoomProfile] = [.stua, .standard, .kjellerstua]
        for preset in LunaSubtitlePreset.allCases {
            for format in LunaVideoFormat.allCases {
                let stua = LunaSubtitleLuminancePolicy.resolve(
                    dynamicRange: .confirmed(format),
                    roomProfile: .stua,
                    preset: preset
                )
                let std = LunaSubtitleLuminancePolicy.resolve(
                    dynamicRange: .confirmed(format),
                    roomProfile: .standard,
                    preset: preset
                )
                let kjeller = LunaSubtitleLuminancePolicy.resolve(
                    dynamicRange: .confirmed(format),
                    roomProfile: .kjellerstua,
                    preset: preset
                )

                XCTAssertLessThan(kjeller.textFill.r, stua.textFill.r)
                XCTAssertLessThan(kjeller.textFill.relativeLuminance, stua.textFill.relativeLuminance)
                XCTAssertLessThanOrEqual(std.textFill.relativeLuminance, stua.textFill.relativeLuminance + 1e-9)
                XCTAssertLessThan(kjeller.textFill.relativeLuminance, std.textFill.relativeLuminance)

                for spec in [stua, std, kjeller] {
                    XCTAssertLessThan(spec.textFill.maxChannel, 1.0)
                    XCTAssertLessThan(spec.bitmapMultiply.maxChannel, 1.0)
                    XCTAssertGreaterThanOrEqual(spec.textFill.r, spec.textFill.g)
                    XCTAssertGreaterThanOrEqual(spec.textFill.g, spec.textFill.b)
                    XCTAssertGreaterThan(spec.textFill.b, 0.0)
                    XCTAssertTrue(spec.isDynamicRangeConfirmed)
                    XCTAssertEqual(spec.videoFormat, format)
                }
            }

            for room in rooms {
                let sdr = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.sdr), roomProfile: room, preset: preset)
                let hlg = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hlg), roomProfile: room, preset: preset)
                let hdr10 = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10), roomProfile: room, preset: preset)
                let hdr10Plus = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10Plus), roomProfile: room, preset: preset)
                let dv = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.dolbyVision), roomProfile: room, preset: preset)

                XCTAssertLessThan(dv.textFill.relativeLuminance, hdr10.textFill.relativeLuminance)
                XCTAssertEqual(hdr10.textFill.relativeLuminance, hdr10Plus.textFill.relativeLuminance, accuracy: 1e-9)
                XCTAssertLessThanOrEqual(hdr10.textFill.relativeLuminance, hlg.textFill.relativeLuminance + 1e-9)
                XCTAssertLessThan(hlg.textFill.relativeLuminance, sdr.textFill.relativeLuminance)
            }
        }

        let unconfirmed = LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: .unconfirmedSent(.dolbyVision),
            roomProfile: .kjellerstua,
            preset: .warm75
        )
        XCTAssertFalse(unconfirmed.isDynamicRangeConfirmed)
        XCTAssertEqual(unconfirmed.roomKind, .kjellerstua)
        XCTAssertEqual(unconfirmed.videoFormat, .dolbyVision)
    }

    func testDimmerPresetsLowerTextAndThinTheOutline() {
        for format in [LunaVideoFormat.sdr, .hdr10, .dolbyVision] {
            let specs = [LunaSubtitlePreset.white100, .warm75, .warm60, .soft50].map {
                LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(format), roomProfile: .standard, preset: $0)
            }
            for (brighter, dimmer) in zip(specs, specs.dropFirst()) {
                XCTAssertGreaterThan(brighter.textFill.relativeLuminance, dimmer.textFill.relativeLuminance)
                XCTAssertGreaterThan(brighter.outline.strokeAlpha, dimmer.outline.strokeAlpha)
                XCTAssertGreaterThan(brighter.outline.strokeWidthPercent, dimmer.outline.strokeWidthPercent)
            }
        }
    }

    func testRichTextColorClampingAndHuePreservation() {
        let kjellerDV = LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: .confirmed(.dolbyVision),
            roomProfile: .kjellerstua,
            preset: .warm75
        )
        XCTAssertEqual(kjellerDV.richTextColor(for: nil), kjellerDV.textFill)
        XCTAssertEqual(kjellerDV.richTextColor(for: LunaSubtitleColor(r: 0, g: 0, b: 0)), LunaRGBColor(r: 0, g: 0, b: 0))

        let clampedWhite = kjellerDV.richTextColor(for: LunaSubtitleColor(r: 255, g: 255, b: 255))
        XCTAssertEqual(clampedWhite.r, kjellerDV.textFill.r, accuracy: 1e-4)
        XCTAssertEqual(clampedWhite.g, kjellerDV.textFill.g, accuracy: 1e-4)
        XCTAssertEqual(clampedWhite.b, kjellerDV.textFill.b, accuracy: 1e-4)
        XCTAssertLessThanOrEqual(clampedWhite.maxChannel, kjellerDV.curve.richTextMaxChannelCeiling)

        let clampedYellow = kjellerDV.richTextColor(for: LunaSubtitleColor(r: 255, g: 255, b: 0))
        XCTAssertEqual(clampedYellow.r, clampedYellow.g, accuracy: 1e-6)
        XCTAssertEqual(clampedYellow.b, 0.0, accuracy: 1e-6)
        XCTAssertLessThanOrEqual(clampedYellow.maxChannel, kjellerDV.curve.richTextMaxChannelCeiling)

        let clampedCyan = kjellerDV.richTextColor(for: LunaSubtitleColor(r: 0, g: 255, b: 255))
        XCTAssertEqual(clampedCyan.r, 0.0, accuracy: 1e-6)
        XCTAssertEqual(clampedCyan.g, clampedCyan.b, accuracy: 1e-6)

        let stuaSDR = LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: .confirmed(.sdr),
            roomProfile: .stua,
            preset: .white100
        )
        let paleWhite = stuaSDR.richTextColor(for: LunaSubtitleColor(r: 255, g: 248, b: 240))
        XCTAssertLessThanOrEqual(paleWhite.maxChannel, stuaSDR.curve.richTextMaxChannelCeiling)
        XCTAssertGreaterThan(paleWhite.r, paleWhite.b)
    }

    func testPGSBitmapFloorChromaPreservationAndOutlineBoost() {
        let kjellerSoftDV = LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: .confirmed(.dolbyVision),
            roomProfile: .kjellerstua,
            preset: .soft50
        )
        XCTAssertLessThan(kjellerSoftDV.textFill.relativeLuminance, 0.42)
        XCTAssertGreaterThanOrEqual(kjellerSoftDV.bitmapMultiply.relativeLuminance, 0.42 - 1e-9)

        let stuaSoftDV = LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: .confirmed(.dolbyVision),
            roomProfile: .stua,
            preset: .soft50
        )
        XCTAssertGreaterThanOrEqual(stuaSoftDV.bitmapMultiply.relativeLuminance, 0.48 - 1e-9)

        // Chroma lift narrows the G/R ratio compared with raw textFill so yellow PGS cues stay faithful.
        let rawGRRatio = kjellerSoftDV.textFill.g / kjellerSoftDV.textFill.r
        let multGRRatio = kjellerSoftDV.bitmapMultiply.g / kjellerSoftDV.bitmapMultiply.r
        XCTAssertGreaterThan(multGRRatio, rawGRRatio)
        XCTAssertLessThanOrEqual(multGRRatio, 1.0)

        // Jet-black PGS outlines remain exact zero after `.colorMultiply`.
        XCTAssertEqual(0.0 * kjellerSoftDV.bitmapMultiply.r, 0.0)
        XCTAssertEqual(0.0 * kjellerSoftDV.bitmapMultiply.g, 0.0)
        XCTAssertEqual(0.0 * kjellerSoftDV.bitmapMultiply.b, 0.0)

        let stuaOutline = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10), roomProfile: .stua, preset: .warm75).outline
        let stdOutline = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10), roomProfile: .standard, preset: .warm75).outline
        let kjellerOutline = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10), roomProfile: .kjellerstua, preset: .warm75).outline
        XCTAssertGreaterThan(stuaOutline.strokeWidthPercent, stdOutline.strokeWidthPercent)
        XCTAssertGreaterThan(stdOutline.strokeWidthPercent, kjellerOutline.strokeWidthPercent)
        XCTAssertGreaterThan(stuaOutline.strokeAlpha, stdOutline.strokeAlpha)
        XCTAssertGreaterThan(stdOutline.strokeAlpha, kjellerOutline.strokeAlpha)

        let outline100 = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10), roomProfile: .standard, preset: .white100).outline
        let outline75 = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10), roomProfile: .standard, preset: .warm75).outline
        let outline60 = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10), roomProfile: .standard, preset: .warm60).outline
        let outline50 = LunaSubtitleLuminancePolicy.resolve(dynamicRange: .confirmed(.hdr10), roomProfile: .standard, preset: .soft50).outline
        XCTAssertGreaterThan(outline100.strokeAlpha, outline75.strokeAlpha)
        XCTAssertGreaterThan(outline75.strokeAlpha, outline60.strokeAlpha)
        XCTAssertGreaterThan(outline60.strokeAlpha, outline50.strokeAlpha)
    }
}
