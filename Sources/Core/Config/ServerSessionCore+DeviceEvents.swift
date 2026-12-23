import Foundation

extension ServerSessionCore {
    public func setAppForegroundActive(_ active: Bool) {
        guard isAppForegroundActive != active else { return }
        isAppForegroundActive = active
        syncDeviceEventSocketState()
    }

    /// Keeps the device socket open while something plays in Picture in Picture or behind the
    /// lock screen, so remote pause and handoff still reach the app.
    public func setBackgroundPlaybackActive(_ active: Bool) {
        guard isBackgroundPlaybackActive != active else { return }
        isBackgroundPlaybackActive = active
        syncDeviceEventSocketState()
    }

    internal var shouldRunDeviceEventSocket: Bool {
        isPaired && !isPreviewSession && isDeviceRealtimeWsSupported
            && (isAppForegroundActive || isBackgroundPlaybackActive)
    }

    public func syncDeviceEventSocketState(forceReconnect: Bool = false) {
        guard shouldRunDeviceEventSocket else {
            deviceEventSocket?.stop()
            return
        }
        let socket = ensureDeviceEventSocket()
        if socket.isRunning {
            if forceReconnect {
                socket.reconnectIfRunning()
            }
        } else {
            socket.start()
        }
    }

    private func ensureDeviceEventSocket() -> DeviceEventSocket {
        if let existing = deviceEventSocket {
            return existing
        }
        let socket = DeviceEventSocket(
            transport: deviceEventTransport,
            connectionProvider: { [weak self] in
                guard let self,
                      self.isPaired,
                      !self.isPreviewSession,
                      self.isAppForegroundActive,
                      self.isDeviceRealtimeWsSupported,
                      let client = self.makeClient() else {
                    return nil
                }
                return DeviceEventSocketConnectionConfig(
                    baseURL: client.baseURL,
                    wsPath: self.deviceWebsocketPath,
                    headers: client.streamHTTPHeaders(),
                    allowSelfSignedLanTLS: client.allowSelfSignedLanTLS
                )
            },
            onEvent: { [weak self] event in
                self?.handleIncomingDeviceEvent(event)
            },
            onUnauthorized: { [weak self] in
                self?.unpairDevice()
            },
            onFailoverProbe: { [weak self] in
                guard let self, self.isPaired, self.isAppForegroundActive else { return false }
                let previousURL = self.serverBaseURL
                let switched = await self.probeAndFailoverServerURLIfNeeded(
                    timeoutSeconds: 3.0,
                    reconnectDeviceSocket: false
                )
                return switched && self.serverBaseURL != previousURL
            }
        )
        deviceEventSocket = socket
        return socket
    }

    public func bumpAllContentRefreshNonces() {
        lastContentInvalidation = nil
        homeRefreshNonce &+= 1
        catalogRefreshNonce &+= 1
        libraryRefreshNonce &+= 1
        detailRefreshNonce &+= 1
    }

    public func registerActivePlayerEventHandler(
        token: UUID,
        handler: @escaping @MainActor (TvDeviceSocketEvent) -> Bool
    ) {
        activePlayerEventToken = token
        activePlayerEventHandler = handler
        if let queued = pendingUnboundPlayerCommand {
            pendingUnboundPlayerCommand = nil
            if Date().timeIntervalSince(queued.receivedAt) <= 10.0,
               case .playbackCommand(let sessionId, let commandId, _, _) = queued.event,
               !commandDeduplicator.hasClaimed(commandId: commandId),
               handler(queued.event) {
                _ = claimDeviceCommand(commandId: commandId)
                acknowledgeDeviceCommand(sessionId: sessionId, commandId: commandId)
            }
        }
    }

    public func unregisterActivePlayerEventHandler(token: UUID) {
        guard activePlayerEventToken == token else { return }
        activePlayerEventToken = nil
        activePlayerEventHandler = nil
    }

    @discardableResult
    public func claimDeviceCommand(commandId: String?) -> Bool {
        commandDeduplicator.claim(commandId: commandId)
    }

    public func acknowledgeDeviceCommand(sessionId: String?, commandId: String?) {
        let cleanCmd = commandId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSid = sessionId?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (cleanCmd?.isEmpty == false) || (cleanSid?.isEmpty == false) else { return }
        if let socket = deviceEventSocket, socket.isConnected {
            socket.sendCommandAck(sessionId: cleanSid, commandId: cleanCmd)
            return
        }
        let dedupKey = "\(cleanSid ?? "")#\(cleanCmd ?? "")"
        if !pendingCommandAcks.contains(where: { "\($0.sessionId ?? "")#\($0.commandId ?? "")" == dedupKey }) {
            pendingCommandAcks.append((sessionId: cleanSid, commandId: cleanCmd))
            if pendingCommandAcks.count > 8 {
                pendingCommandAcks.removeFirst(pendingCommandAcks.count - 8)
            }
        }
    }

    private func flushPendingCommandAcks() {
        guard let socket = deviceEventSocket, socket.isConnected, !pendingCommandAcks.isEmpty else { return }
        let queued = pendingCommandAcks
        pendingCommandAcks.removeAll()
        for entry in queued {
            socket.sendCommandAck(sessionId: entry.sessionId, commandId: entry.commandId)
        }
    }

    public func observeServerRev(_ serverRev: Int?) {
        guard let rev = serverRev, rev > 0 else { return }
        guard let prev = lastKnownServerRev else {
            lastKnownServerRev = rev
            return
        }
        guard rev != prev else { return }
        lastKnownServerRev = rev
        applyContentInvalidation(TvContentInvalidationEvent(domains: ["all"], serverRev: rev))
    }

    public func applyContentInvalidation(_ event: TvContentInvalidationEvent) {
        if let rev = event.serverRev, rev > 0 {
            lastKnownServerRev = rev
        }
        if let origin = event.originDeviceId, !origin.isEmpty, origin == deviceID {
            return
        }
        if event.isWildcardItemScope {
            ItemDetailMemoryCache.shared.clear()
        } else {
            ItemDetailMemoryCache.invalidate(itemId: event.itemId, tmdbId: event.tmdbId)
        }
        if event.isWildcardAll {
            DiskSWRStore.clearMemory()
        } else if event.affectsHome {
            DiskSWRStore.clearMemory(matchingPrefix: "home-")
        }
        if event.affectsCatalog {
            CatalogBrowseMemoryCache.shared.clear()
            if !event.isWildcardAll {
                DiskSWRStore.clearMemory(matchingPrefix: "catalog-")
            }
        }
        if event.affectsLibrary {
            LibraryBrowseMemoryCache.shared.clear()
            if !event.isWildcardAll {
                DiskSWRStore.clearMemory(matchingPrefix: "library-")
            }
        }
        lastContentInvalidation = event
        if event.affectsHome { homeRefreshNonce &+= 1 }
        if event.affectsCatalog { catalogRefreshNonce &+= 1 }
        if event.affectsLibrary { libraryRefreshNonce &+= 1 }
        if event.affectsDetail { detailRefreshNonce &+= 1 }
    }

    @discardableResult
    public func handlePendingHandoffCommand(_ command: TvPendingCommand, sessionId: String? = nil) -> Bool {
        guard command.type == "start_handoff",
              let launch = Self.buildHandoffLaunchRequest(from: command) else {
            return false
        }
        let commandId = command.commandId
        if commandDeduplicator.hasClaimed(commandId: commandId) {
            acknowledgeDeviceCommand(sessionId: sessionId, commandId: commandId)
            return false
        }
        guard claimDeviceCommand(commandId: commandId) else {
            return false
        }
        acknowledgeDeviceCommand(sessionId: sessionId, commandId: commandId)
        handoffDismissNonce &+= 1
        pendingHandoffPlaybackTarget = launch
        return true
    }

    public func handleIncomingDeviceEvent(_ event: TvDeviceSocketEvent) {
        switch event {
        case .hello(_, _, let serverRev, _, _):
            flushPendingCommandAcks()
            observeServerRev(serverRev)
            return
        case .pong, .commandAcked, .unknown:
            return
        case .profileUpdated(let eventDeviceId, let device, _):
            if let eventDeviceId,
               !eventDeviceId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               eventDeviceId != deviceID {
                return
            }
            let prevRoom = roomName
            let prevProfile = hardwareProfile
            let prevName = deviceName
            let prevOverrides = comfort.toDeviceOverrides()
            if let device {
                syncFromBootstrap(device, defaultRooms: nil)
                if roomName != prevRoom || hardwareProfile != prevProfile || deviceName != prevName || comfort.toDeviceOverrides() != prevOverrides {
                    bumpAllContentRefreshNonces()
                }
            } else {
                let startEpoch = pairingEpoch
                Task { @MainActor [weak self] in
                    guard let self, self.pairingEpoch == startEpoch else { return }
                    await self.refreshProfileFromServer()
                }
            }
        case .contentInvalidated(let invalidation):
            applyContentInvalidation(invalidation)
        case .playbackCommand(let sessionId, let topCommandId, let command, let serverTime):
            let effectiveCommandId = command.commandId ?? topCommandId
            if command.type == "start_handoff" {
                let normalizedCmd = TvPendingCommand(
                    type: command.type,
                    commandId: effectiveCommandId,
                    language: command.language,
                    issuedAt: command.issuedAt,
                    switchedAt: command.switchedAt,
                    playbackSession: command.playbackSession,
                    itemId: command.itemId,
                    title: command.title,
                    seriesTitle: command.seriesTitle,
                    season: command.season,
                    episode: command.episode,
                    positionSeconds: command.positionSeconds,
                    startPositionSeconds: command.startPositionSeconds,
                    candidateId: command.candidateId,
                    prepareToken: command.prepareToken,
                    backdropUrl: command.backdropUrl,
                    logoUrl: command.logoUrl,
                    sourceRoomName: command.sourceRoomName,
                    targetRoomName: command.targetRoomName,
                    reason: command.reason
                )
                _ = handlePendingHandoffCommand(normalizedCmd, sessionId: sessionId)
                return
            }
            if commandDeduplicator.hasClaimed(commandId: effectiveCommandId) {
                acknowledgeDeviceCommand(sessionId: sessionId, commandId: effectiveCommandId)
                return
            }
            let normalizedEvent = TvDeviceSocketEvent.playbackCommand(
                sessionId: sessionId,
                commandId: effectiveCommandId,
                command: command,
                serverTime: serverTime
            )
            if let handler = activePlayerEventHandler {
                if handler(normalizedEvent) {
                    _ = claimDeviceCommand(commandId: effectiveCommandId)
                    acknowledgeDeviceCommand(sessionId: sessionId, commandId: effectiveCommandId)
                }
            } else {
                pendingUnboundPlayerCommand = (event: normalizedEvent, receivedAt: Date())
            }
        case .prewarmReady, .subtitlesAttached:
            _ = activePlayerEventHandler?(event)
        }
    }

    public func promotePendingHandoffPlaybackTarget() {
        guard let target = pendingHandoffPlaybackTarget else { return }
        pendingHandoffPlaybackTarget = nil
        activePlaybackTarget = target
    }

    public nonisolated static func buildHandoffLaunchRequest(from command: TvPendingCommand) -> PlaybackLaunchRequest? {
        let session = command.playbackSession
        let rawItemId = command.itemId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedItemId = (rawItemId?.isEmpty == false ? rawItemId : nil) ?? session?.item.itemId
        guard let itemId = resolvedItemId, !itemId.isEmpty else {
            return nil
        }
        let rawTitle = command.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = (rawTitle?.isEmpty == false ? rawTitle : nil) ?? session?.item.title ?? ""
        let rawSeriesTitle = command.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSeriesTitle = (rawSeriesTitle?.isEmpty == false ? rawSeriesTitle : nil) ?? session?.item.seriesTitle
        let resolvedSeason = command.season ?? session?.item.season
        let resolvedEpisode = command.episode ?? session?.item.episode
        let resolvedStart = command.resolvedStartPositionSeconds ?? session?.stream.startPositionSeconds
        let rawCandidate = command.candidateId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCandidate = rawCandidate?.isEmpty == false ? rawCandidate : nil
        let rawPrepTok = command.prepareToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPrepareToken = (rawPrepTok?.isEmpty == false ? rawPrepTok : nil) ?? session?.sessionId
        let preparedSession = resolvedCandidate == nil ? session : nil
        let resolvedBackdrop = command.backdropUrl ?? session?.item.backdropUrl
        let resolvedLogo = command.logoUrl ?? session?.item.logoUrl

        return PlaybackLaunchRequest(
            itemId: itemId,
            title: resolvedTitle,
            seriesTitle: resolvedSeriesTitle,
            season: resolvedSeason,
            episode: resolvedEpisode,
            startPositionSeconds: resolvedStart,
            candidateId: resolvedCandidate,
            prepareToken: resolvedPrepareToken,
            preparedSession: preparedSession,
            backdropUrl: resolvedBackdrop,
            logoUrl: resolvedLogo
        )
    }
}
