import Foundation

/// The server's answer for one downloaded title.
public struct OfflineServerWatchStatus: Equatable, Sendable {
    public let watched: Bool
    public let positionSeconds: Double
    public let durationSeconds: Double

    public init(watched: Bool, positionSeconds: Double = 0, durationSeconds: Double = 0) {
        self.watched = watched
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
    }
}

public protocol OfflineWatchStatusTransport: OfflineSyncTransport {
    func fetchItemDetail(mediaType: String, itemId: String, seasonNumber: Int?) async throws -> TvItemDetail
    func fetchSeasonEpisodes(tmdbId: Int, seasonNumber: Int) async throws -> TvSeasonDetailResponse
}

/// One movie, or every downloaded episode of one series.
public struct OfflineDownloadGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let manifests: [OfflineDownloadManifest]

    public var sizeBytes: Int64 { manifests.reduce(0) { $0 + max(0, $1.sizeBytes) } }
}

/// What «Slett sette» would remove, shown to the user before anything is deleted.
public struct OfflineCleanupPlan: Equatable, Sendable {
    public let manifests: [OfflineDownloadManifest]
    public let usedServerStatus: Bool
    /// Titles the server could not answer for. They are kept.
    public let uncheckedCount: Int

    public var sizeBytes: Int64 { manifests.reduce(0) { $0 + max(0, $1.sizeBytes) } }

    /// Names what goes, so nobody confirms a bare number.
    public func confirmationMessage(maxTitles: Int = 5) -> String {
        let names = OfflineCleanupPolicy.groups(manifests).map { group in
            guard group.manifests.first?.mediaMetadata.isEpisode == true else { return group.title }
            return "\(group.title) (\(LunaCopy.episodesCount(group.manifests.count)))"
        }
        var lines = Array(names.prefix(maxTitles))
        if names.count > maxTitles { lines.append("og \(names.count - maxTitles) til") }
        if !usedServerStatus {
            lines.append("Uten kontakt med LunaCore brukes sist kjente status.")
        } else if uncheckedCount > 0 {
            lines.append("Titler LunaCore ikke svarte for, beholdes.")
        }
        return lines.joined(separator: "\n")
    }
}

/// Which finished downloads may be cleaned up. Any doubt keeps the file.
public enum OfflineCleanupPolicy: Sendable {
    /// Started again and not finished: a title can be marked watched and still be in use.
    public static func isInProgress(positionSeconds: Double, durationSeconds: Double) -> Bool {
        guard positionSeconds > 15 else { return false }
        guard durationSeconds > 0 else { return true }
        return positionSeconds / durationSeconds < OfflineProgressQueue.completionThresholdFraction
    }

    /// - Parameter serverStatus: `nil` when working without a server.
    public static func mayDelete(
        _ manifest: OfflineDownloadManifest,
        localProgress: OfflineProgressEvent?,
        hasUnsentProgress: Bool,
        worksWithoutServer: Bool,
        serverStatus: OfflineServerWatchStatus?
    ) -> Bool {
        guard manifest.status == .completed, hasReliableIdentity(manifest.mediaMetadata) else { return false }
        if let localProgress, !localProgress.completed, localProgress.positionSeconds > 15 { return false }
        // A title that was already watched when it was downloaded is there to be seen again.
        guard manifest.watchedWhenDownloaded == false
            || wasFinishedHere(manifest, localProgress: localProgress) else { return false }
        if worksWithoutServer { return localProgress?.completed == true }
        guard !hasUnsentProgress, let serverStatus, serverStatus.watched else { return false }
        return !isInProgress(
            positionSeconds: serverStatus.positionSeconds,
            durationSeconds: serverStatus.durationSeconds
        )
    }

    static func wasFinishedHere(_ manifest: OfflineDownloadManifest, localProgress: OfflineProgressEvent?) -> Bool {
        guard let localProgress, localProgress.completed, !localProgress.isFromServer,
              let finished = OfflineDateCodec.parse(localProgress.clientUpdatedAt),
              let downloaded = OfflineDateCodec.parse(manifest.createdAt) else { return false }
        return finished >= downloaded
    }

    private static func hasReliableIdentity(_ meta: OfflineMediaMetadata) -> Bool {
        guard (meta.tmdbId ?? 0) > 0 || meta.imdbId?.isEmpty == false else { return false }
        return !meta.isEpisode || (meta.season != nil && (meta.episode ?? 0) > 0)
    }

    /// Grouped by identity, so two series with the same name stay apart.
    public static func groups(_ manifests: [OfflineDownloadManifest]) -> [OfflineDownloadGroup] {
        Dictionary(grouping: manifests) { groupId($0.mediaMetadata) }
            .map { id, members in
                let sorted = members.sorted {
                    ($0.mediaMetadata.season ?? 0, $0.mediaMetadata.episode ?? 0, $0.downloadId)
                        < ($1.mediaMetadata.season ?? 0, $1.mediaMetadata.episode ?? 0, $1.downloadId)
                }
                return OfflineDownloadGroup(
                    id: id,
                    title: sorted[0].mediaMetadata.displayGroupTitle,
                    manifests: sorted
                )
            }
            .sorted {
                let order = $0.title.localizedCaseInsensitiveCompare($1.title)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
    }

    private static func groupId(_ meta: OfflineMediaMetadata) -> String {
        guard meta.isEpisode else { return "movie:\(meta.itemId)" }
        if let tmdbId = meta.tmdbId, tmdbId > 0 { return "series:\(tmdbId)" }
        if let imdbId = meta.imdbId, !imdbId.isEmpty { return "series:\(imdbId)" }
        return "series:\(meta.displayGroupTitle.lowercased())"
    }

    /// Sends what this device has watched first, then asks the server about each title.
    @MainActor
    public static func planWatchedCleanup(
        manifests: [OfflineDownloadManifest],
        syncCoordinator: OfflineSyncCoordinator,
        transport: (any OfflineWatchStatusTransport)?
    ) async -> OfflineCleanupPlan {
        let completed = manifests.filter { $0.status == .completed }
        var statuses: [String: OfflineServerWatchStatus] = [:]
        if syncCoordinator.isServerReachable, let transport {
            await syncCoordinator.flushIfPossible(transport: transport)
            if syncCoordinator.isServerReachable {
                statuses = await serverStatuses(for: completed, transport: transport)
            }
        }
        let queue = syncCoordinator.queue
        let worksWithoutServer = transport == nil || !syncCoordinator.isServerReachable
        return OfflineCleanupPlan(
            manifests: completed.filter { manifest in
                let key = manifest.mediaMetadata.progressKey
                return mayDelete(
                    manifest,
                    localProgress: queue.localProgress(forKey: key),
                    hasUnsentProgress: queue.pendingEventsByKey[key] != nil,
                    worksWithoutServer: worksWithoutServer,
                    serverStatus: statuses[manifest.downloadId]
                )
            },
            usedServerStatus: !worksWithoutServer,
            uncheckedCount: worksWithoutServer ? 0 : completed.count - statuses.count
        )
    }

    /// Titles without an answer are left out.
    private static func serverStatuses(
        for manifests: [OfflineDownloadManifest],
        transport: any OfflineWatchStatusTransport
    ) async -> [String: OfflineServerWatchStatus] {
        struct SeasonKey: Hashable { let tmdbId: Int; let season: Int }
        var result: [String: OfflineServerWatchStatus] = [:]
        var bySeason: [SeasonKey: [OfflineDownloadManifest]] = [:]
        for manifest in manifests {
            let meta = manifest.mediaMetadata
            if meta.isEpisode {
                guard let tmdbId = meta.tmdbId, tmdbId > 0, let season = meta.season else { continue }
                bySeason[SeasonKey(tmdbId: tmdbId, season: season), default: []].append(manifest)
            } else if let detail = try? await transport.fetchItemDetail(
                mediaType: "movie", itemId: meta.itemId, seasonNumber: nil
            ), detail.itemId == meta.itemId || (meta.tmdbId != nil && detail.ids.tmdb == meta.tmdbId) {
                result[manifest.downloadId] = OfflineServerWatchStatus(
                    watched: detail.watched,
                    positionSeconds: detail.progress?.positionSeconds ?? 0,
                    durationSeconds: detail.progress?.durationSeconds ?? 0
                )
            }
        }
        for (key, members) in bySeason {
            guard let response = try? await transport.fetchSeasonEpisodes(
                tmdbId: key.tmdbId, seasonNumber: key.season
            ) else { continue }
            for manifest in members {
                guard let card = response.episodes.first(where: {
                    $0.seasonNumber == key.season && $0.episodeNumber == manifest.mediaMetadata.episode
                }) else { continue }
                result[manifest.downloadId] = OfflineServerWatchStatus(
                    watched: card.watched,
                    positionSeconds: card.progress?.positionSeconds ?? 0,
                    durationSeconds: card.progress?.durationSeconds ?? 0
                )
            }
        }
        return result
    }
}
