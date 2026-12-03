import Foundation
import UIKit
import AetherBridge

extension PlayerSessionController {
    func runResolveAndLoad(request: PlaybackLaunchRequest, client: LunaCoreClient, autoplay: Bool = true, allowServerFailover: Bool = true) async {
        guard let host else { return }
        host.scrubController.resetScrubStateOnSessionChange()
        fatalError = nil
        host.qosReporter.transientBannerMessage = nil
        isResolving = true
        cancelFirstFrameFallbackWatchdog()
        firstFrameFallbackUnlocked = false
        host.trackController.resetFlagsForResolve()
        if let prepSession = request.preparedSession {
            startupState.resolveStageLabel = "Starter klargjort strøm…"
            startupState.resolvePercent = 82
            startupState.resolveHeadline = prepSession.selectedCandidate.displayHeadline
        } else {
            startupState.resolveStageLabel = "Søker etter beste kilde…"
            startupState.resolvePercent = 16
            startupState.resolveHeadline = nil
        }
        let initialHeavyStream = PlayerEngineConfigurator.isLikelyHeavySoftwareSession(
            request.preparedSession,
            dualLayerOverride: comfort.dualLayerOverride,
            lowResUpscaleMode: comfort.lowResUpscaleMode,
            upscalesFullHDVideo: comfort.upscalesFullHDVideo
        )
        ArtworkPipeline.shared.enterPlaybackMemoryMode(
            isHeavySoftwareStream: initialHeavyStream,
            preservedURLs: PlayerResolvePipeline.curtainPreservedURLs(
                request: request,
                session: request.preparedSession,
                client: client
            )
        )
        if PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(engineOwnerToken) {
            UIApplication.shared.isIdleTimerDisabled = true
        }

        var didAttemptEngineLoad = false
        do {
            var effectivePreparedSession = request.preparedSession
            var effectivePrepareToken = request.prepareToken

            if effectivePreparedSession == nil, request.candidateId == nil, let inflightPrep = pendingInflightPrepareTask {
                startupState.resolveStageLabel = "Fullfører klargjort strøm…"
                startupState.resolvePercent = 68
                let prepResult = await withTaskCancellationHandler {
                    await inflightPrep.value
                } onCancel: { inflightPrep.cancel() }
                pendingInflightPrepareTask = nil
                pendingInflightPrepareToken = nil
                try Task.checkCancellation()
                guard !isTeardownCompleted, !isDismissing else { throw CancellationError() }
                if let prepResult, let readySession = prepResult.playbackSession {
                    effectivePreparedSession = readySession
                    effectivePrepareToken = prepResult.prepareToken ?? readySession.sessionId
                    pendingHandedOverSessionId = readySession.sessionId
                }
            }

            if let prepSession = effectivePreparedSession,
               PlayerResolvePipeline.canDirectMountPreparedSession(request, candidateSession: prepSession) {
                try await performWarmDirectMount(
                    prepSession,
                    prepareToken: effectivePrepareToken,
                    request: request,
                    client: client,
                    autoplay: autoplay,
                    alreadyHadPreparedSession: request.preparedSession != nil,
                    initialHeavyStream: initialHeavyStream,
                    didAttemptEngineLoad: &didAttemptEngineLoad
                )
                return
            }

            let (status, startRes) = try await client.resolvePlayback(
                itemId: request.itemId,
                title: request.apiTitle,
                seriesTitle: request.seriesTitle,
                startPositionSeconds: request.startPositionSeconds,
                candidateId: request.candidateId,
                prepareToken: effectivePrepareToken
            )
            let resolved = try await PlayerResolvePipeline.extractResolvedSession(
                status: status,
                startRes: startRes,
                client: client,
                onResolveIdChanged: { [weak self] resolveId in
                    self?.activeResolveId = resolveId
                    if resolveId != nil {
                        self?.releaseOutgoingPictureIfHeld()
                    }
                },
                onProgress: { [weak self] in self?.applyResolveProgressEvent($0) }
            )
            try await finishColdMount(
                resolved,
                request: request,
                client: client,
                autoplay: autoplay,
                initialHeavyStream: initialHeavyStream,
                didAttemptEngineLoad: &didAttemptEngineLoad
            )
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            guard !Task.isCancelled, !isTeardownCompleted, !isDismissing else { return }
            isResolving = false
            if PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(engineOwnerToken) {
                UIApplication.shared.isIdleTimerDisabled = false
            }
            onUnauthorized?()
        } catch {
            guard !Task.isCancelled, !isTeardownCompleted, !isDismissing else { return }
            if allowServerFailover, !didAttemptEngineLoad,
               ServerFailoverPolicy.isFailoverEligibleError(error),
               let failoverClient = await onServerUnreachable?() {
                guard !Task.isCancelled, !isTeardownCompleted, !isDismissing else { return }
                pendingInflightPrepareTask?.cancel(); pendingInflightPrepareTask = nil
                pendingInflightPrepareToken = nil; pendingHandedOverSessionId = nil; activeResolveId = nil
                if let oldTok = registeredStreamToken, oldTok.count >= 8 {
                    EngineLog.unregisterSecret(oldTok); registeredStreamToken = nil
                }
                activeClient = failoverClient
                let cleanReq = PlaybackLaunchRequest(
                    itemId: request.itemId, title: request.title, seriesTitle: request.seriesTitle,
                    season: request.season, episode: request.episode,
                    startPositionSeconds: request.startPositionSeconds, candidateId: request.candidateId,
                    backdropUrl: request.backdropUrl, logoUrl: request.logoUrl
                )
                currentRequest = cleanReq
                await runResolveAndLoad(request: cleanReq, client: failoverClient, autoplay: autoplay, allowServerFailover: false)
                return
            }
            isResolving = false
            if PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(engineOwnerToken) {
                UIApplication.shared.isIdleTimerDisabled = false
            }
            fatalError = PlayerResolvePipeline.friendlyEngineFailure(
                error,
                engineErrorInfo: didAttemptEngineLoad ? engine.errorInfo : nil
            )
        }
    }

    private func performWarmDirectMount(
        _ prepSession: TvPlaybackSession,
        prepareToken: String?,
        request: PlaybackLaunchRequest,
        client: LunaCoreClient,
        autoplay: Bool,
        alreadyHadPreparedSession: Bool,
        initialHeavyStream: Bool,
        didAttemptEngineLoad: inout Bool
    ) async throws {
        guard let host else { return }
        pendingHandedOverSessionId = prepSession.sessionId
        let warmHeavyStream = PlayerEngineConfigurator.isLikelyHeavySoftwareSession(
            prepSession,
            dualLayerOverride: comfort.dualLayerOverride,
            lowResUpscaleMode: comfort.lowResUpscaleMode,
            upscalesFullHDVideo: comfort.upscalesFullHDVideo
        )
        if PlayerEngineConfigurator.shouldUpgradePlaybackMemoryMode(
            alreadyHadPreparedSession: alreadyHadPreparedSession,
            initialHeavyStream: initialHeavyStream,
            resolvedHeavyStream: warmHeavyStream
        ) {
            ArtworkPipeline.shared.enterPlaybackMemoryMode(
                isHeavySoftwareStream: true,
                preservedURLs: PlayerResolvePipeline.curtainPreservedURLs(
                    request: request,
                    session: prepSession,
                    client: client
                )
            )
        }
        startupState.resolveHeadline = prepSession.selectedCandidate.displayHeadline
        startupState.resolveStageLabel = skipDisplaySwitchWaitForContinuousNextEpisode
            ? "Starter neste episode…"
            : "Tilpasser skjerm og starter avspilling…"
        startupState.resolvePercent = 95

        let promoteTask = Task {
            try await client.resolvePlayback(
                itemId: request.itemId,
                title: request.apiTitle,
                seriesTitle: request.seriesTitle,
                startPositionSeconds: request.startPositionSeconds,
                candidateId: nil,
                prepareToken: prepareToken ?? prepSession.sessionId
            )
        }
        defer { promoteTask.cancel() }

        let warmSwitchGeneration = activeSwitchGeneration
        var didAttemptPromotedMount = false
        var promotedSwitchGeneration: UInt64 = warmSwitchGeneration
        do {
            isSpeculativeWarmMountInFlight = true
            didAttemptEngineLoad = true
            try await mountSessionInEngine(
                prepSession,
                client: client,
                overrideStartPosition: request.startPositionSeconds ?? prepSession.stream.startPositionSeconds,
                autoplay: autoplay
            )
            isSpeculativeWarmMountInFlight = false
            fatalError = nil
            isResolving = false
            isReplacingSourceItem = false
            if skipDisplaySwitchWaitForContinuousNextEpisode && isAwaitingDisplaySwitch {
                isAwaitingDisplaySwitch = false
            }
            armFirstFrameFallbackWatchdog()
            evaluateOutgoingPictureRelease()
            host.qosReporter.startHeartbeatLoop()

            if let (status, startRes) = try? await withTaskCancellationHandler(
                operation: { try await promoteTask.value },
                onCancel: { promoteTask.cancel() }
            ) {
                let stopClient = activeClient ?? client
                if status == 200,
                   let immediatePromoted = startRes.playbackSession,
                   (Task.isCancelled || isTeardownCompleted || isDismissing ||
                    activeSwitchGeneration != warmSwitchGeneration ||
                    activeSession?.sessionId != prepSession.sessionId) {
                    if !immediatePromoted.sessionId.isEmpty,
                       immediatePromoted.sessionId != prepSession.sessionId,
                       immediatePromoted.sessionId != activeSession?.sessionId {
                        PlayerResolvePipeline.stopSessionDetached(sessionId: immediatePromoted.sessionId, client: stopClient)
                    }
                    if immediatePromoted.streamToken.count >= 8,
                       immediatePromoted.streamToken != registeredStreamToken {
                        EngineLog.unregisterSecret(immediatePromoted.streamToken)
                    }
                    return
                }
                guard !Task.isCancelled, !isTeardownCompleted, !isDismissing else { return }
                let promoted = try? await PlayerResolvePipeline.extractResolvedSession(
                    status: status,
                    startRes: startRes,
                    client: client,
                    onResolveIdChanged: { [weak self] resolveId in
                        self?.activeResolveId = resolveId
                        if resolveId != nil {
                            self?.releaseOutgoingPictureIfHeld()
                        }
                    },
                    onProgress: { [weak self] in self?.applyResolveProgressEvent($0) }
                )
                if let promoted {
                    guard !Task.isCancelled, !isTeardownCompleted, !isDismissing,
                          activeSwitchGeneration == warmSwitchGeneration,
                          activeSession?.sessionId == prepSession.sessionId else {
                        if !promoted.sessionId.isEmpty,
                           promoted.sessionId != prepSession.sessionId,
                           promoted.sessionId != activeSession?.sessionId {
                            PlayerResolvePipeline.stopSessionDetached(sessionId: promoted.sessionId, client: stopClient)
                        }
                        if promoted.streamToken.count >= 8,
                           promoted.streamToken != registeredStreamToken {
                            EngineLog.unregisterSecret(promoted.streamToken)
                        }
                        return
                    }
                    if promoted.sessionId == prepSession.sessionId {
                        activeSession = promoted
                        host.trackController.rebuildMergedChapters()
                    } else {
                        skipDisplaySwitchWaitForContinuousNextEpisode = false
                        let promotedIntent = host.trackController.captureCurrentTrackIntent()
                        isSwitchingSource = true
                        isAutomaticFailoverInProgress = false
                        activeSwitchGeneration &+= 1
                        let switchGeneration = activeSwitchGeneration
                        promotedSwitchGeneration = switchGeneration
                        let livePos = max(0, transport.currentTime)
                        didAttemptEngineLoad = true
                        didAttemptPromotedMount = true
                        try await mountSwitchedSession(
                            promoted,
                            client: client,
                            overrideStartPosition: livePos > 0.5 ? livePos : (request.startPositionSeconds ?? promoted.stream.startPositionSeconds),
                            autoplay: autoplay,
                            trackIntent: promotedIntent,
                            switchGeneration: switchGeneration
                        )
                    }
                }
            }
            if !Task.isCancelled, !isTeardownCompleted, !isDismissing {
                scheduleAlternativesPrefetch()
            }
        } catch where LunaCoreError.isCancellation(error) {
            isSpeculativeWarmMountInFlight = false
            skipDisplaySwitchWaitForContinuousNextEpisode = false
            promoteTask.cancel()
        } catch {
            isSpeculativeWarmMountInFlight = false
            skipDisplaySwitchWaitForContinuousNextEpisode = false
            if didAttemptPromotedMount {
                try Task.checkCancellation()
                guard !isTeardownCompleted, !isDismissing,
                      activeSwitchGeneration == promotedSwitchGeneration else { return }
                throw error
            }
            fatalError = nil
            try Task.checkCancellation()
            guard !isTeardownCompleted, !isDismissing,
                  activeSwitchGeneration == warmSwitchGeneration else { return }
            didAttemptEngineLoad = false
            let (status, startRes) = try await withTaskCancellationHandler(
                operation: { try await promoteTask.value },
                onCancel: { promoteTask.cancel() }
            )
            let fallbackSession = try await PlayerResolvePipeline.extractResolvedSession(
                status: status,
                startRes: startRes,
                client: client,
                onResolveIdChanged: { [weak self] resolveId in
                    self?.activeResolveId = resolveId
                    if resolveId != nil {
                        self?.releaseOutgoingPictureIfHeld()
                    }
                },
                onProgress: { [weak self] in self?.applyResolveProgressEvent($0) }
            )
            try await finishColdMount(
                fallbackSession,
                request: request,
                client: client,
                autoplay: autoplay,
                initialHeavyStream: initialHeavyStream || warmHeavyStream,
                didAttemptEngineLoad: &didAttemptEngineLoad
            )
        }
    }

    private func finishColdMount(
        _ resolvedSession: TvPlaybackSession,
        request: PlaybackLaunchRequest,
        client: LunaCoreClient,
        autoplay: Bool,
        initialHeavyStream: Bool,
        didAttemptEngineLoad: inout Bool
    ) async throws {
        guard let host else { return }
        skipDisplaySwitchWaitForContinuousNextEpisode = false
        pendingHandedOverSessionId = resolvedSession.sessionId
        pendingInflightPrepareTask = nil
        pendingInflightPrepareToken = nil
        try Task.checkCancellation()
        guard !isTeardownCompleted, !isDismissing else { throw CancellationError() }
        let resolvedHeavyStream = PlayerEngineConfigurator.isLikelyHeavySoftwareSession(
            resolvedSession,
            dualLayerOverride: comfort.dualLayerOverride,
            lowResUpscaleMode: comfort.lowResUpscaleMode,
            upscalesFullHDVideo: comfort.upscalesFullHDVideo
        )
        if PlayerEngineConfigurator.shouldUpgradePlaybackMemoryMode(
            alreadyHadPreparedSession: false,
            initialHeavyStream: initialHeavyStream,
            resolvedHeavyStream: resolvedHeavyStream
        ) {
            ArtworkPipeline.shared.enterPlaybackMemoryMode(
                isHeavySoftwareStream: true,
                preservedURLs: PlayerResolvePipeline.curtainPreservedURLs(
                    request: request,
                    session: resolvedSession,
                    client: client
                )
            )
        }
        startupState.resolveStageLabel = "Tilpasser skjerm og starter avspilling…"
        startupState.resolvePercent = 95
        didAttemptEngineLoad = true
        do {
            try await mountSessionInEngine(
                resolvedSession,
                client: client,
                overrideStartPosition: request.startPositionSeconds ?? resolvedSession.stream.startPositionSeconds,
                autoplay: autoplay
            )
        } catch {
            if !Task.isCancelled, !isTeardownCompleted, !isDismissing,
               engine.errorInfo?.kind == .dolbyVisionRequiresHardware,
               request.candidateId == nil, failoverPolicy.canAttemptAutomaticFailover {
                activeSession = resolvedSession
                isResolving = false
                isReplacingSourceItem = false
                await attemptAutomaticStreamFailover(
                    reason: PlaybackFailoverPolicy.serverReason(for: .dolbyVisionRequiresHardware),
                    fallbackErrorMessage: PlayerResolvePipeline.friendlyEngineFailure(error, engineErrorInfo: engine.errorInfo)
                )
                if fatalError == nil && activeSession != nil { host.qosReporter.startHeartbeatLoop() }
                return
            }
            throw error
        }
        fatalError = nil
        isResolving = false
        isReplacingSourceItem = false
        armFirstFrameFallbackWatchdog()
        evaluateOutgoingPictureRelease()
        host.qosReporter.startHeartbeatLoop()
        scheduleAlternativesPrefetch()
    }

    func applyResolveProgressEvent(_ event: TvResolveSocketEvent) {
        if let pct = event.percent { startupState.resolvePercent = pct }
        if let headline = event.winnerHeadline, !headline.isEmpty { startupState.resolveHeadline = headline }
        if let msg = event.message, !msg.isEmpty { startupState.resolveStageLabel = msg }
    }

    func triggerSourceSwitch(to candidateId: String) {
        guard !isSwitchingSource, activeSession?.selectedCandidate.candidateId != candidateId else { return }
        switchSourceTask?.cancel()
        switchSourceTask = Task { @MainActor [weak self] in await self?.switchSource(to: candidateId) }
    }

    func scheduleAlternativesPrefetch(delayNanoseconds: UInt64 = 350_000_000) {
        guard let session = activeSession,
              alternativesSessionId != session.sessionId,
              !isDismissing,
              !isTeardownCompleted else {
            return
        }
        let expectedSessionId = session.sessionId
        alternativesPrefetchTask?.cancel()
        alternativesPrefetchTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled,
                  let self,
                  !self.isDismissing,
                  !self.isTeardownCompleted,
                  self.activeSession?.sessionId == expectedSessionId,
                  self.alternativesSessionId != expectedSessionId else {
                return
            }
            await self.loadAlternatives()
        }
    }

    func loadAlternatives() async {
        guard let client = activeClient,
              let session = activeSession,
              !isDismissing,
              !isTeardownCompleted else {
            return
        }
        let targetSessionId = session.sessionId
        if alternativesSessionId == targetSessionId {
            return
        }
        if let existingTask = alternativesLoadTask,
           alternativesLoadingSessionId == targetSessionId {
            await existingTask.value
            return
        }
        alternativesLoadTask?.cancel()
        alternativesLoadingSessionId = targetSessionId
        isLoadingAlternatives = true

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.alternativesLoadingSessionId == targetSessionId {
                    self.isLoadingAlternatives = false
                    self.alternativesLoadTask = nil
                    self.alternativesLoadingSessionId = nil
                }
            }
            do {
                let res = try await client.fetchAlternatives(sessionId: targetSessionId)
                guard !Task.isCancelled,
                      !self.isDismissing,
                      !self.isTeardownCompleted,
                      self.activeSession?.sessionId == targetSessionId else {
                    return
                }
                self.alternatives = res.alternatives
                self.markAlternativesLoaded(forSessionId: targetSessionId)
            } catch LunaCoreError.unauthorized {
                guard !Task.isCancelled,
                      !self.isDismissing,
                      !self.isTeardownCompleted,
                      self.activeSession?.sessionId == targetSessionId else {
                    return
                }
                self.onUnauthorized?()
            } catch {}
        }
        alternativesLoadTask = task
        await task.value
    }

    func mountSwitchedSession(
        _ targetSession: TvPlaybackSession,
        client: LunaCoreClient,
        overrideStartPosition: Double?,
        autoplay: Bool = true,
        trackIntent: PlaybackTrackIntent,
        switchGeneration: UInt64,
        resetsSwitchingFlagsOnError: Bool = true
    ) async throws {
        guard let host else { return }
        var holdToken: UInt64?
        var handoffHoldToFirstFrameGate = false
        defer {
            if !handoffHoldToFirstFrameGate {
                releaseOutgoingPicture(ifMatching: holdToken)
                if activeSwitchGeneration == switchGeneration {
                    isReplacingSourceItem = false
                    if resetsSwitchingFlagsOnError {
                        isSwitchingSource = false
                        isAutomaticFailoverInProgress = false
                    }
                }
            }
        }

        cancelFirstFrameFallbackWatchdog()
        holdToken = await beginOutgoingPictureHold()
        try Task.checkCancellation()
        guard !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else {
            throw CancellationError()
        }

        cancelFirstFrameFallbackWatchdog()
        isReplacingSourceItem = true
        hasFirstFrameReadyForDisplay = false
        firstFrameFallbackUnlocked = false
        embeddedFontRegistry.clearAndUnregisterAll()
        host.scrubController.clearServerTrickplayCache()
        transport.prepareForItemReplacement()
        transport.discardSessionCaches(preservePrewarmedSources: true)
        try await mountSessionInEngine(
            targetSession,
            client: client,
            overrideStartPosition: overrideStartPosition,
            autoplay: autoplay,
            trackIntent: trackIntent
        )
        handoffHoldToFirstFrameGate = true
        isReplacingSourceItem = false
        isSwitchingSource = false
        isAutomaticFailoverInProgress = false
        armFirstFrameFallbackWatchdog()
        evaluateOutgoingPictureRelease()
        scheduleAlternativesPrefetch()
    }

    func switchSource(to candidateId: String) async {
        guard let host, let client = activeClient, let session = activeSession else {
            isSwitchingSource = false
            isAutomaticFailoverInProgress = false
            return
        }
        resolveTask?.cancel(); resolveTask = nil
        activeResolveId = nil
        host.trackController.flushPendingAudioDelayCommitIfNeeded()
        let capturedIntent = host.trackController.captureCurrentTrackIntent()
        host.trackController.cancelTasks()
        host.scrubController.cancelAllSeekTasks()
        host.scrubController.resetScrubStateOnSessionChange()
        host.scrubController.clearServerTrickplayCache()
        let currentPos = max(0, transport.currentTime)
        skipDisplaySwitchWaitForContinuousNextEpisode = false
        isSwitchingSource = true
        isAutomaticFailoverInProgress = false
        activeSwitchGeneration &+= 1
        let switchGeneration = activeSwitchGeneration
        startupState.resolveStageLabel = "Bytter utgave sømløst på samme tidskode…"
        startupState.resolvePercent = 70

        var didEnterMount = false
        defer {
            if !didEnterMount, activeSwitchGeneration == switchGeneration {
                isReplacingSourceItem = false
                isSwitchingSource = false
                isAutomaticFailoverInProgress = false
            }
        }

        do {
            let updatedSession = try await client.switchCandidate(
                sessionId: session.sessionId,
                candidateId: candidateId,
                positionSeconds: currentPos
            )
            try Task.checkCancellation()
            guard !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else {
                throw CancellationError()
            }
            didEnterMount = true
            try await mountSwitchedSession(
                updatedSession,
                client: client,
                overrideStartPosition: updatedSession.stream.startPositionSeconds ?? currentPos,
                trackIntent: capturedIntent,
                switchGeneration: switchGeneration
            )
            failoverPolicy.reset()
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            guard !Task.isCancelled, !isDismissing, !didTeardown else { return }
            onUnauthorized?()
        } catch {
            guard !Task.isCancelled, !isDismissing, !didTeardown else { return }
            let msg = PlayerResolvePipeline.friendlyEngineFailure(
                error,
                engineErrorInfo: engine.errorInfo
            )
            host.qosReporter.showTransientBanner("Utgavebytte feilet: \(msg)")
        }
    }

    func applyServerSwitchedSession(
        _ switchedSession: TvPlaybackSession,
        client: LunaCoreClient,
        fallbackPosition: Double
    ) async {
        guard let host, !isSwitchingSource, !isResolving, !isDismissing, !didTeardown else { return }
        resolveTask?.cancel(); resolveTask = nil
        activeResolveId = nil
        host.trackController.flushPendingAudioDelayCommitIfNeeded()
        let capturedIntent = host.trackController.captureCurrentTrackIntent()
        host.trackController.cancelTasks()
        host.scrubController.cancelAllSeekTasks()
        host.scrubController.resetScrubStateOnSessionChange()
        host.scrubController.clearServerTrickplayCache()
        skipDisplaySwitchWaitForContinuousNextEpisode = false
        isSwitchingSource = true
        isAutomaticFailoverInProgress = false
        activeSwitchGeneration &+= 1
        let switchGeneration = activeSwitchGeneration
        startupState.resolveStageLabel = "Bytter utgave valgt fra iPhone…"
        startupState.resolvePercent = 75

        do {
            try await mountSwitchedSession(
                switchedSession,
                client: client,
                overrideStartPosition: switchedSession.stream.startPositionSeconds ?? fallbackPosition,
                trackIntent: capturedIntent,
                switchGeneration: switchGeneration
            )
            failoverPolicy.reset()
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            guard !Task.isCancelled, !isDismissing, !didTeardown else { return }
            onUnauthorized?()
        } catch {
            guard !Task.isCancelled, !isDismissing, !didTeardown else { return }
            let msg = PlayerResolvePipeline.friendlyEngineFailure(
                error,
                engineErrorInfo: engine.errorInfo
            )
            host.qosReporter.showTransientBanner("Utgavebytte feilet: \(msg)")
        }
    }
}
