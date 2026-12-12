import Foundation
import Synchronization

private final class LockedUserDefaults: Sendable {
    let storage: Mutex<UserDefaults>

    init(suiteName: String?) {
        let resolved: UserDefaults = if let suiteName {
            UserDefaults(suiteName: suiteName) ?? UserDefaults()
        } else {
            UserDefaults()
        }
        self.storage = Mutex(resolved)
    }
}

/// Sideload-safe, thread-safe persistence for per-title «Norsk tale» preference
/// and per-release/`candidateId` subtitle delay (`ms`), keyed exclusively under `"luna.v1.*"`.
public struct PlaybackPreferenceStore: Sendable {
    public static let defaultMaxSubtitleDelayEntries: Int = 250

    private let defaultsBox: LockedUserDefaults
    private let maxSubtitleDelayEntries: Int

    public init(
        suiteName: String? = nil,
        maxSubtitleDelayEntries: Int = PlaybackPreferenceStore.defaultMaxSubtitleDelayEntries
    ) {
        self.defaultsBox = LockedUserDefaults(suiteName: suiteName)
        self.maxSubtitleDelayEntries = max(1, maxSubtitleDelayEntries)
    }

    public func preferNorwegianAudio(forItemId itemId: String) -> Bool {
        let key = Self.norwegianAudioKey(forItemId: itemId)
        guard !key.isEmpty else { return false }
        return defaultsBox.storage.withLock { $0.bool(forKey: key) }
    }

    public func setPreferNorwegianAudio(_ enabled: Bool, forItemId itemId: String) {
        let key = Self.norwegianAudioKey(forItemId: itemId)
        guard !key.isEmpty else { return }
        defaultsBox.storage.withLock { defaults in
            if enabled {
                defaults.set(true, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
    }

    public func hasStoredSubtitleDelay(forCandidateId candidateId: String) -> Bool {
        let key = Self.subtitleDelayKey(forCandidateId: candidateId)
        guard !key.isEmpty else { return false }
        return defaultsBox.storage.withLock { $0.object(forKey: key) != nil }
    }

    public func subtitleDelayMs(forCandidateId candidateId: String) -> Int {
        let key = Self.subtitleDelayKey(forCandidateId: candidateId)
        guard !key.isEmpty else { return 0 }
        return defaultsBox.storage.withLock { defaults in
            guard defaults.object(forKey: key) != nil else { return 0 }
            return PlaybackSyncTimingPolicy.clampSubtitleDelayMs(defaults.integer(forKey: key))
        }
    }

    public func setSubtitleDelayMs(_ delayMs: Int, forCandidateId candidateId: String) {
        let cleanId = Self.sanitizeKeyComponent(candidateId)
        let key = Self.subtitleDelayKey(forCandidateId: cleanId)
        guard !cleanId.isEmpty, !key.isEmpty else { return }
        let clamped = PlaybackSyncTimingPolicy.clampSubtitleDelayMs(delayMs)
        let cap = maxSubtitleDelayEntries
        defaultsBox.storage.withLock { defaults in
            defaults.set(clamped, forKey: key)

            var index = defaults.stringArray(forKey: SideloadSafeStorage.candidateSubtitleDelayIndexKey) ?? []
            if index.isEmpty {
                let prefix = SideloadSafeStorage.candidateSubtitleDelayPrefix
                index = defaults.dictionaryRepresentation().keys
                    .filter { $0.hasPrefix(prefix) }
                    .map { String($0.dropFirst(prefix.count)) }
                    .filter { !$0.isEmpty }
                    .sorted()
            }
            index.removeAll { $0 == cleanId }
            index.append(cleanId)
            while index.count > cap {
                let evicted = index.removeFirst()
                let evictedKey = Self.subtitleDelayKey(forCandidateId: evicted)
                if !evictedKey.isEmpty {
                    defaults.removeObject(forKey: evictedKey)
                }
            }
            defaults.set(index, forKey: SideloadSafeStorage.candidateSubtitleDelayIndexKey)
        }
    }

    public static func norwegianAudioKey(forItemId itemId: String) -> String {
        let clean = sanitizeKeyComponent(itemId)
        return clean.isEmpty ? "" : "\(SideloadSafeStorage.preferNorwegianAudioPrefix)\(clean)"
    }

    public static func subtitleDelayKey(forCandidateId candidateId: String) -> String {
        let clean = sanitizeKeyComponent(candidateId)
        return clean.isEmpty ? "" : "\(SideloadSafeStorage.candidateSubtitleDelayPrefix)\(clean)"
    }

    private static func sanitizeKeyComponent(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
