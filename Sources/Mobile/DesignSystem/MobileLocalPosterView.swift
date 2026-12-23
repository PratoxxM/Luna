import ImageIO
import SwiftUI
import UIKit

/// Posters from disk, decoded off the main thread at the size they are shown.
struct MobileLocalPosterView: View {
    let url: URL?
    let placeholderSymbol: String

    @State private var image: UIImage?

    private static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 80
        return cache
    }()

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LunaTheme.surfaceCard
                    .overlay(
                        Image(systemName: placeholderSymbol)
                            .font(LunaTheme.Font.pillIcon)
                            .foregroundStyle(LunaTheme.sandMuted)
                    )
            }
        }
        .frame(width: 48, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            if let cached = Self.cache.object(forKey: url as NSURL) {
                image = cached
                return
            }
            let decoded = await Task.detached(priority: .utility) {
                Self.thumbnail(at: url, maxPixelSize: 216)
            }.value
            guard !Task.isCancelled, let decoded else { return }
            let thumbnail = UIImage(cgImage: decoded)
            Self.cache.setObject(thumbnail, forKey: url as NSURL)
            image = thumbnail
        }
    }

    private nonisolated static func thumbnail(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
