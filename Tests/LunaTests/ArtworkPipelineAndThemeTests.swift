import AetherBridge
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import MediaPlayer
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class ArtworkPipelineAndThemeTests: XCTestCase {
    // MARK: - BlurHashImageCache & ArtworkPipeline (CoreGraphics / ImageIO / MediaPlayer)

    func testBlurHashImageCacheCoalescingCancellationAndPipelineClearAll() async throws {
        let sampleHash = "LEHV6nWB2yk8pyo0adR*.7kCMdnj"
        BlurHashDecoder.clearCache()
        defer { BlurHashDecoder.clearCache() }

        let standard = BlurHashDecoder.decode(sampleHash, width: 32, height: 24, punch: 1.0)
        XCTAssertEqual(standard?.width, 32)
        XCTAssertEqual(standard?.height, 24)
        XCTAssertNotNil(BlurHashDecoder.decode(sampleHash, width: 32, height: 24, punch: 1.4))
        XCTAssertNotNil(BlurHashDecoder.cachedImage(sampleHash, width: 32, height: 24, punch: 1.0))
        XCTAssertNotNil(BlurHashDecoder.cachedImage(sampleHash, width: 32, height: 24, punch: 1.4))
        XCTAssertNil(BlurHashDecoder.decode("short", width: 32, height: 24, punch: 1.0))
        XCTAssertNil(BlurHashDecoder.decode(nil, width: 32, height: 24, punch: 1.0))

        BlurHashDecoder.clearCache()
        let invalid = await BlurHashDecoder.decodeAsync("bad", width: 64, height: 48)
        XCTAssertNil(invalid)
        let zeroDim = await BlurHashDecoder.decodeAsync(sampleHash, width: 0, height: 48)
        XCTAssertNil(zeroDim)

        let results = await withTaskGroup(of: CGImage?.self) { group in
            for _ in 0..<12 {
                group.addTask {
                    await BlurHashDecoder.decodeAsync(sampleHash, width: 64, height: 48, punch: 1.0)
                }
            }
            var collected: [CGImage] = []
            for await item in group {
                if let item { collected.append(item) }
            }
            return collected
        }
        XCTAssertEqual(results.count, 12)
        let first = try XCTUnwrap(results.first)
        for image in results {
            XCTAssertTrue(image === first, "Concurrent BlurHash callers must share one decoded CGImage")
        }

        BlurHashDecoder.clearCache()
        let preCancelled = Task { () -> CGImage? in
            while !Task.isCancelled { await Task.yield() }
            return await BlurHashDecoder.decodeAsync(sampleHash, width: 32, height: 24, punch: 1.0)
        }
        preCancelled.cancel()
        let cancelledImage = await preCancelled.value
        XCTAssertNil(cancelledImage)
        XCTAssertNil(BlurHashDecoder.cachedImage(sampleHash, width: 32, height: 24, punch: 1.0))

        XCTAssertNotNil(BlurHashDecoder.decode(sampleHash, width: 32, height: 24))
        await ArtworkPipeline.shared.clearAll()
        XCTAssertNil(BlurHashDecoder.cachedImage(sampleHash, width: 32, height: 24))
    }

    func testArtworkPipelineSubjectBridgingGrayscaleDecodeAndOffMainNowPlayingArtwork() async throws {
        let host = "artwork-gray-\(UUID().uuidString.lowercased()).local"
        try await withCleanArtworkPipeline(host: host) {
            let lanHostA = try XCTUnwrap(URL(string: "http://lunacore.local:8090/api/tv/v2/artwork/123?w=600"))
            let lanHostB = try XCTUnwrap(URL(string: "https://lunacore.example.test:8920/api/tv/v2/artwork/123?w=600"))
            XCTAssertEqual(ArtworkPipeline.rawIdentity(for: lanHostA), ArtworkPipeline.rawIdentity(for: lanHostB))
            XCTAssertNotEqual(ArtworkPipeline.cacheKey(for: lanHostA, maxPixelSize: 480), ArtworkPipeline.cacheKey(for: lanHostA, maxPixelSize: 960))

            let w1280URL = try XCTUnwrap(URL(string: "https://image.tmdb.org/t/p/w1280/severance_hero.jpg"))
            let orig4KURL = try XCTUnwrap(URL(string: "https://image.tmdb.org/t/p/original/severance_hero.jpg"))
            let sampleCG = try XCTUnwrap(BlurHashDecoder.decode("LEHV6nWB2yk8pyo0adR*.7kCMdnj", width: 64, height: 36))
            ArtworkPipeline.shared.insertMemoryCachedImage(sampleCG, url: w1280URL, maxPixelSize: 1280)
            let bridgedHit = ArtworkPipeline.shared.anyMemoryCachedImage(for: orig4KURL, preferredMaxPixelSize: 3840)
            XCTAssertTrue(bridgedHit?.image === sampleCG)

            struct UncheckedArtworkBox: @unchecked Sendable {
                let artwork: MPMediaItemArtwork
            }
            let box = await MainActor.run {
                UncheckedArtworkBox(artwork: NowPlayingArtworkFactory.makeArtwork(cgImage: sampleCG))
            }
            let renderedSize = await Task.detached(priority: .userInitiated) {
                box.artwork.image(at: CGSize(width: 64, height: 36))?.size
            }.value
            XCTAssertEqual(renderedSize, CGSize(width: 64, height: 36))

            let graySpace = CGColorSpaceCreateDeviceGray()
            var grayPixels = [UInt8](repeating: 180, count: 16 * 16)
            let grayCG: CGImage = try grayPixels.withUnsafeMutableBytes { rawBuf in
                let ctx = try XCTUnwrap(CGContext(data: rawBuf.baseAddress, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16, space: graySpace, bitmapInfo: CGImageAlphaInfo.none.rawValue))
                return try XCTUnwrap(ctx.makeImage())
            }
            let pngData = NSMutableData()
            let dest = try XCTUnwrap(CGImageDestinationCreateWithData(pngData as CFMutableData, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(dest, grayCG, nil)
            XCTAssertTrue(CGImageDestinationFinalize(dest))
            let pngBytes = pngData as Data

            MockURLProtocol.register(host: host) { request in
                let url = try XCTUnwrap(request.url)
                let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                return (resp, pngBytes)
            }
            let client = try MockURLProtocol.makeClient(host: host)
            let grayURL = try XCTUnwrap(URL(string: "http://\(host):8090/api/tv/v2/img/grayscale.png"))
            let loadedGray = await ArtworkPipeline.shared.loadImage(url: grayURL, maxPixelSize: 1920, client: client)
            XCTAssertEqual(loadedGray?.width, 16)
            XCTAssertEqual(loadedGray?.height, 16)

            // A19 2 GiB disk cap & 900 MiB playback memory shed floor
            XCTAssertEqual(ArtworkPipeline.defaultDiskMaxBytes, 2 * 1_073_741_824)
            let preservedURL = try XCTUnwrap(URL(string: "http://\(host):8090/api/tv/v2/img/preserved.png"))
            let sheddableURL = try XCTUnwrap(URL(string: "http://\(host):8090/api/tv/v2/img/sheddable.png"))
            ArtworkPipeline.shared.insertMemoryCachedImage(sampleCG, url: preservedURL, maxPixelSize: 1920)
            ArtworkPipeline.shared.insertMemoryCachedImage(sampleCG, url: sheddableURL, maxPixelSize: 480)
            ArtworkPipeline.shared.enterPlaybackMemoryMode(preservedURLs: [preservedURL], availableMemoryBytes: 1_500 * 1_048_576)
            XCTAssertTrue(ArtworkPipeline.shared.isPlaybackActive)
            XCTAssertNotNil(ArtworkPipeline.shared.anyMemoryCachedImage(for: sheddableURL, preferredMaxPixelSize: 480))
            ArtworkPipeline.shared.enterPlaybackMemoryMode(preservedURLs: [preservedURL], availableMemoryBytes: 400 * 1_048_576)
            XCTAssertNil(ArtworkPipeline.shared.anyMemoryCachedImage(for: sheddableURL, preferredMaxPixelSize: 480))
            XCTAssertNotNil(ArtworkPipeline.shared.anyMemoryCachedImage(for: preservedURL, preferredMaxPixelSize: 1920))
            ArtworkPipeline.shared.exitPlaybackMemoryMode()
            XCTAssertFalse(ArtworkPipeline.shared.isPlaybackActive)
        }
    }

    func testArtworkPipelineCorruptDiskEvictionHTTP200GuardCancellationAndRollover() async throws {
        let host = "artwork-resilience-\(UUID().uuidString.lowercased()).local"
        try await withCleanArtworkPipeline(host: host) {
            let validPNG = try PlayerTestFixtures.makeImageData(utType: "public.png", width: 16, height: 16)
            let requestCount = TestLockedBox(0)
            MockURLProtocol.register(host: host) { request in
                let reqURL = try XCTUnwrap(request.url)
                let resp = try XCTUnwrap(HTTPURLResponse(url: reqURL, statusCode: 200, httpVersion: nil, headerFields: nil))
                if reqURL.path.hasSuffix("corrupt_http.png") {
                    let attempt = requestCount.withLock { count -> Int in count += 1; return count }
                    if attempt == 1 {
                        return (resp, Data("<html>502 Bad Gateway</html>".utf8))
                    }
                }
                return (resp, validPNG)
            }
            let client = try MockURLProtocol.makeClient(host: host)

            // 1. Corrupt disk file is evicted synchronously and recovered on next load
            let diskCorruptURL = try XCTUnwrap(URL(string: "http://\(host):8090/api/tv/v2/img/poster/tmdb/corrupt_disk.png"))
            let diskFileURL = ArtworkPipeline.diskFileURL(for: diskCorruptURL)
            try FileManager.default.createDirectory(at: ArtworkPipeline.imageCacheDirectoryURL, withIntermediateDirectories: true)
            try Data("corrupt-bytes-not-an-image".utf8).write(to: diskFileURL, options: .atomic)

            let firstLoad = await ArtworkPipeline.shared.loadImage(url: diskCorruptURL, maxPixelSize: 480, client: client)
            XCTAssertNil(firstLoad)
            XCTAssertFalse(FileManager.default.fileExists(atPath: diskFileURL.path))

            let secondLoad = await ArtworkPipeline.shared.loadImage(url: diskCorruptURL, maxPixelSize: 480, client: client)
            XCTAssertEqual(secondLoad?.width, 16)
            for _ in 0..<100 where !FileManager.default.fileExists(atPath: diskFileURL.path) {
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            XCTAssertEqual(try Data(contentsOf: diskFileURL), validPNG)
            let committedTempFiles = (try? FileManager.default.contentsOfDirectory(
                at: ArtworkPipeline.imageCacheDirectoryURL, includingPropertiesForKeys: nil
            ))?.filter { $0.pathExtension == "tmp" } ?? []
            XCTAssertTrue(committedTempFiles.isEmpty)

            // 2. Corrupt HTTP 200 payload is never persisted to disk and recovers on retry
            let httpCorruptURL = try XCTUnwrap(URL(string: "http://\(host):8090/api/tv/v2/img/poster/tmdb/corrupt_http.png"))
            let httpDiskURL = ArtworkPipeline.diskFileURL(for: httpCorruptURL)
            let badLoad = await ArtworkPipeline.shared.loadImage(url: httpCorruptURL, maxPixelSize: 480, client: client)
            XCTAssertNil(badLoad)
            try? await Task.sleep(nanoseconds: 40_000_000)
            XCTAssertFalse(FileManager.default.fileExists(atPath: httpDiskURL.path))
            let recoveredLoad = await ArtworkPipeline.shared.loadImage(url: httpCorruptURL, maxPixelSize: 480, client: client)
            XCTAssertEqual(recoveredLoad?.width, 16)

            // 3. Cancelled loadImage preserves valid cached disk file
            let cancelURL = try XCTUnwrap(URL(string: "http://\(host):8090/api/tv/v2/img/poster/tmdb/valid_cancel.png"))
            let cancelDiskURL = ArtworkPipeline.diskFileURL(for: cancelURL)
            try validPNG.write(to: cancelDiskURL, options: .atomic)
            let cancelledTask = Task { () -> CGImage? in
                while !Task.isCancelled { await Task.yield() }
                return await ArtworkPipeline.shared.loadImage(url: cancelURL, maxPixelSize: 780, client: client)
            }
            cancelledTask.cancel()
            let cancelledRes = await cancelledTask.value
            XCTAssertNil(cancelledRes)
            XCTAssertEqual(try Data(contentsOf: cancelDiskURL), validPNG)

            // 4. Truncated PNG rejection & stale generation guard
            let truncatedPNG = Data(validPNG.prefix(40))
            XCTAssertTrue(ArtworkPipeline.isDecodableImagePayload(validPNG))
            XCTAssertFalse(ArtworkPipeline.isDecodableImagePayload(truncatedPNG))

            let truncURL = try XCTUnwrap(URL(string: "http://\(host):8090/api/tv/v2/img/poster/tmdb/truncated.png"))
            let rawKey = ArtworkPipeline.rawIdentity(for: truncURL)
            let truncDiskURL = ArtworkPipeline.diskFileURL(for: truncURL)
            let pin = ArtworkPipeline.shared.diskMutation.pin(key: rawKey)
            withExtendedLifetime(pin.lease) {
                ArtworkPipeline.shared.evictCorruptDiskFile(at: truncDiskURL, rawKey: rawKey, clearEpoch: pin.clearEpoch, expectedGeneration: pin.generation)
            }
            XCTAssertNotEqual(ArtworkPipeline.shared.diskMutation.generation(for: rawKey), pin.generation)
            ArtworkPipeline.shared.scheduleDiskWrite(data: truncatedPNG, to: truncDiskURL, rawKey: rawKey, clearEpoch: pin.clearEpoch, expectedGeneration: pin.generation, lease: pin.lease)
            try? await Task.sleep(nanoseconds: 50_000_000)
            XCTAssertFalse(FileManager.default.fileExists(atPath: truncDiskURL.path))
            let abortedTempFiles = (try? FileManager.default.contentsOfDirectory(
                at: ArtworkPipeline.imageCacheDirectoryURL, includingPropertiesForKeys: nil
            ))?.filter { $0.pathExtension == "tmp" } ?? []
            XCTAssertTrue(abortedTempFiles.isEmpty)
        }

        // 5. DiskMutationCoordinator 2048-key rollover pins active key lease
        let coordinator = ArtworkPipeline.DiskMutationCoordinator()
        var activeLease: ArtworkPipeline.DiskKeyLease?
        let pinnedGeneration: UInt64
        do {
            let pin = coordinator.pin(key: "active-key")
            pinnedGeneration = pin.generation
            activeLease = pin.lease
        }
        withExtendedLifetime(activeLease) {
            for i in 0..<2_500 { _ = coordinator.advanceGeneration(for: "idle-\(i)") }
            XCTAssertLessThanOrEqual(coordinator.trackedKeyCount, 2048)
            XCTAssertEqual(coordinator.generation(for: "active-key"), pinnedGeneration)
        }
        let updatedGen = coordinator.advanceGeneration(for: "active-key")
        activeLease = nil
        for i in 2_500..<5_000 { _ = coordinator.advanceGeneration(for: "idle-\(i)") }
        XCTAssertLessThanOrEqual(coordinator.trackedKeyCount, 2048)
        XCTAssertGreaterThan(coordinator.generation(for: "active-key"), updatedGen)
    }

    // MARK: - LunaTheme, Tokens, WCAG Contrast & Warm Lampelys Surfaces

    func testTokensTypographyFloorWarmPaletteContrastAndAssetHygiene() throws {
        XCTAssertEqual(6.0 * LunaTokens.Layout.gridPosterW + 5.0 * LunaTokens.Layout.gridCardGap, 1740.0)
        XCTAssertGreaterThanOrEqual(LunaTheme.Font.minimumPointSizeFloor, 22.0)
        XCTAssertFalse(LunaTheme.Font.allFixedPointSizes.isEmpty)
        for (role, size) in LunaTheme.Font.allFixedPointSizes {
            XCTAssertGreaterThanOrEqual(size, LunaTheme.Font.minimumPointSizeFloor, "Role \(role) below 22 pt floor")
        }

        XCTAssertEqual(LunaRoomAtmosphere.resolve(atmosphere: nil, hardwareProfile: "dv-fel-714", roomName: "Kjellerstua"), .cinema)
        XCTAssertEqual(LunaRoomAtmosphere.resolve(atmosphere: nil, hardwareProfile: "hdr10-512", roomName: "Stua"), .living)

        try assertRGB(LunaTheme.espressoBase, r: 23, g: 19, b: 15)
        try assertRGB(LunaTheme.walnutGlow, r: 33, g: 26, b: 20)
        try assertRGB(LunaTheme.champagneLight, r: 214, g: 183, b: 122)
        try assertRGB(LunaTheme.champagneDeep, r: 181, g: 146, b: 84)
        try assertRGB(LunaTheme.ctaBronzeLight, r: 194, g: 160, b: 112)
        try assertRGB(LunaTheme.ctaBronzeDeep, r: 162, g: 126, b: 80)
        try assertRGB(LunaTheme.espressoInk, r: 26, g: 17, b: 9)
        try assertRGB(LunaTheme.linenPrimary, r: 244, g: 235, b: 221)
        try assertRGB(LunaTheme.sandMuted, r: 184, g: 169, b: 151)
        try assertRGB(LunaTheme.warmSpecular, r: 255, g: 244, b: 232)
        try assertRGB(LunaTheme.terracottaAlert, r: 217, g: 119, b: 87)

        try assertRGB(LunaTheme.canvas, r: 23, g: 19, b: 15)
        try assertRGB(LunaTheme.surface, r: 33, g: 26, b: 20)
        try assertRGB(LunaTheme.surfaceRaised, r: 41, g: 33, b: 25)
        try assertRGB(LunaTheme.linen, r: 244, g: 235, b: 221)
        try assertRGB(LunaTheme.moonlight, r: 184, g: 169, b: 151)
        try assertRGB(LunaTheme.muted, r: 166, g: 151, b: 134)
        try assertRGB(LunaTheme.amber, r: 214, g: 183, b: 122)
        try assertRGB(LunaTheme.warn, r: 224, g: 168, b: 75)
        try assertRGB(LunaTheme.danger, r: 217, g: 119, b: 87)
        try assertRGB(LunaTheme.statusOk, r: 94, g: 191, b: 142)

        let glass = try rgbaComponents(LunaTheme.cinemaGlass)
        XCTAssertEqual(glass.a, 0.92, accuracy: 0.01)
        XCTAssertEqual(try rgbaComponents(LunaTheme.warmBorder).a, 0.09, accuracy: 0.01)
        XCTAssertEqual(LunaTheme.horizontalGutter, 80.0, accuracy: 0.01)

        for warmToken in [
            LunaTheme.espressoBase, LunaTheme.walnutGlow, LunaTheme.surface, LunaTheme.surfaceRaised,
            LunaTheme.surfaceSelected, LunaTheme.linenPrimary, LunaTheme.sandMuted, LunaTheme.muted,
            LunaTheme.champagneLight, LunaTheme.champagneDeep, LunaTheme.espressoInk, LunaTheme.warmSpecular,
            LunaTheme.warn, LunaTheme.terracottaAlert,
        ] {
            let c = try rgbaComponents(warmToken)
            XCTAssertGreaterThanOrEqual(c.r + 0.002, c.g)
            XCTAssertGreaterThanOrEqual(c.g + 0.002, c.b)
        }

        XCTAssertGreaterThan(try contrastRatio(foreground: LunaTheme.linenPrimary, background: LunaTheme.espressoBase), 15.0)
        XCTAssertGreaterThan(try contrastRatio(foreground: LunaTheme.sandMuted, background: LunaTheme.surfaceRaised), 6.5)
        XCTAssertGreaterThan(try contrastRatio(foreground: LunaTheme.champagneLight, background: LunaTheme.surfacePanel), 8.5)
        XCTAssertGreaterThan(try contrastRatio(foreground: LunaTheme.muted, background: LunaTheme.espressoBase), 6.2)
        XCTAssertGreaterThan(try contrastRatio(foreground: LunaTheme.espressoInk, background: LunaTheme.champagneDeep), 6.0)
        XCTAssertGreaterThan(try contrastRatio(foreground: LunaTheme.espressoInk, background: LunaTheme.ctaBronzeDeep), 4.5)
        XCTAssertGreaterThan(try contrastRatio(foreground: LunaTheme.terracottaAlert, background: LunaTheme.espressoBase), 5.0)

        let accentUI = try XCTUnwrap(UIColor(named: "AccentColor"))
        let resolved = accentUI.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&r, green: &g, blue: &b, alpha: &a))
        XCTAssertEqual(Double(r), 0.839, accuracy: 0.015)
        XCTAssertEqual(Double(g), 0.718, accuracy: 0.015)
        XCTAssertEqual(Double(b), 0.478, accuracy: 0.015)
    }

    @MainActor
    func testLampelysControlsCachedArtworkMemoAndDarkTextFieldSurfaces() throws {
        XCTAssertEqual(LunaFocusStyle.scaleEffect(for: .card, isFocused: true), 1.048, accuracy: 0.001)
        XCTAssertEqual(LunaFocusStyle.scaleEffect(for: .listRow, isFocused: true), 1.015, accuracy: 0.001)
        XCTAssertEqual(LunaFocusStyle.scaleEffect(for: .control, isFocused: true), 1.045, accuracy: 0.001)
        XCTAssertEqual(LunaFocusStyle.glowBlur, 24.0, accuracy: 0.001)
        XCTAssertEqual(LunaFocusStyle.glowOpacity, 0.14, accuracy: 0.001)
        XCTAssertEqual(LunaFocusStyle.borderWidth, 0.8, accuracy: 0.001)
        XCTAssertEqual(LunaFocusStyle.cardBorderWidth, 1.25, accuracy: 0.001)
        XCTAssertEqual(LunaFocusStyle.springResponse, 0.26, accuracy: 0.001)
        XCTAssertEqual(LunaFocusStyle.springDamping, 0.80, accuracy: 0.001)

        try assertRGB(LunaPillButton.resolveIconForeground(isFocused: false, isSelected: true, prominence: .glassPill, accent: .amber), r: 214, g: 183, b: 122)
        try assertRGB(LunaPillButton.resolveLabelForeground(isFocused: true, isSelected: false, prominence: .glassPill, accent: .amber), r: 244, g: 235, b: 221)
        try assertRGB(LunaPillButton.resolveLabelForeground(isFocused: false, isSelected: false, prominence: .primary, accent: .amber), r: 232, g: 222, b: 206)
        try assertRGB(LunaPillButton.resolveIconForeground(isFocused: false, isSelected: false, prominence: .primary, accent: .amber), r: 200, g: 172, b: 120)
        try assertRGB(LunaPillButton.resolveLabelForeground(isFocused: true, isSelected: false, prominence: .primary, accent: .amber), r: 244, g: 235, b: 221)
        try assertRGB(LunaPillButton.resolveIconForeground(isFocused: true, isSelected: false, prominence: .primary, accent: .amber), r: 244, g: 235, b: 221)
        XCTAssertFalse(LunaPillButton.showsFocusedOuterRing(isFocused: false, isSelected: false, prominence: .primary))
        XCTAssertFalse(LunaPillButton.showsFocusedOuterRing(isFocused: true, isSelected: false, prominence: .primary))
        try assertRGB(LunaPillButton.resolveLabelForeground(isFocused: false, isSelected: true, emphasizedSelection: true, prominence: .glassPill, accent: .amber), r: 214, g: 183, b: 122)
        XCTAssertFalse(LunaPillButton.showsFocusedOuterRing(isFocused: true, isSelected: true, emphasizedSelection: true, prominence: .glassPill))
        XCTAssertEqual(LunaSegmentedControlState.resolve(isSelected: true, isFocused: true), .selectedFocused)
        XCTAssertEqual(LunaSegmentedControlState.resolve(isSelected: true, isFocused: false), .selectedUnfocused)
        XCTAssertEqual(LunaSegmentedControlState.resolve(isSelected: false, isFocused: true), .unselectedFocused)
        XCTAssertEqual(LunaSegmentedControlState.resolve(isSelected: false, isFocused: false), .unselectedUnfocused)
        XCTAssertEqual(LunaSegmentedControlState.unselectedFocused.borderColor, .clear)
        XCTAssertEqual(LunaSegmentedControlState.selectedFocused.borderColor, .clear)
        XCTAssertEqual(LunaSegmentedControlState.selectedUnfocused.textColor, LunaTheme.primaryRestingIconColor)
        XCTAssertEqual(LunaSegmentedControlState.unselectedFocused.textColor, LunaTheme.linenPrimary)
        XCTAssertEqual(LunaSegmentedControlState.selectedFocused.textColor(hdrSafe: true), LunaTheme.hdrSafeTextPrimary)
        XCTAssertEqual(LunaSegmentedControlState.selectedUnfocused.fillColor, LunaTheme.segmentSelectedFill)
        XCTAssertEqual(LunaSegmentedControlState.selectedUnfocused.contourBorderColor, LunaTheme.champagneLight.opacity(0.32))
        XCTAssertEqual(LunaSegmentedControlState.selectedUnfocused.contourBorderWidth, 1.0, accuracy: 0.001)
        XCTAssertEqual(LunaTheme.rowSeparator, LunaTheme.linenPrimary.opacity(0.06))
        XCTAssertEqual(LunaPillButton.resolveLabelForeground(isFocused: true, isSelected: false, prominence: .primary, accent: .amber, hdrSafe: true), LunaTheme.hdrSafeTextPrimary)
        XCTAssertEqual(LunaToggleSwitch.resolveTrackFill(isOn: true, isFocused: false), LunaTheme.toggleOnTrackResting)
        XCTAssertEqual(LunaToggleSwitch.resolveThumbFill(isOn: true, isFocused: false), LunaTheme.toggleOnThumbResting)
        XCTAssertEqual(LunaToggleSwitch.resolveThumbFill(isOn: false, isFocused: false), LunaTheme.sandMuted.opacity(0.76))
        XCTAssertEqual(LunaToggleSwitch.resolveBorderColor(isOn: false, isFocused: true), LunaTheme.controlFocusedBorderColor)
        XCTAssertEqual(LunaPillButton.resolveTrailingDotColor(isFocused: false), LunaTheme.sandMuted)
        XCTAssertEqual(LunaPillButton.resolveTrailingDotColor(isFocused: true), LunaTheme.champagneLight)
        XCTAssertEqual(LunaPillButton.resolveTrailingDotColor(isFocused: true, prominence: .primary), LunaTheme.linenPrimary)
        XCTAssertEqual(LunaListRow.resolveLeadingIconColor(isDestructive: true, isFocused: false), LunaTheme.terracottaAlert)
        XCTAssertEqual(LunaListRow.resolveTitleColor(isDestructive: false, dimUnfocusedTitle: true, isFocused: true, isSelected: false), LunaTheme.linenPrimary)

        XCTAssertEqual(LunaGlassStyle.cardBaseOpacity, 0.66, accuracy: 0.001)
        XCTAssertEqual(LunaGlassStyle.modalBaseOpacity, 0.90, accuracy: 0.001)
        XCTAssertEqual(LunaSmokedBadge.defaultBaseOpacity, 0.78, accuracy: 0.001)
        XCTAssertEqual(LunaSelectableRow.focusedScale, 1.015, accuracy: 0.001)
        XCTAssertEqual(
            LunaSelectableRow.resolveBackgroundColor(isFocused: true, isSelected: false, isDestructive: false),
            LunaTheme.surfaceCard
        )
        XCTAssertEqual(
            LunaSelectableRow.resolveBackgroundColor(isFocused: false, isSelected: true, isDestructive: false),
            LunaTheme.champagneLight.opacity(0.07)
        )
        XCTAssertEqual(LunaTheme.modalRowRadius, 12.0, accuracy: 0.001)
        XCTAssertEqual(LunaSelectableRow.resolveBackgroundColor(isFocused: false, isSelected: false, isDestructive: false, usesRestingCardSurface: true), LunaTheme.gridCellRestingFill)
        XCTAssertEqual(LunaSectionHeader<EmptyView>.resolveTitleFont(usesSerif: true), LunaTheme.Font.sectionSerif)
        XCTAssertEqual(LunaCardProgressBar.fillColor, LunaTheme.progressBronze)
        let stars = AmbientBackdropView.nordicStars
        XCTAssertFalse(stars.isEmpty)
        XCTAssertTrue(stars.allSatisfy { $0.y > 0 && $0.y <= 0.16 && $0.opacity <= 0.16 })
        XCTAssertEqual(Set(stars.map(\.layer)), [1, 2, 3])
        XCTAssertTrue((2...3).contains(stars.filter(\.isFourPointGlint).count))

        let crescentPoints = LunaCrescentGeometry.crescentPoints(side: 100, center: CGPoint(x: 50, y: 50))
        XCTAssertGreaterThan(crescentPoints.count, 100)
        XCTAssertFalse(crescentPoints.contains(where: { $0.x > 64 && $0.y < 33 }))

        XCTAssertTrue(TopBarTabPillButton.shouldShowRestingActiveIndicator(isActive: true, isFocused: false, isBarFocused: false))
        XCTAssertFalse(TopBarTabPillButton.shouldShowRestingActiveIndicator(isActive: true, isFocused: false, isBarFocused: true))
        XCTAssertEqual(TopBarTabPillButton.resolveTextColor(isActive: true, isFocused: false, isBarFocused: true), LunaTheme.sandMuted)

        XCTAssertFalse(LunaCardProgressBar(percent: 2.0, trackWidth: 400).isVisible)
        XCTAssertTrue(LunaCardProgressBar(percent: 50.0, trackWidth: 400).isVisible)
        XCTAssertFalse(LunaCardProgressBar(percent: 95.0, trackWidth: 400).isVisible)
        XCTAssertEqual(LunaTierDotView.resolveIndicatorStyle(for: TvAvailabilityInfo(state: "instant", tier: "nvme")), .nvme)
        XCTAssertEqual(LunaTierDotView.resolveIndicatorStyle(for: TvAvailabilityInfo(state: "instant", tier: "archive")), .archive)
        XCTAssertEqual(LunaTierDotView.resolveIndicatorStyle(for: TvAvailabilityInfo(state: "remote", tier: "vfs")), .none)

        // CachedArtworkView key-matched image selection, epoch skip policy & URL memoization
        let staleImg = try XCTUnwrap(BlurHashDecoder.decode("LEHV6nWB2yk8pyo0adR*.7kCMdnj", width: 8, height: 12))
        let freshImg = try XCTUnwrap(BlurHashDecoder.decode("LEHV6nWB2yk8pyo0adR*.7kCMdnj", width: 16, height: 9))
        defer { BlurHashDecoder.clearCache() }

        XCTAssertTrue(
            CachedArtworkView.selectKeyMatchedImage(
                expectedKey: "movie-A#px750", stateKey: "movie-A#px750", stateImage: staleImg, memoryFallback: { nil }
            ) === staleImg
        )
        XCTAssertTrue(
            CachedArtworkView.selectKeyMatchedImage(
                expectedKey: "movie-B#px750", stateKey: "movie-A#px750", stateImage: staleImg, memoryFallback: { freshImg }
            ) === freshImg
        )
        XCTAssertTrue(CachedArtworkView.shouldSkipAsyncLoad(
            targetImageKey: "movie-1#px820", currentMemoryEpoch: 4, retainDuringPlayback: true,
            loadedKey: "movie-1#px820", loadedIsExact: true, loadedEpoch: 3,
            syncHitKey: nil, syncHitIsExact: false, syncHitEpoch: 0
        ))
        XCTAssertFalse(CachedArtworkView.shouldSkipAsyncLoad(
            targetImageKey: "movie-1#px820", currentMemoryEpoch: 4, retainDuringPlayback: false,
            loadedKey: "movie-1#px820", loadedIsExact: true, loadedEpoch: 3,
            syncHitKey: "movie-1#px820", syncHitIsExact: true, syncHitEpoch: 3
        ))

        let memo = ArtworkURLMemoBox()
        let baseA = try XCTUnwrap(URL(string: "http://lunacore-a.local:8090"))
        var resolverCalls = 0
        _ = memo.resolve(path: "/api/tv/v2/img/card/1", baseURL: baseA, target: .poster2x) {
            resolverCalls += 1
            return URL(string: "http://lunacore-a.local:8090/api/tv/v2/img/card/1")
        }
        _ = memo.resolve(path: "/api/tv/v2/img/card/1", baseURL: baseA, target: .poster2x) {
            resolverCalls += 1
            return nil
        }
        XCTAssertEqual(resolverCalls, 1)

        // Focused LunaTextField stays dark espresso and hidden keyboard host is non-focusable
        let focusedSurface = UIColor(LunaTextField.resolveSurfaceColor(isFocused: true))
        var fr: CGFloat = 0, fg: CGFloat = 0, fb: CGFloat = 0, fa: CGFloat = 0
        XCTAssertTrue(focusedSurface.getRed(&fr, green: &fg, blue: &fb, alpha: &fa))
        XCTAssertLessThan(Double(fr), 0.30)
        XCTAssertLessThan(Double(fg), 0.25)
        XCTAssertLessThan(Double(fb), 0.25)

        let hiddenTF = NonFocusableTVTextField(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        XCTAssertFalse(hiddenTF.canBecomeFocused)
    }

    private func withCleanArtworkPipeline(host: String, _ body: () async throws -> Void) async throws {
        await ArtworkPipeline.shared.clearAll()
        do {
            try await body()
        } catch {
            MockURLProtocol.unregister(host: host)
            await ArtworkPipeline.shared.clearAll()
            throw error
        }
        MockURLProtocol.unregister(host: host)
        await ArtworkPipeline.shared.clearAll()
    }

    private func assertRGB(_ color: Color, r: Double, g: Double, b: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        let c = try rgbaComponents(color)
        XCTAssertEqual(c.r, r / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(c.g, g / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(c.b, b / 255.0, accuracy: 0.01, file: file, line: line)
    }

    private func rgbaComponents(_ color: Color) throws -> (r: Double, g: Double, b: Double, a: Double) {
        let ui = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if !ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            throw NSError(domain: "ColorTest", code: 1)
        }
        return (Double(r), Double(g), Double(b), Double(a))
    }

    private func relativeLuminance(_ color: Color) throws -> Double {
        let (r, g, b, _) = try rgbaComponents(color)
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    private func contrastRatio(foreground: Color, background: Color) throws -> Double {
        let l1 = try relativeLuminance(foreground)
        let l2 = try relativeLuminance(background)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    // MARK: - Playback Memory Mode & EmbeddedFontRegistry CoreText Lifecycle

    @MainActor
    func testArtworkPlaybackMemoryModeAndEmbeddedFontRegistry() async throws {
        defer { BlurHashDecoder.clearCache() }

        let familyName = "LunaTestFont\(UUID().uuidString.filter(\.isHexDigit).prefix(8))"
        let tempDir = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first? .appendingPathComponent("Luna/EmbeddedFonts/ttf-\(UUID().uuidString.lowercased())", isDirectory: true))
        let registry = EmbeddedFontRegistry(cacheDirectoryURL: tempDir)
        defer { registry.clearAndUnregisterAll() }

        registry.ingestRawAttachments([EmbeddedFontRegistry.RawFontAttachment(filename: "corrupt.ttf", mimeType: "font/ttf", data: Data("invalid".utf8))])
        await registry.activeIngestTask?.value
        XCTAssertEqual(registry.registeredFontCount, 0)

        registry.ingest(attachments: [FontAttachment(filename: "LunaTestFont.ttf", mimeType: "font/ttf", data: Self.makeMinimalTrueTypeFontData(familyName: familyName))])
        await registry.activeIngestTask?.value
        XCTAssertEqual(registry.registeredFontCount, 1)
        let descriptor = try XCTUnwrap(registry.descriptor(forFontName: "@\(familyName)"))
        XCTAssertEqual(CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String, familyName)
        XCTAssertEqual(CTFontGetSize(LunaTheme.Font.subtitleCueCTFont(descriptor: descriptor, size: 14, isBold: false, isItalic: false)), 22.0)

        registry.clearAndUnregisterAll()
        XCTAssertEqual(registry.registeredFontCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.path))
    }

    func testBackgroundLifecycleMemoryWarningNoEpochBumpAndReservedInteractivePermits() async throws {
        let host = "artwork-bg-perm-\(UUID().uuidString.lowercased()).local"
        try await withCleanArtworkPipeline(host: host) {
            let didBecomeActive = TestLockedBox(false)
            let obs = NotificationCenter.default.addObserver(
                forName: ArtworkPipeline.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { _ in
                didBecomeActive.withLock { $0 = true }
            }
            defer { NotificationCenter.default.removeObserver(obs) }

            ArtworkPipeline.shared.handleSceneDidEnterBackground()
            XCTAssertTrue(ArtworkPipeline.shared.isBackgrounded)
            let epochAfterBackground = ArtworkPipeline.shared.memoryEpoch
            ArtworkPipeline.shared.handleSceneDidBecomeActive()
            XCTAssertFalse(ArtworkPipeline.shared.isBackgrounded)
            XCTAssertEqual(ArtworkPipeline.shared.memoryEpoch, epochAfterBackground)
            for _ in 0..<50 where !didBecomeActive.withLock({ $0 }) {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            XCTAssertTrue(didBecomeActive.withLock { $0 })

            // UIApplicationDidReceiveMemoryWarningNotification must clear RAM without bumping memoryEpoch
            let memURL = try XCTUnwrap(URL(string: "https://image.tmdb.org/t/p/w780/mem_warn_only.jpg"))
            let sampleCG = try XCTUnwrap(BlurHashDecoder.decode("LEHV6nWB2yk8pyo0adR*.7kCMdnj", width: 32, height: 24))
            ArtworkPipeline.shared.insertMemoryCachedImage(sampleCG, url: memURL, maxPixelSize: 64)
            XCTAssertNotNil(ArtworkPipeline.shared.anyMemoryCachedImage(for: memURL, preferredMaxPixelSize: 64))
            let epochBeforeWarn = ArtworkPipeline.shared.memoryEpoch
            NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
            XCTAssertNil(ArtworkPipeline.shared.anyMemoryCachedImage(for: memURL, preferredMaxPixelSize: 64))
            XCTAssertEqual(ArtworkPipeline.shared.memoryEpoch, epochBeforeWarn)

            // maxPrefetchDecodes reserves 2 interactive slots so saturated prefetch never starves visible cards
            let expectedReserved = min(2, max(1, ArtworkPipeline.shared.maxConcurrentDecodes - 1))
            XCTAssertEqual(ArtworkPipeline.shared.maxConcurrentDecodes - ArtworkPipeline.shared.maxPrefetchDecodes, expectedReserved)
            let prefetchLimit = ArtworkPipeline.shared.maxPrefetchDecodes
            var heldPrefetch: [ArtworkPipeline.DecodePermitKind] = []
            defer {
                for kind in heldPrefetch {
                    ArtworkPipeline.shared.releaseDecodePermit(kind)
                }
            }
            for idx in 0..<prefetchLimit {
                let permit = await ArtworkPipeline.shared.acquireDecodePermit(key: "pf-\(idx)", priority: .prefetch)
                XCTAssertEqual(permit, .prefetch)
                if let permit { heldPrefetch.append(permit) }
            }
            let interactivePermit = await ArtworkPipeline.shared.acquireDecodePermit(key: "interactive-1", priority: .interactive)
            XCTAssertEqual(interactivePermit, .interactive)
            if let interactivePermit {
                ArtworkPipeline.shared.releaseDecodePermit(interactivePermit)
            }
        }
    }

    // MARK: - Minimal Valid SFNT TrueType Generator

    nonisolated private static func appendBE16(_ data: inout Data, _ value: UInt16) {
        var big = value.bigEndian; withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
    }
    nonisolated private static func appendBE16S(_ data: inout Data, _ value: Int16) { appendBE16(&data, UInt16(bitPattern: value)) }
    nonisolated private static func appendBE32(_ data: inout Data, _ value: UInt32) {
        var big = value.bigEndian; withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
    }
    nonisolated private static func appendBE64S(_ data: inout Data, _ value: Int64) {
        var big = UInt64(bitPattern: value).bigEndian; withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
    }

    nonisolated private static func sfntChecksum(_ data: Data) -> UInt32 {
        var padded = data
        let rem = padded.count % 4
        if rem != 0 { padded.append(contentsOf: repeatElement(UInt8(0), count: 4 - rem)) }
        var sum: UInt32 = 0, idx = padded.startIndex
        while idx < padded.endIndex {
            let word = (UInt32(padded[idx]) << 24) | (UInt32(padded[idx + 1]) << 16) | (UInt32(padded[idx + 2]) << 8) | UInt32(padded[idx + 3])
            sum = sum &+ word; idx += 4
        }
        return sum
    }

    nonisolated private static func makeMinimalTrueTypeFontData(familyName: String) -> Data {
        var head = Data()
        appendBE32(&head, 0x00010000); appendBE32(&head, 0x00010000); appendBE32(&head, 0); appendBE32(&head, 0x5F0F3CF5)
        appendBE16(&head, 0x0003); appendBE16(&head, 1000); appendBE64S(&head, 0); appendBE64S(&head, 0)
        appendBE16S(&head, 0); appendBE16S(&head, 0); appendBE16S(&head, 500); appendBE16S(&head, 700)
        appendBE16(&head, 0); appendBE16(&head, 8); appendBE16S(&head, 2); appendBE16S(&head, 0); appendBE16S(&head, 0)

        var hhea = Data()
        appendBE32(&hhea, 0x00010000); appendBE16S(&hhea, 800); appendBE16S(&hhea, -200); appendBE16S(&hhea, 0)
        appendBE16(&hhea, 600); appendBE16S(&hhea, 0); appendBE16S(&hhea, 0); appendBE16S(&hhea, 500)
        appendBE16S(&hhea, 1); appendBE16S(&hhea, 0); appendBE16S(&hhea, 0)
        for _ in 0..<5 { appendBE16S(&hhea, 0) }
        appendBE16(&hhea, 2)

        var maxp = Data()
        appendBE32(&maxp, 0x00010000); appendBE16(&maxp, 2); appendBE16(&maxp, 4); appendBE16(&maxp, 1)
        for _ in 0..<3 { appendBE16(&maxp, 0) }
        appendBE16(&maxp, 2)
        for _ in 0..<7 { appendBE16(&maxp, 0) }

        var os2 = Data()
        appendBE16(&os2, 4); appendBE16S(&os2, 500); appendBE16(&os2, 400); appendBE16(&os2, 5); appendBE16(&os2, 0)
        appendBE16S(&os2, 650); appendBE16S(&os2, 700); appendBE16S(&os2, 0); appendBE16S(&os2, 140)
        appendBE16S(&os2, 650); appendBE16S(&os2, 700); appendBE16S(&os2, 0); appendBE16S(&os2, 480)
        appendBE16S(&os2, 50); appendBE16S(&os2, 260); appendBE16S(&os2, 0)
        os2.append(contentsOf: [2, 0, 5, 3, 0, 0, 0, 0, 0, 0])
        appendBE32(&os2, 1); appendBE32(&os2, 0); appendBE32(&os2, 0); appendBE32(&os2, 0)
        os2.append(contentsOf: Array("LUNA".utf8))
        appendBE16(&os2, 0x0040); appendBE16(&os2, 0x0041); appendBE16(&os2, 0x0041)
        appendBE16S(&os2, 800); appendBE16S(&os2, -200); appendBE16S(&os2, 0)
        appendBE16(&os2, 800); appendBE16(&os2, 200); appendBE32(&os2, 1); appendBE32(&os2, 0)
        appendBE16S(&os2, 500); appendBE16S(&os2, 700); appendBE16(&os2, 0); appendBE16(&os2, 0x0020); appendBE16(&os2, 0)

        var hmtx = Data()
        appendBE16(&hmtx, 600); appendBE16S(&hmtx, 0); appendBE16(&hmtx, 600); appendBE16S(&hmtx, 0)

        var fmt4 = Data()
        appendBE16(&fmt4, 4); appendBE16(&fmt4, 32); appendBE16(&fmt4, 0)
        appendBE16(&fmt4, 4); appendBE16(&fmt4, 4); appendBE16(&fmt4, 1); appendBE16(&fmt4, 0)
        appendBE16(&fmt4, 0x0041); appendBE16(&fmt4, 0xFFFF); appendBE16(&fmt4, 0)
        appendBE16(&fmt4, 0x0041); appendBE16(&fmt4, 0xFFFF)
        appendBE16S(&fmt4, -64); appendBE16S(&fmt4, 1); appendBE16(&fmt4, 0); appendBE16(&fmt4, 0)

        var cmap = Data()
        appendBE16(&cmap, 0); appendBE16(&cmap, 1); appendBE16(&cmap, 3); appendBE16(&cmap, 1); appendBE32(&cmap, 12)
        cmap.append(fmt4)

        var glyf = Data()
        appendBE16S(&glyf, 1); appendBE16S(&glyf, 0); appendBE16S(&glyf, 0); appendBE16S(&glyf, 500); appendBE16S(&glyf, 700)
        appendBE16(&glyf, 3); appendBE16(&glyf, 0)
        glyf.append(contentsOf: [0x01, 0x01, 0x01, 0x01])
        appendBE16S(&glyf, 0); appendBE16S(&glyf, 0); appendBE16S(&glyf, 500); appendBE16S(&glyf, 0)
        appendBE16S(&glyf, 0); appendBE16S(&glyf, 700); appendBE16S(&glyf, 0); appendBE16S(&glyf, -700)

        var loca = Data()
        appendBE16(&loca, 0); appendBE16(&loca, 0); appendBE16(&loca, UInt16(glyf.count / 2))

        let nameEntries: [(UInt16, String)] = [(1, familyName), (2, "Regular"), (3, "\(familyName)-Regular"), (4, familyName), (6, familyName)]
        var nameStrings = Data(), nameRecords = Data()
        for (nameID, value) in nameEntries {
            let encoded = value.data(using: .utf16BigEndian) ?? Data()
            appendBE16(&nameRecords, 3); appendBE16(&nameRecords, 1); appendBE16(&nameRecords, 0x0409)
            appendBE16(&nameRecords, nameID); appendBE16(&nameRecords, UInt16(encoded.count)); appendBE16(&nameRecords, UInt16(nameStrings.count))
            nameStrings.append(encoded)
        }
        var nameTable = Data()
        appendBE16(&nameTable, 0); appendBE16(&nameTable, UInt16(nameEntries.count)); appendBE16(&nameTable, UInt16(6 + nameEntries.count * 12))
        nameTable.append(nameRecords); nameTable.append(nameStrings)

        var post = Data()
        appendBE32(&post, 0x00030000); appendBE32(&post, 0); appendBE16S(&post, -100); appendBE16S(&post, 50)
        for _ in 0..<5 { appendBE32(&post, 0) }

        let tables: [(String, Data)] = [("OS/2", os2), ("cmap", cmap), ("glyf", glyf), ("head", head), ("hhea", hhea), ("hmtx", hmtx), ("loca", loca), ("maxp", maxp), ("name", nameTable), ("post", post),]
        var font = Data()
        appendBE32(&font, 0x00010000); appendBE16(&font, UInt16(tables.count)); appendBE16(&font, 128); appendBE16(&font, 3); appendBE16(&font, 32)
        var offset = UInt32(12 + tables.count * 16), directory = Data(), body = Data(), headOffset = 0
        for (tag, tableData) in tables {
            if tag == "head" { headOffset = Int(offset) }
            directory.append(contentsOf: Array(tag.utf8))
            appendBE32(&directory, sfntChecksum(tableData))
            appendBE32(&directory, offset)
            appendBE32(&directory, UInt32(tableData.count))
            body.append(tableData)
            let pad = (4 - (tableData.count % 4)) % 4
            if pad > 0 { body.append(contentsOf: repeatElement(UInt8(0), count: pad)) }
            offset += UInt32(tableData.count + pad)
        }
        font.append(directory); font.append(body)
        let adjustment = UInt32(0xB1B0AFBA) &- sfntChecksum(font)
        var bigAdj = adjustment.bigEndian
        withUnsafeBytes(of: &bigAdj) { raw in font.replaceSubrange((headOffset + 8)..<(headOffset + 12), with: raw) }
        return font
    }
}
