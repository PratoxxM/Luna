import Foundation

/// What to do with a download whose transfer ended without a complete file.
public enum OfflineDownloadFailureAction: Equatable, Sendable {
    /// The app cancelled the task itself (pause, delete or relaunch bookkeeping).
    case ignore
    /// The signed link is gone (expired, or the server restarted): ask for a new one.
    case renewLink
    case retryAfter(TimeInterval)
    /// Keep the download queued until the network comes back.
    case waitForNetwork
    case fail
}

/// Pure queue, retry, disk space and integrity rules for offline downloads.
public enum OfflineDownloadPolicy: Sendable {
    public static let defaultRetryDelaySeconds: TimeInterval = 15
    /// Sizes of remotely sourced files are announced, not measured, so allow a small shortfall.
    public static let completeSizeTolerance = 0.98
    private static let linkGoneStatuses: Set<Int> = [404, 410]
    private static let networkErrorCodes: Set<Int> = [
        URLError.timedOut.rawValue,
        URLError.cannotFindHost.rawValue,
        URLError.cannotConnectToHost.rawValue,
        URLError.networkConnectionLost.rawValue,
        URLError.dnsLookupFailed.rawValue,
        URLError.notConnectedToInternet.rawValue,
        URLError.internationalRoamingOff.rawValue,
        URLError.dataNotAllowed.rawValue,
        URLError.secureConnectionFailed.rawValue,
    ]

    public static func failureAction(
        httpStatus: Int?,
        retryAfterSeconds: TimeInterval?,
        urlErrorCode: Int?
    ) -> OfflineDownloadFailureAction {
        if urlErrorCode == URLError.cancelled.rawValue { return .ignore }
        if let httpStatus, httpStatus >= 400 {
            if linkGoneStatuses.contains(httpStatus) { return .renewLink }
            if httpStatus == 429 || httpStatus == 503 {
                return .retryAfter(retryAfterSeconds ?? defaultRetryDelaySeconds)
            }
            return .fail
        }
        if let urlErrorCode, networkErrorCodes.contains(urlErrorCode) { return .waitForNetwork }
        return .fail
    }

    public static func failureMessage(httpStatus: Int) -> String {
        switch httpStatus {
        case 401, 403:
            return "LunaCore avviste nedlastingen. Par enheten på nytt."
        case 404, 410:
            return "Filen er ikke tilgjengelig lenger. Prøv igjen."
        case 429, 503:
            return "LunaCore er opptatt. Prøver igjen om litt."
        default:
            return "LunaCore kunne ikke levere filen. Prøv igjen."
        }
    }

    /// Brings stored states in line with the tasks the system still runs after a relaunch.
    /// A download that was running but has no task any more goes back into the queue.
    public static func reconciledStatus(
        stored: OfflineDownloadStatus,
        hasRunningTask: Bool
    ) -> OfflineDownloadStatus {
        if stored == .completed { return .completed }
        if hasRunningTask { return .downloading }
        return stored == .downloading ? .queued : stored
    }

    /// Queued downloads to start now, oldest first (`manifests` are stored newest first).
    public static func downloadsToStart(
        manifests: [OfflineDownloadManifest],
        activeIds: Set<String>,
        blockedIds: Set<String>,
        limit: Int
    ) -> [String] {
        let free = limit - activeIds.count
        guard free > 0 else { return [] }
        return manifests.reversed()
            .filter { $0.status == .queued && !activeIds.contains($0.downloadId) && !blockedIds.contains($0.downloadId) }
            .prefix(free)
            .map(\.downloadId)
    }

    /// Bytes that unfinished downloads will still claim.
    public static func reservedBytes(_ manifests: [OfflineDownloadManifest]) -> Int64 {
        manifests
            .filter { $0.status != .completed && $0.status != .failed }
            .reduce(0) { $0 + max(0, $1.sizeBytes - $1.bytesDownloaded) }
    }

    public static func hasSpace(
        requiredBytes: Int64,
        reservedBytes: Int64,
        availableBytes: Int64?,
        marginBytes: Int64
    ) -> Bool {
        guard let availableBytes, requiredBytes > 0 else { return true }
        var needed: Int64 = 0
        for part in [requiredBytes, max(0, reservedBytes), max(0, marginBytes)] {
            let (sum, overflow) = needed.addingReportingOverflow(part)
            if overflow { return false }
            needed = sum
        }
        return availableBytes >= needed
    }

    /// Unwatched, released episodes not downloaded yet, in order. `count == nil` means all of them.
    public static func nextEpisodesToDownload(
        _ episodes: [TvEpisodeCard],
        count: Int?,
        isDownloaded: (TvEpisodeCard) -> Bool
    ) -> [TvEpisodeCard] {
        let pending = episodes
            .filter { !$0.watched && $0.isUpcoming != true && !isDownloaded($0) }
            .sorted { ($0.seasonNumber, $0.episodeNumber) < ($1.seasonNumber, $1.episodeNumber) }
        guard let count else { return pending }
        return Array(pending.prefix(max(0, count)))
    }

    /// Views only need a new value when the shown percentage moves.
    public static func isVisibleProgressChange(previousBytes: Int64, newBytes: Int64, totalBytes: Int64) -> Bool {
        guard totalBytes > 0 else { return abs(newBytes - previousBytes) >= 5_000_000 }
        let percent = { (bytes: Int64) in Int(Double(bytes) / Double(totalBytes) * 100.0) }
        return percent(newBytes) != percent(previousBytes)
    }

    public static func isCompleteFile(expectedBytes: Int64, actualBytes: Int64) -> Bool {
        guard actualBytes > 0 else { return false }
        guard expectedBytes > 0 else { return true }
        return Double(actualBytes) >= Double(expectedBytes) * completeSizeTolerance
    }
}
