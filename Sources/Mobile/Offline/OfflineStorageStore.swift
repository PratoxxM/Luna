import Foundation

struct OfflineStorageStore: Sendable {
    static let defaultSafetyMarginBytes: Int64 = 1_073_741_824 // 1 GiB

    let rootDirectory: URL

    static func defaultRootDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("LunaOffline", isDirectory: true)
    }

    static var defaultProgressQueueURL: URL {
        defaultRootDirectory().appendingPathComponent("progress-queue.json")
    }

    init(rootDirectory: URL = OfflineStorageStore.defaultRootDirectory()) {
        self.rootDirectory = rootDirectory
        try? ensureRootDirectory()
    }

    func ensureRootDirectory() throws {
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        applyExcludeFromBackup(to: rootDirectory)
    }

    func applyExcludeFromBackup(to url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    func availableImportantCapacityBytes() -> Int64? {
        try? ensureRootDirectory()
        let values = try? rootDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        if let avail = values?.volumeAvailableCapacity, avail > 0 {
            return Int64(avail)
        }
        return nil
    }

    func hasSufficientDiskSpace(
        requiredBytes: Int64,
        safetyMarginBytes: Int64 = OfflineStorageStore.defaultSafetyMarginBytes
    ) -> Bool {
        guard requiredBytes > 0 else { return true }
        guard let available = availableImportantCapacityBytes() else { return true }
        return available >= requiredBytes.saturatingAdding(safetyMarginBytes)
    }

    func downloadDirectory(for downloadId: String) -> URL {
        rootDirectory.appendingPathComponent(sanitizePathComponent(downloadId), isDirectory: true)
    }

    func subtitlesDirectory(for downloadId: String) -> URL {
        downloadDirectory(for: downloadId).appendingPathComponent("subtitles", isDirectory: true)
    }

    func ensureDownloadDirectories(for downloadId: String) throws -> (base: URL, subtitles: URL) {
        try ensureRootDirectory()
        let base = downloadDirectory(for: downloadId)
        let subs = subtitlesDirectory(for: downloadId)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        applyExcludeFromBackup(to: base)
        try FileManager.default.createDirectory(at: subs, withIntermediateDirectories: true)
        applyExcludeFromBackup(to: subs)
        return (base, subs)
    }

    func manifestURL(for downloadId: String) -> URL {
        downloadDirectory(for: downloadId).appendingPathComponent("manifest.json")
    }

    func videoFileURL(for manifest: OfflineDownloadManifest) -> URL {
        downloadDirectory(for: manifest.downloadId).appendingPathComponent(manifest.localVideoFilename)
    }

    func partialVideoFileURL(for manifest: OfflineDownloadManifest) -> URL {
        downloadDirectory(for: manifest.downloadId).appendingPathComponent("partial.\(manifest.localVideoFilename)")
    }

    func posterFileURL(for manifest: OfflineDownloadManifest) -> URL? {
        guard let name = manifest.localPosterFilename, !name.isEmpty else { return nil }
        return downloadDirectory(for: manifest.downloadId).appendingPathComponent(name)
    }

    func subtitleFileURL(for downloadId: String, localFilename: String) -> URL {
        subtitlesDirectory(for: downloadId).appendingPathComponent(sanitizePathComponent(localFilename))
    }

    func resumeDataURL(for downloadId: String) -> URL {
        downloadDirectory(for: downloadId).appendingPathComponent("resume.data")
    }

    func writeFileExcludedFromBackup(_ data: Data, to url: URL) throws {
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        applyExcludeFromBackup(to: parent)
        try data.write(to: url, options: .atomic)
        applyExcludeFromBackup(to: url)
    }

    func writeManifest(_ manifest: OfflineDownloadManifest) throws {
        _ = try ensureDownloadDirectories(for: manifest.downloadId)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        let target = manifestURL(for: manifest.downloadId)
        try writeFileExcludedFromBackup(data, to: target)
    }

    func saveResumeData(_ data: Data, for downloadId: String) {
        let target = resumeDataURL(for: downloadId)
        try? writeFileExcludedFromBackup(data, to: target)
    }

    func loadResumeData(for downloadId: String) -> Data? {
        try? Data(contentsOf: resumeDataURL(for: downloadId))
    }

    func deleteResumeData(for downloadId: String) {
        try? FileManager.default.removeItem(at: resumeDataURL(for: downloadId))
    }

    func moveDownloadedTempFile(from tempLocation: URL, to destination: URL) throws {
        let parent = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        applyExcludeFromBackup(to: parent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempLocation, to: destination)
        applyExcludeFromBackup(to: destination)
    }

    func appendPartialFile(from tempLocation: URL, to destination: URL) throws -> Int64 {
        let parent = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        applyExcludeFromBackup(to: parent)

        if !FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.moveItem(at: tempLocation, to: destination)
            applyExcludeFromBackup(to: destination)
            return fileSizeBytes(at: destination)
        }

        let inHandle = try FileHandle(forReadingFrom: tempLocation)
        let outHandle = try FileHandle(forWritingTo: destination)
        defer {
            try? inHandle.close()
            try? outHandle.close()
            try? FileManager.default.removeItem(at: tempLocation)
        }
        try outHandle.seekToEnd()
        while let chunk = try inHandle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try outHandle.write(contentsOf: chunk)
        }
        applyExcludeFromBackup(to: destination)
        return fileSizeBytes(at: destination)
    }

    func fileSizeBytes(at url: URL) -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let num = attrs[.size] as? NSNumber else {
            return 0
        }
        return num.int64Value
    }

    func loadAllManifests() -> [OfflineDownloadManifest] {
        try? ensureRootDirectory()
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let decoder = JSONDecoder()
        var out: [OfflineDownloadManifest] = []
        for entry in entries {
            let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { continue }
            let mURL = entry.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: mURL),
                  let manifest = try? decoder.decode(OfflineDownloadManifest.self, from: data) else {
                continue
            }
            out.append(manifest)
        }
        return out.sorted {
            let lhs = OfflineDateCodec.parse($0.createdAt) ?? .distantPast
            let rhs = OfflineDateCodec.parse($1.createdAt) ?? .distantPast
            return lhs > rhs
        }
    }

    func deleteDownload(downloadId: String) {
        let dir = downloadDirectory(for: downloadId)
        try? FileManager.default.removeItem(at: dir)
    }

    func totalUsedBytes() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: rootDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey])
            guard vals?.isRegularFile == true else { continue }
            total += Int64(vals?.totalFileAllocatedSize ?? vals?.fileSize ?? 0)
        }
        return total
    }

    func sanitizePathComponent(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "..", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "item" : cleaned
    }
}

private extension Int64 {
    func saturatingAdding(_ other: Int64) -> Int64 {
        let (sum, overflow) = addingReportingOverflow(other)
        return overflow ? Int64.max : sum
    }
}
