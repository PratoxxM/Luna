import Foundation
import UIKit
import LunaEngine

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
        ArtworkPipeline.shared.enterPlaybackMemoryMode(
            preservedURLs: PlayerResolvePipeline.curtainPreservedURLs(request: request, session: request.preparedSession, client: client)
        )
        setIdleTimerIfOwner(true)

        var didAttemptEngineLoad = false
        do {
            var effectivePreparedSession = request.preparedSession
            var effectivePrepareToken = request.prepareToken

            if effectivePreparedSession == nil, request.candidateId == nil, let inflightPrep = pendingInflightPrepareTask {
                startupState.resolveStageLabel = "Fullfører klargjort strøm…"
                startupState.resolvePercent = 68
                let prepResult = await withTaskCancellationHandler { await inflightPrep.value } onCancel: { inflightPrep.cancel() }
                pendingInflightPrepareTask = nil; pendingInflightPrepareToken = nil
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
                    prepSession, prepareToken: effectivePrepareToken, request: request, client: client,
                    autoplay: autoplay, didAttemptEngineLoad: &didAttemptEngineLoad
                )
                return
            }

            let (status, startRes) = try await client.resolvePlayback(
                itemId: request.itemId, title: request.apiTitle, seriesTitle: request.seriesTitle,
                startPositionSeconds: request.startPositionSeconds, candidateId: request.candidateId,
                prepareToken: effectivePrepareToken
            )
            let resolved = try await extractResolvedSession(status: status, startRes: startRes, client: client)
            try await finishColdMount(
                resolved, request: request, client: client, autoplay: autoplay,
                didAttemptEngineLoad: &didAttemptEngineLoad
            )
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            guard !Task.isCancelled, !isTeardownCompleted, !isDismissing else { return }
            isResolving = false
            setIdleTimerIfOwner(false)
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
                    LunaEngineSecurity.unregisterSecret(oldTok); registeredStreamToken = nil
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
            setIdleTimerIfOwner(false)
            if didAttemptEngineLoad { markCandidateFailed(activeSession?.selectedCandidate.candidateId) }
            failureKind = PlaybackFailureKind(error: error)
            fatalError = PlayerResolvePipeline.friendlyEngineFailure(error, engineErrorInfo: didAttemptEngineLoad ? engine.errorInfo : nil)
        }
    }

    private func setIdleTimerIfOwner(_ disabled: Bool) {
        if PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(engineOwnerToken) {
            UIApplication.shared.isIdleTimerDisabled = disabled
        }
    }

    private func completeMountVisualHandoff(host: PlayerViewModel) {
        clearFailedMark(activeSession?.selectedCandidate.candidateId)
        fatalError = nil
        isResolving = false
        isReplacingSourceItem = false
        if engine.hasFirstFrameReadyForDisplay {
            hasFirstFrameReadyForDisplay = true
        }
        armFirstFrameFallbackWatchdog()
        evaluateOutgoingPictureRelease()
        host.qosReporter.startHeartbeatLoop()
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.host?.remoteCommandHandler.flushBufferedCommandIfReady(client: self.activeClient)
        }
    }

    private func extractResolvedSession(
        status: Int,
        startRes: TvResolveStartResponse,
        client: LunaCoreClient
    ) async throws -> TvPlaybackSession {
        try await PlayerResolvePipeline.extractResolvedSession(
            status: status,
            startRes: startRes,
            client: client,
            onResolveIdChanged: { [weak self] resolveId in
                self?.activeResolveId = resolveId
                if resolveId != nil { self?.releaseOutgoingPictureIfHeld() }
            },
            onProgress: { [weak self] in self?.applyResolveProgressEvent($0) }
        )
    }

    private func cleanupOrphanedPromotedSession(
        _ session: TvPlaybackSession,
        preservingSessionId: String,
        stopClient: LunaCoreClient
    ) {
        if !session.sessionId.isEmpty,
           session.sessionId != preservingSessionId,
           session.sessionId != activeSession?.sessionId {
            PlayerResolvePipeline.stopSessionDetached(sessionId: session.sessionId, client: stopClient)
        }
        if session.streamToken.count >= 8, session.streamToken != registeredStreamToken {
            LunaEngineSecurity.unregisterSecret(session.streamToken)
        }
    }

    private func performWarmDirectMount(
        _ prepSession: TvPlaybackSession,
        prepareToken: String?,
        request: PlaybackLaunchRequest,
        client: LunaCoreClient,
        autoplay: Bool,
        didAttemptEngineLoad: inout Bool
    ) async throws {
        guard let host else { return }
        pendingHandedOverSessionId = prepSession.sessionId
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
                prepSession, client: client,
                overrideStartPosition: request.startPositionSeconds ?? prepSession.stream.startPositionSeconds,
                autoplay: autoplay
            )
            isSpeculativeWarmMountInFlight = false
            if skipDisplaySwitchWaitForContinuousNextEpisode && isAwaitingDisplaySwitch { isAwaitingDisplaySwitch = false }
            completeMountVisualHandoff(host: host)

            let promotedTuple: (Int, TvResolveStartResponse)?
            do {
                promotedTuple = try await withTaskCancellationHandler(
                    operation: { try await promoteTask.value }, onCancel: { promoteTask.cancel() }
                )
            } catch LunaCoreError.unauthorized {
                throw LunaCoreError.unauthorized
            } catch where LunaCoreError.isCancellation(error) {
                throw error
            } catch {
                promotedTuple = nil
            }
            if let (status, startRes) = promotedTuple {
                let stopClient = activeClient ?? client
                if status == 200, let immediatePromoted = startRes.playbackSession,
                   (Task.isCancelled || isTeardownCompleted || isDismissing ||
                    activeSwitchGeneration != warmSwitchGeneration || activeSession?.sessionId != prepSession.sessionId) {
                    cleanupOrphanedPromotedSession(immediatePromoted, preservingSessionId: prepSession.sessionId, stopClient: stopClient)
                    return
                }
                guard !Task.isCancelled, !isTeardownCompleted, !isDismissing else { return }
                let promoted: TvPlaybackSession?
                do {
                    promoted = try await extractResolvedSession(status: status, startRes: startRes, client: client)
                } catch LunaCoreError.unauthorized {
                    throw LunaCoreError.unauthorized
                } catch where LunaCoreError.isCancellation(error) {
                    throw error
                } catch {
                    promoted = nil
                }
                if let promoted {
                    guard !Task.isCancelled, !isTeardownCompleted, !isDismissing,
                          activeSwitchGeneration == warmSwitchGeneration, activeSession?.sessionId == prepSession.sessionId else {
                        cleanupOrphanedPromotedSession(promoted, preservingSessionId: prepSession.sessionId, stopClient: stopClient)
                        return
                    }
                    if promoted.sessionId == prepSession.sessionId {
                        activeSession = promoted
                        host.trackController.rebuildMergedChapters()
                    } else {
                        if !prepSession.sessionId.isEmpty {
                            PlayerResolvePipeline.stopSessionDetached(sessionId: prepSession.sessionId, client: stopClient)
                        }
                        skipDisplaySwitchWaitForContinuousNextEpisode = false
                        let promotedIntent = host.trackController.captureCurrentTrackIntent()
                        isSwitchingSource = true; isAutomaticFailoverInProgress = false
                        activeSwitchGeneration &+= 1
                        let switchGeneration = activeSwitchGeneration
                        promotedSwitchGeneration = switchGeneration
                        let livePos = max(0, transport.currentTime)
                        didAttemptEngineLoad = true; didAttemptPromotedMount = true
                        try await mountSwitchedSession(
                            promoted, client: client,
                            overrideStartPosition: livePos > 0.5 ? livePos : (request.startPositionSeconds ?? promoted.stream.startPositionSeconds),
                            autoplay: autoplay, trackIntent: promotedIntent, switchGeneration: switchGeneration
                        )
                    }
                }
            }
            if !Task.isCancelled, !isTeardownCompleted, !isDismissing { scheduleAlternativesPrefetch() }
        } catch where LunaCoreError.isCancellation(error) {
            isSpeculativeWarmMountInFlight = false; skipDisplaySwitchWaitForContinuousNextEpisode = false
            promoteTask.cancel()
        } catch LunaCoreError.unauthorized {
            isSpeculativeWarmMountInFlight = false; skipDisplaySwitchWaitForContinuousNextEpisode = false
            releaseOutgoingPictureIfHeld()
            throw LunaCoreError.unauthorized
        } catch {
            isSpeculativeWarmMountInFlight = false; skipDisplaySwitchWaitForContinuousNextEpisode = false
            releaseOutgoingPictureIfHeld()
            if didAttemptPromotedMount {
                try Task.checkCancellation()
                guard !isTeardownCompleted, !isDismissing, activeSwitchGeneration == promotedSwitchGeneration else { return }
                throw error
            }
            fatalError = nil
            try Task.checkCancellation()
            guard !isTeardownCompleted, !isDismissing, activeSwitchGeneration == warmSwitchGeneration else { return }
            didAttemptEngineLoad = false
            let (status, startRes) = try await withTaskCancellationHandler(
                operation: { try await promoteTask.value }, onCancel: { promoteTask.cancel() }
            )
            let fallbackSession = try await extractResolvedSession(status: status, startRes: startRes, client: client)
            try await finishColdMount(
                fallbackSession, request: request, client: client, autoplay: autoplay,
                didAttemptEngineLoad: &didAttemptEngineLoad
            )
        }
    }

    private func finishColdMount(
        _ resolvedSession: TvPlaybackSession,
        request: PlaybackLaunchRequest,
        client: LunaCoreClient,
        autoplay: Bool,
        didAttemptEngineLoad: inout Bool
    ) async throws {
        guard let host else { return }
        skipDisplaySwitchWaitForContinuousNextEpisode = false
        pendingHandedOverSessionId = resolvedSession.sessionId
        pendingInflightPrepareTask = nil; pendingInflightPrepareToken = nil
        try Task.checkCancellation()
        guard !isTeardownCompleted, !isDismissing else { throw CancellationError() }
        startupState.resolveStageLabel = "Tilpasser skjerm og starter avspilling…"
        startupState.resolvePercent = 95
        didAttemptEngineLoad = true
        releaseOutgoingPictureIfHeld()
        do {
            try await mountSessionInEngine(
                resolvedSession, client: client,
                overrideStartPosition: request.startPositionSeconds ?? resolvedSession.stream.startPositionSeconds,
                autoplay: autoplay
            )
        } catch {
            if LunaCoreError.isCancellation(error) {
                throw error
            }
            if case LunaCoreError.unauthorized = error {
                throw error
            }
            let mountErrInfo = engine.errorInfo
            let mountCategory = mountErrInfo?.kind ?? .unknown
            let serverCode: Int? = if case LunaCoreError.serverMessage(let code, _) = error { code } else { nil }
            let underlyingCode = mountErrInfo?.underlyingCode ?? (error as? URLError)?.errorCode ?? serverCode
            let rawMessage = mountErrInfo?.message ?? error.localizedDescription
            let isRecoverableColdMount = PlaybackFailoverPolicy.isRecoverableMidStreamError(
                category: mountCategory,
                underlyingCode: underlyingCode,
                ffmpegErrorCode: mountErrInfo?.ffmpegErrorCode,
                rawMessage: rawMessage
            )
            if !Task.isCancelled, !isTeardownCompleted, !isDismissing,
               isRecoverableColdMount,
               request.candidateId == nil, failoverPolicy.canAttemptAutomaticFailover {
                activeSession = resolvedSession
                isResolving = false
                isSwitchingSource = true
                isReplacingSourceItem = true
                isAutomaticFailoverInProgress = true
                await attemptAutomaticStreamFailover(
                    reason: PlaybackFailoverPolicy.serverReason(for: mountCategory, underlyingCode: underlyingCode),
                    fallbackErrorMessage: PlayerResolvePipeline.friendlyEngineFailure(error, engineErrorInfo: mountErrInfo),
                    overrideFrozenPosition: request.startPositionSeconds ?? resolvedSession.stream.startPositionSeconds,
                    autoplayOverride: autoplay,
                    cancelResolveTask: false,
                    // The cold start has already retried this source.
                    allowSameSourceRetry: false
                )
                if fatalError != nil {
                    setIdleTimerIfOwner(false)
                } else if activeSession != nil {
                    host.qosReporter.startHeartbeatLoop()
                }
                return
            }
            throw error
        }
        completeMountVisualHandoff(host: host)
        scheduleAlternativesPrefetch()
    }

    func applyResolveProgressEvent(_ event: TvResolveSocketEvent) {
        if let pct = event.percent { startupState.resolvePercent = pct }
        if let headline = event.winnerHeadline, !headline.isEmpty { startupState.resolveHeadline = headline }
        if let msg = event.message, !msg.isEmpty { startupState.resolveStageLabel = msg }
    }
}
