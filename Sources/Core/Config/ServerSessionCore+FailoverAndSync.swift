import Foundation
import Observation

extension ServerSessionCore {
    @discardableResult
    public func probeAndFailoverServerURLIfNeeded(
        timeoutSeconds: TimeInterval = 3.0,
        reconnectDeviceSocket: Bool = true
    ) async -> Bool {
        guard isPaired, let currentPrimary = serverBaseURL else { return false }
        let startEpoch = pairingEpoch
        let candidates = ServerFailoverPolicy.orderedFailoverCandidates(
            primary: currentPrimary,
            localHostnameURL: serverLocalHostnameURL,
            fallbackServerURL: fallbackServerURL
        )
        guard !candidates.isEmpty else { return false }

        for candidate in candidates {
            guard !Task.isCancelled,
                  isPaired,
                  pairingEpoch == startEpoch,
                  serverBaseURL == currentPrimary else {
                return false
            }
            guard let probeClient = makeClient(overrideBaseURL: candidate) else {
                continue
            }
            do {
                let boot = try await probeClient.probeReachability(timeoutSeconds: timeoutSeconds)
                guard !Task.isCancelled,
                      isPaired,
                      pairingEpoch == startEpoch,
                      serverBaseURL == currentPrimary else {
                    return false
                }
                self.serverBaseURL = candidate
                defaults.set(candidate.absoluteString, forKey: SideloadSafeStorage.serverURLKey)
                applyEngineTLSPolicy()
                rebuildCachedClient()
                syncFromBootstrap(boot.device, defaultRooms: boot.defaultRooms, server: boot.server)
                if reconnectDeviceSocket {
                    syncDeviceEventSocketState(forceReconnect: true)
                }
                homeRefreshNonce &+= 1
                return true
            } catch LunaCoreError.unauthorized {
                guard !Task.isCancelled,
                      isPaired,
                      pairingEpoch == startEpoch else {
                    return false
                }
                unpairDevice()
                return false
            } catch {
                guard !Task.isCancelled,
                      isPaired,
                      pairingEpoch == startEpoch else {
                    return false
                }
                continue
            }
        }
        return false
    }

    public func syncFromBootstrap(
        _ device: TvPairedDeviceInfo,
        defaultRooms: [TvRoomDefinition]? = nil,
        server: TvBootstrapServerInfo? = nil
    ) {
        if let server {
            if let wsPath = server.deviceWebsocketPath?.trimmingCharacters(in: .whitespacesAndNewlines),
               !wsPath.isEmpty {
                deviceWebsocketPath = wsPath
            }
            if let supported = server.capabilities?.deviceRealtimeWs {
                isDeviceRealtimeWsSupported = supported
            }
        }
        var clientInputsChanged = false
        if device.deviceName != deviceName {
            self.deviceName = device.deviceName
            defaults.set(device.deviceName, forKey: SideloadSafeStorage.deviceNameKey)
        }
        let nextUnassigned = device.roomUnassigned ?? false
        if nextUnassigned != isRoomUnassigned {
            self.isRoomUnassigned = nextUnassigned
        }
        if let defaultRooms, !defaultRooms.isEmpty, defaultRooms != availableRooms {
            self.availableRooms = defaultRooms
        }
        let pairedRoom = (device.storedRoomName?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 } ?? device.roomName
        let pairedProfile = (device.storedHardwareProfile?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 } ?? device.hardwareProfile
        self.pairedRoomName = pairedRoom
        self.pairedHardwareProfile = pairedProfile
        if pairedRoom == device.roomName && pairedProfile == device.hardwareProfile {
            self.pairedAtmosphere = device.atmosphere
            self.pairedEquipmentLabel = device.equipmentLabel
            self.pairedSpeakerLayout = device.speakerLayout
        } else {
            let matchedPairedRoom = availableRooms.first {
                $0.roomName == pairedRoom && $0.hardwareProfile == pairedProfile
            } ?? availableRooms.first { $0.hardwareProfile == pairedProfile }
            self.pairedAtmosphere = matchedPairedRoom?.atmosphere
            self.pairedEquipmentLabel = matchedPairedRoom?.equipmentLabel
            self.pairedSpeakerLayout = matchedPairedRoom?.speakerLayout
        }

        let nextExplicit = device.hardwareProfileExplicit ?? true
        if nextExplicit != isHardwareProfileExplicit {
            self.isHardwareProfileExplicit = nextExplicit
        }
        if overrideSyncTask == nil {
            self.comfort.adoptServerOverrides(device.overrides)
        }
        let localCaps = platform.currentDeviceCapabilities()
        self.detectedDeviceCapabilities = localCaps
        if applyEffectiveRoomProfile(with: localCaps, bumpRefreshNonce: false) {
            clientInputsChanged = true
        }
        if clientInputsChanged || cachedClient == nil {
            rebuildCachedClient()
        }
        if !Self.isTransientDisplayRevocation(localCaps),
           !didSyncCapabilitiesThisLaunch,
           device.capabilities != localCaps,
           let client = makeClient() {
            didSyncCapabilitiesThisLaunch = true
            lastSyncedCapabilities = localCaps
            capabilitiesSyncTask?.cancel()
            let startEpoch = pairingEpoch
            capabilitiesSyncTask = Task { @MainActor [weak self] in
                guard let self, self.pairingEpoch == startEpoch else { return }
                await self.performProfileSync(context: "capabilities") {
                    try await client.updateDeviceProfile(capabilities: localCaps)
                }
                if !Task.isCancelled, self.pairingEpoch == startEpoch {
                    self.capabilitiesSyncTask = nil
                }
            }
        } else if device.capabilities == localCaps {
            didSyncCapabilitiesThisLaunch = true
            lastSyncedCapabilities = localCaps
        }
    }

    public func setRoomAndProfile(roomName: String, hardwareProfile: String) {
        self.pairedRoomName = roomName
        self.pairedHardwareProfile = hardwareProfile
        self.isRoomUnassigned = false
        self.isHardwareProfileExplicit = true
        let matchedRoom = availableRooms.first {
            $0.roomName == roomName && $0.hardwareProfile == hardwareProfile
        } ?? availableRooms.first { $0.hardwareProfile == hardwareProfile }
        self.pairedAtmosphere = matchedRoom?.atmosphere
        self.pairedEquipmentLabel = matchedRoom?.equipmentLabel
        self.pairedSpeakerLayout = matchedRoom?.speakerLayout

        let localCaps = platform.currentDeviceCapabilities()
        self.detectedDeviceCapabilities = localCaps
        _ = applyEffectiveRoomProfile(with: localCaps, bumpRefreshNonce: false)
        profileSyncTask?.cancel()
        profileSyncTask = nil
        rebuildCachedClient()
        if let client = makeClient() {
            let syncCaps = (Self.isTransientDisplayRevocation(localCaps) ? lastSyncedCapabilities : localCaps) ?? localCaps
            if !Self.isTransientDisplayRevocation(syncCaps) {
                lastSyncedCapabilities = syncCaps
                didSyncCapabilitiesThisLaunch = true
            }
            let startEpoch = pairingEpoch
            let targetRoom = self.pairedRoomName
            let targetProfile = self.pairedHardwareProfile
            profileSyncTask = Task { @MainActor [weak self] in
                guard let self, self.pairingEpoch == startEpoch else { return }
                await self.performProfileSync(context: "room_and_profile") {
                    try await client.updateDeviceProfile(
                        roomName: targetRoom,
                        hardwareProfile: targetProfile,
                        capabilities: syncCaps
                    )
                }
                if !Task.isCancelled, self.pairingEpoch == startEpoch {
                    self.profileSyncTask = nil
                }
            }
        }
        homeRefreshNonce &+= 1
    }

    internal nonisolated static func isTransientDisplayRevocation(_ caps: TvDeviceCapabilities) -> Bool {
        caps.supportsHdr == false
            && caps.supportsDolbyVision != true
            && caps.supportsHdr10 != true
            && caps.supportsHdr10Plus != true
            && caps.supportsHlg != true
    }

    @discardableResult
    internal func applyEffectiveRoomProfile(
        with caps: TvDeviceCapabilities,
        bumpRefreshNonce: Bool = true
    ) -> Bool {
        let resolved = comfort.roomProfileLock.resolveEffectiveRoomProfile(
            capabilities: caps,
            pairedRoomName: pairedRoomName,
            pairedHardwareProfile: pairedHardwareProfile
        )
        let profileChanged = (resolved.roomName != roomName || resolved.hardwareProfile != hardwareProfile)
        self.roomName = resolved.roomName
        self.hardwareProfile = resolved.hardwareProfile

        let usingPaired = (resolved.roomName == pairedRoomName && resolved.hardwareProfile == pairedHardwareProfile)
        let matchedRoom = availableRooms.first {
            $0.roomName == resolved.roomName && $0.hardwareProfile == resolved.hardwareProfile
        } ?? availableRooms.first { $0.hardwareProfile == resolved.hardwareProfile }

        self.serverAtmosphere = usingPaired
            ? (pairedAtmosphere ?? matchedRoom?.atmosphere)
            : (matchedRoom?.atmosphere ?? (resolved.hardwareProfile == HardwareProfilePreset.hdr10512.rawValue ? "living" : "cinema"))
        self.serverEquipmentLabel = usingPaired
            ? (pairedEquipmentLabel ?? matchedRoom?.equipmentLabel)
            : (matchedRoom?.equipmentLabel ?? LunaCopy.roomEquipmentLabel(hardwareProfile: resolved.hardwareProfile, roomName: resolved.roomName))
        self.serverSpeakerLayout = usingPaired
            ? (pairedSpeakerLayout ?? matchedRoom?.speakerLayout)
            : (matchedRoom?.speakerLayout ?? resolved.speakerLayout)

        defaults.set(pairedRoomName, forKey: SideloadSafeStorage.roomNameKey)
        defaults.set(pairedHardwareProfile, forKey: SideloadSafeStorage.hardwareProfileKey)
        syncComfortRoomSpeakerLayout()

        if profileChanged {
            rebuildCachedClient()
            if bumpRefreshNonce {
                homeRefreshNonce &+= 1
            }
        }
        return profileChanged
    }

    @discardableResult
    public func refreshDetectedDeviceCapabilities(forceSync: Bool = false) -> Bool {
        let caps = platform.currentDeviceCapabilities()
        detectedDeviceCapabilities = caps
        let profileChanged = applyEffectiveRoomProfile(with: caps)

        guard isPaired else { return profileChanged }
        if !forceSync && Self.isTransientDisplayRevocation(caps) {
            return profileChanged
        }
        let needsSync = forceSync
            || profileChanged
            || !didSyncCapabilitiesThisLaunch
            || (caps != lastSyncedCapabilities)
        guard needsSync, let client = makeClient() else {
            return profileChanged
        }

        didSyncCapabilitiesThisLaunch = true
        lastSyncedCapabilities = caps
        capabilitiesSyncTask?.cancel()
        let startEpoch = pairingEpoch
        capabilitiesSyncTask = Task { @MainActor [weak self] in
            guard let self, self.pairingEpoch == startEpoch else { return }
            await self.performProfileSync(context: "detected_capabilities") {
                try await client.updateDeviceProfile(
                    roomName: nil,
                    hardwareProfile: nil,
                    capabilities: caps
                )
            }
            if !Task.isCancelled, self.pairingEpoch == startEpoch {
                self.capabilitiesSyncTask = nil
            }
        }
        return profileChanged
    }

    public func refreshProfileFromServer() async {
        guard isPaired else { return }
        let startEpoch = pairingEpoch
        let previousRoom = roomName
        let previousProfile = hardwareProfile
        if let client = makeClient() {
            do {
                let boot = try await client.fetchBootstrap()
                guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
                syncFromBootstrap(boot.device, defaultRooms: boot.defaultRooms, server: boot.server)
                syncDeviceEventSocketState()
            } catch LunaCoreError.unauthorized {
                guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
                unpairDevice()
                return
            } catch where ServerFailoverPolicy.isFailoverEligibleError(error) {
                guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
                if await probeAndFailoverServerURLIfNeeded() {
                    return
                }
                guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
            } catch {
                // Keep cached server values until next bootstrap succeeds
            }
        }
        guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
        if roomName != previousRoom || hardwareProfile != previousProfile {
            homeRefreshNonce &+= 1
        }
    }

    internal func performProfileSync(
        context: String,
        operation: () async throws -> Void
    ) async {
        let startEpoch = pairingEpoch
        guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
        do {
            try await operation()
            guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
            unpairDevice()
        } catch {
            guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return }
            platform.logNonFatalWarning(Self.redactedProfileSyncWarning(context: context, error: error))
        }
    }

    internal nonisolated static func redactedProfileSyncWarning(context: String, error: any Error) -> String {
        let reason: String
        if let lcError = error as? LunaCoreError {
            switch lcError {
            case .unauthorized:
                reason = "unauthorized"
            case .serverMessage(let status, _):
                reason = "http_status=\(status)"
            case .decodingFailed:
                reason = "decoding_failed"
            case .invalidURL:
                reason = "invalid_url"
            }
        } else if let urlError = error as? URLError {
            reason = "url_error=\(urlError.code.rawValue)"
        } else {
            let nsError = error as NSError
            reason = "error_domain=\(nsError.domain) code=\(nsError.code)"
        }
        return "device_profile_sync_failed context=\(context) \(reason)"
    }
}

extension ServerSessionCore: TabSessionContext, SearchSessionContext, PairingSessionContext {
    public var hasActivePlayback: Bool {
        activePlaybackTarget != nil
    }

    public func makeHomeClient() -> (any HomeClientProviding)? {
        makeClient()
    }

    public func makeCatalogClient() -> (any CatalogClientProviding)? {
        makeClient()
    }

    public func makeLibraryClient() -> (any LibraryClientProviding)? {
        makeClient()
    }

    public func makeSearchClient() -> (any SearchClientProviding)? {
        makeClient()
    }

    public func probeAndFailoverServerURLIfNeeded() async -> Bool {
        await probeAndFailoverServerURLIfNeeded(timeoutSeconds: 3.0)
    }

    public var deviceMetadata: PairingDeviceMetadata {
        PairingDeviceMetadata(
            model: platform.hardwareModelString(),
            osVersion: platform.systemVersionString(),
            appVersion: platform.appVersionString()
        )
    }

    public func makePairingClient(baseURL: URL) -> (any PairingClientProviding)? {
        makeClient(overrideBaseURL: baseURL)
    }
}
