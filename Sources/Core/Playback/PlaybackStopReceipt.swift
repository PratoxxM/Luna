import Foundation
import Observation
import Synchronization

public struct PlaybackStopReceipt: Sendable, Equatable {
    public let itemId: String
    public let tmdbId: Int?
    public let mediaType: String
    public let seasonNumber: Int?
    public let episodeNumber: Int?
    public let positionSeconds: Double
    public let durationSeconds: Double
    public let completed: Bool
    public let didStartPlayback: Bool
    public let recordedAt: Date

    public init(
        itemId: String,
        tmdbId: Int? = nil,
        mediaType: String,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        positionSeconds: Double,
        durationSeconds: Double,
        completed: Bool,
        didStartPlayback: Bool = true,
        recordedAt: Date = Date()
    ) {
        self.itemId = itemId
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.completed = completed
        self.didStartPlayback = didStartPlayback
        self.recordedAt = recordedAt
    }

    public nonisolated static func extractTmdbId(from itemId: String?) -> Int? {
        guard let itemId, !itemId.isEmpty else { return nil }
        let parts = itemId.split(separator: ":")
        guard parts.count >= 3, parts[1] == "tmdb" else { return nil }
        return Int(parts[2])
    }

    public nonisolated func matches(itemId lookupItemId: String, tmdbId lookupTmdbId: Int?) -> Bool {
        if itemId == lookupItemId {
            return true
        }
        guard mediaType == "episode" || mediaType == "series",
              !lookupItemId.hasPrefix("movie:"),
              let targetTmdb = lookupTmdbId ?? Self.extractTmdbId(from: lookupItemId),
              let receiptTmdb = tmdbId ?? Self.extractTmdbId(from: itemId),
              targetTmdb == receiptTmdb else {
            return false
        }
        return lookupTmdbId != nil
            || lookupItemId.hasPrefix("series:")
            || lookupItemId.hasPrefix("episode:")
    }
}

@MainActor
@Observable
public final class PlaybackStopReceiptStore {
    private struct WaiterEntry: Sendable {
        let isEligible: @Sendable (PlaybackStopReceipt) -> Bool
        let continuation: CheckedContinuation<PlaybackStopReceipt?, Never>
        var timeoutTask: Task<Void, Never>?
    }

    public private(set) var lastReceipt: PlaybackStopReceipt?

    @ObservationIgnored
    private nonisolated let waiters = Mutex<[UUID: WaiterEntry]>([:])

    public init() {}

    nonisolated deinit {
        let remaining = waiters.withLock { map -> [WaiterEntry] in
            let entries = Array(map.values)
            map.removeAll()
            return entries
        }
        for entry in remaining {
            entry.timeoutTask?.cancel()
            entry.continuation.resume(returning: nil)
        }
    }

    public func record(_ receipt: PlaybackStopReceipt) {
        lastReceipt = receipt
        let matchedEntries = waiters.withLock { map -> [WaiterEntry] in
            let matchingIDs = map.compactMap { id, entry in
                entry.isEligible(receipt) ? id : nil
            }
            return matchingIDs.compactMap { map.removeValue(forKey: $0) }
        }
        for entry in matchedEntries {
            entry.timeoutTask?.cancel()
            entry.continuation.resume(returning: receipt)
        }
    }

    public func awaitReceipt(
        for itemId: String,
        tmdbId: Int? = nil,
        timeout: Duration = .seconds(3),
        recentGraceSeconds: TimeInterval = 5.0,
        recordedAfter: Date? = nil,
        excluding preLaunchReceipt: PlaybackStopReceipt? = nil
    ) async -> PlaybackStopReceipt? {
        let isEligible: @Sendable (PlaybackStopReceipt) -> Bool = { existing in
            guard existing.matches(itemId: itemId, tmdbId: tmdbId),
                  abs(Date().timeIntervalSince(existing.recordedAt)) <= recentGraceSeconds else {
                return false
            }
            if let preLaunchReceipt, existing == preLaunchReceipt {
                return false
            }
            if let recordedAfter, existing.recordedAt < recordedAfter {
                return false
            }
            return true
        }
        if let existing = lastReceipt, isEligible(existing) {
            return existing
        }
        if Task.isCancelled || timeout <= .zero {
            return nil
        }

        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if let existing = lastReceipt, isEligible(existing) {
                    continuation.resume(returning: existing)
                    return
                }
                let inserted = waiters.withLock { map -> Bool in
                    guard !Task.isCancelled else { return false }
                    map[waiterID] = WaiterEntry(
                        isEligible: isEligible,
                        continuation: continuation,
                        timeoutTask: nil
                    )
                    return true
                }
                guard inserted else {
                    continuation.resume(returning: nil)
                    return
                }
                let timeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: timeout)
                    guard !Task.isCancelled, let self else { return }
                    if let entry = self.waiters.withLock({ $0.removeValue(forKey: waiterID) }) {
                        entry.continuation.resume(returning: nil)
                    }
                }
                waiters.withLock { map in
                    if var entry = map[waiterID] {
                        entry.timeoutTask = timeoutTask
                        map[waiterID] = entry
                    } else {
                        timeoutTask.cancel()
                    }
                }
            }
        } onCancel: {
            if let entry = waiters.withLock({ $0.removeValue(forKey: waiterID) }) {
                entry.timeoutTask?.cancel()
                entry.continuation.resume(returning: nil)
            }
        }
    }
}
