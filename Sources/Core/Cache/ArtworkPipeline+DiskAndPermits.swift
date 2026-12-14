import CoreGraphics
#if canImport(Darwin)
import Darwin
#endif
import Foundation
import ImageIO
import Synchronization

extension ArtworkPipeline {
    internal enum DecodePermitKind: Sendable {
        case interactive
        case prefetch
    }

    internal nonisolated var maxPrefetchDecodes: Int {
        max(1, maxConcurrentDecodes - min(2, max(1, maxConcurrentDecodes - 1)))
    }

    internal final class DecodeWaiterBox: Sendable {
        private enum Resolution: Sendable {
            case waiting(CheckedContinuation<DecodePermitKind?, Never>?)
            case resolved(DecodePermitKind?)
        }

        let key: String
        private let state = Mutex<Resolution>(.waiting(nil))

        init(key: String) {
            self.key = key
        }

        func resolve(_ kind: DecodePermitKind?) {
            let cont: CheckedContinuation<DecodePermitKind?, Never>? = state.withLock { current in
                switch current {
                case .waiting(let maybeCont):
                    current = .resolved(kind)
                    return maybeCont
                case .resolved:
                    return nil
                }
            }
            cont?.resume(returning: kind)
        }

        func awaitPermit() async -> DecodePermitKind? {
            await withCheckedContinuation { continuation in
                let immediate: (resolved: Bool, kind: DecodePermitKind?) = state.withLock { current in
                    switch current {
                    case .waiting:
                        current = .waiting(continuation)
                        return (false, nil)
                    case .resolved(let kind):
                        return (true, kind)
                    }
                }
                if immediate.resolved {
                    continuation.resume(returning: immediate.kind)
                }
            }
        }
    }

    internal struct DecodePermitState: Sendable {
        static let maxPromotedKeys = 128
        var activeDecodeCount: Int = 0
        var activePrefetchCount: Int = 0
        var interactiveWaiters: [DecodeWaiterBox] = []
        var prefetchWaiters: [DecodeWaiterBox] = []
        var promotedKeys: [String] = []
    }

    internal final class DiskKeyLease: Sendable {
        private let coordinator: DiskMutationCoordinator
        private let key: String
        private let clearEpoch: UInt64

        fileprivate init(coordinator: DiskMutationCoordinator, key: String, clearEpoch: UInt64) {
            self.coordinator = coordinator
            self.key = key
            self.clearEpoch = clearEpoch
        }

        deinit {
            coordinator.unpin(key: key, clearEpoch: clearEpoch)
        }
    }

    internal final class DiskMutationCoordinator: Sendable {
        struct State: Sendable {
            var clearEpoch: UInt64 = 0
            var minFloor: UInt64 = 0
            var nextGeneration: UInt64 = 1
            var nextSequence: UInt64 = 1
            var keyGenerations: [String: (generation: UInt64, sequence: UInt64)] = [:]
            var activeCounts: [String: Int] = [:]

            mutating func generation(for key: String) -> UInt64 {
                keyGenerations[key]?.generation ?? minFloor
            }

            private mutating func evictIdleKeysIfNeeded(excluding currentKey: String) {
                guard keyGenerations.count >= 2048 else { return }
                let idle = keyGenerations.filter { activeCounts[$0.key] == nil && $0.key != currentKey }
                    .sorted { $0.value.sequence < $1.value.sequence }
                let removeCount = min(idle.count, max(512, keyGenerations.count - 1024))
                guard removeCount > 0 else { return }
                for item in idle.prefix(removeCount) {
                    keyGenerations.removeValue(forKey: item.key)
                }
                minFloor = nextGeneration
                nextGeneration &+= 1
            }

            mutating func pin(key: String) -> (clearEpoch: UInt64, generation: UInt64) {
                let seq = nextSequence
                nextSequence &+= 1
                if keyGenerations[key] == nil {
                    evictIdleKeysIfNeeded(excluding: key)
                }
                let gen = keyGenerations[key]?.generation ?? minFloor
                keyGenerations[key] = (gen, seq)
                activeCounts[key, default: 0] += 1
                return (clearEpoch, gen)
            }

            @discardableResult
            mutating func advanceGeneration(for key: String) -> UInt64 {
                evictIdleKeysIfNeeded(excluding: key)
                let gen = nextGeneration
                nextGeneration &+= 1
                let seq = nextSequence
                nextSequence &+= 1
                keyGenerations[key] = (gen, seq)
                return gen
            }
        }

        private let state = Mutex(State())
        var trackedKeyCount: Int { state.withLock { $0.keyGenerations.count } }
        func generation(for key: String) -> UInt64 { state.withLock { $0.generation(for: key) } }
        func withLock<R>(_ body: (inout State) -> R) -> R { state.withLock { body(&$0) } }

        @discardableResult
        func advanceGeneration(for key: String) -> UInt64 {
            state.withLock { $0.advanceGeneration(for: key) }
        }

        func pin(key: String) -> (clearEpoch: UInt64, generation: UInt64, lease: DiskKeyLease) {
            let (epoch, gen) = state.withLock { $0.pin(key: key) }
            return (epoch, gen, DiskKeyLease(coordinator: self, key: key, clearEpoch: epoch))
        }

        fileprivate func unpin(key: String, clearEpoch expectedEpoch: UInt64) {
            state.withLock { s in
                guard s.clearEpoch == expectedEpoch, let count = s.activeCounts[key] else { return }
                if count <= 1 {
                    s.activeCounts.removeValue(forKey: key)
                } else {
                    s.activeCounts[key] = count - 1
                }
            }
        }

        func reset(after body: () -> Void) {
            state.withLock { s in
                s.clearEpoch &+= 1
                s.minFloor = 0
                s.nextGeneration = 1
                s.nextSequence = 1
                s.keyGenerations.removeAll(keepingCapacity: false)
                s.activeCounts.removeAll(keepingCapacity: false)
                body()
            }
        }
    }

    internal struct RawDataFetchResult: Sendable {
        let data: Data
        let fromDisk: Bool
        let clearEpoch: UInt64
        let generation: UInt64
        let lease: DiskKeyLease
    }

    internal nonisolated func acquireRawData(
        url: URL,
        rawKey: String,
        client: LunaCoreClient?,
        priority: TaskPriority = .userInitiated
    ) async -> RawDataFetchResult? {
        let diskFileURL = Self.diskFileURL(for: url)
        let externalSession = LunaCoreSessionPool.shared.externalArtworkSession()
        let diskTouchTracker = self.diskTouchTracker

        guard let outcome = await inflightRawFetches.coalesceNonThrowing(
            key: rawKey,
            priority: priority,
            operation: { [self] () -> RawDataFetchResult? in
                guard !Task.isCancelled else { return nil }
                do {
                    let diskPin = self.diskMutation.pin(key: rawKey)
                    if let diskData = try? Data(contentsOf: diskFileURL), !diskData.isEmpty {
                        ArtworkDiskCache.touchDiskFileIfNeeded(at: diskFileURL, key: rawKey, tracker: diskTouchTracker)
                        return RawDataFetchResult(
                            data: diskData, fromDisk: true,
                            clearEpoch: diskPin.clearEpoch, generation: diskPin.generation, lease: diskPin.lease
                        )
                    }
                }

                guard !Task.isCancelled else { return nil }
                let fetchedData: Data?
                if let client {
                    fetchedData = (try? await client.fetchRawImageData(from: url))?.0
                } else if let (raw, resp) = try? await externalSession.data(from: url) {
                    let status = (resp as? HTTPURLResponse)?.statusCode ?? 200
                    fetchedData = status < 400 ? raw : nil
                } else {
                    fetchedData = nil
                }
                guard !Task.isCancelled, let data = fetchedData, !data.isEmpty else {
                    return nil
                }

                let netPin = self.diskMutation.pin(key: rawKey)
                return RawDataFetchResult(
                    data: data, fromDisk: false,
                    clearEpoch: netPin.clearEpoch, generation: netPin.generation, lease: netPin.lease
                )
            }
        ) else {
            return nil
        }
        return outcome.value
    }

    internal nonisolated func scheduleDiskWrite(
        data: Data,
        to diskFileURL: URL,
        rawKey: String,
        clearEpoch: UInt64,
        expectedGeneration: UInt64,
        lease: DiskKeyLease
    ) {
        let diskTouchTracker = self.diskTouchTracker
        Task.detached(priority: .utility) { [self, diskFileURL, data, rawKey, diskTouchTracker, clearEpoch, expectedGeneration, lease] in
            let didWrite = withExtendedLifetime(lease) { () -> Bool in
                let isStillCurrent = self.diskMutation.withLock { state in
                    state.clearEpoch == clearEpoch && state.generation(for: rawKey) == expectedGeneration
                }
                guard isStillCurrent else { return false }

                self.ensureCacheDirectoryIfNeeded()
                let tempURL = diskFileURL
                    .deletingLastPathComponent()
                    .appendingPathComponent(".\(diskFileURL.lastPathComponent).\(UUID().uuidString).tmp")
                do {
                    try data.write(to: tempURL, options: [])
                } catch {
                    try? FileManager.default.removeItem(at: tempURL)
                    return false
                }

                let committed = self.diskMutation.withLock { state -> Bool in
                    guard state.clearEpoch == clearEpoch,
                          state.generation(for: rawKey) == expectedGeneration else {
                        return false
                    }
                    #if canImport(Darwin)
                    guard rename(tempURL.path, diskFileURL.path) == 0 else {
                        return false
                    }
                    #else
                    do {
                        _ = try FileManager.default.replaceItemAt(diskFileURL, withItemAt: tempURL)
                    } catch {
                        return false
                    }
                    #endif
                    _ = state.advanceGeneration(for: rawKey)
                    return true
                }

                if !committed {
                    try? FileManager.default.removeItem(at: tempURL)
                }
                return committed
            }
            if didWrite {
                diskTouchTracker.recordWrite(rawKey, now: Date().timeIntervalSinceReferenceDate)
                self.recordDiskWriteCompleted()
            }
        }
    }

    internal nonisolated func evictCorruptDiskFile(
        at diskFileURL: URL, rawKey: String, clearEpoch: UInt64, expectedGeneration: UInt64
    ) {
        diskMutation.withLock { state in
            guard state.clearEpoch == clearEpoch, state.generation(for: rawKey) == expectedGeneration else { return }
            _ = state.advanceGeneration(for: rawKey)
            let fm = FileManager.default
            guard fm.fileExists(atPath: diskFileURL.path) else { return }
            try? fm.removeItem(at: diskFileURL) // Best-effort corrupt cache eviction
        }
    }

    internal nonisolated static func isDecodableImagePayload(_ data: Data) -> Bool {
        decodeThumbnail(from: data, maxPixelSize: 128, cacheImmediately: false) != nil
    }

    private nonisolated func ensureCacheDirectoryIfNeeded() {
        cacheDirInitLock.withLock { didEnsure in
            guard !didEnsure else { return }
            ArtworkDiskCache.migrateLegacyCacheDirectoryIfNeeded()
            try? FileManager.default.createDirectory(at: Self.imageCacheDirectoryURL, withIntermediateDirectories: true)
            didEnsure = true
        }
    }

    internal nonisolated func promotePrefetchWaiterIfNeeded(forKey key: String) {
        let hasInflight = hasInflightImage(key: key)
        decodePermitState.withLock { s in
            var movedAny = false
            while let idx = s.prefetchWaiters.firstIndex(where: { $0.key == key }) {
                let promoted = s.prefetchWaiters.remove(at: idx)
                s.interactiveWaiters.append(promoted)
                movedAny = true
            }
            if movedAny {
                s.promotedKeys.removeAll { $0 == key }
            } else if hasInflight && !s.promotedKeys.contains(key) {
                s.promotedKeys.append(key)
                if s.promotedKeys.count > DecodePermitState.maxPromotedKeys {
                    s.promotedKeys.removeFirst(s.promotedKeys.count - DecodePermitState.maxPromotedKeys)
                }
            }
        }
    }

    internal nonisolated func acquireDecodePermit(key: String, priority: ArtworkLoadPriority) async -> DecodePermitKind? {
        let box = DecodeWaiterBox(key: key)
        enum EnqueueOutcome {
            case acquired(DecodePermitKind)
            case cancelledBeforeQueue
            case queued
        }
        let prefetchLimit = maxPrefetchDecodes
        let outcome: EnqueueOutcome = decodePermitState.withLock { s in
            if Task.isCancelled {
                return .cancelledBeforeQueue
            }
            let wasPromoted: Bool
            if let promotedIdx = s.promotedKeys.firstIndex(of: key) {
                s.promotedKeys.remove(at: promotedIdx)
                wasPromoted = true
            } else {
                wasPromoted = false
            }
            let effectivePriority: ArtworkLoadPriority = (priority == .interactive || wasPromoted)
                ? .interactive
                : .prefetch
            switch effectivePriority {
            case .interactive:
                if s.activeDecodeCount < maxConcurrentDecodes {
                    s.activeDecodeCount += 1
                    return .acquired(.interactive)
                }
                s.interactiveWaiters.append(box)
            case .prefetch:
                if s.activeDecodeCount < maxConcurrentDecodes && s.activePrefetchCount < prefetchLimit {
                    s.activeDecodeCount += 1
                    s.activePrefetchCount += 1
                    return .acquired(.prefetch)
                }
                s.prefetchWaiters.append(box)
            }
            return .queued
        }
        switch outcome {
        case .acquired(let kind):
            return kind
        case .cancelledBeforeQueue:
            return nil
        case .queued:
            return await withTaskCancellationHandler {
                await box.awaitPermit()
            } onCancel: {
                self.cancelDecodeWaiter(box)
            }
        }
    }

    private nonisolated func cancelDecodeWaiter(_ box: DecodeWaiterBox) {
        let removed: DecodeWaiterBox? = decodePermitState.withLock { s in
            if let idx = s.interactiveWaiters.firstIndex(where: { $0 === box }) {
                return s.interactiveWaiters.remove(at: idx)
            }
            if let idx = s.prefetchWaiters.firstIndex(where: { $0 === box }) {
                return s.prefetchWaiters.remove(at: idx)
            }
            return nil
        }
        removed?.resolve(nil)
    }

    internal nonisolated func releaseDecodePermit(_ kind: DecodePermitKind) {
        let prefetchLimit = maxPrefetchDecodes
        let next: (box: DecodeWaiterBox, kind: DecodePermitKind)? = decodePermitState.withLock { s in
            if !s.interactiveWaiters.isEmpty {
                if kind == .prefetch {
                    s.activePrefetchCount = max(0, s.activePrefetchCount - 1)
                }
                return (box: s.interactiveWaiters.removeFirst(), kind: .interactive)
            }
            if !s.prefetchWaiters.isEmpty {
                if kind == .prefetch {
                    return (box: s.prefetchWaiters.removeFirst(), kind: .prefetch)
                }
                if s.activePrefetchCount < prefetchLimit {
                    s.activePrefetchCount += 1
                    return (box: s.prefetchWaiters.removeFirst(), kind: .prefetch)
                }
            }
            if kind == .prefetch {
                s.activePrefetchCount = max(0, s.activePrefetchCount - 1)
            }
            s.activeDecodeCount = max(0, s.activeDecodeCount - 1)
            return nil
        }
        if let next {
            next.box.resolve(next.kind)
        }
    }

    private nonisolated func recordDiskWriteCompleted() {
        let shouldTrim = writesSinceLastTrimCounter.withLock { count -> Bool in
            count += 1
            if count >= trimWriteInterval {
                count = 0
                return true
            }
            return false
        }
        if shouldTrim {
            launchDiskTrimIfIdle(maxBytes: Self.defaultDiskMaxBytes)
        }
    }

    func trimDiskCacheIfNeeded(maxBytes: Int64 = ArtworkPipeline.defaultDiskMaxBytes) {
        launchDiskTrimIfIdle(maxBytes: maxBytes)
    }

    private nonisolated func launchDiskTrimIfIdle(maxBytes: Int64) {
        let acquired = isTrimInFlightLock.withLock { inFlight -> Bool in
            guard !inFlight else { return false }
            inFlight = true
            return true
        }
        guard acquired else { return }
        Task.detached(priority: .utility) { [self] in
            defer { self.isTrimInFlightLock.withLock { $0 = false } }
            Self.trimDiskCacheSynchronously(maxBytes: maxBytes)
        }
    }

    internal static nonisolated var imageCacheDirectoryURL: URL {
        ArtworkDiskCache.imageCacheDirectoryURL
    }

    nonisolated static func diskUsageBytesAsync() async -> Int64 {
        await ArtworkDiskCache.diskUsageBytesAsync()
    }

    internal nonisolated static func diskFileURL(for url: URL) -> URL {
        ArtworkDiskCache.diskFileURL(for: url)
    }

    internal nonisolated static func trimDiskCacheSynchronously(maxBytes: Int64) {
        ArtworkDiskCache.trimDiskCacheSynchronously(maxBytes: maxBytes)
    }
}
