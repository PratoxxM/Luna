import Foundation
import Observation

@MainActor
internal final class FailoverProbeState {
    let epoch: UInt64
    var shouldReconnectSocket: Bool
    var task: Task<Bool, Never>?

    init(epoch: UInt64, shouldReconnectSocket: Bool) {
        self.epoch = epoch
        self.shouldReconnectSocket = shouldReconnectSocket
    }
}

extension ServerSessionCore {
    @discardableResult
    public func probeAndFailoverServerURLIfNeeded(
        timeoutSeconds: TimeInterval = 3.0,
        reconnectDeviceSocket: Bool = true
    ) async -> Bool {
        guard isPaired, serverBaseURL != nil else { return false }
        let startEpoch = pairingEpoch
        if let existing = failoverProbeHandle, existing.epoch == startEpoch, let existingTask = existing.task {
            if reconnectDeviceSocket {
                existing.shouldReconnectSocket = true
            }
            return await existingTask.value
        }

        failoverProbeHandle?.task?.cancel()
        let state = FailoverProbeState(epoch: startEpoch, shouldReconnectSocket: reconnectDeviceSocket)
        let task = Task<Bool, Never> { @MainActor [weak self] in
            guard let self else { return false }
            defer {
                if self.failoverProbeHandle === state {
                    self.failoverProbeHandle = nil
                }
            }
            return await self.executeFailoverProbe(timeoutSeconds: timeoutSeconds, state: state)
        }
        state.task = task
        failoverProbeHandle = state
        return await task.value
    }

    private func executeFailoverProbe(
        timeoutSeconds: TimeInterval,
        state: FailoverProbeState
    ) async -> Bool {
        guard isPaired, let currentPrimary = serverBaseURL else { return false }
        let startEpoch = state.epoch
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
                syncFromBootstrap(boot.device, defaultRooms: boot.defaultRooms, server: boot.server, storage: boot.storage)
                if state.shouldReconnectSocket {
                    syncDeviceEventSocketState(forceReconnect: true)
                }
                if let rev = boot.resolvedServerRev, rev > 0 {
                    lastKnownServerRev = rev
                }
                bumpAllContentRefreshNonces()
                if let pendingHandoff = boot.pendingHandoff {
                    _ = handlePendingHandoffCommand(
                        pendingHandoff,
                        sessionId: pendingHandoff.prepareToken ?? pendingHandoff.playbackSession?.sessionId
                    )
                }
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
        server: TvBootstrapServerInfo? = nil,
        storage: TvLibraryStorageSummary? = nil
    ) {
        if let storage, self.serverStorageSummary != storage {
            self.serverStorageSummary = storage
        }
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
        let nextUnassigned = device.isMobileDevice ? false : (device.roomUnassigned ?? false)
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

        if overrideSyncTask == nil {
            self.comfort.adoptServerOverrides(device.overrides)
        }
        let localCaps = platform.currentDeviceCapabilities()
        if self.detectedDeviceCapabilities != localCaps {
            self.detectedDeviceCapabilities = localCaps
        }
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
            if capabilitiesSyncTask == nil || inFlightSyncCapabilities != localCaps {
                scheduleCapabilitiesSync(capabilities: localCaps, context: "capabilities", client: client)
            }
        } else if device.capabilities == localCaps {
            didSyncCapabilitiesThisLaunch = true
            lastSyncedCapabilities = localCaps
        }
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
        if self.roomName != resolved.roomName {
            self.roomName = resolved.roomName
        }
        if self.hardwareProfile != resolved.hardwareProfile {
            self.hardwareProfile = resolved.hardwareProfile
        }

        let usingPaired = (resolved.roomName == pairedRoomName && resolved.hardwareProfile == pairedHardwareProfile)
        let matchedRoom = availableRooms.first {
            $0.roomName == resolved.roomName && $0.hardwareProfile == resolved.hardwareProfile
        } ?? availableRooms.first { $0.hardwareProfile == resolved.hardwareProfile }

        let nextAtmosphere: String? = usingPaired
            ? (pairedAtmosphere ?? matchedRoom?.atmosphere)
            : (matchedRoom?.atmosphere ?? (resolved.hardwareProfile == HardwareProfilePreset.hdr10512.rawValue ? "living" : "cinema"))
        if self.serverAtmosphere != nextAtmosphere {
            self.serverAtmosphere = nextAtmosphere
        }
        let nextEquip: String? = usingPaired
            ? (pairedEquipmentLabel ?? matchedRoom?.equipmentLabel)
            : (matchedRoom?.equipmentLabel ?? LunaCopy.roomEquipmentLabel(hardwareProfile: resolved.hardwareProfile, roomName: resolved.roomName))
        if self.serverEquipmentLabel != nextEquip {
            self.serverEquipmentLabel = nextEquip
        }
        let nextSpeaker: String? = usingPaired
            ? (pairedSpeakerLayout ?? matchedRoom?.speakerLayout)
            : (matchedRoom?.speakerLayout ?? resolved.speakerLayout)
        if self.serverSpeakerLayout != nextSpeaker {
            self.serverSpeakerLayout = nextSpeaker
        }

        defaults.set(pairedRoomName, forKey: SideloadSafeStorage.roomNameKey)
        defaults.set(pairedHardwareProfile, forKey: SideloadSafeStorage.hardwareProfileKey)
        syncComfortRoomSpeakerLayout()

        if profileChanged {
            rebuildCachedClient()
            if bumpRefreshNonce {
                bumpAllContentRefreshNonces()
            }
        }
        return profileChanged
    }

    @discardableResult
    public func refreshDetectedDeviceCapabilities(forceSync: Bool = false) -> Bool {
        let caps = platform.currentDeviceCapabilities()
        if detectedDeviceCapabilities != caps {
            detectedDeviceCapabilities = caps
        }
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
        if !forceSync, capabilitiesSyncTask != nil, inFlightSyncCapabilities == caps {
            return profileChanged
        }
        scheduleCapabilitiesSync(capabilities: caps, context: "detected_capabilities", client: client)
        return profileChanged
    }

    private func scheduleCapabilitiesSync(
        capabilities: TvDeviceCapabilities,
        context: String,
        client: LunaCoreClient
    ) {
        capabilitiesSyncTask?.cancel()
        capabilitiesSyncGeneration &+= 1
        let gen = capabilitiesSyncGeneration
        let startEpoch = pairingEpoch
        inFlightSyncCapabilities = capabilities
        capabilitiesSyncTask = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.capabilitiesSyncGeneration == gen {
                    self.capabilitiesSyncTask = nil
                    self.inFlightSyncCapabilities = nil
                }
            }
            guard self.pairingEpoch == startEpoch, self.capabilitiesSyncGeneration == gen else { return }
            let succeeded = await self.performProfileSync(context: context) {
                try await client.updateDeviceProfile(capabilities: capabilities)
            }
            if succeeded,
               !Task.isCancelled,
               self.pairingEpoch == startEpoch,
               self.capabilitiesSyncGeneration == gen {
                self.didSyncCapabilitiesThisLaunch = true
                self.lastSyncedCapabilities = capabilities
            }
        }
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
                syncFromBootstrap(boot.device, defaultRooms: boot.defaultRooms, server: boot.server, storage: boot.storage)
                syncDeviceEventSocketState()
                observeServerRev(boot.resolvedServerRev)
                if let pendingHandoff = boot.pendingHandoff {
                    _ = handlePendingHandoffCommand(
                        pendingHandoff,
                        sessionId: pendingHandoff.prepareToken ?? pendingHandoff.playbackSession?.sessionId
                    )
                }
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
            bumpAllContentRefreshNonces()
        }
    }

    @discardableResult
    internal func performProfileSync(
        context: String,
        operation: () async throws -> Void
    ) async -> Bool {
        let startEpoch = pairingEpoch
        guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return false }
        do {
            try await operation()
            guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return false }
            return true
        } catch where LunaCoreError.isCancellation(error) {
            return false
        } catch LunaCoreError.unauthorized {
            guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return false }
            unpairDevice()
            return false
        } catch {
            guard !Task.isCancelled, isPaired, pairingEpoch == startEpoch else { return false }
            platform.logNonFatalWarning(Self.redactedProfileSyncWarning(context: context, error: error))
            return false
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
            appVersion: platform.appVersionString(),
            deviceKind: DeviceHardwareCapabilities.clientDeviceKind
        )
    }

    public func makePairingClient(baseURL: URL) -> (any PairingClientProviding)? {
        makeClient(overrideBaseURL: baseURL)
    }
}
