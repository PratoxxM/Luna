import Foundation

extension PlayerSessionController {
    func triggerSourceSwitch(to candidateId: String) {
        guard !isSwitchingSource, activeSession?.selectedCandidate.candidateId != candidateId else { return }
        switchSourceTask?.cancel()
        switchSourceTask = Task { @MainActor [weak self] in await self?.switchSource(to: candidateId) }
    }

    func mountSwitchedSession(
        _ targetSession: TvPlaybackSession,
        client: LunaCoreClient,
        overrideStartPosition: Double?,
        autoplay: Bool = true,
        trackIntent: PlaybackTrackIntent,
        switchGeneration: UInt64,
        resetsSwitchingFlagsOnError: Bool = true,
        outgoingDynamicRange: NextEpisodeDynamicRange? = nil,
        outgoingFrameRate: Double? = nil,
        alreadyStoppedOutgoing: Bool = false,
        maxAutomaticColdStartRetries: Int = ColdStartLoadPolicy.maxAutomaticRetries
    ) async throws {
        guard let host else { return }
        var didCompleteMount = false
        defer {
            if !didCompleteMount, activeSwitchGeneration == switchGeneration {
                isReplacingSourceItem = false
                skipDisplaySwitchWaitForSourceSwitch = false
                if resetsSwitchingFlagsOnError {
                    isSwitchingSource = false
                    isAutomaticFailoverInProgress = false
                }
            }
        }

        cancelFirstFrameFallbackWatchdog()
        try Task.checkCancellation()
        guard !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else {
            throw CancellationError()
        }

        if !alreadyStoppedOutgoing {
            releaseOutgoingPictureIfHeld()
            embeddedFontRegistry.clearAndUnregisterAll()
            host.scrubController.clearServerTrickplayCache()
            isReplacingSourceItem = true
            hasFirstFrameReadyForDisplay = false
            firstFrameFallbackUnlocked = false
            transport.stop(resetDisplayCriteria: false, finalTeardown: false)
            transport.discardSessionCaches(preservePrewarmedSources: true)
            await Task.yield()
            try Task.checkCancellation()
            guard !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else {
                throw CancellationError()
            }
        }

        let forceBaseLayer = (comfort.dualLayerOverride == .forceOff) || (comfort.roomProfileLock == .stua)
        skipDisplaySwitchWaitForSourceSwitch = NextEpisodeDisplayContinuityPolicy.shouldPreserveDisplayModeForSourceSwitch(
            outgoingDynamicRange: outgoingDynamicRange,
            outgoingFrameRate: outgoingFrameRate,
            incomingSession: targetSession,
            forceDolbyVisionBaseLayerOnly: forceBaseLayer
        )
        startupState.resolveHeadline = targetSession.selectedCandidate.displayHeadline
        startupState.resolveStageLabel = "Laster ny utgave…"
        startupState.resolvePercent = 85

        try await mountSessionInEngine(
            targetSession,
            client: client,
            overrideStartPosition: overrideStartPosition,
            autoplay: autoplay,
            trackIntent: trackIntent,
            maxAutomaticColdStartRetries: maxAutomaticColdStartRetries
        )
        if skipDisplaySwitchWaitForSourceSwitch && isAwaitingDisplaySwitch {
            isAwaitingDisplaySwitch = false
        }
        didCompleteMount = true
        isReplacingSourceItem = false
        isSwitchingSource = false
        isAutomaticFailoverInProgress = false
        if engine.hasFirstFrameReadyForDisplay {
            hasFirstFrameReadyForDisplay = true
        }
        armFirstFrameFallbackWatchdog(isSourceSwitch: true)
        evaluateOutgoingPictureRelease()
        if !Task.isCancelled, !isDismissing, !didTeardown {
            host.qosReporter.startHeartbeatLoop()
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.host?.remoteCommandHandler.flushBufferedCommandIfReady(client: self.activeClient)
            }
        }
        scheduleAlternativesPrefetch()
    }

    private struct ManualSwitchPreparation {
        let intent: PlaybackTrackIntent
        let generation: UInt64
        let outgoingDynamicRange: NextEpisodeDynamicRange?
        let outgoingFrameRate: Double?
    }

    private func prepareManualSwitch(
        host: PlayerViewModel,
        stageLabel: String,
        percent: Int,
        targetHeadline: String? = nil
    ) -> ManualSwitchPreparation {
        resolveTask?.cancel(); resolveTask = nil
        activeResolveId = nil
        alternativesPrefetchTask?.cancel(); alternativesPrefetchTask = nil
        host.qosReporter.cancelHeartbeatOnly()
        phaseHeartbeatTask?.cancel()
        phaseHeartbeatTask = nil
        stopStallWatchdog()
        cancelFirstFrameFallbackWatchdog()
        host.trackController.flushPendingAudioDelayCommitIfNeeded()
        let capturedIntent = host.trackController.captureCurrentTrackIntent()
        let forceBaseLayer = (comfort.dualLayerOverride == .forceOff) || (comfort.roomProfileLock == .stua)
        let outgoingRange = host.qosReporter.currentNextEpisodeDynamicRange(
            outgoingSession: activeSession,
            forceBaseLayerOnly: forceBaseLayer
        )
        let outgoingFps = host.qosReporter.sourceVideoFrameRate ?? activeSession?.tracks?.video?.frameRate
        host.trackController.cancelTasks()
        host.scrubController.cancelAllSeekTasks()
        host.scrubController.resetScrubStateOnSessionChange()
        host.scrubController.clearServerTrickplayCache()
        releaseOutgoingPictureIfHeld()
        embeddedFontRegistry.clearAndUnregisterAll()

        skipDisplaySwitchWaitForContinuousNextEpisode = false
        skipDisplaySwitchWaitForSourceSwitch = false
        isSwitchingSource = true
        isReplacingSourceItem = true
        isAutomaticFailoverInProgress = false
        hasFirstFrameReadyForDisplay = false
        firstFrameFallbackUnlocked = false
        activeSwitchGeneration &+= 1
        startupState.resolveStageLabel = stageLabel
        startupState.resolvePercent = percent
        if let targetHeadline, !targetHeadline.isEmpty {
            startupState.resolveHeadline = targetHeadline
        }

        // Explicit teardown before switching avoids competing I/O, sockets & decoder sessions while keeping HDMI mode.
        transport.stop(resetDisplayCriteria: false, finalTeardown: false)
        transport.discardSessionCaches(preservePrewarmedSources: true)
        return ManualSwitchPreparation(
            intent: capturedIntent,
            generation: activeSwitchGeneration,
            outgoingDynamicRange: outgoingRange,
            outgoingFrameRate: outgoingFps
        )
    }

    private func handleManualSwitchError(
        _ error: Error,
        host: PlayerViewModel,
        fallbackSession: TvPlaybackSession? = nil,
        fallbackPosition: Double? = nil,
        fallbackIntent: PlaybackTrackIntent? = nil,
        switchGeneration: UInt64
    ) async {
        if LunaCoreError.isCancellation(error) { return }
        guard !Task.isCancelled, !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else { return }
        if case LunaCoreError.unauthorized = error {
            onUnauthorized?()
            return
        }
        let msg = PlayerResolvePipeline.friendlyEngineFailure(error, engineErrorInfo: engine.errorInfo)
        if let fallbackSession, let client = activeClient, let fallbackIntent {
            do {
                try await mountSwitchedSession(
                    fallbackSession,
                    client: client,
                    overrideStartPosition: fallbackPosition,
                    trackIntent: fallbackIntent,
                    switchGeneration: switchGeneration,
                    alreadyStoppedOutgoing: true
                )
                host.qosReporter.showTransientBanner("Utgavebytte feilet: \(msg)")
                return
            } catch {
                guard !Task.isCancelled, !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else { return }
            }
        }
        fatalError = "Utgavebytte feilet: \(msg)"
    }

    func switchSource(to candidateId: String) async {
        guard let host, let client = activeClient, let session = activeSession else {
            isSwitchingSource = false
            isReplacingSourceItem = false
            isAutomaticFailoverInProgress = false
            return
        }
        let currentPos = max(0, transport.currentTime)
        let targetHeadline = alternatives.first(where: { $0.candidateId == candidateId })?.displayHeadline
        let prep = prepareManualSwitch(
            host: host, stageLabel: "Bytter utgave…", percent: 55, targetHeadline: targetHeadline
        )
        let switchGeneration = prep.generation

        var didEnterMount = false
        defer {
            if !didEnterMount, activeSwitchGeneration == switchGeneration {
                isReplacingSourceItem = false; isSwitchingSource = false
                isAutomaticFailoverInProgress = false; skipDisplaySwitchWaitForSourceSwitch = false
            }
        }

        // Yield main actor so immediate loading UI paints before network & load work.
        await Task.yield()
        do {
            try Task.checkCancellation()
            guard !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else { throw CancellationError() }
            let updatedSession = try await client.switchCandidate(
                sessionId: session.sessionId, candidateId: candidateId, positionSeconds: currentPos
            )
            try Task.checkCancellation()
            guard !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else { throw CancellationError() }
            didEnterMount = true
            try await mountSwitchedSession(
                updatedSession, client: client,
                overrideStartPosition: updatedSession.stream.startPositionSeconds ?? currentPos,
                trackIntent: prep.intent, switchGeneration: switchGeneration,
                outgoingDynamicRange: prep.outgoingDynamicRange, outgoingFrameRate: prep.outgoingFrameRate,
                alreadyStoppedOutgoing: true
            )
            failoverPolicy.reset()
        } catch {
            await handleManualSwitchError(
                error, host: host, fallbackSession: session, fallbackPosition: currentPos,
                fallbackIntent: prep.intent, switchGeneration: switchGeneration
            )
        }
    }

    nonisolated static func isAlreadyMountedSwitchedSession(
        activeSession: TvPlaybackSession?,
        incomingSession: TvPlaybackSession
    ) -> Bool {
        guard let activeSession else { return false }
        return activeSession.sessionId == incomingSession.sessionId
            && activeSession.stream.url == incomingSession.stream.url
            && activeSession.selectedCandidate.candidateId == incomingSession.selectedCandidate.candidateId
    }

    func triggerServerSwitchedSession(
        _ switchedSession: TvPlaybackSession,
        client: LunaCoreClient,
        fallbackPosition: Double
    ) {
        guard !isSwitchingSource, !isResolving, !isDismissing, !didTeardown,
              !Self.isAlreadyMountedSwitchedSession(activeSession: activeSession, incomingSession: switchedSession) else {
            return
        }
        switchSourceTask?.cancel()
        switchSourceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.applyServerSwitchedSession(
                switchedSession,
                client: client,
                fallbackPosition: fallbackPosition
            )
        }
    }

    func applyServerSwitchedSession(
        _ switchedSession: TvPlaybackSession,
        client: LunaCoreClient,
        fallbackPosition: Double
    ) async {
        guard let host, !isSwitchingSource, !isResolving, !isDismissing, !didTeardown,
              !Self.isAlreadyMountedSwitchedSession(activeSession: activeSession, incomingSession: switchedSession) else {
            return
        }
        let priorSession = activeSession
        let prep = prepareManualSwitch(
            host: host, stageLabel: "Bytter utgave valgt fra iPhone…", percent: 65,
            targetHeadline: switchedSession.selectedCandidate.displayHeadline
        )
        let switchGeneration = prep.generation
        var didEnterMount = false
        defer {
            if !didEnterMount, activeSwitchGeneration == switchGeneration {
                isReplacingSourceItem = false
                isSwitchingSource = false
                isAutomaticFailoverInProgress = false
                skipDisplaySwitchWaitForSourceSwitch = false
            }
        }
        await Task.yield()
        do {
            try Task.checkCancellation()
            guard !isDismissing, !didTeardown, activeSwitchGeneration == switchGeneration else {
                throw CancellationError()
            }
            didEnterMount = true
            try await mountSwitchedSession(
                switchedSession, client: client,
                overrideStartPosition: switchedSession.stream.startPositionSeconds ?? fallbackPosition,
                trackIntent: prep.intent, switchGeneration: switchGeneration,
                outgoingDynamicRange: prep.outgoingDynamicRange, outgoingFrameRate: prep.outgoingFrameRate,
                alreadyStoppedOutgoing: true
            )
            failoverPolicy.reset()
        } catch {
            await handleManualSwitchError(
                error, host: host, fallbackSession: priorSession, fallbackPosition: fallbackPosition,
                fallbackIntent: prep.intent, switchGeneration: switchGeneration
            )
        }
    }
}
