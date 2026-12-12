import Foundation

extension ServerSessionCore {
    public var isDeviceEventSocketConnected: Bool {
        deviceEventSocket?.isConnected ?? false
    }

    public func setAppForegroundActive(_ active: Bool) {
        guard isAppForegroundActive != active else { return }
        isAppForegroundActive = active
        syncDeviceEventSocketState()
    }

    public func syncDeviceEventSocketState(forceReconnect: Bool = false) {
        let shouldRun = isPaired && !isPreviewSession && isAppForegroundActive && isDeviceRealtimeWsSupported
        guard shouldRun else {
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

    public func registerActivePlayerEventHandler(
        token: UUID,
        handler: @escaping @MainActor (TvDeviceSocketEvent) -> Void
    ) {
        activePlayerEventToken = token
        activePlayerEventHandler = handler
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
        deviceEventSocket?.sendCommandAck(sessionId: sessionId, commandId: commandId)
    }

    public func handleIncomingDeviceEvent(_ event: TvDeviceSocketEvent) {
        switch event {
        case .hello, .pong, .commandAcked, .unknown:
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
                    homeRefreshNonce &+= 1
                }
            } else {
                let startEpoch = pairingEpoch
                Task { @MainActor [weak self] in
                    guard let self, self.pairingEpoch == startEpoch else { return }
                    await self.refreshProfileFromServer()
                }
            }
        case .playbackCommand(let sessionId, let topCommandId, let command, let serverTime):
            let effectiveCommandId = command.commandId ?? topCommandId
            if effectiveCommandId != nil || !(sessionId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                acknowledgeDeviceCommand(sessionId: sessionId, commandId: effectiveCommandId)
            }
            guard claimDeviceCommand(commandId: effectiveCommandId) else {
                return
            }
            if command.type == "start_handoff" {
                guard let launch = Self.buildHandoffLaunchRequest(from: command) else {
                    return
                }
                handoffDismissNonce &+= 1
                pendingHandoffPlaybackTarget = launch
                return
            }
            let normalizedEvent = TvDeviceSocketEvent.playbackCommand(
                sessionId: sessionId,
                commandId: effectiveCommandId,
                command: command,
                serverTime: serverTime
            )
            activePlayerEventHandler?(normalizedEvent)
        case .prewarmReady, .subtitlesAttached:
            activePlayerEventHandler?(event)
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
