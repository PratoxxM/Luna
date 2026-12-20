import Foundation

/// Persists per-output (`portUID`) binaural spatial audio overrides (*Auto / På / Av*)
/// in `UserDefaults` with a bounded LRU index (max 32 outputs).
/// Bundle-ID-independent; leaves `SideloadSafeStorage` untouched.
public final class AudioBinauralPreferenceStore: @unchecked Sendable {
    public static let keyPrefix = "luna.v1.audio.binaural_override."
    public static let indexKey = "luna.v1.audio.binaural_override_index"
    public static let maxStoredEntries = 32

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func override(forPortUID rawPortUID: String?) -> AudioBinauralOverrideMode {
        guard let key = Self.storageKey(forPortUID: rawPortUID) else {
            return .auto
        }
        lock.lock()
        defer { lock.unlock() }
        guard let raw = defaults.string(forKey: key),
              let mode = AudioBinauralOverrideMode(rawValue: raw) else {
            return .auto
        }
        return mode
    }

    public func setOverride(
        _ mode: AudioBinauralOverrideMode,
        forPortUID rawPortUID: String?
    ) {
        guard let normUID = Self.normalizedPortUID(rawPortUID),
              let key = Self.storageKey(forPortUID: normUID) else {
            return
        }
        lock.lock()
        defer { lock.unlock() }
        var index = (defaults.stringArray(forKey: Self.indexKey) ?? []).filter { $0 != normUID }
        if mode == .auto {
            defaults.removeObject(forKey: key)
            defaults.set(index, forKey: Self.indexKey)
            return
        }
        defaults.set(mode.rawValue, forKey: key)
        index.append(normUID)
        while index.count > Self.maxStoredEntries {
            let evicted = index.removeFirst()
            defaults.removeObject(forKey: Self.keyPrefix + evicted)
        }
        defaults.set(index, forKey: Self.indexKey)
    }

    public func allStoredPortUIDs() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return defaults.stringArray(forKey: Self.indexKey) ?? []
    }

    private static func normalizedPortUID(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func storageKey(forPortUID raw: String?) -> String? {
        guard let norm = normalizedPortUID(raw) else { return nil }
        return keyPrefix + norm
    }
}
