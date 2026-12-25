import Foundation
import Observation
import Synchronization

@MainActor
@Observable
final class OfflineDownloadManager {
    static let backgroundSessionIdentifier = "local.lunacore.luna.offline.bg"
    static let maxConcurrentDownloads = 2
    static let allowCellularKey = "luna.v1.offline.allow_cellular"

    static let shared = OfflineDownloadManager()

    let storage: OfflineStorageStore
    private(set) var manifests: [OfflineDownloadManifest] = [] {
        didSet {
            // Stored apart so views of the library ignore progress on unfinished downloads.
            let completed = manifests.filter { $0.status == .completed }
            if completed != completedManifests { completedManifests = completed }
        }
    }
    private(set) var completedManifests: [OfflineDownloadManifest] = []
    /// Titles the server is still resolving, before there is a manifest.
    private(set) var preparingItemIds: Set<String> = []
    private(set) var totalUsedBytes: Int64 = 0
    private(set) var activeErrorBanner: String?

    var allowCellularDownloads: Bool {
        didSet {
            defaults.set(allowCellularDownloads, forKey: Self.allowCellularKey)
        }
    }

    // Transfer bookkeeping, shared with `OfflineDownloadManager+Transfers`.
    @ObservationIgnored let delegate = OfflineDownloadSessionDelegate()
    @ObservationIgnored let enableBackgroundURLSession: Bool
    @ObservationIgnored var bgSession: URLSession?
    @ObservationIgnored var activeTasksById: [String: URLSessionDownloadTask] = [:]
    @ObservationIgnored var finishedTaskIds: Set<Int> = []
    @ObservationIgnored var retryTasksById: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var waitingForNetworkIds: Set<String> = []
    /// Paused or renewing: the previous task or link must be done with before a new one starts.
    @ObservationIgnored var settlingIds: Set<String> = []
    @ObservationIgnored var renewedOnceIds: Set<String> = []
    @ObservationIgnored var lastProgressWriteById: [String: Date] = [:]
    @ObservationIgnored var didReattachTasks = false
    @ObservationIgnored var backgroundEventsCompletion: (() -> Void)?
    @ObservationIgnored var activeClientProvider: (() -> LunaCoreClient?)?
    @ObservationIgnored let serverHostLock = Mutex<String?>(nil)
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var ranOutOfSpace = false
    @ObservationIgnored private var usedBytesTask: Task<Void, Never>?

    init(
        storage: OfflineStorageStore = OfflineStorageStore(),
        defaults: UserDefaults = .standard,
        enableBackgroundURLSession: Bool = true
    ) {
        self.storage = storage
        self.defaults = defaults
        self.enableBackgroundURLSession = enableBackgroundURLSession
        self.allowCellularDownloads = defaults.bool(forKey: Self.allowCellularKey)
        self.delegate.handler = self
        reloadFromDisk()
        if enableBackgroundURLSession {
            reattachBackgroundTasks()
        }
    }

    func bindClientProvider(_ provider: @escaping () -> LunaCoreClient?) {
        activeClientProvider = provider
        serverHostLock.withLock { $0 = provider()?.baseURL.host?.lowercased() }
        scheduleNextDownloadsIfPossible()
    }

    func handleBackgroundSessionEvents(identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == Self.backgroundSessionIdentifier else {
            completionHandler()
            return
        }
        backgroundEventsCompletion = completionHandler
        if enableBackgroundURLSession {
            _ = ensureBackgroundSession()
        }
    }

    func reloadFromDisk() {
        let activeSnapshot = Dictionary(
            uniqueKeysWithValues: manifests.compactMap { m in
                activeTasksById[m.downloadId] != nil ? (m.downloadId, m) : nil
            }
        )
        var loaded = storage.loadAllManifests()
        for idx in loaded.indices {
            if let live = activeSnapshot[loaded[idx].downloadId] {
                loaded[idx] = live
            }
        }
        manifests = loaded
        refreshTotalUsedBytes()
    }

    /// Walks the download tree, so it runs off the main thread and only the latest answer wins.
    func refreshTotalUsedBytes() {
        usedBytesTask?.cancel()
        usedBytesTask = Task { [storage] in
            let total = await Task.detached(priority: .utility) { storage.totalUsedBytes() }.value
            guard !Task.isCancelled else { return }
            totalUsedBytes = total
        }
    }

    func clearErrorBanner() {
        activeErrorBanner = nil
    }

    func manifest(forItemId itemId: String) -> OfflineDownloadManifest? {
        manifests.first { $0.mediaMetadata.itemId == itemId }
    }

    func completedManifest(forProgressKey key: String) -> OfflineDownloadManifest? {
        manifests.first { $0.status == .completed && $0.mediaMetadata.progressKey == key }
    }

    var activeOrQueuedManifests: [OfflineDownloadManifest] {
        manifests.filter { $0.status != .completed }
    }

    func availableDiskSpaceBytes() -> Int64? {
        storage.availableImportantCapacityBytes()
    }

    @discardableResult
    func enqueueDownload(
        itemId: String,
        mediaType: String,
        tmdbId: Int?,
        imdbId: String? = nil,
        tvdbId: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        title: String,
        seriesTitle: String? = nil,
        isWatched: Bool,
        qualityProfile: OfflineQualityProfile,
        client: LunaCoreClient
    ) async -> Bool {
        serverHostLock.withLock { $0 = client.baseURL.host?.lowercased() }
        guard preparingItemIds.insert(itemId).inserted else { return false }
        activeErrorBanner = nil
        ranOutOfSpace = false
        defer { preparingItemIds.remove(itemId) }
        do {
            let resolved = try await client.resolveOfflineDownload(
                itemId: itemId,
                mediaType: mediaType,
                tmdbId: tmdbId,
                imdbId: imdbId,
                tvdbId: tvdbId,
                season: season,
                episode: episode,
                title: title,
                seriesTitle: seriesTitle,
                qualityProfile: qualityProfile
            )

            guard OfflineDownloadPolicy.hasSpace(
                requiredBytes: resolved.sizeBytes,
                reservedBytes: OfflineDownloadPolicy.reservedBytes(manifests),
                availableBytes: storage.availableImportantCapacityBytes(),
                marginBytes: OfflineStorageStore.defaultSafetyMarginBytes
            ) else {
                let needed = LunaByteFormatter.formatBinarySize(bytes: resolved.sizeBytes, gbDecimals: 1) ?? "—"
                ranOutOfSpace = true
                activeErrorBanner = "Ikke nok ledig plass på enheten (trenger minst \(needed) + 1 GB margin)."
                return false
            }

            if let existing = manifest(forItemId: resolved.mediaMetadata.itemId) {
                if existing.status == .completed {
                    return true
                }
                cancelDownload(downloadId: existing.downloadId)
            }

            var manifest = OfflineDownloadManifest(from: resolved)
            manifest.watchedWhenDownloaded = isWatched
            _ = try storage.ensureDownloadDirectories(for: manifest.downloadId)

            // Download poster and ALL UTF-8 .srt subtitles immediately in foreground
            // before iOS suspends the app during background video transfer.
            if let posterPath = resolved.mediaMetadata.posterUrl {
                if let (posterData, _) = try? await client.fetchOfflineAssetData(from: posterPath, accept: "image/webp,image/*;q=0.9"),
                   !posterData.isEmpty {
                    let ext = URL(fileURLWithPath: posterPath).pathExtension
                    let localPosterName = ext.isEmpty ? "poster.webp" : "poster.\(ext.lowercased())"
                    let posterURL = storage.downloadDirectory(for: manifest.downloadId).appendingPathComponent(localPosterName)
                    try? storage.writeFileExcludedFromBackup(posterData, to: posterURL)
                    manifest.localPosterFilename = localPosterName
                }
            }

            var updatedSubs: [OfflineSubtitleEntry] = []
            for var sub in resolved.subtitles {
                if let dlPath = sub.downloadUrl,
                   let (subData, _) = try? await client.fetchOfflineAssetData(from: dlPath, accept: "text/plain,application/x-subrip,*/*"),
                   !subData.isEmpty {
                    let safeName = storage.sanitizePathComponent("\(sub.index)_\(sub.filename)")
                    let localName = safeName.lowercased().hasSuffix(".srt") ? safeName : "\(safeName).srt"
                    let subURL = storage.subtitleFileURL(for: manifest.downloadId, localFilename: localName)
                    try? storage.writeFileExcludedFromBackup(subData, to: subURL)
                    sub.localFilename = localName
                }
                updatedSubs.append(sub)
            }
            manifest.subtitles = updatedSubs
            manifest.status = .queued
            try storage.writeManifest(manifest)
            upsertManifest(manifest)
            activeErrorBanner = nil
            scheduleNextDownloadsIfPossible()
            return true
        } catch {
            activeErrorBanner = LunaCopy.friendlyErrorMessage(error)
            return false
        }
    }

    @discardableResult
    func enqueueNextUnwatchedEpisodes(
        detail: TvItemDetail,
        episodes: [TvEpisodeCard],
        count: Int? = 3,
        qualityProfile: OfflineQualityProfile,
        client: LunaCoreClient
    ) async -> Int {
        let targets = OfflineDownloadPolicy.nextEpisodesToDownload(episodes, count: count) {
            manifest(forItemId: $0.itemId) != nil
        }

        var enqueued = 0
        for ep in targets {
            let ok = await enqueueDownload(
                itemId: ep.itemId,
                mediaType: "episode",
                tmdbId: detail.ids.tmdb,
                imdbId: detail.ids.imdb,
                tvdbId: detail.ids.tvdb,
                season: ep.seasonNumber,
                episode: ep.episodeNumber,
                title: ep.title,
                seriesTitle: detail.title,
                isWatched: ep.watched,
                qualityProfile: qualityProfile,
                client: client
            )
            if ok { enqueued += 1 }
            if ranOutOfSpace {
                // The rest will not fit either; say how far it got.
                activeErrorBanner = "Lagt i kø: \(enqueued) av \(targets.count). Resten får ikke plass."
                break
            }
        }
        return enqueued
    }

    func pauseDownload(downloadId: String) {
        cancelRetry(for: downloadId)
        waitingForNetworkIds.remove(downloadId)
        if let task = activeTasksById.removeValue(forKey: downloadId) {
            settlingIds.insert(downloadId)
            task.cancel { [weak self] data in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let data, !data.isEmpty, self.manifests.contains(where: { $0.downloadId == downloadId }) {
                        self.storage.saveResumeData(data, for: downloadId)
                    }
                    self.settlingIds.remove(downloadId)
                    self.scheduleNextDownloadsIfPossible()
                }
            }
        }
        updateManifest(downloadId: downloadId) { m in
            guard m.status != .completed else { return }
            m.status = .paused
            m.errorMessage = nil
        }
        scheduleNextDownloadsIfPossible()
    }

    func resumeDownload(downloadId: String) {
        cancelRetry(for: downloadId)
        waitingForNetworkIds.remove(downloadId)
        renewedOnceIds.remove(downloadId)
        updateManifest(downloadId: downloadId) { m in
            guard m.status != .completed else { return }
            m.status = .queued
            m.errorMessage = nil
        }
        scheduleNextDownloadsIfPossible()
    }

    func cancelDownload(downloadId: String) {
        deleteDownload(downloadId: downloadId)
        scheduleNextDownloadsIfPossible()
    }

    func deleteDownload(downloadId: String) {
        cancelRetry(for: downloadId)
        waitingForNetworkIds.remove(downloadId)
        settlingIds.remove(downloadId)
        renewedOnceIds.remove(downloadId)
        lastProgressWriteById[downloadId] = nil
        activeTasksById.removeValue(forKey: downloadId)?.cancel()
        storage.deleteDownload(downloadId: downloadId)
        manifests.removeAll { $0.downloadId == downloadId }
        refreshTotalUsedBytes()
    }

    func cancelRetry(for downloadId: String) {
        retryTasksById.removeValue(forKey: downloadId)?.cancel()
    }

    /// Deletes finished downloads, but never a file that is being played.
    func deleteDownloads(_ targets: [OfflineDownloadManifest], except playingIds: Set<String>) {
        for manifest in targets where !playingIds.contains(manifest.downloadId) {
            deleteDownload(downloadId: manifest.downloadId)
        }
    }

    private func upsertManifest(_ manifest: OfflineDownloadManifest) {
        if let idx = manifests.firstIndex(where: { $0.downloadId == manifest.downloadId }) {
            manifests[idx] = manifest
        } else {
            manifests.insert(manifest, at: 0)
        }
        refreshTotalUsedBytes()
    }

    func updateManifest(downloadId: String, mutate: (inout OfflineDownloadManifest) -> Void) {
        guard let idx = manifests.firstIndex(where: { $0.downloadId == downloadId }) else { return }
        var copy = manifests[idx]
        mutate(&copy)
        copy.updatedAt = OfflineDateCodec.format(Date())
        manifests[idx] = copy
        try? storage.writeManifest(copy)
        refreshTotalUsedBytes()
    }

    /// Progress ticks only live in memory.
    func applyProgress(downloadId: String, bytesDownloaded: Int64, expectedBytes: Int64) {
        guard let idx = manifests.firstIndex(where: { $0.downloadId == downloadId }),
              OfflineDownloadPolicy.isVisibleProgressChange(
                  previousBytes: manifests[idx].bytesDownloaded,
                  newBytes: bytesDownloaded,
                  totalBytes: manifests[idx].sizeBytes
              ) else { return }
        manifests[idx].bytesDownloaded = bytesDownloaded
        if manifests[idx].sizeBytes <= 0 && expectedBytes > 0 {
            manifests[idx].sizeBytes = expectedBytes
        }
    }

    func replaceManifests(_ updated: [OfflineDownloadManifest]) {
        manifests = updated
    }
}
