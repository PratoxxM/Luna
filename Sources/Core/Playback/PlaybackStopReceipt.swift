import Foundation
import Observation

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
    public private(set) var lastReceipt: PlaybackStopReceipt?

    @ObservationIgnored
    private var waiters: [UUID: (itemId: String, tmdbId: Int?, continuation: CheckedContinuation<PlaybackStopReceipt?, Never>)] = [:]

    public init() {}

    public func record(_ receipt: PlaybackStopReceipt) {
        lastReceipt = receipt
        let matchingIDs = waiters.compactMap { id, entry in
            receipt.matches(itemId: entry.itemId, tmdbId: entry.tmdbId) ? id : nil
        }
        for id in matchingIDs {
            if let entry = waiters.removeValue(forKey: id) {
                entry.continuation.resume(returning: receipt)
            }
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
        let isEligible: (PlaybackStopReceipt) -> Bool = { existing in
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
                if Task.isCancelled {
                    continuation.resume(returning: nil)
                    return
                }
                waiters[waiterID] = (itemId: itemId, tmdbId: tmdbId, continuation: continuation)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: timeout)
                    if let entry = self?.waiters.removeValue(forKey: waiterID) {
                        entry.continuation.resume(returning: nil)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if let entry = self?.waiters.removeValue(forKey: waiterID) {
                    entry.continuation.resume(returning: nil)
                }
            }
        }
    }
}
