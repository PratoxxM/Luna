import Foundation

/// Pure lookups in the downloaded library, so pages can prefer a file that is already on the device.
public enum OfflineLibraryLookup: Sendable {
    /// A finished download of exactly this movie or episode.
    public static func completed(
        itemId: String,
        tmdbId: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        in manifests: [OfflineDownloadManifest]
    ) -> OfflineDownloadManifest? {
        let finished = manifests.filter { $0.status == .completed }
        if let exact = finished.first(where: { $0.mediaMetadata.itemId == itemId }) {
            return exact
        }
        guard let tmdbId, let season, let episode else { return nil }
        return finished.first {
            $0.mediaMetadata.isEpisode
                && $0.mediaMetadata.tmdbId == tmdbId
                && $0.mediaMetadata.season == season
                && $0.mediaMetadata.episode == episode
        }
    }

    /// Everything downloaded for a detail page, such as `series:tmdb:1396`, in episode order.
    public static func completed(
        forPageItemId pageItemId: String,
        in manifests: [OfflineDownloadManifest]
    ) -> [OfflineDownloadManifest] {
        let seriesTmdbId = pageItemId.hasPrefix("series:tmdb:")
            ? Int(pageItemId.dropFirst("series:tmdb:".count))
            : nil
        return manifests
            .filter { manifest in
                guard manifest.status == .completed else { return false }
                let meta = manifest.mediaMetadata
                if meta.itemId == pageItemId { return true }
                guard let seriesTmdbId else { return false }
                return meta.isEpisode && meta.tmdbId == seriesTmdbId
            }
            .sorted { episodeOrder($0) < episodeOrder($1) }
    }

    /// The next downloaded episode of the same series, skipping gaps in what was downloaded.
    public static func nextEpisode(
        after current: OfflineDownloadManifest,
        in manifests: [OfflineDownloadManifest]
    ) -> OfflineDownloadManifest? {
        let meta = current.mediaMetadata
        guard meta.isEpisode, let tmdbId = meta.tmdbId else { return nil }
        let order = episodeOrder(current)
        return manifests
            .filter {
                $0.status == .completed && $0.mediaMetadata.isEpisode
                    && $0.mediaMetadata.tmdbId == tmdbId && episodeOrder($0) > order
                    // Specials never follow a regular episode automatically.
                    && ($0.mediaMetadata.season ?? 0) > 0
            }
            .min { episodeOrder($0) < episodeOrder($1) }
    }

    private static func episodeOrder(_ manifest: OfflineDownloadManifest) -> Int {
        (manifest.mediaMetadata.season ?? 0) * 100_000 + (manifest.mediaMetadata.episode ?? 0)
    }
}

/// How a change in the network path affects the app.
public enum NetworkTransition: Equatable, Sendable {
    case none
    /// Probe the server again: the network is back, or moved between Wi-Fi and mobile data.
    case reprobe
    case lost

    public static func resolve(
        wasAvailable: Bool,
        isAvailable: Bool,
        wasUnmetered: Bool,
        isUnmetered: Bool
    ) -> NetworkTransition {
        guard isAvailable else { return wasAvailable ? .lost : .none }
        return !wasAvailable || wasUnmetered != isUnmetered ? .reprobe : .none
    }
}
