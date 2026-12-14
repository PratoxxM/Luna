import Foundation
import Observation

/// Platform bridge allowing `ServerSessionCore` to run in pure-Swift `LunaCore`
/// on Linux while delegating `AetherEngine`, `EngineTLS`, `UIKit`, and `os.Logger`
/// integrations to the Darwin host adapter.
public protocol SessionPlatformAdapting: Sendable {
    func registerSecret(_ secret: String)
    func unregisterSecret(_ secret: String)
    func discardEngineSessionCaches()
    func flushDeferredDisplayCriteriaResetIfIdle()
    func applyLANServerTrustPolicy(configuredHost: String?, allowSelfSignedLanTLS: Bool)
    func appVersionString() -> String
    func systemVersionString() -> String
    func hardwareModelString() -> String
    @MainActor func currentDeviceCapabilities() -> TvDeviceCapabilities
    func logNonFatalWarning(_ message: String)
    func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String
    ) -> LunaCoreClient
    func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String,
        profileScope: String
    ) -> LunaCoreClient
}

public extension SessionPlatformAdapting {
    func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String,
        profileScope: String
    ) -> LunaCoreClient {
        makeClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: appVersion,
            osVersion: osVersion
        )
    }
}

public struct NoopSessionPlatformAdapter: SessionPlatformAdapting {
    public init() {}

    public func registerSecret(_ secret: String) {}
    public func unregisterSecret(_ secret: String) {}
    public func discardEngineSessionCaches() {}
    public func flushDeferredDisplayCriteriaResetIfIdle() {}
    public func applyLANServerTrustPolicy(configuredHost: String?, allowSelfSignedLanTLS: Bool) {}
    public func appVersionString() -> String { SideloadSafeStorage.currentAppVersionString() }
    public func systemVersionString() -> String { "tvOS" }
    public func hardwareModelString() -> String { "AppleTV" }
    @MainActor public func currentDeviceCapabilities() -> TvDeviceCapabilities { DeviceHardwareCapabilities.asTvCapabilities }
    public func logNonFatalWarning(_ message: String) {}

    public func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String
    ) -> LunaCoreClient {
        LunaCoreClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: appVersion,
            osVersion: osVersion
        )
    }

    public func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String,
        profileScope: String
    ) -> LunaCoreClient {
        LunaCoreClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: appVersion,
            osVersion: osVersion,
            profileScope: profileScope
        )
    }
}

@MainActor
@Observable
public final class ServerSessionCore {
    public internal(set) var serverBaseURL: URL?
    public private(set) var serverLocalHostnameURL: URL?
    public private(set) var fallbackServerURL: URL?
    public private(set) var deviceToken: String?
    public let deviceID: String
    public var roomName: String
    public internal(set) var isRoomUnassigned: Bool = false
    public var hardwareProfile: String
    public var serverAtmosphere: String? = nil
    public internal(set) var serverEquipmentLabel: String? = nil
    public internal(set) var serverSpeakerLayout: String? = nil
    public internal(set) var availableRooms: [TvRoomDefinition] = HardwareProfilePreset.fallbackRooms
    public internal(set) var detectedDeviceCapabilities: TvDeviceCapabilities = DeviceHardwareCapabilities.asTvCapabilities
    public internal(set) var serverStorageSummary: TvLibraryStorageSummary? = nil
    public internal(set) var homeRefreshNonce: Int = 0
    public internal(set) var catalogRefreshNonce: Int = 0
    public internal(set) var libraryRefreshNonce: Int = 0
    public internal(set) var detailRefreshNonce: Int = 0
    public let comfort: ComfortPreferences

    public var allowSelfSignedLanTLS: Bool {
        didSet {
            if !allowSelfSignedLanTLS {
                allowSelfSignedLanTLS = true
                return
            }
            defaults.set(true, forKey: SideloadSafeStorage.allowSelfSignedLanTLSKey)
            guard oldValue else { return }
        }
    }

    public var activePlaybackTarget: PlaybackLaunchRequest? = nil
    public var pendingHandoffPlaybackTarget: PlaybackLaunchRequest? = nil
    public internal(set) var handoffDismissNonce: Int = 0
    public var lastPlaybackStopReceipt: PlaybackStopReceipt? {
        stopReceiptStore.lastReceipt
    }

    @ObservationIgnored internal let platform: any SessionPlatformAdapting
    @ObservationIgnored private let stopReceiptStore = PlaybackStopReceiptStore()
    @ObservationIgnored public internal(set) var deviceName: String
    @ObservationIgnored internal let defaults: UserDefaults
    @ObservationIgnored private let cachedAppVersion: String
    @ObservationIgnored private let cachedOSVersion: String
    @ObservationIgnored internal var cachedClient: LunaCoreClient?
    @ObservationIgnored internal var overrideSyncTask: Task<Void, Never>?
    @ObservationIgnored internal var capabilitiesSyncTask: Task<Void, Never>?
    @ObservationIgnored internal var overrideSyncDebounceNs: UInt64 = 350_000_000
    @ObservationIgnored internal var didSyncCapabilitiesThisLaunch: Bool = false
    @ObservationIgnored internal var lastSyncedCapabilities: TvDeviceCapabilities?
    @ObservationIgnored internal var pairedRoomName: String
    @ObservationIgnored internal var pairedHardwareProfile: String
    @ObservationIgnored internal var pairedAtmosphere: String? = nil
    @ObservationIgnored internal var pairedEquipmentLabel: String? = nil
    @ObservationIgnored internal var pairedSpeakerLayout: String? = nil
    @ObservationIgnored public internal(set) var pairingEpoch: UInt64 = 0
    @ObservationIgnored internal let isPreviewSession: Bool
    @ObservationIgnored internal var deviceEventSocket: DeviceEventSocket?
    @ObservationIgnored internal let deviceEventTransport: any DeviceEventWebSocketTransport
    @ObservationIgnored internal var isAppForegroundActive: Bool = false
    @ObservationIgnored internal var deviceWebsocketPath: String = "/api/tv/v2/ws/device"
    @ObservationIgnored internal var isDeviceRealtimeWsSupported: Bool = true
    @ObservationIgnored internal var commandDeduplicator = DeviceCommandDeduplicator()
    @ObservationIgnored internal var activePlayerEventToken: UUID?
    @ObservationIgnored internal var activePlayerEventHandler: (@MainActor (TvDeviceSocketEvent) -> Bool)?
    @ObservationIgnored internal var lastKnownServerRev: Int? = nil
    @ObservationIgnored public internal(set) var lastContentInvalidation: TvContentInvalidationEvent? = nil
    @ObservationIgnored internal var pendingCommandAcks: [(sessionId: String?, commandId: String?)] = []
    @ObservationIgnored internal var pendingUnboundPlayerCommand: (event: TvDeviceSocketEvent, receivedAt: Date)? = nil

    public var isPaired: Bool {
        serverBaseURL != nil && !(deviceToken ?? "").isEmpty
    }

    public func loadRecentSearches() -> [String] {
        SideloadSafeStorage.loadRecentSearches(defaults: defaults)
    }

    @discardableResult
    public func recordRecentSearch(_ term: String) -> [String] {
        SideloadSafeStorage.recordRecentSearch(term, defaults: defaults)
    }

    public func clearRecentSearches() {
        SideloadSafeStorage.clearRecentSearches(defaults: defaults)
    }

    public var effectiveAtmosphereRawValue: String? {
        if isRoomUnassigned {
            return "neutral"
        }
        return serverAtmosphere ?? matchedRoomDefinition()?.atmosphere
    }

    public var effectiveRoomSpeakerLayout: String {
        let matchedRoom = matchedRoomDefinition()
        if comfort.roomProfileLock == .auto && comfort.speakerLayoutOverride == .auto {
            if detectedDeviceCapabilities.supportsAtmos == false {
                return "2.0"
            }
            if let maxCh = detectedDeviceCapabilities.maxAudioChannels, maxCh > 0 {
                if maxCh <= 6 {
                    return HardwareProfilePreset.hdr10512.defaultSpeakerLayout
                }
                if detectedDeviceCapabilities.supportsAtmos == true {
                    let roomTarget = (matchedRoom?.speakerLayout ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    return HardwareProfilePreset(rawValue: hardwareProfile)?.defaultSpeakerLayout
                        ?? ((roomTarget.isEmpty || roomTarget == "2.0") ? nil : roomTarget)
                        ?? HardwareProfilePreset.dvFel714.defaultSpeakerLayout
                }
            }
        }
        return SpeakerLayoutOverrideMode.resolveAutoSpeakerLayout(
            speakerLayout: serverSpeakerLayout ?? matchedRoom?.speakerLayout,
            equipmentLabel: serverEquipmentLabel ?? matchedRoom?.equipmentLabel,
            hardwareProfile: hardwareProfile,
            roomName: roomName
        )
    }

    public func matchedRoomDefinition() -> TvRoomDefinition? {
        availableRooms.first {
            $0.roomName == roomName && $0.hardwareProfile == hardwareProfile
        } ?? availableRooms.first {
            $0.roomName.caseInsensitiveCompare(roomName) == .orderedSame
        } ?? availableRooms.first {
            $0.hardwareProfile == hardwareProfile
        }
    }

    internal func syncComfortRoomSpeakerLayout() {
        let resolved = effectiveRoomSpeakerLayout
        if comfort.roomAutoSpeakerLayout != resolved {
            comfort.roomAutoSpeakerLayout = resolved
        }
    }

    public init(
        defaults: UserDefaults = .standard,
        platform: any SessionPlatformAdapting = NoopSessionPlatformAdapter(),
        deviceEventTransport: any DeviceEventWebSocketTransport = URLSessionDeviceEventWebSocketTransport()
    ) {
        self.defaults = defaults
        self.platform = platform
        self.deviceEventTransport = deviceEventTransport
        self.isPreviewSession = false
        self.comfort = ComfortPreferences(defaults: defaults)
        self.deviceID = SideloadSafeStorage.ensurePersistentDeviceID(defaults: defaults)
        self.cachedAppVersion = platform.appVersionString()
        self.cachedOSVersion = platform.systemVersionString()

        if let rawURL = defaults.string(forKey: SideloadSafeStorage.serverURLKey),
           let parsed = ServerFailoverPolicy.normalizeServerURL(rawURL) {
            self.serverBaseURL = parsed
        } else {
            self.serverBaseURL = nil
        }
        if let rawLocal = defaults.string(forKey: SideloadSafeStorage.serverLocalHostnameURLKey),
           let parsedLocal = ServerFailoverPolicy.normalizeServerURL(rawLocal) {
            self.serverLocalHostnameURL = parsedLocal
        } else {
            self.serverLocalHostnameURL = nil
        }
        if let rawFallback = defaults.string(forKey: SideloadSafeStorage.fallbackServerURLKey),
           let parsedFallback = ServerFailoverPolicy.normalizeServerURL(rawFallback) {
            self.fallbackServerURL = parsedFallback
        } else {
            self.fallbackServerURL = nil
        }

        let loadedToken = SideloadSafeStorage.loadDeviceToken(defaults: defaults)
        self.deviceToken = loadedToken
        if let loadedToken, loadedToken.count >= 8 {
            platform.registerSecret(loadedToken)
        }

        self.deviceName = defaults.string(forKey: SideloadSafeStorage.deviceNameKey) ?? "Apple TV"
        let storedRoom = defaults.string(forKey: SideloadSafeStorage.roomNameKey) ?? "Kjellerstua"
        let storedProfile = defaults.string(forKey: SideloadSafeStorage.hardwareProfileKey) ?? HardwareProfilePreset.dvFel714.rawValue
        self.pairedRoomName = storedRoom
        self.pairedHardwareProfile = storedProfile
        let initialResolved = self.comfort.roomProfileLock.resolveEffectiveRoomProfile(
            capabilities: nil,
            pairedRoomName: storedRoom,
            pairedHardwareProfile: storedProfile
        )
        self.roomName = initialResolved.roomName
        self.hardwareProfile = initialResolved.hardwareProfile
        self.activePlaybackTarget = nil
        if let savedTLS = defaults.object(forKey: SideloadSafeStorage.allowSelfSignedLanTLSKey) as? Bool, !savedTLS {
            defaults.set(true, forKey: SideloadSafeStorage.allowSelfSignedLanTLSKey)
        }
        self.allowSelfSignedLanTLS = true

        applyEngineTLSPolicy()
        rebuildCachedClient()
        syncComfortRoomSpeakerLayout()

        self.comfort.onSyncRequested = { [weak self] updatedOverrides in
            self?.scheduleOverridesSync(updatedOverrides)
        }
    }

    public init(
        previewConfiguration: PreviewLaunchConfiguration,
        platform: any SessionPlatformAdapting = NoopSessionPlatformAdapter()
    ) {
        let suiteName = "luna.v1.preview.\(previewConfiguration.screen.rawValue)"
        let ephemeralDefaults = UserDefaults(suiteName: suiteName) ?? .standard
        ephemeralDefaults.removePersistentDomain(forName: suiteName)
        if previewConfiguration.screen == .search {
            ephemeralDefaults.set(["Severance", "Oppenheimer", "Lykkeland"], forKey: SideloadSafeStorage.recentSearchesKey)
        }
        self.defaults = ephemeralDefaults
        self.platform = platform
        self.deviceEventTransport = URLSessionDeviceEventWebSocketTransport()
        self.isPreviewSession = true
        let previewComfort = ComfortPreferences(defaults: ephemeralDefaults)
        if previewConfiguration.screen == .playerNextEpisode || previewConfiguration.screen == .playerNerdHud {
            previewComfort.showNerdHUD = true
            previewComfort.autoPlayNextEpisode = true
        }
        if previewConfiguration.screen == .details || previewConfiguration.screen == .settings {
            previewComfort.hideEpisodeSpoilers = true
        }
        self.comfort = previewComfort
        self.deviceID = "luna-preview-appletv"
        self.cachedAppVersion = platform.appVersionString()
        self.cachedOSVersion = platform.systemVersionString()
        self.serverBaseURL = PreviewMockFixtures.previewBaseURL
        self.serverLocalHostnameURL = nil
        self.fallbackServerURL = nil
        self.deviceToken = "preview-device-token"
        self.deviceName = "Apple TV 4K"
        self.pairedRoomName = "Stua"
        self.pairedHardwareProfile = HardwareProfilePreset.hdr10512.rawValue
        self.pairedAtmosphere = "living"
        self.pairedEquipmentLabel = LunaCopy.roomEquipmentLabel(hardwareProfile: HardwareProfilePreset.hdr10512.rawValue)
        self.pairedSpeakerLayout = HardwareProfilePreset.hdr10512.defaultSpeakerLayout
        self.roomName = "Stua"
        self.hardwareProfile = HardwareProfilePreset.hdr10512.rawValue
        self.serverAtmosphere = "living"
        self.serverEquipmentLabel = self.pairedEquipmentLabel
        self.serverSpeakerLayout = self.pairedSpeakerLayout
        self.activePlaybackTarget = nil
        self.allowSelfSignedLanTLS = true
        self.cachedClient = PreviewMockFixtures.makeClient()
        self.serverStorageSummary = PreviewMockFixtures.previewStorageSummary
        syncComfortRoomSpeakerLayout()
        PreviewMockFixtures.prewarmHomeCache()
    }

    internal func rebuildCachedClient() {
        guard let base = serverBaseURL else {
            cachedClient = nil
            return
        }
        cachedClient = platform.makeClient(
            baseURL: base,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: cachedAppVersion,
            osVersion: cachedOSVersion,
            profileScope: "\(roomName)#\(hardwareProfile)"
        )
    }

    private func scheduleOverridesSync(_ overrides: TvDeviceOverrides) {
        let caps = platform.currentDeviceCapabilities()
        if detectedDeviceCapabilities != caps {
            detectedDeviceCapabilities = caps
        }
        _ = applyEffectiveRoomProfile(with: caps)
        let syncCaps = (Self.isTransientDisplayRevocation(caps) ? lastSyncedCapabilities : caps) ?? caps
        overrideSyncTask?.cancel()
        let debounceNs = overrideSyncDebounceNs
        let startEpoch = pairingEpoch
        overrideSyncTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: debounceNs)
            guard !Task.isCancelled,
                  let self,
                  self.pairingEpoch == startEpoch,
                  let client = self.makeClient() else { return }
            await self.performProfileSync(context: "overrides") {
                try await client.updateDeviceProfile(
                    roomName: nil,
                    hardwareProfile: nil,
                    overrides: overrides,
                    capabilities: syncCaps
                )
            }
            if !Task.isCancelled, self.pairingEpoch == startEpoch {
                self.overrideSyncTask = nil
            }
        }
    }

    public func notifyContentMutated() {
        LunaCoreSessionPool.shared.bumpMutationEpoch()
        bumpAllContentRefreshNonces()
    }

    public func recordPlaybackStopReceipt(_ receipt: PlaybackStopReceipt) {
        stopReceiptStore.record(receipt)
    }

    public func awaitPlaybackStopReceipt(
        for itemId: String,
        tmdbId: Int? = nil,
        timeout: Duration = .seconds(3),
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        await stopReceiptStore.awaitReceipt(
            for: itemId,
            tmdbId: tmdbId,
            timeout: timeout,
            recordedAfter: recordedAfter,
            excluding: preLaunchReceipt
        )
    }

    public func makeClient() -> LunaCoreClient? {
        cachedClient
    }

    public func makeClient(overrideBaseURL: URL) -> LunaCoreClient? {
        if isPreviewSession, overrideBaseURL.host?.lowercased() == PreviewMockFixtures.previewHost {
            return cachedClient
        }
        return platform.makeClient(
            baseURL: overrideBaseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: cachedAppVersion,
            osVersion: cachedOSVersion,
            profileScope: "\(roomName)#\(hardwareProfile)"
        )
    }

    public func setFallbackServerURL(_ rawURL: String?) {
        let trimmed = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            if fallbackServerURL != nil {
                fallbackServerURL = nil
            }
            defaults.removeObject(forKey: SideloadSafeStorage.fallbackServerURLKey)
            return
        }
        if let parsed = ServerFailoverPolicy.normalizeServerURL(trimmed) {
            if fallbackServerURL != parsed {
                fallbackServerURL = parsed
            }
            defaults.set(parsed.absoluteString, forKey: SideloadSafeStorage.fallbackServerURLKey)
        }
    }

    public func completePairing(
        baseURL: URL,
        token: String,
        pairedDevice: TvPairedDeviceInfo,
        localHostnameURL: URL? = nil
    ) {
        pairingEpoch &+= 1
        overrideSyncTask?.cancel()
        overrideSyncTask = nil
        capabilitiesSyncTask?.cancel()
        capabilitiesSyncTask = nil

        let previousToken = deviceToken
        if let old = previousToken, old != token, old.count >= 8 {
            platform.unregisterSecret(old)
        }
        if token.count >= 8, token != previousToken {
            platform.registerSecret(token)
        }
        SideloadSafeStorage.saveDeviceToken(token, defaults: defaults)

        self.serverBaseURL = baseURL
        if let localHostnameURL {
            self.serverLocalHostnameURL = localHostnameURL
            defaults.set(localHostnameURL.absoluteString, forKey: SideloadSafeStorage.serverLocalHostnameURLKey)
        } else if baseURL.host?.lowercased().hasSuffix(".local") == true {
            self.serverLocalHostnameURL = baseURL
            defaults.set(baseURL.absoluteString, forKey: SideloadSafeStorage.serverLocalHostnameURLKey)
        }
        self.deviceToken = token
        self.deviceName = pairedDevice.deviceName
        let pairedRoom = (pairedDevice.storedRoomName?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 } ?? pairedDevice.roomName
        let pairedProfile = (pairedDevice.storedHardwareProfile?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 } ?? pairedDevice.hardwareProfile
        self.pairedRoomName = pairedRoom
        self.pairedHardwareProfile = pairedProfile
        let pairedMatchesDevice = (pairedRoom == pairedDevice.roomName && pairedProfile == pairedDevice.hardwareProfile)
        let matchedPairedRoom = availableRooms.first {
            $0.roomName == pairedRoom && $0.hardwareProfile == pairedProfile
        } ?? availableRooms.first { $0.hardwareProfile == pairedProfile }
        self.pairedAtmosphere = pairedMatchesDevice ? pairedDevice.atmosphere : matchedPairedRoom?.atmosphere
        self.pairedEquipmentLabel = pairedMatchesDevice ? pairedDevice.equipmentLabel : matchedPairedRoom?.equipmentLabel
        self.pairedSpeakerLayout = pairedMatchesDevice ? pairedDevice.speakerLayout : matchedPairedRoom?.speakerLayout
        self.isRoomUnassigned = pairedDevice.roomUnassigned ?? false
        self.comfort.adoptServerOverrides(pairedDevice.overrides)
        let localCaps = platform.currentDeviceCapabilities()
        self.detectedDeviceCapabilities = localCaps
        let resolved = self.comfort.roomProfileLock.resolveEffectiveRoomProfile(
            capabilities: localCaps,
            pairedRoomName: pairedRoom,
            pairedHardwareProfile: pairedProfile
        )
        self.roomName = resolved.roomName
        self.hardwareProfile = resolved.hardwareProfile
        let usingPaired = (resolved.roomName == pairedRoom && resolved.hardwareProfile == pairedProfile)
        let matchedRoom = usingPaired ? nil : matchedRoomDefinition()
        self.serverAtmosphere = usingPaired ? self.pairedAtmosphere : (matchedRoom?.atmosphere ?? self.pairedAtmosphere)
        self.serverEquipmentLabel = usingPaired ? self.pairedEquipmentLabel : (matchedRoom?.equipmentLabel ?? LunaCopy.roomEquipmentLabel(hardwareProfile: resolved.hardwareProfile, roomName: resolved.roomName))
        self.serverSpeakerLayout = usingPaired ? self.pairedSpeakerLayout : (matchedRoom?.speakerLayout ?? resolved.speakerLayout)
        self.didSyncCapabilitiesThisLaunch = pairedDevice.capabilities == localCaps
        self.lastSyncedCapabilities = self.didSyncCapabilitiesThisLaunch ? localCaps : nil

        defaults.set(baseURL.absoluteString, forKey: SideloadSafeStorage.serverURLKey)
        defaults.set(pairedDevice.deviceName, forKey: SideloadSafeStorage.deviceNameKey)
        defaults.set(pairedRoom, forKey: SideloadSafeStorage.roomNameKey)
        defaults.set(pairedProfile, forKey: SideloadSafeStorage.hardwareProfileKey)
        applyEngineTLSPolicy()
        rebuildCachedClient()
        syncComfortRoomSpeakerLayout()
        pendingHandoffPlaybackTarget = nil
        commandDeduplicator.reset()
        lastKnownServerRev = nil
        pendingCommandAcks.removeAll()
        pendingUnboundPlayerCommand = nil
        isDeviceRealtimeWsSupported = true
        syncDeviceEventSocketState(forceReconnect: true)
        bumpAllContentRefreshNonces()
    }

    public func unpairDevice() {
        pairingEpoch &+= 1
        overrideSyncTask?.cancel()
        overrideSyncTask = nil
        capabilitiesSyncTask?.cancel()
        capabilitiesSyncTask = nil
        deviceEventSocket?.stop()
        activePlayerEventToken = nil
        activePlayerEventHandler = nil
        pendingHandoffPlaybackTarget = nil
        commandDeduplicator.reset()
        lastKnownServerRev = nil
        pendingCommandAcks.removeAll()
        pendingUnboundPlayerCommand = nil
        deviceWebsocketPath = "/api/tv/v2/ws/device"
        isDeviceRealtimeWsSupported = true
        if let old = deviceToken, old.count >= 8 {
            platform.unregisterSecret(old)
        }
        SideloadSafeStorage.deleteDeviceToken(defaults: defaults)
        platform.discardEngineSessionCaches()
        platform.flushDeferredDisplayCriteriaResetIfIdle()
        LunaCoreSessionPool.shared.invalidateAll()
        CatalogBrowseMemoryCache.shared.clear()
        LibraryBrowseMemoryCache.shared.clear()
        ItemDetailMemoryCache.shared.clear()
        DiskSWRStore.clearMemory()
        Task { await DiskSWRStore.clearAllAsync() }
        deviceToken = nil
        didSyncCapabilitiesThisLaunch = false
        lastSyncedCapabilities = nil
        pairedAtmosphere = nil
        pairedEquipmentLabel = nil
        pairedSpeakerLayout = nil
        serverAtmosphere = nil
        serverEquipmentLabel = nil
        serverSpeakerLayout = nil
        serverStorageSummary = nil
        availableRooms = HardwareProfilePreset.fallbackRooms
        activePlaybackTarget = nil
        syncComfortRoomSpeakerLayout()
        bumpAllContentRefreshNonces()
        rebuildCachedClient()
    }

    public func resetAllConnectionSettings() {
        unpairDevice()
        pairingEpoch &+= 1
        serverBaseURL = nil
        serverLocalHostnameURL = nil
        fallbackServerURL = nil
        isRoomUnassigned = false
        defaults.removeObject(forKey: SideloadSafeStorage.serverURLKey)
        defaults.removeObject(forKey: SideloadSafeStorage.serverLocalHostnameURLKey)
        defaults.removeObject(forKey: SideloadSafeStorage.fallbackServerURLKey)
        applyEngineTLSPolicy()
        rebuildCachedClient()
    }

    internal func applyEngineTLSPolicy() {
        let allowLan = allowSelfSignedLanTLS
        let configuredHost = serverBaseURL?.host?.lowercased()
        platform.applyLANServerTrustPolicy(configuredHost: configuredHost, allowSelfSignedLanTLS: allowLan)
    }
}
