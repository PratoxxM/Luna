import Foundation
#if canImport(Security)
import Security
#endif

/// Sideload-safe persistence namespace.
///
/// ATVLoadly rewrites `CFBundleIdentifier` when signing IPAs with a free Apple ID,
/// so `Luna` NEVER keys `UserDefaults`, Keychain items, or cache paths off the
/// runtime bundle identifier.
public enum SideloadSafeStorage {
    public static let serverURLKey = "luna.v1.server_url"
    public static let serverLocalHostnameURLKey = "luna.v1.server_local_hostname_url"
    public static let fallbackServerURLKey = "luna.v1.fallback_server_url"
    public static let deviceIDKey = "luna.v1.device_id"
    public static let deviceNameKey = "luna.v1.device_name"
    public static let roomNameKey = "luna.v1.room_name"
    public static let hardwareProfileKey = "luna.v1.hardware_profile"
    public static let allowSelfSignedLanTLSKey = "luna.v1.allow_lan_tls"

    // Comfort, HDR/OLED subtitle & playback preference keys (sideload-safe)
    public static let hdrSubtitlePresetKey = "luna.v1.comfort.hdr_subtitle_preset"
    public static let subtitleFontScaleKey = "luna.v1.comfort.subtitle_font_scale"
    public static let subtitleBoxOpacityKey = "luna.v1.comfort.subtitle_box_opacity"
    public static let dualLayerOverrideKey = "luna.v1.comfort.dual_layer_override"
    public static let speakerLayoutOverrideKey = "luna.v1.comfort.speaker_layout_override"
    public static let roomProfileLockKey = "luna.v1.comfort.room_profile_lock"
    public static let autoPlayNextEpisodeKey = "luna.v1.comfort.auto_play_next_episode"
    public static let smartNordicSubtitleRuleKey = "luna.v1.comfort.smart_nordic_subtitle_rule"
    public static let recognizesBitmapSubtitleTextKey = "luna.v1.comfort.recognizes_bitmap_subtitle_text"
    public static let showNerdHUDKey = "luna.v1.comfort.show_nerd_hud"
    public static let lowResUpscaleModeKey = "luna.v1.comfort.low_res_upscale_mode"
    public static let fullHDUpscaleEnabledKey = "luna.v1.comfort.upscale_full_hd_video"
    public static let audioDelayMsKey = "luna.v1.comfort.audio_delay_ms"
    public static let audioEnhancementModeKey = "luna.v1.comfort.audio_enhancement_mode"
    public static let menuDisplayModeKey = "luna.v1.comfort.menu_display_mode"
    public static let skipStepSecondsKey = "luna.v1.comfort.skip_step_seconds"
    public static let subtitlePlacementKey = "luna.v1.comfort.subtitle_placement"
    public static let hideEpisodeSpoilersKey = "luna.v1.comfort.hide_episode_spoilers"
    public static let recentSearchesKey = "luna.v1.recent_searches"
    public static let preferNorwegianAudioPrefix = "luna.v1.playback.norwegian_audio."
    public static let candidateSubtitleDelayPrefix = "luna.v1.playback.subtitle_delay."
    public static let candidateSubtitleDelayIndexKey = "luna.v1.playback.subtitle_delay_index"

    internal static let keychainService = "luna.v1.credentials"
    internal static let tokenAccount = "device_bearer_token"
    internal static let fallbackPrefix = "luna.v1.keychain_fallback."
    public static let appMarketingVersion = "4.5.0"

    public static func ensurePersistentDeviceID(defaults: UserDefaults = .standard) -> String {
        if let existing = defaults.string(forKey: deviceIDKey), !existing.isEmpty {
            return existing
        }
        if let keychainID = readKeychainString(account: "device_id", defaults: defaults), !keychainID.isEmpty {
            defaults.set(keychainID, forKey: deviceIDKey)
            return keychainID
        }
        let generated = "luna-\(UUID().uuidString.lowercased())"
        defaults.set(generated, forKey: deviceIDKey)
        writeKeychainString(generated, account: "device_id", defaults: defaults)
        return generated
    }

    public static func loadDeviceToken(defaults: UserDefaults = .standard) -> String? {
        readKeychainString(account: tokenAccount, defaults: defaults)
    }

    public static func saveDeviceToken(_ token: String, defaults: UserDefaults = .standard) {
        writeKeychainString(token, account: tokenAccount, defaults: defaults)
    }

    public static func deleteDeviceToken(defaults: UserDefaults = .standard) {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: tokenAccount,
        ]
        SecItemDelete(query as CFDictionary)
        #endif
        defaults.removeObject(forKey: "\(fallbackPrefix)\(tokenAccount)")
    }

    public nonisolated static func currentAppVersionString(
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary
    ) -> String {
        if let ver = infoDictionary?["CFBundleShortVersionString"] as? String {
            let trimmed = ver.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return appMarketingVersion
    }

    public nonisolated static func currentBuildNumberString(
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary
    ) -> String? {
        if let build = infoDictionary?["CFBundleVersion"] as? String {
            let trimmed = build.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if let num = infoDictionary?["CFBundleVersion"] as? Int, num > 0 {
            return String(num)
        }
        return nil
    }

    public nonisolated static func currentAppVersionDisplayString(
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary
    ) -> String {
        let version = currentAppVersionString(infoDictionary: infoDictionary)
        if let build = currentBuildNumberString(infoDictionary: infoDictionary) {
            return "\(version) (bygg \(build))"
        }
        return version
    }

    public static func sanitizeRecentSearches(_ terms: [String], maxCount: Int = 8) -> [String] {
        guard maxCount > 0 else { return [] }
        var deduped: [String] = []
        var seenLower: Set<String> = []
        for raw in terms {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { continue }
            let lower = trimmed.lowercased()
            guard seenLower.insert(lower).inserted else { continue }
            deduped.append(trimmed)
        }

        var filtered: [String] = []
        filtered.reserveCapacity(min(deduped.count, maxCount))
        for (idx, term) in deduped.enumerated() {
            let lowerTerm = term.lowercased()
            let isPrefixOfNewerLongerTerm = deduped.prefix(idx).contains { newer in
                let newerLower = newer.lowercased()
                return newerLower.count > lowerTerm.count && newerLower.hasPrefix(lowerTerm)
            }
            if !isPrefixOfNewerLongerTerm {
                filtered.append(term)
                if filtered.count >= maxCount {
                    break
                }
            }
        }
        return filtered
    }

    public static func loadRecentSearches(defaults: UserDefaults = .standard) -> [String] {
        sanitizeRecentSearches(defaults.stringArray(forKey: recentSearchesKey) ?? [])
    }

    @discardableResult
    public static func recordRecentSearch(
        _ term: String,
        defaults: UserDefaults = .standard,
        maxCount: Int = 8
    ) -> [String] {
        let normalized = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = loadRecentSearches(defaults: defaults)
        guard normalized.count >= 2 else { return current }
        var updated = current.filter { $0.caseInsensitiveCompare(normalized) != .orderedSame }
        updated.insert(normalized, at: 0)
        updated = sanitizeRecentSearches(updated, maxCount: maxCount)
        defaults.set(updated, forKey: recentSearchesKey)
        return updated
    }

    public static func clearRecentSearches(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: recentSearchesKey)
    }

    private static func readKeychainString(account: String, defaults: UserDefaults) -> String? {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess,
           let data = result as? Data,
           let text = String(data: data, encoding: .utf8),
           !text.isEmpty {
            return text
        }
        #endif
        if let fallback = defaults.string(forKey: "\(fallbackPrefix)\(account)"), !fallback.isEmpty {
            return fallback
        }
        return nil
    }

    private static func writeKeychainString(_ value: String, account: String, defaults: UserDefaults) {
        #if canImport(Security)
        let encoded = Data(value.utf8)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(baseQuery as CFDictionary)

        var insert = baseQuery
        insert[kSecValueData as String] = encoded
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var status = SecItemAdd(insert as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let updateAttributes: [String: Any] = [
                kSecValueData as String: encoded,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ]
            status = SecItemUpdate(baseQuery as CFDictionary, updateAttributes as CFDictionary)
        }
        if status == errSecSuccess {
            defaults.removeObject(forKey: "\(fallbackPrefix)\(account)")
        } else {
            // Preserve pairing across sideload profiles if securityd rejects Keychain write (e.g. -34018)
            defaults.set(value, forKey: "\(fallbackPrefix)\(account)")
        }
        #else
        defaults.set(value, forKey: "\(fallbackPrefix)\(account)")
        #endif
    }
}
