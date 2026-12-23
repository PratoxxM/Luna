import Foundation
import Synchronization

/// Background `URLSession` side of the download manager: queue, retries and delegate callbacks.
extension OfflineDownloadManager {
    func ensureBackgroundSession() -> URLSession {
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

    /// Adopts transfers that kept running while the app was gone, so nothing is started twice.
    func reattachBackgroundTasks() {
        ensureBackgroundSession().getAllTasks { [weak self] tasks in
            let running = tasks.compactMap { $0 as? URLSessionDownloadTask }
            Task { @MainActor [weak self] in self?.adopt(running) }
        }
    }

    private func adopt(_ tasks: [URLSessionDownloadTask]) {
        for task in tasks where task.state == .running || task.state == .suspended {
            guard let id = task.taskDescription,
                  manifests.contains(where: { $0.downloadId == id && $0.status != .completed }),
                  activeTasksById[id] == nil else {
                task.cancel()
                continue
            }
            activeTasksById[id] = task
        }
        var updated = manifests
        for idx in updated.indices {
            let status = OfflineDownloadPolicy.reconciledStatus(
                stored: updated[idx].status,
                hasRunningTask: activeTasksById[updated[idx].downloadId] != nil
            )
            guard status != updated[idx].status else { continue }
            updated[idx].status = status
            try? storage.writeManifest(updated[idx])
        }
        replaceManifests(updated)
        storage.removeOrphanDirectories()
        didReattachTasks = true
        scheduleNextDownloadsIfPossible()
    }

    func handleNetworkBecameAvailable() {
        let waiting = waitingForNetworkIds
        waitingForNetworkIds.removeAll()
        for id in waiting {
            updateManifest(downloadId: id) { $0.errorMessage = nil }
        }
        scheduleNextDownloadsIfPossible()
    }

    func scheduleNextDownloadsIfPossible() {
        // Without a client (a background launch) the queue simply waits.
        guard enableBackgroundURLSession, didReattachTasks, let client = activeClientProvider?() else { return }
        let ids = OfflineDownloadPolicy.downloadsToStart(
            manifests: manifests,
            activeIds: Set(activeTasksById.keys),
            blockedIds: waitingForNetworkIds.union(settlingIds).union(retryTasksById.keys),
            limit: Self.maxConcurrentDownloads
        )
        for id in ids {
            guard let manifest = manifests.first(where: { $0.downloadId == id }) else { continue }
            startDownloadTask(for: manifest, client: client)
        }
    }

    private func startDownloadTask(for manifest: OfflineDownloadManifest, client: LunaCoreClient) {
        guard let url = client.buildAbsoluteURL(manifest.downloadUrl) else {
            markFailed(manifest.downloadId, message: "Ugyldig nedlastingslenke.")
            return
        }
        let session = ensureBackgroundSession()
        let task: URLSessionDownloadTask
        if let resumeData = storage.loadResumeData(for: manifest.downloadId) {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.allowsCellularAccess = allowCellularDownloads
            task = session.downloadTask(with: req)
        }
        task.taskDescription = manifest.downloadId
        activeTasksById[manifest.downloadId] = task
        updateManifest(downloadId: manifest.downloadId) { m in
            m.status = .downloading
            m.errorMessage = nil
        }
        task.resume()
    }

    private func markFailed(_ downloadId: String, message: String) {
        updateManifest(downloadId: downloadId) { m in
            guard m.status != .completed else { return }
            m.status = .failed
            m.errorMessage = message
        }
    }

    private func handleFailure(_ downloadId: String, action: OfflineDownloadFailureAction, message: String) {
        switch action {
        case .ignore:
            return
        case .renewLink:
            renewLink(for: downloadId)
        case .retryAfter(let delay):
            scheduleRetry(for: downloadId, delaySeconds: delay)
        case .waitForNetwork:
            waitForNetwork(downloadId)
        case .fail:
            markFailed(downloadId, message: message)
        }
        scheduleNextDownloadsIfPossible()
    }

    private func waitForNetwork(_ downloadId: String) {
        waitingForNetworkIds.insert(downloadId)
        updateManifest(downloadId: downloadId) { m in
            guard m.status != .completed else { return }
            m.status = .queued
            m.errorMessage = "Venter på nettverk…"
        }
    }

    private func scheduleRetry(for downloadId: String, delaySeconds: TimeInterval) {
        cancelRetry(for: downloadId)
        updateManifest(downloadId: downloadId) { m in
            m.status = .queued
            m.errorMessage = "Venter på ledig kapasitet på serveren…"
        }
        let clampedDelay = max(2.0, min(120.0, delaySeconds))
        retryTasksById[downloadId] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(clampedDelay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.retryTasksById[downloadId] = nil
            self.scheduleNextDownloadsIfPossible()
        }
    }

    /// Links live in the server's memory, so they disappear on expiry and on a server restart.
    /// The resume data is tied to the old link, so the transfer starts over.
    private func renewLink(for downloadId: String) {
        guard !renewedOnceIds.contains(downloadId),
              let manifest = manifests.first(where: { $0.downloadId == downloadId }) else {
            markFailed(downloadId, message: "Nedlastingslenken utløp og kunne ikke fornyes.")
            return
        }
        guard let client = activeClientProvider?() else {
            waitForNetwork(downloadId)
            return
        }
        renewedOnceIds.insert(downloadId)
        settlingIds.insert(downloadId)
        updateManifest(downloadId: downloadId) { $0.status = .queued }
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.settlingIds.remove(downloadId)
                self.scheduleNextDownloadsIfPossible()
            }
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
                    m.bytesDownloaded = 0
                    m.errorMessage = nil
                }
            } catch {
                if ServerFailoverPolicy.isFailoverEligibleError(error) {
                    self.renewedOnceIds.remove(downloadId)
                    self.waitForNetwork(downloadId)
                } else {
                    self.markFailed(downloadId, message: "Kunne ikke fornye nedlastingslenke: \(LunaCopy.friendlyErrorMessage(error))")
                }
            }
        }
    }

    /// A callback from a task that has since been replaced must not touch its successor.
    private func isSuperseded(_ downloadId: String, taskIdentifier: Int) -> Bool {
        guard let current = activeTasksById[downloadId] else { return false }
        return current.taskIdentifier != taskIdentifier
    }

    private func finishTransfer(_ manifest: OfflineDownloadManifest, stagedFileURL: URL) {
        let id = manifest.downloadId
        let finalURL = storage.videoFileURL(for: manifest)
        do {
            try storage.moveDownloadedTempFile(from: stagedFileURL, to: finalURL)
        } catch {
            markFailed(id, message: "Kunne ikke lagre videofilen. Sjekk ledig plass og prøv igjen.")
            return
        }
        storage.deleteResumeData(for: id)
        let size = storage.fileSizeBytes(at: finalURL)
        guard OfflineDownloadPolicy.isCompleteFile(expectedBytes: manifest.sizeBytes, actualBytes: size) else {
            try? FileManager.default.removeItem(at: finalURL)
            updateManifest(downloadId: id) { $0.bytesDownloaded = 0 }
            markFailed(id, message: "Filen ble ikke komplett. Prøv igjen.")
            return
        }
        updateManifest(downloadId: id) { m in
            m.status = .completed
            m.sizeBytes = size
            m.bytesDownloaded = size
            m.errorMessage = nil
        }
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
            guard let self, !self.isSuperseded(downloadId, taskIdentifier: taskIdentifier) else { return }
            let now = Date()
            if let last = self.lastProgressWriteById[downloadId], now.timeIntervalSince(last) < 0.25 {
                return
            }
            self.lastProgressWriteById[downloadId] = now
            if totalBytesWritten > 0 {
                self.renewedOnceIds.remove(downloadId)
            }
            self.applyProgress(
                downloadId: downloadId,
                bytesDownloaded: totalBytesWritten,
                expectedBytes: totalBytesExpectedToWrite
            )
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
            guard let self, !self.isSuperseded(downloadId, taskIdentifier: taskIdentifier) else { return }
            self.activeTasksById.removeValue(forKey: downloadId)
            self.finishedTaskIds.insert(taskIdentifier)
            guard let manifest = self.manifests.first(where: { $0.downloadId == downloadId }) else {
                // Deleted while finishing: drop the staged file with it.
                self.storage.deleteDownload(downloadId: downloadId)
                return
            }
            if let httpStatusCode, httpStatusCode >= 400 {
                self.handleFailure(
                    downloadId,
                    action: OfflineDownloadPolicy.failureAction(
                        httpStatus: httpStatusCode, retryAfterSeconds: retryAfterSeconds, urlErrorCode: nil
                    ),
                    message: OfflineDownloadPolicy.failureMessage(httpStatus: httpStatusCode)
                )
                return
            }
            guard let stagedFileURL, error == nil else {
                self.handleFailure(downloadId, action: .fail, message: "Nedlastingen ble avbrutt. Prøv igjen.")
                return
            }
            self.finishTransfer(manifest, stagedFileURL: stagedFileURL)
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
            guard let self, !self.isSuperseded(downloadId, taskIdentifier: taskIdentifier) else { return }
            self.activeTasksById.removeValue(forKey: downloadId)
            if self.finishedTaskIds.remove(taskIdentifier) != nil {
                return
            }
            guard self.manifests.contains(where: { $0.downloadId == downloadId }) else { return }
            if let resumeData, !resumeData.isEmpty {
                self.storage.saveResumeData(resumeData, for: downloadId)
            }
            guard let error else { return }
            let action = OfflineDownloadPolicy.failureAction(
                httpStatus: httpStatusCode,
                retryAfterSeconds: retryAfterSeconds,
                urlErrorCode: (error as NSError).code
            )
            if action == .fail, resumeData != nil {
                self.updateManifest(downloadId: downloadId) { m in
                    guard m.status != .completed else { return }
                    m.status = .paused
                }
                self.scheduleNextDownloadsIfPossible()
                return
            }
            self.handleFailure(
                downloadId,
                action: action,
                message: LunaCopy.friendlyErrorMessage(error, fallback: "Nedlastingen ble avbrutt. Prøv igjen.")
            )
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
