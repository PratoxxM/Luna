import Foundation
import UIKit
import LunaEngine

extension PlayerSessionController {
    func playNextEpisode(_ next: TvNextEpisodeSummary) {
        guard let host, let client = activeClient, let current = activeSession else { return }
        host.restoreController.resetTransientTransitionState()
        resolveTask?.cancel()
        activeResolveId = nil
        pendingInflightPrepareTask?.cancel()
        pendingInflightPrepareTask = nil
        pendingInflightPrepareToken = nil
        let handoff = host.nextEpisodePrewarmer.consumePrewarmForNextEpisode(itemId: next.itemId, client: client)
        let matchedSessionId = handoff.matchedSessionId ?? handoff.preparedSession?.sessionId
        pendingHandedOverSessionId = matchedSessionId
        if let nextTok = handoff.streamToken, nextTok.count >= 8 {
            if matchedSessionId != nil {
                if let oldTok = registeredStreamToken, oldTok.count >= 8, oldTok != nextTok {
                    LunaEngineSecurity.unregisterSecret(oldTok)
                }
                if !handoff.secretRegistered && registeredStreamToken != nextTok {
                    _ = LunaEngineSecurity.registerSecret(nextTok)
                }
                registeredStreamToken = nextTok
            } else {
                LunaEngineSecurity.unregisterSecret(nextTok)
            }
        }
        switchSourceTask?.cancel(); switchSourceTask = nil
        renewSessionTask?.cancel(); renewSessionTask = nil
        phaseHeartbeatTask?.cancel(); phaseHeartbeatTask = nil
        activeSwitchGeneration &+= 1
        let switchGeneration = activeSwitchGeneration
        didRenewExpiredSession = false
        wasStoppedForHandoff = false
        resetFailoverState()
        cancelFirstFrameFallbackWatchdog()
        isSwitchingSource = false
        isReplacingSourceItem = false
        let forceBaseLayer = comfort.forcesDolbyVisionBaseLayerOnly
        skipDisplaySwitchWaitForContinuousNextEpisode = handoff.preparedSession.map {
            NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayMode(
                outgoingDynamicRange: host.qosReporter.currentNextEpisodeDynamicRange(
                    outgoingSession: current,
                    forceBaseLayerOnly: forceBaseLayer
                ),
                outgoingFrameRate: host.qosReporter.sourceVideoFrameRate ?? current.tracks?.video?.frameRate,
                incomingSession: $0,
                forceDolbyVisionBaseLayerOnly: forceBaseLayer
            )
        } ?? false
        host.qosReporter.cancelHeartbeatOnly()
        host.qosReporter.resetTelemetryForSession()
        embeddedFontRegistry.clearAndUnregisterAll()
        host.scrubController.clearServerTrickplayCache()

        let seriesName = current.item.seriesTitle
        let cleanNextTitle = EpisodeTitleFormatter.nonGenericEpisodeTitle(
            next.title, seriesTitle: seriesName, season: next.season, episode: next.episode
        ) ?? ""
        let req = PlaybackLaunchRequest(
            itemId: next.itemId, title: cleanNextTitle, seriesTitle: seriesName,
            season: next.season, episode: next.episode, startPositionSeconds: 0,
            prepareToken: matchedSessionId,
            preparedSession: handoff.preparedSession,
            preparedStreamSecretRegistered: matchedSessionId != nil && handoff.secretRegistered,
            backdropUrl: next.stillUrl ?? current.item.backdropUrl, logoUrl: current.item.logoUrl
        )
        resetFailureMemory(nextItemId: next.itemId)
        currentRequest = req
        alternativesLoadTask?.cancel(); alternativesLoadTask = nil
        alternativesLoadingSessionId = nil
        alternativesPrefetchTask?.cancel(); alternativesPrefetchTask = nil
        isLoadingAlternatives = false
        clearAlternativesState()
        host.trackController.resetForNewLaunch(itemId: next.itemId)
        startupState.resolveHeadline = nil
        startupState.resolvePercent = 12
        startupState.resolveStageLabel = "Starter neste episode…"

        let prevSessionId = current.sessionId
        let finalPos = max(0, transport.currentTime)
        let finalDur = max(0, effectiveDurationSeconds)
        let isCompleted = PlaybackSessionPolicy.isPlaybackCompleted(
            positionSeconds: finalPos, durationSeconds: finalDur,
            playbackEnded: didPlaybackEndNaturally,
            chapters: host.trackController.chapters
        )
        activeSession = nil

        Task.detached(priority: .utility) {
            _ = try? await client.sendHeartbeat(
                sessionId: prevSessionId, state: "stopped",
                positionSeconds: finalPos, durationSeconds: finalDur,
                completed: isCompleted ? true : nil
            )
        }

        if matchedSessionId != nil {
            isReplacingSourceItem = true
            isResolving = true
            hasFirstFrameReadyForDisplay = false
            firstFrameFallbackUnlocked = false
            cancelFirstFrameFallbackWatchdog()
            transport.pause()
            resolveTask = Task { @MainActor [weak self] in
                guard let self else { return }
                var holdToken: UInt64?
                var handoffHoldToFirstFrameGate = false
                defer {
                    if !handoffHoldToFirstFrameGate {
                        self.releaseOutgoingPicture(ifMatching: holdToken)
                        if self.activeSwitchGeneration == switchGeneration {
                            self.isReplacingSourceItem = false
                        }
                    }
                }
                holdToken = await self.beginOutgoingPictureHold()
                guard !Task.isCancelled, !self.isDismissing, !self.didTeardown else { return }
                self.cancelFirstFrameFallbackWatchdog()
                self.transport.prepareForItemReplacement()
                self.transport.discardSessionCaches(preservePrewarmedSources: true)
                await self.runResolveAndLoad(request: req, client: client)
                if !Task.isCancelled, !self.isDismissing, !self.didTeardown,
                   self.fatalError == nil, self.activeSession != nil {
                    handoffHoldToFirstFrameGate = true
                    self.isReplacingSourceItem = false
                    if (self.isHoldingOutgoingPicture || !self.isPictureReadyForReveal),
                       self.firstFrameFallbackTask == nil {
                        self.armFirstFrameFallbackWatchdog()
                    }
                    self.evaluateOutgoingPictureRelease()
                    await self.host?.remoteCommandHandler.flushBufferedCommandIfReady(client: self.activeClient)
                }
            }
        } else {
            isReplacingSourceItem = false
            releaseOutgoingPictureIfHeld()
            isResolving = true
            hasFirstFrameReadyForDisplay = false
            firstFrameFallbackUnlocked = false
            transport.prepareForItemReplacement()
            transport.discardSessionCaches(preservePrewarmedSources: false)
            resolveTask = Task { @MainActor [weak self] in
                await self?.runResolveAndLoad(request: req, client: client)
            }
        }
    }

    func triggerExpiredSessionRenewal(
        atPositionSeconds: Double?,
        preferredCandidateId: String?,
        autoplay: Bool
    ) {
        let activeSid = activeSession?.sessionId
        guard !isDismissing,
              !didTeardown,
              !wasStoppedForHandoff,
              !(activeSid.map { handedOffSessionIDs.contains($0) } ?? false),
              !didRenewExpiredSession,
              renewSessionTask == nil else {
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
        cancelFailoverTask: Bool = true,
        cancelResolveTask: Bool = true
    ) async -> Bool {
        let activeSid = activeSession?.sessionId
        guard let host,
              let client = activeClient,
              !isDismissing,
              !didTeardown,
              !wasStoppedForHandoff,
              !(activeSid.map { handedOffSessionIDs.contains($0) } ?? false),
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
        if cancelResolveTask {
            resolveTask?.cancel(); resolveTask = nil
        }
        switchSourceTask?.cancel(); switchSourceTask = nil
        if cancelFailoverTask {
            failoverTask?.cancel(); failoverTask = nil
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
            LunaEngineSecurity.unregisterSecret(oldTok)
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

    func stopPriorLaunchArtifacts(for request: PlaybackLaunchRequest, incomingClient: LunaCoreClient?) {
        let priorSession = activeSession
        let priorHandedOverSid = pendingHandedOverSessionId
        let priorResolveId = activeResolveId
        let priorPrepareToken = pendingInflightPrepareToken
        let priorItemId = currentRequest?.itemId
        let priorClient = activeClient ?? incomingClient
        let priorFinalPos = priorSession != nil ? max(0, transport.currentTime) : 0
        let priorFinalDur = priorSession != nil ? max(0, effectiveDurationSeconds) : 0
        let priorCompleted = priorSession != nil && PlaybackSessionPolicy.isPlaybackCompleted(
            positionSeconds: priorFinalPos, durationSeconds: priorFinalDur,
            playbackEnded: didPlaybackEndNaturally,
            chapters: host?.trackController.chapters ?? []
        )
        let priorPrewarmSid = host?.nextEpisodePrewarmer.prewarmedNextEpisodeSessionId
            ?? host?.nextEpisodePrewarmer.prewarmedNextEpisodeSession?.sessionId
        let incomingSessionId = request.preparedSession?.sessionId ?? request.prepareToken

        activeSession = nil
        isResolving = true
        hasFirstFrameReadyForDisplay = false
        isAwaitingDisplaySwitch = false

        guard let priorClient else { return }
        let priorSid: String? = if let sid = priorSession?.sessionId, !sid.isEmpty, sid != incomingSessionId { sid } else { nil }
        let nonEmptyResolveId = priorResolveId.flatMap { $0.isEmpty ? nil : $0 }
        if let priorSid {
            Task.detached(priority: .utility) {
                if let nonEmptyResolveId {
                    try? await priorClient.cancelInflightPlayback(sessionId: priorSid, resolveId: nonEmptyResolveId)
                }
                _ = try? await priorClient.sendHeartbeat(
                    sessionId: priorSid,
                    state: "stopped",
                    positionSeconds: priorFinalPos,
                    durationSeconds: priorFinalDur,
                    completed: priorCompleted ? true : nil
                )
            }
        }
        let remainingResolveId = (priorSid == nil) ? nonEmptyResolveId : nil
        let cancelPrepTok = (priorPrepareToken != request.inflightPrepareToken) ? priorPrepareToken : nil
        if remainingResolveId != nil || cancelPrepTok != nil {
            let cancelSid = (priorHandedOverSid != priorSession?.sessionId && priorHandedOverSid != incomingSessionId)
                ? priorHandedOverSid
                : nil
            Task.detached(priority: .utility) {
                try? await priorClient.cancelInflightPlayback(
                    sessionId: cancelSid,
                    resolveId: remainingResolveId,
                    itemId: priorItemId,
                    prepareToken: cancelPrepTok
                )
            }
        }
        if let priorHandedOverSid,
           !priorHandedOverSid.isEmpty,
           priorHandedOverSid != priorSession?.sessionId,
           priorHandedOverSid != incomingSessionId {
            PlayerResolvePipeline.stopSessionDetached(sessionId: priorHandedOverSid, client: priorClient)
        }
        if let priorPrewarmSid,
           !priorPrewarmSid.isEmpty,
           priorPrewarmSid != priorSession?.sessionId,
           priorPrewarmSid != priorHandedOverSid,
           priorPrewarmSid != incomingSessionId {
            PlayerResolvePipeline.stopSessionDetached(sessionId: priorPrewarmSid, client: priorClient)
        }
    }

    func captureStopSnapshot() -> PendingStopSnapshot {
        let hasActive = activeSession != nil
        let currentSessionId = activeSession?.sessionId ?? pendingHandedOverSessionId
        let rawPrewarmId = host?.nextEpisodePrewarmer.prewarmedNextEpisodeSessionId
            ?? host?.nextEpisodePrewarmer.prewarmedNextEpisodeSession?.sessionId
        let abandonedPrewarmSessionId = (rawPrewarmId?.isEmpty == false && rawPrewarmId != currentSessionId)
            ? rawPrewarmId
            : nil
        let finalPos = hasActive ? max(0, transport.currentTime) : 0
        let finalDur = hasActive ? max(0, effectiveDurationSeconds) : 0
        let isCompleted = hasActive && PlaybackSessionPolicy.isPlaybackCompleted(
            positionSeconds: finalPos, durationSeconds: finalDur,
            playbackEnded: didPlaybackEndNaturally,
            chapters: host?.trackController.chapters ?? []
        )
        let stoppedForHandoff = wasStoppedForHandoff || (currentSessionId.map { handedOffSessionIDs.contains($0) } ?? false)
        let itemId = activeSession?.item.itemId ?? currentRequest?.itemId
        let tmdbId = activeSession?.item.ids.tmdb
            ?? currentRequest?.preparedSession?.item.ids.tmdb
            ?? PlaybackStopReceipt.extractTmdbId(from: itemId)
        return PendingStopSnapshot(
            client: activeClient, sessionId: currentSessionId,
            abandonedPrewarmSessionId: abandonedPrewarmSessionId,
            resolveId: activeResolveId,
            cancelItemId: hasActive ? nil : currentRequest?.itemId,
            cancelPrepareToken: hasActive ? nil : pendingInflightPrepareToken,
            inflightPrepareTask: hasActive ? nil : pendingInflightPrepareTask,
            finalPos: finalPos, finalDur: finalDur, isCompleted: isCompleted,
            didStartPlayback: hasActive,
            itemId: itemId,
            tmdbId: tmdbId,
            mediaType: PlaybackSessionPolicy.inferredMediaType(
                sessionMediaType: activeSession?.item.mediaType,
                requestItemId: currentRequest?.itemId,
                requestSeason: currentRequest?.season, requestEpisode: currentRequest?.episode
            ),
            seasonNumber: activeSession?.item.season ?? currentRequest?.season,
            episodeNumber: activeSession?.item.episode ?? currentRequest?.episode,
            subtitleDelayMs: host?.trackController.subtitleDelayMs ?? 0,
            wasStoppedForHandoff: stoppedForHandoff
        )
    }

    func prepareForDismissal() {
        guard let host, !didTeardown, !isDismissing else { return }
        isDismissing = true
        activeSwitchGeneration &+= 1
        resetFailoverState()
        cancelFirstFrameFallbackWatchdog()
        isSwitchingSource = false
        isReplacingSourceItem = false
        skipDisplaySwitchWaitForContinuousNextEpisode = false
        skipDisplaySwitchWaitForSourceSwitch = false
        releaseOutgoingPictureIfHeld()
        embeddedFontRegistry.clearAndUnregisterAll()
        host.cancelAllSessionTasks()
        host.scrubController.resetScrubStateOnSessionChange()
        host.scrubController.clearServerTrickplayCache()
        pendingStopSnapshot = captureStopSnapshot()
        activeResolveId = nil
        pendingInflightPrepareTask?.cancel(); pendingInflightPrepareTask = nil
        pendingInflightPrepareToken = nil; pendingHandedOverSessionId = nil
        host.cancellables.removeAll()
        host.didBindEnginePublishers = false

        if PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(engineOwnerToken) {
            UIApplication.shared.isIdleTimerDisabled = false
            if PlayerResolvePipeline.shouldPauseEngineOnDismiss(
                engineState: transport.state, playbackPhase: host.qosReporter.playbackPhase
            ) {
                transport.pause()
            }
        }
    }

    func teardownAndStop(
        forceResetDisplayCriteria: Bool = false,
        onComplete: (@MainActor @Sendable () -> Void)? = nil,
        onStopReceipt: (@MainActor @Sendable (PlaybackStopReceipt) -> Void)? = nil
    ) {
        guard let host, !didTeardown else { return }
        didTeardown = true
        activeSwitchGeneration &+= 1
        resetFailoverState()
        cancelFirstFrameFallbackWatchdog()
        isSwitchingSource = false
        isReplacingSourceItem = false
        skipDisplaySwitchWaitForContinuousNextEpisode = false
        skipDisplaySwitchWaitForSourceSwitch = false
        releaseOutgoingPictureIfHeld()
        embeddedFontRegistry.clearAndUnregisterAll()
        host.cancelAllSessionTasks()
        host.scrubController.resetScrubStateOnSessionChange()
        host.scrubController.clearServerTrickplayCache()

        let snapshot = pendingStopSnapshot ?? captureStopSnapshot()
        pendingStopSnapshot = nil; activeResolveId = nil
        pendingHandedOverSessionId = nil; pendingInflightPrepareTask = nil; pendingInflightPrepareToken = nil
        host.cancellables.removeAll()
        host.didBindEnginePublishers = false

        if PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(engineOwnerToken) {
            UIApplication.shared.isIdleTimerDisabled = false
            ArtworkPipeline.shared.exitPlaybackMemoryMode()
            PlayerNowPlayingCoordinator.clear(engine: engine)
            let supportsDV = LunaPlaybackEngine.displayCapabilities.supportsDolbyVision
            // Read before `stop`, which clears the source format.
            let menuVideoFormat = PlayerAudioSessionCoordinator.menuVideoFormatOnPlayerExit(
                outputFormat: host.qosReporter.effectiveOutputVideoFormat,
                sourceFormat: engine.sourceVideoFormat,
                capabilities: LunaPlaybackEngine.displayCapabilities
            )
            let hadMountedVideoRoute = hasFirstFrameReadyForDisplay || (snapshot.sessionId != nil && !isResolving)
            let resetOnExit = forceResetDisplayCriteria || PlayerAudioSessionCoordinator.shouldResetDisplayCriteriaOnPlayerExit(
                menuDisplayMode: comfort.menuDisplayMode,
                videoFormat: host.qosReporter.effectiveOutputVideoFormat,
                isForegroundActive: host.restoreController.isForegroundActive,
                hadMountedVideoRoute: hadMountedVideoRoute,
                supportsDolbyVision: supportsDV
            )
            transport.stop(resetDisplayCriteria: resetOnExit, finalTeardown: true)
            transport.discardSessionCaches(preservePrewarmedSources: false)
            if resetOnExit {
                PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
            } else {
                PlayerAudioSessionCoordinator.shared.applyMenu60HzCriteriaForMode(
                    comfort.menuDisplayMode,
                    outgoingVideoFormat: menuVideoFormat,
                    supportsDolbyVision: supportsDV
                )
                PlayerAudioSessionCoordinator.shared.holdDisplayCriteriaUntilBackground(engine: engine)
            }
        }

        if let tok = registeredStreamToken, tok.count >= 8 {
            LunaEngineSecurity.unregisterSecret(tok)
            registeredStreamToken = nil
        }
        host.nextEpisodePrewarmer.unregisterPrewarmSecretOnTeardown()
        PlayerResolvePipeline.dispatchTeardownNetworkAndReceipt(
            snapshot: snapshot, onComplete: onComplete, onStopReceipt: onStopReceipt
        )
    }
}
