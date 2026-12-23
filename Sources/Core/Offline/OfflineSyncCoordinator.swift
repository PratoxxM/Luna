import Foundation
import Observation

public protocol OfflineSyncTransport: Sendable {
    func syncOfflineProgressBatch(_ events: [OfflineProgressEvent]) async throws -> OfflineSyncBatchResponse
}

@MainActor
@Observable
public final class OfflineSyncCoordinator {
    public let queue: OfflineProgressQueue
    public private(set) var isSyncing: Bool = false
    public private(set) var isServerReachable: Bool = true
    public private(set) var lastSyncedAt: Date?
    public private(set) var lastSyncError: String?

    @ObservationIgnored public var onDidSyncApplied: (@MainActor () -> Void)?
    @ObservationIgnored public var onUnauthorized: (@MainActor () -> Void)?
    @ObservationIgnored private var needsAnotherPass: Bool = false

    public init(queue: OfflineProgressQueue) {
        self.queue = queue
    }

    public func markReachability(_ reachable: Bool) {
        if isServerReachable != reachable {
            isServerReachable = reachable
        }
    }

    @discardableResult
    public func flushIfPossible(transport: (any OfflineSyncTransport)?) async -> Int {
        guard let transport else {
            return 0
        }
        guard queue.pendingCount > 0 else {
            return 0
        }
        if isSyncing {
            needsAnotherPass = true
            return 0
        }

        isSyncing = true
        defer {
            isSyncing = false
        }

        var totalApplied = 0
        var totalStale = 0

        repeat {
            needsAnotherPass = false
            while queue.pendingCount > 0 {
                let batch = queue.batchForSync(maxCount: OfflineProgressQueue.maxBatchSize)
                guard !batch.isEmpty else { break }
                do {
                    let response = try await transport.syncOfflineProgressBatch(batch)
                    isServerReachable = true
                    lastSyncError = nil
                    queue.applySyncResponse(response, sentEvents: batch)
                    totalApplied += response.appliedCount
                    totalStale += response.skippedStaleCount
                    lastSyncedAt = Date()
                    // An answer that settles nothing would send the same batch forever.
                    if response.results.isEmpty
                        || queue.batchForSync(maxCount: OfflineProgressQueue.maxBatchSize) == batch {
                        break
                    }
                } catch LunaCoreError.unauthorized {
                    onUnauthorized?()
                    return totalApplied
                } catch {
                    if ServerFailoverPolicy.isFailoverEligibleError(error) {
                        isServerReachable = false
                    }
                    lastSyncError = LunaCopy.friendlyErrorMessage(error)
                    return totalApplied
                }
            }
        } while needsAnotherPass && queue.pendingCount > 0

        if totalApplied > 0 || totalStale > 0 {
            onDidSyncApplied?()
        }
        return totalApplied
    }
}
