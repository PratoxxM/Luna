import Foundation
import ImageIO
import CoreGraphics
import Synchronization
#if canImport(UIKit)
import UIKit
#endif

/// Off-main-thread WebP/JPEG/PNG artwork loader, GPU-ready bitmap cache, and adaptive NVMe disk cache.
private final class PrefetchTaskRegistry: Sendable {
    private struct RegistryState: Sendable {
        var pending: [String: UUID] = [:]
        var tasks: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    }

    private let state = Mutex(RegistryState())

    func begin(scope: String, token: UUID) {
        let prev = state.withLock { s -> Task<Void, Never>? in
            s.pending[scope] = token
            return s.tasks.removeValue(forKey: scope)?.task
        }
        prev?.cancel()
    }

    func finishRegistration(scope: String, token: UUID, task: Task<Void, Never>) {
        let shouldCancel = state.withLock { s -> Bool in
            guard s.pending[scope] == token else {
                return true
            }
            s.tasks[scope] = (token: token, task: task)
            return false
        }
        if shouldCancel {
            task.cancel()
        }
    }

    func removeIfMatching(scope: String, token: UUID) {
        state.withLock { s in
            if s.pending[scope] == token {
                s.pending.removeValue(forKey: scope)
            }
            if s.tasks[scope]?.token == token {
                s.tasks.removeValue(forKey: scope)
            }
        }
    }

    func cancel(scope: String) {
        let task = state.withLock { s -> Task<Void, Never>? in
            s.pending.removeValue(forKey: scope)
            return s.tasks.removeValue(forKey: scope)?.task
        }
        task?.cancel()
    }

    func cancelAll() {
        let running = state.withLock { s -> [Task<Void, Never>] in
            s.pending.removeAll()
            let list = s.tasks.values.map(\.task)
            s.tasks.removeAll()
            return list
        }
        for task in running {
            task.cancel()
        }
    }
}

actor ArtworkPipeline {
    static let shared = ArtworkPipeline()

    nonisolated static let didPurgeMemoryNotification = Notification.Name("LunaArtworkPipelineDidPurgeMemory")
    nonisolated static let didBecomeActiveNotification = Notification.Name("LunaArtworkPipelineDidBecomeActive")
    nonisolated static let didExitPlaybackMemoryModeNotification = Notification.Name("LunaArtworkPipelineDidExitPlaybackMemoryMode")

    private nonisolated let ramCache = ThreadSafeImageMemoryCache(
        totalCostLimit: DeviceMemoryProfile.current.artworkMemoryBytes,
        countLimit: DeviceMemoryProfile.current.artworkMemoryCountLimit
    )
    internal nonisolated let diskTouchTracker = DiskTouchTracker()
    private nonisolated let inflightImages = InflightTaskCoalescer<String, CGImage?>()
    internal nonisolated let inflightRawFetches = InflightTaskCoalescer<String, RawDataFetchResult?>()
    internal nonisolated func hasInflightImage(key: String) -> Bool {
        inflightImages.hasInflight(key: key)
    }
    private nonisolated let isPlaybackActiveFlag = Mutex(false)
    private nonisolated let isBackgroundedFlag = Mutex(false)
    private static let memoryEpochCounter = Mutex<UInt64>(0)
    private nonisolated let activePrefetchTasks = PrefetchTaskRegistry()

    nonisolated var isPlaybackActive: Bool {
        isPlaybackActiveFlag.withLock { $0 }
    }

    nonisolated var isBackgrounded: Bool {
        isBackgroundedFlag.withLock { $0 }
    }

    nonisolated var memoryEpoch: UInt64 {
        Self.memoryEpochCounter.withLock { $0 }
    }

    internal nonisolated let writesSinceLastTrimCounter = Mutex<Int>(0)
    internal nonisolated let isTrimInFlightLock = Mutex<Bool>(false)
    internal nonisolated let cacheDirInitLock = Mutex<Bool>(false)
    internal nonisolated let diskMutation = DiskMutationCoordinator()

    internal nonisolated let maxConcurrentDecodes = DeviceMemoryProfile.current.maxConcurrentDecodes
    internal nonisolated let trimWriteInterval = DeviceMemoryProfile.current.artworkDiskTrimWriteInterval

    nonisolated static var defaultDiskMaxBytes: Int64 {
        DeviceMemoryProfile.current.artworkDiskMaxBytes
    }

    internal nonisolated let decodePermitState = Mutex(DecodePermitState())

    private init() {
        let cache = self.ramCache
        let prefetchTasks = self.activePrefetchTasks
        NotificationCenter.default.addObserver(
            forName: Notification.Name("UIApplicationDidReceiveMemoryWarningNotification"),
            object: nil,
            queue: nil
        ) { _ in
            prefetchTasks.cancelAll()
            cache.removeAll()
            BlurHashDecoder.clearCache()
        }
    }

    private nonisolated func recordAndPostMemoryPurge() {
        Self.memoryEpochCounter.withLock { $0 &+= 1 }
        Task { @MainActor in
            NotificationCenter.default.post(name: Self.didPurgeMemoryNotification, object: nil)
        }
    }

    nonisolated static func rawIdentity(for url: URL) -> String {
        ArtworkSubjectKey.rawIdentity(for: url)
    }

    nonisolated static func canonicalSubjectIdentity(for url: URL) -> String {
        ArtworkSubjectKey.canonicalSubjectIdentity(for: url)
    }

    nonisolated static func cacheKey(for url: URL, maxPixelSize: Int) -> String {
        ArtworkSubjectKey.cacheKey(for: url, maxPixelSize: maxPixelSize)
    }

    nonisolated func memoryCachedImage(for url: URL, maxPixelSize: Int) -> CGImage? {
        let key = Self.cacheKey(for: url, maxPixelSize: maxPixelSize)
        return ramCache.image(forKey: key)
    }

    private nonisolated static let candidateCachedPixelSizes: [Int] = ArtworkSubjectKey.candidateCachedPixelSizes

    /// Looks up any already-decoded bitmap in RAM for `url` (checking exact `preferredMaxPixelSize`,
    /// canonical size-agnostic subject match, and standard pixel buckets) in `0 ms`.
    nonisolated func anyMemoryCachedImage(
        for url: URL,
        preferredMaxPixelSize: Int
    ) -> (key: String, image: CGImage)? {
        let preferredKey = Self.cacheKey(for: url, maxPixelSize: preferredMaxPixelSize)
        if let exact = ramCache.image(forKey: preferredKey) {
            return (preferredKey, exact)
        }
        let subjectKey = Self.canonicalSubjectIdentity(for: url)
        if let subjectHit = ramCache.bestImage(forSubjectKey: subjectKey) {
            return (subjectKey, subjectHit)
        }
        for bucket in Self.candidateCachedPixelSizes where bucket != preferredMaxPixelSize {
            let key = Self.cacheKey(for: url, maxPixelSize: bucket)
            if let hit = ramCache.image(forKey: key) {
                return (key, hit)
            }
        }
        return nil
    }

    internal nonisolated func insertMemoryCachedImage(_ image: CGImage, url: URL, maxPixelSize: Int) {
        ramCache.insert(
            image,
            forKey: Self.cacheKey(for: url, maxPixelSize: maxPixelSize),
            subjectKey: Self.canonicalSubjectIdentity(for: url)
        )
    }

    nonisolated func loadImage(
        url: URL,
        maxPixelSize: Int,
        client: LunaCoreClient?,
        priority: ArtworkLoadPriority = .interactive
    ) async -> CGImage? {
        let key = Self.cacheKey(for: url, maxPixelSize: maxPixelSize)
        if let memHit = ramCache.image(forKey: key) {
            return memHit
        }

        let taskPriority: TaskPriority = priority == .interactive ? .userInitiated : .utility
        let rawKey = Self.rawIdentity(for: url)
        let subjectKey = Self.canonicalSubjectIdentity(for: url)
        let ramCacheRef = self.ramCache
        if priority == .interactive {
            promotePrefetchWaiterIfNeeded(forKey: key)
        }

        guard let outcome = await inflightImages.coalesceNonThrowing(
            key: key,
            priority: taskPriority,
            operation: { [self] () -> CGImage? in
                if let memHit = ramCacheRef.image(forKey: key) {
                    return memHit
                }
                guard !Task.isCancelled,
                      let rawResult = await self.acquireRawData(
                          url: url,
                          rawKey: rawKey,
                          client: client,
                          priority: taskPriority
                      ),
                      !Task.isCancelled else {
                    return nil
                }
                guard let permitKind = await self.acquireDecodePermit(key: key, priority: priority) else {
                    return nil
                }
                var didAttemptDecode = false
                let decoded: CGImage?
                if Task.isCancelled {
                    decoded = nil
                } else {
                    didAttemptDecode = true
                    decoded = await Self.downsampleAndDecode(data: rawResult.data, maxPixelSize: maxPixelSize)
                }
                self.releaseDecodePermit(permitKind)
                guard let decoded else {
                    if didAttemptDecode && !Task.isCancelled {
                        withExtendedLifetime(rawResult.lease) {
                            self.evictCorruptDiskFile(
                                at: Self.diskFileURL(for: url),
                                rawKey: rawKey,
                                clearEpoch: rawResult.clearEpoch,
                                expectedGeneration: rawResult.generation
                            )
                        }
                    }
                    return nil
                }
                ramCacheRef.insert(decoded, forKey: key, subjectKey: subjectKey)
                if !rawResult.fromDisk {
                    self.scheduleDiskWrite(
                        data: rawResult.data,
                        to: Self.diskFileURL(for: url),
                        rawKey: rawKey,
                        clearEpoch: rawResult.clearEpoch,
                        expectedGeneration: rawResult.generation,
                        lease: rawResult.lease
                    )
                }
                return decoded
            }
        ) else {
            return nil
        }
        return outcome.value
    }

    /// Viewport lookahead prefetching for horizontal shelves and 6-column poster grids.
    /// Automatically pauses during active video playback and yields decode permits to interactive views.
    nonisolated func prefetchUpcomingCards(
        in cards: [TvMediaCard],
        afterIndex index: Int,
        isBackdrop: Bool = false,
        maxLookahead: Int? = nil,
        scope: String = "default",
        client: LunaCoreClient?
    ) {
        guard let client,
              !(isPlaybackActiveFlag.withLock { $0 }),
              !(isBackgroundedFlag.withLock { $0 }),
              index >= 0,
              index + 1 < cards.count else {
            return
        }
        let strideStep = isBackdrop ? 2 : 3
        guard index == 0 || index % strideStep == 0 else { return }

        let window = min(maxLookahead ?? DeviceMemoryProfile.current.scrollPrefetchCardWindow, DeviceMemoryProfile.current.scrollPrefetchCardWindow)
        guard window > 0 else { return }
        let targetPixelSize = isBackdrop
            ? ArtworkDecodeTargets.backdropCardMaxPixelSize
            : ArtworkDecodeTargets.posterCardMaxPixelSize
        let urls = ArtworkDiskCache.prefetchArtworkURLs(
            in: cards,
            afterIndex: index,
            isBackdrop: isBackdrop,
            window: window,
            client: client
        )
        prefetchImages(urls: urls, maxPixelSize: targetPixelSize, scope: scope, client: client)
    }

    nonisolated func prefetchImages(
        urls: [URL],
        maxPixelSize: Int,
        scope: String = "default",
        client: LunaCoreClient?
    ) {
        guard !urls.isEmpty,
              !(isPlaybackActiveFlag.withLock { $0 }),
              !(isBackgroundedFlag.withLock { $0 }) else {
            return
        }
        let missingURLs = urls.filter { memoryCachedImage(for: $0, maxPixelSize: maxPixelSize) == nil }
        guard !missingURLs.isEmpty else { return }

        let taskToken = UUID()
        activePrefetchTasks.begin(scope: scope, token: taskToken)
        let created = Task.detached(priority: .utility) { [self] in
            defer {
                self.activePrefetchTasks.removeIfMatching(scope: scope, token: taskToken)
            }
            let floorBytes = DeviceMemoryProfile.current.playbackMemoryShedFloorBytes
            for url in missingURLs {
                guard !Task.isCancelled,
                      !(self.isPlaybackActiveFlag.withLock { $0 }),
                      !(self.isBackgroundedFlag.withLock { $0 }) else {
                    return
                }
                if self.memoryCachedImage(for: url, maxPixelSize: maxPixelSize) != nil {
                    continue
                }
                if DeviceHardwareCapabilities.availableMemoryBytes() > floorBytes {
                    _ = await self.loadImage(
                        url: url,
                        maxPixelSize: maxPixelSize,
                        client: client,
                        priority: .prefetch
                    )
                } else {
                    let rawKey = Self.rawIdentity(for: url)
                    if let rawResult = await self.acquireRawData(url: url, rawKey: rawKey, client: client, priority: .utility),
                       !rawResult.fromDisk {
                        let permitKey = Self.cacheKey(for: url, maxPixelSize: maxPixelSize)
                        if let permitKind = await self.acquireDecodePermit(key: permitKey, priority: .prefetch) {
                            let isValid = !Task.isCancelled && Self.isDecodableImagePayload(rawResult.data)
                            self.releaseDecodePermit(permitKind)
                            let diskURL = Self.diskFileURL(for: url)
                            if isValid {
                                self.scheduleDiskWrite(
                                    data: rawResult.data, to: diskURL, rawKey: rawKey,
                                    clearEpoch: rawResult.clearEpoch, expectedGeneration: rawResult.generation, lease: rawResult.lease
                                )
                            } else if !Task.isCancelled {
                                withExtendedLifetime(rawResult.lease) {
                                    self.evictCorruptDiskFile(
                                        at: diskURL, rawKey: rawKey,
                                        clearEpoch: rawResult.clearEpoch, expectedGeneration: rawResult.generation
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        activePrefetchTasks.finishRegistration(scope: scope, token: taskToken, task: created)
    }

    nonisolated func cancelPrefetch(scope: String) {
        activePrefetchTasks.cancel(scope: scope)
    }

    /// Cancels background artwork prefetches and proactively frees RAM bitmaps under A19 memory pressure
    /// (`< 512 MiB` `playbackMemoryShedFloorBytes`) so 4K Dolby Vision Profile 7 FEL / AV1 frame pools
    /// retain Jetsam headroom, while keeping any active curtain backdrop/logo bitmaps resident
    /// (`0 ms` curtain reveal).
    nonisolated func enterPlaybackMemoryMode(
        preservedURLs: [URL] = [],
        availableMemoryBytes: UInt64 = DeviceHardwareCapabilities.availableMemoryBytes()
    ) {
        isPlaybackActiveFlag.withLock { $0 = true }
        cancelAllPrefetchTasks()

        let floorBytes = DeviceMemoryProfile.current.playbackMemoryShedFloorBytes
        let shouldShed = availableMemoryBytes < floorBytes
        if shouldShed {
            var preservedEntries: [(key: String, subjectKey: String, image: CGImage)] = []
            for url in preservedURLs {
                let subjectKey = Self.canonicalSubjectIdentity(for: url)
                var matchedForURL = false
                for px in Self.candidateCachedPixelSizes {
                    let key = Self.cacheKey(for: url, maxPixelSize: px)
                    if let img = ramCache.image(forKey: key) {
                        preservedEntries.append((key: key, subjectKey: subjectKey, image: img))
                        matchedForURL = true
                    }
                }
                if !matchedForURL, let best = ramCache.bestImage(forSubjectKey: subjectKey) {
                    let fallbackPx = max(best.width, best.height)
                    let key = Self.cacheKey(for: url, maxPixelSize: fallbackPx)
                    preservedEntries.append((key: key, subjectKey: subjectKey, image: best))
                }
            }
            ramCache.removeAll()
            for entry in preservedEntries {
                ramCache.insert(entry.image, forKey: entry.key, subjectKey: entry.subjectKey)
            }
            BlurHashDecoder.clearCache()
            recordAndPostMemoryPurge()
        }
    }

    nonisolated func exitPlaybackMemoryMode() {
        isPlaybackActiveFlag.withLock { $0 = false }
        decodePermitState.withLock { $0.promotedKeys.removeAll(keepingCapacity: false) }
        Task { @MainActor in
            NotificationCenter.default.post(name: Self.didExitPlaybackMemoryModeNotification, object: nil)
        }
    }

    nonisolated func handleSceneDidEnterBackground() {
        isBackgroundedFlag.withLock { $0 = true }
        cancelAllPrefetchTasks()
        ramCache.removeAll()
        BlurHashDecoder.clearCache()
        recordAndPostMemoryPurge()
    }

    nonisolated func handleSceneDidBecomeActive() {
        let wasBackgrounded = isBackgroundedFlag.withLock { flag -> Bool in
            let prev = flag
            flag = false
            return prev
        }
        if wasBackgrounded {
            Task { @MainActor in
                NotificationCenter.default.post(name: Self.didBecomeActiveNotification, object: nil)
            }
        }
    }

    private nonisolated func cancelAllPrefetchTasks() {
        activePrefetchTasks.cancelAll()
    }

    func clearAll() {
        cancelAllPrefetchTasks()
        inflightImages.cancelAll()
        inflightRawFetches.cancelAll()
        decodePermitState.withLock { $0.promotedKeys.removeAll(keepingCapacity: false) }
        ramCache.removeAll()
        BlurHashDecoder.clearCache()
        diskTouchTracker.removeAll()
        let cacheURL = Self.imageCacheDirectoryURL
        let staleDirURL = cacheURL.deletingLastPathComponent()
            .appendingPathComponent(".Luna-img-purge-\(UUID().uuidString)", isDirectory: true)
        var movedDirURL: URL?
        diskMutation.reset {
            cacheDirInitLock.withLock { $0 = false }
            writesSinceLastTrimCounter.withLock { $0 = 0 }
            if FileManager.default.fileExists(atPath: cacheURL.path) {
                do {
                    try FileManager.default.moveItem(at: cacheURL, to: staleDirURL)
                    movedDirURL = staleDirURL
                } catch {
                    try? FileManager.default.removeItem(at: cacheURL)
                }
            }
        }
        if let movedDirURL {
            try? FileManager.default.removeItem(at: movedDirURL)
        }
    }

    internal nonisolated static func decodeThumbnail(
        from data: Data,
        maxPixelSize: Int,
        cacheImmediately: Bool
    ) -> CGImage? {
        guard !data.isEmpty else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        var effectiveMax = maxPixelSize
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let nativeMax = max(
                (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0,
                (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
            )
            if nativeMax > 0 {
                effectiveMax = max(1, min(effectiveMax, nativeMax))
            }
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCache: cacheImmediately,
            kCGImageSourceShouldCacheImmediately: cacheImmediately,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: effectiveMax
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary)
    }

    /// Hardware-accelerated ImageIO thumbnail creation & GPU-ready bitmap preparation
    /// on a background worker thread, falling back cleanly to `ImageIO` `CGImage` if
    /// `byPreparingForDisplay()` returns `nil` (grayscale / indexed / special color profiles).
    private nonisolated static func downsampleAndDecode(data: Data, maxPixelSize: Int) async -> CGImage? {
        let clampedMax = max(32, maxPixelSize)
        #if canImport(UIKit)
        guard let lazyThumbnail = decodeThumbnail(from: data, maxPixelSize: clampedMax, cacheImmediately: false) else {
            return nil
        }
        if let displayReady = await UIImage(cgImage: lazyThumbnail).byPreparingForDisplay()?.cgImage {
            return displayReady
        }
        #endif
        return decodeThumbnail(from: data, maxPixelSize: clampedMax, cacheImmediately: true)
    }
}
