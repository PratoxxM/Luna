import CoreGraphics
import SwiftUI
import Synchronization

enum HeroLogoLuminancePolicy {
    static let darkLuminanceThreshold: Double = 0.15
    private static let tintDecisionCache = Mutex<[String: Bool]>([:])

    nonisolated static func cachedTintDecision(for cacheKey: String) -> Bool? {
        tintDecisionCache.withLock { $0[cacheKey] }
    }

    private nonisolated static func storeTintDecision(_ value: Bool, for cacheKey: String) {
        tintDecisionCache.withLock { cache in
            if cache.count >= 128 {
                cache.removeAll(keepingCapacity: true)
            }
            cache[cacheKey] = value
        }
    }

    /// Computes average relative luminance across visible (`alpha > 20`) pixels in a compact
    /// `32×32` `RGBA8` downsample. Pure-black or very dark transparent logos (`< 0.15`) are
    /// tinted to `LunaTheme.linen` so they remain legible against dark hero backdrops.
    nonisolated static func shouldTintToLinen(cgImage: CGImage, cacheKey: String? = nil) -> Bool {
        if let cacheKey, let cached = cachedTintDecision(for: cacheKey) {
            return cached
        }
        let sampleWidth = 32
        let sampleHeight = 32
        let bytesPerRow = sampleWidth * 4
        var pixels = [UInt8](repeating: 0, count: sampleHeight * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = pixels.withUnsafeMutableBytes({ rawBuf -> CGContext? in
            guard let ptr = rawBuf.baseAddress else { return nil }
            return CGContext(
                data: ptr,
                width: sampleWidth,
                height: sampleHeight,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        }) else {
            return false
        }

        ctx.clear(CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))

        var luminanceSum = 0.0
        var visiblePixels = 0
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let a = pixels[idx + 3]
            guard a > 20 else { continue }
            let alpha = Double(a)
            let r = min(1.0, max(0.0, Double(pixels[idx]) / alpha))
            let g = min(1.0, max(0.0, Double(pixels[idx + 1]) / alpha))
            let b = min(1.0, max(0.0, Double(pixels[idx + 2]) / alpha))
            luminanceSum += (0.2126 * r + 0.7152 * g + 0.0722 * b)
            visiblePixels += 1
        }
        guard visiblePixels > 0 else {
            if let cacheKey {
                storeTintDecision(false, for: cacheKey)
            }
            return false
        }
        let result = (luminanceSum / Double(visiblePixels)) < darkLuminanceThreshold
        if let cacheKey {
            storeTintDecision(result, for: cacheKey)
        }
        return result
    }
}

struct DetailHeroTitleLogoView: View {
    private struct LoadedLogo: Equatable {
        let url: URL
        let image: CGImage
        let tintToLinen: Bool

        static func == (lhs: LoadedLogo, rhs: LoadedLogo) -> Bool {
            lhs.url == rhs.url && lhs.image === rhs.image && lhs.tintToLinen == rhs.tintToLinen
        }
    }

    private static let decodeMaxPixelSize = 800

    let logoURL: URL?
    let fallbackTitle: String
    let fallbackOriginalTitle: String?
    let client: LunaCoreClient?
    let maxWidth: CGFloat
    let maxHeight: CGFloat

    @State private var loadedLogo: LoadedLogo?

    init(
        logoURL: URL?,
        fallbackTitle: String,
        fallbackOriginalTitle: String?,
        client: LunaCoreClient?,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) {
        self.logoURL = logoURL
        self.fallbackTitle = fallbackTitle
        self.fallbackOriginalTitle = fallbackOriginalTitle
        self.client = client
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        if let logoURL,
           let cached = ArtworkPipeline.shared.anyMemoryCachedImage(
               for: logoURL,
               preferredMaxPixelSize: Self.decodeMaxPixelSize
           ),
           let cachedTint = HeroLogoLuminancePolicy.cachedTintDecision(for: logoURL.absoluteString) {
            _loadedLogo = State(
                initialValue: LoadedLogo(
                    url: logoURL,
                    image: cached.image,
                    tintToLinen: cachedTint
                )
            )
        } else {
            _loadedLogo = State(initialValue: nil)
        }
    }

    private var activeLogo: LoadedLogo? {
        guard let logoURL else { return nil }
        if let loadedLogo, loadedLogo.url == logoURL {
            return loadedLogo
        }
        if let cached = ArtworkPipeline.shared.anyMemoryCachedImage(
            for: logoURL,
            preferredMaxPixelSize: Self.decodeMaxPixelSize
        ),
           let cachedTint = HeroLogoLuminancePolicy.cachedTintDecision(for: logoURL.absoluteString) {
            return LoadedLogo(
                url: logoURL,
                image: cached.image,
                tintToLinen: cachedTint
            )
        }
        return nil
    }

    var body: some View {
        Group {
            if let logo = activeLogo {
                Group {
                    if logo.tintToLinen {
                        Image(decorative: logo.image, scale: 1.0, orientation: .up)
                            .renderingMode(.template)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .foregroundStyle(LunaTheme.linen)
                    } else {
                        Image(decorative: logo.image, scale: 1.0, orientation: .up)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .shadow(color: LunaTheme.pureBlack.opacity(0.65), radius: 8, x: 0, y: 2)
                    }
                }
                .frame(maxWidth: maxWidth, maxHeight: maxHeight, alignment: .leading)
                .frame(maxWidth: 960, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(fallbackTitle)
                        .font(LunaTheme.Font.heroSerif)
                        .foregroundStyle(LunaTheme.linen)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .frame(maxWidth: 960, alignment: .leading)

                    if let fallbackOriginalTitle {
                        Text(fallbackOriginalTitle)
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.muted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 960, alignment: .leading)
                    }
                }
            }
        }
        .accessibilityLabel(fallbackTitle)
        .task(id: logoURL) {
            guard let logoURL else {
                loadedLogo = nil
                return
            }
            if loadedLogo?.url == logoURL {
                return
            }
            let cacheKey = logoURL.absoluteString
            if let cached = ArtworkPipeline.shared.anyMemoryCachedImage(
                for: logoURL,
                preferredMaxPixelSize: Self.decodeMaxPixelSize
            ) {
                let tint: Bool
                if let cachedTint = HeroLogoLuminancePolicy.cachedTintDecision(for: cacheKey) {
                    tint = cachedTint
                } else {
                    let cachedImage = cached.image
                    tint = await Task.detached(priority: .userInitiated) {
                        HeroLogoLuminancePolicy.shouldTintToLinen(cgImage: cachedImage, cacheKey: cacheKey)
                    }.value
                }
                guard !Task.isCancelled else { return }
                loadedLogo = LoadedLogo(
                    url: logoURL,
                    image: cached.image,
                    tintToLinen: tint
                )
                return
            }
            let fetched = await ArtworkPipeline.shared.loadImage(
                url: logoURL,
                maxPixelSize: Self.decodeMaxPixelSize,
                client: client
            )
            guard !Task.isCancelled, let fetched else { return }
            let tint = await Task.detached(priority: .userInitiated) {
                HeroLogoLuminancePolicy.shouldTintToLinen(cgImage: fetched, cacheKey: cacheKey)
            }.value
            guard !Task.isCancelled else { return }
            loadedLogo = LoadedLogo(url: logoURL, image: fetched, tintToLinen: tint)
        }
    }
}
