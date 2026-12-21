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
    private(set) var manifests: [OfflineDownloadManifest] = []
    private(set) var totalUsedBytes: Int64 = 0
    private(set) var activeErrorBanner: String?

    var allowCellularDownloads: Bool {
        didSet {
            defaults.set(allowCellularDownloads, forKey: Self.allowCellularKey)
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let delegate = OfflineDownloadSessionDelegate()
    @ObservationIgnored private let enableBackgroundURLSession: Bool
    @ObservationIgnored private var bgSession: URLSession?
    @ObservationIgnored private var activeTasksById: [String: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var rangeResumeIds: Set<String> = []
    @ObservationIgnored private var pendingCompletionIds: Set<String> = []
    @ObservationIgnored private var retryTasksById: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var renewedOnceIds: Set<String> = []
    @ObservationIgnored private var lastProgressWriteById: [String: Date] = [:]
    @ObservationIgnored private var backgroundEventsCompletion: (() -> Void)?
    @ObservationIgnored private var activeClientProvider: (() -> LunaCoreClient?)?
    @ObservationIgnored private let serverHostLock = Mutex<String?>(nil)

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
            _ = ensureBackgroundSession()
        }
    }

    func bindClientProvider(_ provider: @escaping () -> LunaCoreClient?) {
        activeClientProvider = provider
        serverHostLock.withLock { $0 = provider()?.baseURL.host?.lowercased() }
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

    private func ensureBackgroundSession() -> URLSession {
        if let bgSession { return bgSession }
        let config = URLSessionConfiguration.background(withIdentifier: Self.backgroundSessionIdentifier)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.allowsCellularAccess = true
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 60 * 60 * 12
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        bgSession = session
        return session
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
            } else if loaded[idx].status == .downloading && activeTasksById[loaded[idx].downloadId] == nil {
                loaded[idx].status = .paused
            }
        }
        manifests = loaded
        totalUsedBytes = storage.totalUsedBytes()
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

    var completedManifests: [OfflineDownloadManifest] {
        manifests.filter { $0.status == .completed }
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
        qualityProfile: OfflineQualityProfile,
        client: LunaCoreClient
    ) async -> Bool {
        serverHostLock.withLock { $0 = client.baseURL.host?.lowercased() }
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

            guard storage.hasSufficientDiskSpace(requiredBytes: resolved.sizeBytes) else {
                let needed = LunaByteFormatter.formatBinarySize(bytes: resolved.sizeBytes, gbDecimals: 1) ?? "—"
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
        count: Int = 3,
        qualityProfile: OfflineQualityProfile,
        client: LunaCoreClient
    ) async -> Int {
        let targets = episodes
            .filter { !$0.watched && $0.isUpcoming != true && manifest(forItemId: $0.itemId) == nil }
            .sorted {
                if $0.seasonNumber != $1.seasonNumber { return $0.seasonNumber < $1.seasonNumber }
                return $0.episodeNumber < $1.episodeNumber
            }
            .prefix(max(1, count))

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
                qualityProfile: qualityProfile,
                client: client
            )
            if ok { enqueued += 1 }
        }
        return enqueued
    }

    func pauseDownload(downloadId: String) {
        retryTasksById[downloadId]?.cancel()
        retryTasksById[downloadId] = nil
        if let task = activeTasksById.removeValue(forKey: downloadId) {
            task.cancel { [weak self] data in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let data, !data.isEmpty {
                        self.storage.saveResumeData(data, for: downloadId)
                    }
                }
            }
        }
        rangeResumeIds.remove(downloadId)
        updateManifest(downloadId: downloadId) { m in
            guard m.status != .completed else { return }
            m.status = .paused
            m.updatedAt = OfflineDateCodec.format(Date())
        }
        scheduleNextDownloadsIfPossible()
    }

    func resumeDownload(downloadId: String) {
        retryTasksById[downloadId]?.cancel()
        retryTasksById[downloadId] = nil
        renewedOnceIds.remove(downloadId)
        updateManifest(downloadId: downloadId) { m in
            guard m.status != .completed else { return }
            m.status = .queued
            m.errorMessage = nil
            m.updatedAt = OfflineDateCodec.format(Date())
        }
        scheduleNextDownloadsIfPossible()
    }

    func cancelDownload(downloadId: String) {
        retryTasksById[downloadId]?.cancel()
        retryTasksById[downloadId] = nil
        activeTasksById.removeValue(forKey: downloadId)?.cancel()
        rangeResumeIds.remove(downloadId)
        pendingCompletionIds.remove(downloadId)
        renewedOnceIds.remove(downloadId)
        deleteDownload(downloadId: downloadId)
        scheduleNextDownloadsIfPossible()
    }

    func deleteDownload(downloadId: String) {
        retryTasksById[downloadId]?.cancel()
        retryTasksById[downloadId] = nil
        activeTasksById.removeValue(forKey: downloadId)?.cancel()
        storage.deleteDownload(downloadId: downloadId)
        manifests.removeAll { $0.downloadId == downloadId }
        totalUsedBytes = storage.totalUsedBytes()
    }

    func removeFinishedWatchedDownloads(queue: OfflineProgressQueue) -> Int {
        let toDelete = completedManifests.filter { manifest in
            queue.localProgress(for: manifest.mediaMetadata)?.completed == true
        }
        for manifest in toDelete {
            deleteDownload(downloadId: manifest.downloadId)
        }
        return toDelete.count
    }

    private func scheduleNextDownloadsIfPossible() {
        guard enableBackgroundURLSession else { return }
        while activeTasksById.count < Self.maxConcurrentDownloads {
            guard let next = manifests.first(where: { $0.status == .queued && activeTasksById[$0.downloadId] == nil }) else {
                break
            }
            startDownloadTask(for: next)
        }
    }

    private func startDownloadTask(for manifest: OfflineDownloadManifest) {
        guard let client = activeClientProvider?(),
              let url = client.buildAbsoluteURL(manifest.downloadUrl) else {
            updateManifest(downloadId: manifest.downloadId) { m in
                m.status = .failed
                m.errorMessage = "Mangler tilkobling til LunaCore for å starte nedlasting."
                m.updatedAt = OfflineDateCodec.format(Date())
            }
            return
        }

        let session = ensureBackgroundSession()
        let task: URLSessionDownloadTask
        let partialURL = storage.partialVideoFileURL(for: manifest)
        let partialBytes = storage.fileSizeBytes(at: partialURL)

        if partialBytes > 0 {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.allowsCellularAccess = allowCellularDownloads
            req.setValue("bytes=\(partialBytes)-", forHTTPHeaderField: "Range")
            if !manifest.etag.isEmpty {
                req.setValue(manifest.etag, forHTTPHeaderField: "If-Range")
            }
            rangeResumeIds.insert(manifest.downloadId)
            task = session.downloadTask(with: req)
        } else if let resumeData = storage.loadResumeData(for: manifest.downloadId) {
            rangeResumeIds.remove(manifest.downloadId)
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.allowsCellularAccess = allowCellularDownloads
            rangeResumeIds.remove(manifest.downloadId)
            task = session.downloadTask(with: req)
        }

        task.taskDescription = manifest.downloadId
        activeTasksById[manifest.downloadId] = task
        updateManifest(downloadId: manifest.downloadId) { m in
            m.status = .downloading
            m.errorMessage = nil
            m.updatedAt = OfflineDateCodec.format(Date())
        }
        task.resume()
    }

    private func handleExpiredTokenRenewal(for downloadId: String) {
        guard !renewedOnceIds.contains(downloadId),
              let manifest = manifests.first(where: { $0.downloadId == downloadId }),
              let client = activeClientProvider?() else {
            updateManifest(downloadId: downloadId) { m in
                m.status = .failed
                m.errorMessage = "Nedlastingslenken utløp og kunne ikke fornyes."
                m.updatedAt = OfflineDateCodec.format(Date())
            }
            scheduleNextDownloadsIfPossible()
            return
        }

        renewedOnceIds.insert(downloadId)
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let meta = manifest.mediaMetadata
                let renewed = try await client.resolveOfflineDownload(
                    itemId: meta.itemId,
                    mediaType: meta.mediaType,
                    tmdbId: meta.tmdbId,
                    imdbId: meta.imdbId,
                    tvdbId: meta.tvdbId,
                    season: meta.season,
                    episode: meta.episode,
                    title: meta.title,
                    seriesTitle: meta.seriesTitle,
                    qualityProfile: manifest.qualityProfile,
                    sourceId: manifest.sourceId
                )
                self.storage.deleteResumeData(for: downloadId)
                self.updateManifest(downloadId: downloadId) { m in
                    m.downloadUrl = renewed.downloadUrl
                    m.tokenExpiresAt = renewed.tokenExpiresAt
                    m.etag = renewed.etag
                    m.status = .queued
                    m.errorMessage = nil
                    m.updatedAt = OfflineDateCodec.format(Date())
                }
                self.scheduleNextDownloadsIfPossible()
            } catch {
                self.updateManifest(downloadId: downloadId) { m in
                    m.status = .failed
                    m.errorMessage = "Kunne ikke fornye nedlastingslenke: \(LunaCopy.friendlyErrorMessage(error))"
                    m.updatedAt = OfflineDateCodec.format(Date())
                }
                self.scheduleNextDownloadsIfPossible()
            }
        }
    }

    private func scheduleRateLimitedRetry(for downloadId: String, delaySeconds: TimeInterval) {
        retryTasksById[downloadId]?.cancel()
        updateManifest(downloadId: downloadId) { m in
            m.status = .queued
            m.errorMessage = "Venter på ledig kapasitet på serveren…"
            m.updatedAt = OfflineDateCodec.format(Date())
        }
        let clampedDelay = max(2.0, min(120.0, delaySeconds))
        retryTasksById[downloadId] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(clampedDelay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.retryTasksById[downloadId] = nil
            self.scheduleNextDownloadsIfPossible()
        }
    }

    private func upsertManifest(_ manifest: OfflineDownloadManifest) {
        if let idx = manifests.firstIndex(where: { $0.downloadId == manifest.downloadId }) {
            manifests[idx] = manifest
        } else {
            manifests.insert(manifest, at: 0)
        }
        totalUsedBytes = storage.totalUsedBytes()
    }

    private func updateManifest(downloadId: String, mutate: (inout OfflineDownloadManifest) -> Void) {
        guard let idx = manifests.firstIndex(where: { $0.downloadId == downloadId }) else { return }
        var copy = manifests[idx]
        mutate(&copy)
        manifests[idx] = copy
        try? storage.writeManifest(copy)
        totalUsedBytes = storage.totalUsedBytes()
    }
}

extension OfflineDownloadManager: OfflineDownloadDelegateHandling {
    nonisolated func configuredServerHostForTrust() -> String? {
        serverHostLock.withLock { $0 }
    }

    nonisolated func stageTemporaryDownloadFile(from tempLocation: URL, downloadId: String) throws -> URL {
        let stagingURL = storage.downloadDirectory(for: downloadId).appendingPathComponent("incoming.tmp")
        try storage.moveDownloadedTempFile(from: tempLocation, to: stagingURL)
        return stagingURL
    }

    nonisolated func didWriteData(
        taskIdentifier: Int,
        downloadId: String,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let now = Date()
            if let last = self.lastProgressWriteById[downloadId], now.timeIntervalSince(last) < 0.25 {
                return
            }
            self.lastProgressWriteById[downloadId] = now
            guard let idx = self.manifests.firstIndex(where: { $0.downloadId == downloadId }) else { return }
            if totalBytesWritten > 0 {
                self.renewedOnceIds.remove(downloadId)
            }
            let partialOffset = self.rangeResumeIds.contains(downloadId)
                ? self.storage.fileSizeBytes(at: self.storage.partialVideoFileURL(for: self.manifests[idx]))
                : 0
            self.manifests[idx].bytesDownloaded = partialOffset + totalBytesWritten
            if self.manifests[idx].sizeBytes <= 0 && totalBytesExpectedToWrite > 0 {
                self.manifests[idx].sizeBytes = partialOffset + totalBytesExpectedToWrite
            }
        }
    }

    nonisolated func didFinishDownloadingTo(
        taskIdentifier: Int,
        downloadId: String,
        httpStatusCode: Int?,
        retryAfterSeconds: TimeInterval?,
        stagedFileURL: URL?,
        error: Error?
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.activeTasksById.removeValue(forKey: downloadId)
            self.pendingCompletionIds.insert(downloadId)

            if httpStatusCode == 410 {
                self.handleExpiredTokenRenewal(for: downloadId)
                return
            }
            if httpStatusCode == 429 {
                self.scheduleRateLimitedRetry(for: downloadId, delaySeconds: retryAfterSeconds ?? 15.0)
                return
            }
            if let httpStatusCode, httpStatusCode >= 400 {
                self.updateManifest(downloadId: downloadId) { m in
                    m.status = .failed
                    m.errorMessage = "Server svarte HTTP \(httpStatusCode)"
                    m.updatedAt = OfflineDateCodec.format(Date())
                }
                self.scheduleNextDownloadsIfPossible()
                return
            }
            guard let stagedFileURL, error == nil,
                  let manifest = self.manifests.first(where: { $0.downloadId == downloadId }) else {
                self.updateManifest(downloadId: downloadId) { m in
                    m.status = .failed
                    m.errorMessage = error?.localizedDescription ?? "Nedlasting feilet."
                    m.updatedAt = OfflineDateCodec.format(Date())
                }
                self.scheduleNextDownloadsIfPossible()
                return
            }

            let finalURL = self.storage.videoFileURL(for: manifest)
            let partialURL = self.storage.partialVideoFileURL(for: manifest)
            let wasRangeAppend = self.rangeResumeIds.remove(downloadId) != nil && httpStatusCode == 206
            do {
                if wasRangeAppend {
                    let total = try self.storage.appendPartialFile(from: stagedFileURL, to: partialURL)
                    try self.storage.moveDownloadedTempFile(from: partialURL, to: finalURL)
                    self.storage.deleteResumeData(for: downloadId)
                    self.updateManifest(downloadId: downloadId) { m in
                        m.status = .completed
                        m.sizeBytes = max(m.sizeBytes, total)
                        m.bytesDownloaded = max(m.sizeBytes, total)
                        m.errorMessage = nil
                        m.updatedAt = OfflineDateCodec.format(Date())
                    }
                } else {
                    try? FileManager.default.removeItem(at: partialURL)
                    try self.storage.moveDownloadedTempFile(from: stagedFileURL, to: finalURL)
                    let finalSize = self.storage.fileSizeBytes(at: finalURL)
                    self.storage.deleteResumeData(for: downloadId)
                    self.updateManifest(downloadId: downloadId) { m in
                        m.status = .completed
                        m.sizeBytes = max(m.sizeBytes, finalSize)
                        m.bytesDownloaded = max(m.sizeBytes, finalSize)
                        m.errorMessage = nil
                        m.updatedAt = OfflineDateCodec.format(Date())
                    }
                }
            } catch {
                self.updateManifest(downloadId: downloadId) { m in
                    m.status = .failed
                    m.errorMessage = "Kunne ikke lagre videofil: \(error.localizedDescription)"
                    m.updatedAt = OfflineDateCodec.format(Date())
                }
            }
            self.scheduleNextDownloadsIfPossible()
        }
    }

    nonisolated func didCompleteWithError(
        taskIdentifier: Int,
        downloadId: String,
        httpStatusCode: Int?,
        retryAfterSeconds: TimeInterval?,
        resumeData: Data?,
        error: Error?
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.activeTasksById.removeValue(forKey: downloadId)
            if self.pendingCompletionIds.remove(downloadId) != nil {
                return
            }
            if let resumeData, !resumeData.isEmpty {
                self.storage.saveResumeData(resumeData, for: downloadId)
            }
            guard let error else { return }
            if (error as NSError).code == NSURLErrorCancelled {
                return
            }
            if httpStatusCode == 410 {
                self.handleExpiredTokenRenewal(for: downloadId)
                return
            }
            if httpStatusCode == 429 {
                self.scheduleRateLimitedRetry(for: downloadId, delaySeconds: retryAfterSeconds ?? 15.0)
                return
            }
            self.updateManifest(downloadId: downloadId) { m in
                guard m.status != .completed else { return }
                m.status = resumeData != nil ? .paused : .failed
                m.errorMessage = resumeData != nil ? nil : error.localizedDescription
                m.updatedAt = OfflineDateCodec.format(Date())
            }
            self.scheduleNextDownloadsIfPossible()
        }
    }

    nonisolated func didFinishBackgroundEvents() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let completion = self.backgroundEventsCompletion
            self.backgroundEventsCompletion = nil
            completion?()
        }
    }
}
