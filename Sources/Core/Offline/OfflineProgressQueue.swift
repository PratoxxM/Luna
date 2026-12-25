import Foundation
import Observation

@MainActor
@Observable
public final class OfflineProgressQueue {
    public nonisolated static let completionThresholdFraction: Double = 0.90
    public static let periodicSampleIntervalSeconds: TimeInterval = 30.0
    public static let maxBatchSize: Int = 100

    private struct PersistedState: Codable {
        var pendingEventsByKey: [String: OfflineProgressEvent]
        var localProgressByKey: [String: OfflineProgressEvent]
    }

    public private(set) var pendingEventsByKey: [String: OfflineProgressEvent] = [:]
    public private(set) var localProgressByKey: [String: OfflineProgressEvent] = [:]

    @ObservationIgnored private let storageURL: URL?
    @ObservationIgnored private var lastPeriodicSampleAtByKey: [String: Date] = [:]
    @ObservationIgnored private let encoder = JSONEncoder()
    @ObservationIgnored private let decoder = JSONDecoder()

    public var pendingCount: Int {
        pendingEventsByKey.count
    }

    public var pendingEventsOrdered: [OfflineProgressEvent] {
        pendingEventsByKey.values.sorted {
            let lhs = OfflineDateCodec.parse($0.clientUpdatedAt) ?? .distantPast
            let rhs = OfflineDateCodec.parse($1.clientUpdatedAt) ?? .distantPast
            if lhs != rhs { return lhs < rhs }
            return $0.key < $1.key
        }
    }

    public var localProgressValues: [OfflineProgressEvent] {
        Array(localProgressByKey.values)
    }

    public init(storageURL: URL? = nil) {
        self.storageURL = storageURL
        loadFromDiskIfAvailable()
    }

    public func shouldEmitPeriodicSample(
        forKey key: String,
        now: Date = Date(),
        intervalSeconds: TimeInterval = OfflineProgressQueue.periodicSampleIntervalSeconds
    ) -> Bool {
        guard let last = lastPeriodicSampleAtByKey[key] else {
            return true
        }
        return now.timeIntervalSince(last) >= intervalSeconds
    }

    @discardableResult
    public func recordProgress(
        metadata: OfflineMediaMetadata,
        positionSeconds: Double,
        durationSeconds: Double,
        completed: Bool = false,
        isPeriodic: Bool = false,
        now: Date = Date()
    ) -> OfflineProgressEvent? {
        let key = metadata.progressKey
        if isPeriodic && !shouldEmitPeriodicSample(forKey: key, now: now) {
            return nil
        }
        let resolvedDuration = durationSeconds > 0 ? durationSeconds : (metadata.runtimeSeconds ?? 0)
        let autoCompleted = completed || (resolvedDuration > 0 && (positionSeconds / resolvedDuration) >= Self.completionThresholdFraction)
        let event = OfflineProgressEvent(
            mediaType: metadata.mediaType,
            tmdbId: metadata.tmdbId,
            imdbId: metadata.imdbId,
            tvdbId: metadata.tvdbId,
            title: metadata.title,
            seriesTitle: metadata.seriesTitle,
            year: metadata.year,
            season: metadata.season,
            episode: metadata.episode,
            positionSeconds: positionSeconds,
            durationSeconds: resolvedDuration,
            completed: autoCompleted,
            clientUpdatedAt: OfflineDateCodec.format(now)
        )
        enqueue(event)
        lastPeriodicSampleAtByKey[key] = now
        return event
    }

    public func enqueue(_ event: OfflineProgressEvent) {
        pendingEventsByKey[event.key] = event
        localProgressByKey[event.key] = event
        persistToDisk()
    }

    public func localProgress(for metadata: OfflineMediaMetadata) -> OfflineProgressEvent? {
        localProgressByKey[metadata.progressKey]
    }

    public func localProgress(forKey key: String) -> OfflineProgressEvent? {
        localProgressByKey[key]
    }

    /// Local positions that may replace what the server's rows say. While the server answers, only
    /// events it has not received yet; without a server, everything this device knows.
    public func progressOverridingServerRows(serverIsReachable: Bool) -> [OfflineProgressEvent] {
        serverIsReachable ? Array(pendingEventsByKey.values) : localProgressValues
    }

    /// Takes over newer progress from the server (watched on the TV or streamed here), so that an
    /// offline start resumes from it. Events still waiting to be sent win. A watched title with a
    /// position is being seen again, and `watched == nil` means that the server did not say.
    public func adoptServerProgress(
        metadata: OfflineMediaMetadata,
        positionSeconds: Double,
        durationSeconds: Double,
        watched: Bool?
    ) {
        let key = metadata.progressKey
        guard pendingEventsByKey[key] == nil else { return }
        let duration = durationSeconds > 0 ? durationSeconds : (metadata.runtimeSeconds ?? 0)
        let completed = watched == true && !OfflineCleanupPolicy.isInProgress(
            positionSeconds: positionSeconds,
            durationSeconds: duration
        )
        guard completed || positionSeconds > 15 else {
            if watched == false, localProgressByKey[key]?.completed == true {
                localProgressByKey[key] = nil
                persistToDisk()
            }
            return
        }
        let position = completed ? 0 : positionSeconds
        if let current = localProgressByKey[key],
           current.completed == completed,
           completed || abs(current.positionSeconds - position) < 1 {
            return
        }
        localProgressByKey[key] = OfflineProgressEvent(
            eventId: OfflineProgressEvent.makeServerEventId(),
            mediaType: metadata.mediaType,
            tmdbId: metadata.tmdbId,
            imdbId: metadata.imdbId,
            tvdbId: metadata.tvdbId,
            title: metadata.title,
            seriesTitle: metadata.seriesTitle,
            year: metadata.year,
            season: metadata.season,
            episode: metadata.episode,
            positionSeconds: position,
            durationSeconds: duration,
            completed: completed,
            clientUpdatedAt: OfflineDateCodec.format(Date())
        )
        persistToDisk()
    }

    /// Adopts progress from server shelf cards for the titles that are downloaded.
    public func adoptServerProgress(rows: [TvShelfRow], downloadedManifests: [OfflineDownloadManifest]) {
        let manifestByKey = Dictionary(
            downloadedManifests.map { ($0.mediaMetadata.progressKey, $0.mediaMetadata) },
            uniquingKeysWith: { first, _ in first }
        )
        guard !manifestByKey.isEmpty else { return }
        for card in rows.flatMap(\.items) {
            guard let progress = card.progress,
                  let metadata = manifestByKey[Self.progressKey(of: card)] else { continue }
            adoptServerProgress(
                metadata: metadata,
                positionSeconds: progress.positionSeconds,
                durationSeconds: progress.durationSeconds,
                watched: progress.watched
            )
        }
    }

    private static func progressKey(of card: TvMediaCard) -> String {
        OfflineProgressKey.make(
            mediaType: card.mediaType == "series" ? "episode" : "movie",
            tmdbId: card.ids.tmdb,
            imdbId: card.ids.imdb,
            season: card.progress?.season ?? card.nextUp?.season ?? card.directPlayTarget?.season,
            episode: card.progress?.episode ?? card.nextUp?.episode ?? card.directPlayTarget?.episode
        )
    }

    public func batchForSync(maxCount: Int = OfflineProgressQueue.maxBatchSize) -> [OfflineProgressEvent] {
        let limit = max(1, min(Self.maxBatchSize, maxCount))
        return Array(pendingEventsOrdered.prefix(limit))
    }

    public func applySyncResponse(
        _ response: OfflineSyncBatchResponse,
        sentEvents: [OfflineProgressEvent]
    ) {
        let sentByEventId = Dictionary(uniqueKeysWithValues: sentEvents.map { ($0.eventId, $0) })
        var didChange = false

        for item in response.results {
            let matched = item.eventId.flatMap { sentByEventId[$0] }
            let key = item.key ?? matched?.key
            guard let key else { continue }

            switch item.status {
            case "applied", "rejected":
                if let pending = pendingEventsByKey[key],
                   matched == nil || pending.eventId == matched?.eventId {
                    pendingEventsByKey.removeValue(forKey: key)
                    didChange = true
                }
            case "skipped_stale":
                if let pending = pendingEventsByKey[key],
                   matched == nil || pending.eventId == matched?.eventId {
                    pendingEventsByKey.removeValue(forKey: key)
                    didChange = true
                }
                if let base = matched ?? localProgressByKey[key] {
                    let serverDur = max(0, item.serverDurationSeconds ?? base.durationSeconds)
                    let serverCompleted = item.serverCompleted == true && !OfflineCleanupPolicy.isInProgress(
                        positionSeconds: item.serverPositionSeconds ?? 0,
                        durationSeconds: serverDur
                    )
                    let serverPos = serverCompleted ? 0 : max(0, item.serverPositionSeconds ?? base.positionSeconds)
                    let authoritative = OfflineProgressEvent(
                        eventId: OfflineProgressEvent.makeServerEventId(),
                        mediaType: base.mediaType,
                        tmdbId: base.tmdbId,
                        imdbId: base.imdbId,
                        tvdbId: base.tvdbId,
                        title: base.title,
                        seriesTitle: base.seriesTitle,
                        year: base.year,
                        season: base.season,
                        episode: base.episode,
                        positionSeconds: serverPos,
                        durationSeconds: serverDur,
                        completed: serverCompleted,
                        clientUpdatedAt: item.serverUpdatedAt ?? base.clientUpdatedAt
                    )
                    localProgressByKey[key] = authoritative
                    didChange = true
                }
            default:
                break
            }
        }

        if didChange {
            persistToDisk()
        }
    }

    public func clearAll() {
        pendingEventsByKey.removeAll()
        localProgressByKey.removeAll()
        lastPeriodicSampleAtByKey.removeAll()
        persistToDisk()
    }

    public static func mergeIntoContinueWatching(
        serverRows: [TvShelfRow],
        localProgress: [OfflineProgressEvent],
        downloadedManifests: [OfflineDownloadManifest]
    ) -> [TvShelfRow] {
        let completedManifests = downloadedManifests.filter { $0.status == .completed }
        let manifestByKey = Dictionary(
            completedManifests.map { ($0.mediaMetadata.progressKey, $0) },
            uniquingKeysWith: { lhs, rhs in
                let lt = OfflineDateCodec.parse(lhs.updatedAt) ?? .distantPast
                let rt = OfflineDateCodec.parse(rhs.updatedAt) ?? .distantPast
                return rt >= lt ? rhs : lhs
            }
        )

        let activeLocal = localProgress
            .filter { !$0.completed && $0.positionSeconds > 15 }
            .map { (event: $0, updated: OfflineDateCodec.parse($0.clientUpdatedAt) ?? .distantPast) }
            .sorted { $0.updated > $1.updated }
            .map(\.event)
        let completedKeys = Set(localProgress.filter(\.completed).map(\.key))
        let localByKey = Dictionary(uniqueKeysWithValues: localProgress.map { ($0.key, $0) })

        var rows = serverRows
        let continueIdx = rows.firstIndex {
            let rid = $0.rowId.lowercased()
            return rid == "medialogg-continue" || rid.contains("continue")
        }

        var existingKeys = Set<String>()
        if let continueIdx {
            var updatedItems: [TvMediaCard] = []
            for var card in rows[continueIdx].items {
                let cardKey = progressKey(of: card)
                existingKeys.insert(cardKey)
                if completedKeys.contains(cardKey) {
                    continue
                }
                if let local = localByKey[cardKey], !local.completed, local.positionSeconds > 15 {
                    let pct = local.durationSeconds > 0 ? min(100, (local.positionSeconds / local.durationSeconds) * 100.0) : (card.progress?.percent ?? 0)
                    card.progress = TvWatchProgress(
                        positionSeconds: local.positionSeconds,
                        durationSeconds: local.durationSeconds,
                        percent: pct,
                        season: local.season,
                        episode: local.episode,
                        watched: false
                    )
                }
                updatedItems.append(card)
            }

            let additions = activeLocal.compactMap { event -> TvMediaCard? in
                guard !existingKeys.contains(event.key), let manifest = manifestByKey[event.key] else { return nil }
                return makeOfflineContinueCard(manifest: manifest, progress: event)
            }
            let mergedItems = additions + updatedItems
            if mergedItems.isEmpty {
                rows.remove(at: continueIdx)
            } else {
                let base = rows[continueIdx]
                rows[continueIdx] = TvShelfRow(
                    rowId: base.rowId,
                    title: base.title,
                    rowStyle: base.rowStyle,
                    sourceKind: base.sourceKind,
                    listMode: base.listMode,
                    hasMore: base.hasMore,
                    nextPath: base.nextPath,
                    items: mergedItems
                )
            }
            return rows
        }

        let localCards = activeLocal.compactMap { event -> TvMediaCard? in
            guard let manifest = manifestByKey[event.key] else { return nil }
            return makeOfflineContinueCard(manifest: manifest, progress: event)
        }
        guard !localCards.isEmpty else { return rows }
        let offlineRow = TvShelfRow(
            rowId: "medialogg-continue",
            title: "Fortsett å se",
            rowStyle: "backdrop",
            sourceKind: "offline",
            items: localCards
        )
        rows.insert(offlineRow, at: 0)
        return rows
    }

    private static func makeOfflineContinueCard(
        manifest: OfflineDownloadManifest,
        progress: OfflineProgressEvent
    ) -> TvMediaCard {
        let meta = manifest.mediaMetadata
        let pct = progress.durationSeconds > 0
            ? min(100, max(0, (progress.positionSeconds / progress.durationSeconds) * 100.0))
            : 0
        let cardType = meta.isEpisode ? "series" : "movie"
        let cardItemId = meta.isEpisode && (meta.tmdbId ?? 0) > 0
            ? "series:tmdb:\(meta.tmdbId!)"
            : meta.itemId
        return TvMediaCard(
            itemId: cardItemId,
            mediaType: cardType,
            ids: TvMediaIds(tmdb: meta.tmdbId, imdb: meta.imdbId, tvdb: meta.tvdbId),
            title: meta.displayGroupTitle,
            year: meta.year,
            posterUrl: meta.posterUrl,
            backdropUrl: meta.backdropUrl ?? meta.posterUrl,
            cardBackdropUrl: meta.backdropUrl ?? meta.posterUrl,
            episodeCode: meta.episodeCodeLabel,
            episodeTitle: meta.isEpisode ? meta.title : nil,
            origin: "offline",
            originLabel: "Nedlastet",
            availability: TvAvailabilityInfo(state: "instant", tier: "ssd", benefitLabel: "Lagret på enheten"),
            progress: TvWatchProgress(
                positionSeconds: progress.positionSeconds,
                durationSeconds: progress.durationSeconds,
                percent: pct,
                season: meta.season,
                episode: meta.episode,
                watched: false
            )
        )
    }

    private func loadFromDiskIfAvailable() {
        guard let storageURL, let data = try? Data(contentsOf: storageURL) else { return }
        if let state = try? decoder.decode(PersistedState.self, from: data) {
            pendingEventsByKey = state.pendingEventsByKey
            localProgressByKey = state.localProgressByKey
        }
    }

    private func persistToDisk() {
        guard let storageURL else { return }
        let state = PersistedState(
            pendingEventsByKey: pendingEventsByKey,
            localProgressByKey: localProgressByKey
        )
        guard let data = try? encoder.encode(state) else { return }
        let parent = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try? data.write(to: storageURL, options: .atomic)
        #if os(iOS) || os(tvOS) || os(macOS)
        var mutableURL = storageURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
        #endif
    }
}
