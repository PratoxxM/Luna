import Foundation
import AetherBridge

extension PlayerSessionController {
    func resetFailoverState() {
        stopStallWatchdog()
        failoverTask?.cancel()
        failoverTask = nil
        failoverPolicy.reset()
        isAutomaticFailoverInProgress = false
    }

    func stopStallWatchdog() {
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
    }

    var isStallWatchdogBlocked: Bool {
        guard let host else { return true }
        if !host.restoreController.isForegroundActive { return true }
        if activeSession == nil || activeClient == nil || fatalError != nil { return true }
        if isDismissing || didTeardown { return true }
        if host.qosReporter.playbackPhase == .paused || transport.state == .paused { return true }
        if host.scrubController.isScrubbing || host.scrubController.hasInFlightSeek { return true }
        if isResolving || isSwitchingSource || isReplacingSourceItem || isSpeculativeWarmMountInFlight { return true }
        if host.restoreController.isRestoringFromBackground { return true }
        if host.trackController.hasInFlightReload { return true }
        return false
    }

    func handleObservedPlaybackPhaseChange(
        _ phase: PlaybackPhase,
        errorInfo: PlaybackErrorInfo?
    ) {
        guard let host else { return }
        let previousPhase = host.qosReporter.lastObservedPhase
        host.qosReporter.lastObservedPhase = phase
        if host.qosReporter.playbackPhase != phase {
            host.qosReporter.playbackPhase = phase
        }
        let isTransientTransition = isResolving
            || isSwitchingSource
            || isReplacingSourceItem
            || host.restoreController.isRestoringFromBackground
            || isDismissing
            || didTeardown
        host.qosReporter.recordPlaybackPhaseTransition(
            from: previousPhase,
            to: phase,
            isTransientTransition: isTransientTransition
        )
        host.restoreController.updateIdleTimer(for: phase)
        if host.restoreController.isForegroundActive,
           !host.restoreController.isRestoringFromBackground,
           !isResolving,
           !isSwitchingSource,
           !transport.needsForegroundVideoRestore {
            host.restoreController.lastForegroundPlaybackWasPlaying = PlayerRestoreController.isActiveTransportIntent(
                playbackPhase: phase,
                engineState: transport.state
            )
        }

        switch phase {
        case .error(let errMsg):
            stopStallWatchdog()
            failoverPolicy.clearWatchdog()
            guard !isDismissing,
                  !didTeardown,
                  !isResolving,
                  !host.restoreController.isRestoringFromBackground,
                  !isSpeculativeWarmMountInFlight,
                  !isSwitchingSource,
                  !isReplacingSourceItem else {
                return
            }
            let category = errorInfo.map { PlayerResolvePipeline.errorCategory(for: $0.kind) } ?? .unknown
            let rawMessage = errorInfo?.message ?? errMsg
            let friendlyMessage = PlayerResolvePipeline.friendlyEngineErrorMessage(
                rawMessage: errMsg,
                errorInfo: errorInfo
            )
            if !isResolving,
               activeSession != nil,
               activeClient != nil,
               fatalError == nil,
               !isDismissing,
               !didTeardown,
               failoverPolicy.canAttemptAutomaticFailover,
               PlaybackFailoverPolicy.isRecoverableMidStreamError(
                   category: category,
                   underlyingCode: errorInfo?.underlyingCode,
                   ffmpegErrorCode: errorInfo?.ffmpegErrorCode,
                   rawMessage: rawMessage
               ) {
                triggerAutomaticFailover(
                    reason: PlaybackFailoverPolicy.serverReason(for: category),
                    fallbackErrorMessage: friendlyMessage
                )
                return
            }

            host.qosReporter.cancelHeartbeatOnly()
            isResolving = false
            isSwitchingSource = false
            isAutomaticFailoverInProgress = false
            if fatalError == nil {
                fatalError = friendlyMessage
            }
            if let expectedSessionId = activeSession?.sessionId {
                schedulePhaseHeartbeat(
                    overrideState: "stopped",
                    completed: false,
                    expectedSessionId: expectedSessionId,
                    requireIdleTransitionState: false
                )
            }

        case .stalled, .rebuffering:
            evaluateAndManageStallWatchdog(phase: phase)

        case .paused, .ended:
            failoverPolicy.clearWatchdog()
            stopStallWatchdog()
            guard !host.restoreController.isRestoringFromBackground,
                  !isResolving,
                  !isSwitchingSource,
                  !isReplacingSourceItem,
                  !isDismissing,
                  !didTeardown,
                  let expectedSessionId = activeSession?.sessionId else { return }
            schedulePhaseHeartbeat(
                overrideState: phase == .ended ? "stopped" : "paused",
                completed: phase == .ended,
                expectedSessionId: expectedSessionId,
                requireIdleTransitionState: true
            )

        case .playing:
            failoverPolicy.clearWatchdog()
            stopStallWatchdog()
            guard previousPhase != .playing,
                  !host.restoreController.isRestoringFromBackground,
                  !isResolving,
                  !isSwitchingSource,
                  !isReplacingSourceItem,
                  !isDismissing,
                  !didTeardown else { return }
            if host.qosReporter.lastReportedServerState != nil,
               host.qosReporter.lastReportedServerState != "playing",
               let expectedSessionId = activeSession?.sessionId {
                schedulePhaseHeartbeat(
                    overrideState: "playing",
                    completed: false,
                    expectedSessionId: expectedSessionId,
                    requireIdleTransitionState: true
                )
            }

        case .idle, .loading, .seeking:
            failoverPolicy.clearWatchdog()
            stopStallWatchdog()
        }
    }

    func observePlaybackClockTick(_ currentTime: Double) {
        guard let host else { return }
        switch host.qosReporter.playbackPhase {
        case .stalled, .rebuffering:
            _ = evaluateStallWatchdog(
                atNowSeconds: ProcessInfo.processInfo.systemUptime,
                clockSeconds: currentTime
            )
        default:
            break
        }
    }

    private func evaluateAndManageStallWatchdog(phase: PlaybackPhase) {
        let triggered = evaluateStallWatchdog(
            atNowSeconds: ProcessInfo.processInfo.systemUptime,
            clockSeconds: transport.currentTime
        )
        guard triggered == nil else { return }
        if !isStallWatchdogBlocked && failoverPolicy.canAttemptAutomaticFailover {
            startStallWatchdogIfNeeded()
        } else {
            stopStallWatchdog()
        }
    }

    @discardableResult
    func evaluateStallWatchdog(
        atNowSeconds nowSeconds: Double = ProcessInfo.processInfo.systemUptime,
        clockSeconds: Double? = nil
    ) -> PlaybackStallWatchdogKind? {
        guard let host else { return nil }
        let kind: PlaybackStallWatchdogKind = switch host.qosReporter.playbackPhase {
        case .stalled: .stalled
        case .rebuffering: .rebuffering
        default: .none
        }
        let triggered = failoverPolicy.evaluateStallWatchdog(
            kind: kind,
            clockSeconds: clockSeconds ?? transport.currentTime,
            nowSeconds: nowSeconds,
            isBlocked: isStallWatchdogBlocked
        )
        if let triggered {
            triggerAutomaticFailover(
                reason: PlaybackFailoverPolicy.serverReason(forWatchdog: triggered),
                fallbackErrorMessage: "Avspillingen stoppet opp under strømming. Prøv en annen utgave."
            )
        }
        return triggered
    }

    func startStallWatchdogIfNeeded() {
        guard stallWatchdogTask == nil,
              !isStallWatchdogBlocked,
              failoverPolicy.canAttemptAutomaticFailover else {
            return
        }
        stallWatchdogTask = Task { @MainActor [weak self] in
            defer { self?.stallWatchdogTask = nil }
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let host = self.host else { break }
                let phase = host.qosReporter.playbackPhase
                switch phase {
                case .stalled, .rebuffering:
                    break
                default:
                    self.failoverPolicy.clearWatchdog()
                    return
                }
                if self.evaluateStallWatchdog(
                    atNowSeconds: ProcessInfo.processInfo.systemUptime,
                    clockSeconds: self.transport.currentTime
                ) != nil {
                    return
                }
            }
        }
    }

    private func triggerAutomaticFailover(reason: String, fallbackErrorMessage: String) {
        stopStallWatchdog()
        failoverPolicy.clearWatchdog()
        resolveTask?.cancel(); resolveTask = nil
        activeResolveId = nil
        host?.trackController.flushPendingAudioDelayCommitIfNeeded()
        host?.trackController.cancelTasks()
        isSwitchingSource = true
        isAutomaticFailoverInProgress = true
        failoverTask?.cancel()
        failoverTask = Task { @MainActor [weak self] in
            await self?.attemptAutomaticStreamFailover(
                reason: reason,
                fallbackErrorMessage: fallbackErrorMessage
            )
        }
    }

    func attemptAutomaticStreamFailover(
        reason: String,
        fallbackErrorMessage: String
    ) async {
        guard !Task.isCancelled else { return }
        guard let host, let client = activeClient, var currentSession = activeSession,
              !isDismissing, !didTeardown else {
            isSwitchingSource = false
            isAutomaticFailoverInProgress = false
            failoverTask = nil
            return
        }
        resolveTask?.cancel(); resolveTask = nil
        activeResolveId = nil

        let scrubTarget = host.scrubController.isScrubbing ? host.scrubController.scrubState.targetSeconds : nil
        let rawFrozenPosition = host.scrubController.activeSeekTargetSeconds ?? scrubTarget ?? transport.currentTime
        let frozenPosition = max(0, rawFrozenPosition.isFinite ? rawFrozenPosition : 0)

        host.trackController.flushPendingAudioDelayCommitIfNeeded()
        let capturedIntent = host.trackController.captureCurrentTrackIntent()
        host.trackController.cancelTasks()
        host.scrubController.cancelAllSeekTasks()
        host.scrubController.resetScrubStateOnSessionChange()
        host.scrubController.clearServerTrickplayCache()

        let shouldAutoplay = (transport.state != .paused && host.qosReporter.playbackPhase != .paused)
        let forceBaseLayer = (comfort.dualLayerOverride == .forceOff) || (comfort.roomProfileLock == .stua)
        let outgoingRange = host.qosReporter.currentNextEpisodeDynamicRange(
            outgoingSession: currentSession,
            forceBaseLayerOnly: forceBaseLayer
        )
        let outgoingFps = host.qosReporter.sourceVideoFrameRate ?? currentSession.tracks?.video?.frameRate
        phaseHeartbeatTask?.cancel()
        phaseHeartbeatTask = nil
        releaseOutgoingPictureIfHeld()
        embeddedFontRegistry.clearAndUnregisterAll()
        skipDisplaySwitchWaitForContinuousNextEpisode = false
        skipDisplaySwitchWaitForSourceSwitch = false
        isSwitchingSource = true
        isReplacingSourceItem = true
        isAutomaticFailoverInProgress = true
        hasFirstFrameReadyForDisplay = false
        firstFrameFallbackUnlocked = false
        activeSwitchGeneration &+= 1
        let switchGeneration = activeSwitchGeneration
        startupState.resolveStageLabel = "Bytter til reservekilde…"
        startupState.resolvePercent = 70
        transport.stop(resetDisplayCriteria: false, finalTeardown: false)
        transport.discardSessionCaches(preservePrewarmedSources: true)
        await Task.yield()

        defer {
            if activeSwitchGeneration == switchGeneration {
                isReplacingSourceItem = false
                isSwitchingSource = false
                isAutomaticFailoverInProgress = false
                failoverTask = nil
            }
        }

        var terminalErrorMessage = fallbackErrorMessage
        var didRefundAlreadySwitched = false

        while failoverPolicy.canAttemptAutomaticFailover {
            guard !Task.isCancelled, !isDismissing, !didTeardown,
                  activeSwitchGeneration == switchGeneration else {
                return
            }

            let failedCandidateId = currentSession.selectedCandidate.candidateId
            let excludeIds = failoverPolicy.registerAttempt(failedCandidateId: failedCandidateId)

            do {
                let switchResponse = try await client.switchPlaybackSource(
                    sessionId: currentSession.sessionId,
                    candidateId: nil,
                    positionSeconds: frozenPosition,
                    mode: "failover",
                    failedCandidateId: failedCandidateId,
                    excludeCandidateIds: excludeIds,
                    reason: reason
                )
                if switchResponse.alreadySwitched == true, !didRefundAlreadySwitched {
                    didRefundAlreadySwitched = true
                    failoverPolicy.refundAttemptIfAlreadySwitched()
                }
                if let info = switchResponse.failoverInfo {
                    var excluded = info.excludedCandidateIds ?? []
                    if let blacklisted = info.blacklistedCandidateId {
                        excluded.append(blacklisted)
                    }
                    failoverPolicy.recordExcludedCandidateIds(excluded)
                }
                try Task.checkCancellation()
                guard !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else {
                    throw CancellationError()
                }

                currentSession = switchResponse.playbackSession
                let targetPosition = switchResponse.playbackSession.stream.startPositionSeconds ?? frozenPosition
                do {
                    try await mountSwitchedSession(
                        switchResponse.playbackSession,
                        client: client,
                        overrideStartPosition: targetPosition,
                        autoplay: shouldAutoplay,
                        trackIntent: capturedIntent,
                        switchGeneration: switchGeneration,
                        resetsSwitchingFlagsOnError: false,
                        outgoingDynamicRange: outgoingRange,
                        outgoingFrameRate: outgoingFps,
                        alreadyStoppedOutgoing: true
                    )
                    return
                } catch where LunaCoreError.isCancellation(error) {
                    return
                } catch {
                    guard !Task.isCancelled, !isDismissing, !didTeardown,
                          activeSwitchGeneration == switchGeneration else {
                        return
                    }
                    let mountErrInfo = engine.errorInfo
                    let mountCategory = mountErrInfo.map { PlayerResolvePipeline.errorCategory(for: $0.kind) } ?? .unknown
                    let underlyingCode = mountErrInfo?.underlyingCode ?? (error as? URLError)?.errorCode
                    terminalErrorMessage = PlayerResolvePipeline.friendlyEngineFailure(
                        error,
                        engineErrorInfo: mountErrInfo
                    )
                    let canRetry = PlaybackFailoverPolicy.isRecoverableMidStreamError(
                        category: mountCategory,
                        underlyingCode: underlyingCode,
                        ffmpegErrorCode: mountErrInfo?.ffmpegErrorCode,
                        rawMessage: mountErrInfo?.message ?? error.localizedDescription
                    )
                    if !canRetry || !failoverPolicy.canAttemptAutomaticFailover {
                        break
                    }
                    isReplacingSourceItem = true
                    hasFirstFrameReadyForDisplay = false
                    firstFrameFallbackUnlocked = false
                    transport.stop(resetDisplayCriteria: false, finalTeardown: false)
                    transport.discardSessionCaches(preservePrewarmedSources: true)
                }
            } catch where LunaCoreError.isCancellation(error) {
                return
            } catch LunaCoreError.unauthorized {
                guard !Task.isCancelled, !isDismissing, !didTeardown else { return }
                onUnauthorized?()
                return
            } catch let LunaCoreError.serverMessage(statusCode, msg) where (statusCode == 410 || statusCode == 404) && !didRenewExpiredSession {
                guard !Task.isCancelled, !isDismissing, !didTeardown,
                      activeSwitchGeneration == switchGeneration else {
                    return
                }
                if await renewExpiredSession(
                    atPositionSeconds: frozenPosition,
                    preferredCandidateId: nil,
                    autoplay: shouldAutoplay,
                    cancelFailoverTask: false
                ) {
                    return
                }
                terminalErrorMessage = fatalError ?? LunaCopy.friendlyErrorMessage(
                    LunaCoreError.serverMessage(statusCode, msg),
                    fallback: fallbackErrorMessage
                )
                break
            } catch {
                guard !Task.isCancelled, !isDismissing, !didTeardown,
                      activeSwitchGeneration == switchGeneration else {
                    return
                }
                terminalErrorMessage = LunaCopy.friendlyErrorMessage(error, fallback: fallbackErrorMessage)
                break
            }
        }

        guard !Task.isCancelled, !isDismissing, !didTeardown,
              activeSwitchGeneration == switchGeneration else {
            return
        }
        stopStallWatchdog()
        failoverPolicy.clearWatchdog()
        host.qosReporter.cancelHeartbeatOnly()
        isResolving = false
        isSwitchingSource = false
        isAutomaticFailoverInProgress = false
        if fatalError == nil {
            fatalError = terminalErrorMessage
        }
        await host.qosReporter.sendHeartbeatOnce(overrideState: "stopped")
    }

    private func schedulePhaseHeartbeat(
        overrideState: String,
        completed: Bool,
        expectedSessionId: String,
        requireIdleTransitionState: Bool
    ) {
        phaseHeartbeatTask?.cancel()
        phaseHeartbeatTask = Task { @MainActor [weak self] in
            guard let self,
                  !Task.isCancelled,
                  !self.isDismissing,
                  !self.didTeardown,
                  self.activeSession?.sessionId == expectedSessionId else {
                return
            }
            if requireIdleTransitionState,
               self.isResolving || self.isSwitchingSource || self.isReplacingSourceItem {
                return
            }
            await self.host?.qosReporter.sendHeartbeatOnce(
                overrideState: overrideState,
                completed: completed,
                expectedSessionId: expectedSessionId
            )
        }
    }

    func triggerExpiredSessionRenewal(
        atPositionSeconds: Double?,
        preferredCandidateId: String?,
        autoplay: Bool
    ) {
        guard !isDismissing, !didTeardown, !didRenewExpiredSession, renewSessionTask == nil else {
            return
        }
        renewSessionTask = Task { @MainActor [weak self] in
            defer { self?.renewSessionTask = nil }
            guard let self, !Task.isCancelled, !self.isDismissing, !self.didTeardown else { return }
            _ = await self.renewExpiredSession(
                atPositionSeconds: atPositionSeconds,
                preferredCandidateId: preferredCandidateId,
                autoplay: autoplay
            )
        }
    }

    @discardableResult
    func renewExpiredSession(
        atPositionSeconds: Double?,
        preferredCandidateId: String?,
        autoplay: Bool,
        cancelFailoverTask: Bool = true
    ) async -> Bool {
        guard let host,
              let client = activeClient,
              !isDismissing,
              !didTeardown,
              !didRenewExpiredSession else {
            return false
        }
        let baseReq = currentRequest
        let fallbackItem = activeSession?.item
        guard let itemId = baseReq?.itemId ?? fallbackItem?.itemId else {
            return false
        }
        didRenewExpiredSession = true
        activeSwitchGeneration &+= 1
        resolveTask?.cancel()
        resolveTask = nil
        switchSourceTask?.cancel()
        switchSourceTask = nil
        if cancelFailoverTask {
            failoverTask?.cancel()
            failoverTask = nil
        }
        isSwitchingSource = false
        isReplacingSourceItem = false
        isAutomaticFailoverInProgress = false
        activeResolveId = nil
        host.qosReporter.cancelHeartbeatOnly()
        stopStallWatchdog()
        failoverPolicy.clearWatchdog()
        host.trackController.cancelTasks()
        host.scrubController.cancelAllSeekTasks()
        host.scrubController.resetScrubStateOnSessionChange()
        host.scrubController.clearServerTrickplayCache()
        embeddedFontRegistry.clearAndUnregisterAll()

        if let oldTok = registeredStreamToken, oldTok.count >= 8 {
            EngineLog.unregisterSecret(oldTok)
            registeredStreamToken = nil
        }
        activeSession = nil
        pendingHandedOverSessionId = nil
        pendingInflightPrepareTask?.cancel()
        pendingInflightPrepareTask = nil
        pendingInflightPrepareToken = nil
        hasFirstFrameReadyForDisplay = false
        isAwaitingDisplaySwitch = false
        firstFrameFallbackUnlocked = false
        transport.prepareForItemReplacement()
        transport.discardSessionCaches(preservePrewarmedSources: false)

        let renewReq = PlaybackLaunchRequest(
            itemId: itemId,
            title: baseReq?.title ?? fallbackItem?.title ?? "",
            seriesTitle: baseReq?.seriesTitle ?? fallbackItem?.seriesTitle,
            season: baseReq?.season ?? fallbackItem?.season,
            episode: baseReq?.episode ?? fallbackItem?.episode,
            startPositionSeconds: atPositionSeconds ?? baseReq?.startPositionSeconds,
            candidateId: preferredCandidateId ?? baseReq?.candidateId,
            prepareToken: nil,
            preparedSession: nil,
            backdropUrl: baseReq?.backdropUrl ?? fallbackItem?.backdropUrl,
            logoUrl: baseReq?.logoUrl ?? fallbackItem?.logoUrl
        )
        currentRequest = renewReq
        isResolving = true

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runResolveAndLoad(request: renewReq, client: client, autoplay: autoplay)
        }
        resolveTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        return !isDismissing && !didTeardown && fatalError == nil && activeSession != nil
    }
}
