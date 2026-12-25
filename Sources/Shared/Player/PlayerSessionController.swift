import Foundation
import Observation
import LunaEngine

/// Owns playback resolution, warm/cold `LunaPlaybackEngine` mount, episode & source switches,
/// curtain watchdog, two-phase dismissal, and `PlaybackStopReceipt` dispatch.
@MainActor
@Observable
final class PlayerSessionController {
    var isResolving: Bool = true
    let startupState = PlayerStartupState()
    var failureKind: PlaybackFailureKind = .generic
    var fatalError: String? {
        didSet {
            if fatalError == nil { failureKind = .generic }
            if fatalError != nil {
                skipDisplaySwitchWaitForContinuousNextEpisode = false
                skipDisplaySwitchWaitForSourceSwitch = false
                stopStallWatchdog()
                isAutomaticFailoverInProgress = false
                cancelFirstFrameFallbackWatchdog()
                releaseOutgoingPictureIfHeld()
            }
        }
    }
    var didPlaybackEndPrematurely: Bool = false
    @ObservationIgnored var lastObservedPosition: (sessionId: String, seconds: Double)?
    var currentRequest: PlaybackLaunchRequest?
    var activeSession: TvPlaybackSession?
    var alternatives: [TvCandidateInfo] = []
    private(set) var alternativesSessionId: String?
    var isLoadingAlternatives: Bool = false
    /// Editions of the current title that failed in this player, marked in «Velg utgave».
    private(set) var failedCandidateIds: Set<String> = []
    var isSwitchingSource: Bool = false
    var isAutomaticFailoverInProgress: Bool = false
    var isReplacingSourceItem: Bool = false
    var isHoldingOutgoingPicture: Bool = false
    var hasFirstFrameReadyForDisplay: Bool = false {
        didSet {
            evaluateOutgoingPictureRelease()
        }
    }
    var isAwaitingDisplaySwitch: Bool = false {
        didSet {
            evaluateOutgoingPictureRelease()
        }
    }
    var firstFrameFallbackUnlocked: Bool = false {
        didSet {
            evaluateOutgoingPictureRelease()
        }
    }

    @ObservationIgnored weak var host: PlayerViewModel?
    @ObservationIgnored let engine: LunaPlaybackEngine
    @ObservationIgnored let comfort: ComfortPreferences
    @ObservationIgnored let transport: any PlayerTransportControlling
    @ObservationIgnored let embeddedFontRegistry = EmbeddedFontRegistry()

    @ObservationIgnored var resolveTask: Task<Void, Never>?
    @ObservationIgnored var firstFrameFallbackTask: Task<Void, Never>?
    @ObservationIgnored var heldStillWatchdogTask: Task<Void, Never>?
    @ObservationIgnored var heldStillWatchdogTimeoutNanoseconds: UInt64?
    @ObservationIgnored var nowPlayingArtworkTask: Task<Void, Never>?
    @ObservationIgnored var switchSourceTask: Task<Void, Never>?
    @ObservationIgnored var alternativesLoadTask: Task<Void, Never>?
    @ObservationIgnored var alternativesLoadingSessionId: String?
    @ObservationIgnored var alternativesPrefetchTask: Task<Void, Never>?
    @ObservationIgnored var registeredStreamToken: String?
    @ObservationIgnored var activeClient: LunaCoreClient?
    @ObservationIgnored var didTeardown: Bool = false
    @ObservationIgnored var engineOwnerToken: UInt64 = 0
    @ObservationIgnored var isDismissing: Bool = false
    @ObservationIgnored var isSpeculativeWarmMountInFlight: Bool = false
    @ObservationIgnored var pendingStopSnapshot: PendingStopSnapshot?
    @ObservationIgnored var pendingHandedOverSessionId: String?
    @ObservationIgnored var pendingInflightPrepareTask: Task<TvPrepareResponse?, Never>?
    @ObservationIgnored var pendingInflightPrepareToken: String?
    @ObservationIgnored var activeResolveId: String?
    @ObservationIgnored private var outgoingPictureHoldGeneration: UInt64 = 0
    @ObservationIgnored private var inFlightOutgoingPictureHoldCount: Int = 0
    @ObservationIgnored private var hasUnclaimedTransportHold: Bool = false
    @ObservationIgnored var activeSwitchGeneration: UInt64 = 0
    @ObservationIgnored var skipDisplaySwitchWaitForContinuousNextEpisode: Bool = false
    @ObservationIgnored var skipDisplaySwitchWaitForSourceSwitch: Bool = false
    @ObservationIgnored var coldStartTimeoutOverrideNanoseconds: UInt64?
    @ObservationIgnored var coldStartRetryBackoffOverrideNanoseconds: UInt64?
    @ObservationIgnored var failoverPolicy = PlaybackFailoverPolicy()
    @ObservationIgnored var stallWatchdogTask: Task<Void, Never>?
    @ObservationIgnored var failoverTask: Task<Void, Never>?
    @ObservationIgnored var renewSessionTask: Task<Void, Never>?
    @ObservationIgnored var phaseHeartbeatTask: Task<Void, Never>?
    @ObservationIgnored var onUnauthorized: (() -> Void)?
    @ObservationIgnored var onServerUnreachable: (@MainActor () async -> LunaCoreClient?)?
    @ObservationIgnored var didRenewExpiredSession: Bool = false
    @ObservationIgnored var wasStoppedForHandoff: Bool = false
    @ObservationIgnored var handedOffSessionIDs: Set<String> = []

    func markStoppedForHandoff(sessionId: String? = nil) {
        wasStoppedForHandoff = true
        if let sid = sessionId?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
            handedOffSessionIDs.insert(sid)
        }
        if let activeSid = activeSession?.sessionId, !activeSid.isEmpty {
            handedOffSessionIDs.insert(activeSid)
        }
        if let pendingSid = pendingHandedOverSessionId, !pendingSid.isEmpty {
            handedOffSessionIDs.insert(pendingSid)
        }
        renewSessionTask?.cancel(); renewSessionTask = nil
        failoverTask?.cancel(); failoverTask = nil
        host?.qosReporter.cancelHeartbeatOnly()
    }

    init(
        engine: LunaPlaybackEngine,
        comfort: ComfortPreferences,
        transport: any PlayerTransportControlling
    ) {
        self.engine = engine
        self.comfort = comfort
        self.transport = transport
    }

    func markCandidateFailed(_ candidateId: String?) {
        guard let candidateId, !candidateId.isEmpty else { return }
        failedCandidateIds.insert(candidateId)
    }

    /// Marks belong to one title, and an observed position to one launch.
    func resetFailureMemory(nextItemId: String) {
        if currentRequest?.itemId != nextItemId, !failedCandidateIds.isEmpty { failedCandidateIds = [] }
        lastObservedPosition = nil
    }

    /// An edition that plays after all loses its mark.
    func clearFailedMark(_ candidateId: String?) {
        guard let candidateId, failedCandidateIds.contains(candidateId) else { return }
        failedCandidateIds.remove(candidateId)
    }

    func bindHost(_ host: PlayerViewModel) { self.host = host }
    func markAlternativesLoaded(forSessionId sessionId: String) { alternativesSessionId = sessionId }
    func clearAlternativesState() {
        alternatives = []
        alternativesSessionId = nil
    }
    var isTeardownCompleted: Bool { didTeardown }

    private var effectiveIsAwaitingDisplaySwitch: Bool {
        (skipDisplaySwitchWaitForContinuousNextEpisode || skipDisplaySwitchWaitForSourceSwitch)
            ? false
            : isAwaitingDisplaySwitch
    }

    var isPictureReadyForReveal: Bool {
        PlaybackCurtainWatchdog.isPictureReadyForReveal(
            hasFatalError: fatalError != nil,
            isSwitchingSource: isSwitchingSource,
            isResolving: isResolving,
            isRestoringFromBackground: host?.restoreController.isRestoringFromBackground ?? false,
            needsForegroundVideoRestore: transport.needsForegroundVideoRestore,
            firstFrameFallbackUnlocked: firstFrameFallbackUnlocked,
            hasFirstFrameReadyForDisplay: hasFirstFrameReadyForDisplay,
            isAwaitingDisplaySwitch: effectiveIsAwaitingDisplaySwitch,
            isReplacingSourceItem: isReplacingSourceItem,
            isHoldingOutgoingPicture: isHoldingOutgoingPicture
        )
    }

    func attachStillView(_ view: LunaStillView?) {
        if view == nil {
            releaseOutgoingPictureIfHeld()
        }
        transport.attachStillView(view)
    }

    func detachStillView() {
        releaseOutgoingPictureIfHeld()
        transport.attachStillView(nil)
    }

    func cancelFirstFrameFallbackWatchdog() {
        firstFrameFallbackTask?.cancel()
        firstFrameFallbackTask = nil
    }

    func cancelHeldStillWatchdog() {
        heldStillWatchdogTask?.cancel()
        heldStillWatchdogTask = nil
    }

    func armHeldStillWatchdog() {
        cancelHeldStillWatchdog()
        guard !isDismissing, !didTeardown, isHoldingOutgoingPicture else { return }
        let token = outgoingPictureHoldGeneration
        let sleepNs = heldStillWatchdogTimeoutNanoseconds
            ?? UInt64((PlaybackCurtainWatchdog.heldStillFallbackTimeoutSeconds * 1_000_000_000).rounded())
        heldStillWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: sleepNs)
            guard !Task.isCancelled,
                  let self,
                  !self.isDismissing,
                  !self.didTeardown,
                  self.isHoldingOutgoingPicture,
                  token == self.outgoingPictureHoldGeneration else {
                return
            }
            self.releaseOutgoingPictureIfHeld()
        }
    }

    func beginOutgoingPictureHold() async -> UInt64? {
        releaseOutgoingPictureIfHeld()
        outgoingPictureHoldGeneration &+= 1
        let token = outgoingPictureHoldGeneration
        inFlightOutgoingPictureHoldCount += 1
        let held: Bool
        do {
            defer { inFlightOutgoingPictureHoldCount -= 1 }
            held = await transport.holdOutgoingPicture()
        }
        guard held else {
            if hasUnclaimedTransportHold && !isHoldingOutgoingPicture && inFlightOutgoingPictureHoldCount == 0 {
                hasUnclaimedTransportHold = false
                transport.releaseOutgoingPicture()
            }
            return nil
        }
        guard !Task.isCancelled, !isDismissing, !didTeardown, token == outgoingPictureHoldGeneration else {
            hasUnclaimedTransportHold = true
            if !isHoldingOutgoingPicture && inFlightOutgoingPictureHoldCount == 0 {
                hasUnclaimedTransportHold = false
                transport.releaseOutgoingPicture()
            }
            return nil
        }
        isHoldingOutgoingPicture = true
        hasUnclaimedTransportHold = false
        armHeldStillWatchdog()
        return token
    }

    func releaseOutgoingPicture(ifMatching token: UInt64?) {
        guard let token, token == outgoingPictureHoldGeneration else { return }
        releaseOutgoingPictureIfHeld()
    }

    func releaseOutgoingPictureIfHeld() {
        cancelHeldStillWatchdog()
        outgoingPictureHoldGeneration &+= 1
        let shouldRelease = isHoldingOutgoingPicture || (hasUnclaimedTransportHold && inFlightOutgoingPictureHoldCount == 0)
        isHoldingOutgoingPicture = false
        if shouldRelease {
            hasUnclaimedTransportHold = false
            transport.releaseOutgoingPicture()
        }
    }

    func evaluateOutgoingPictureRelease() {
        let awaitingDisplaySwitch = effectiveIsAwaitingDisplaySwitch
        if hasFirstFrameReadyForDisplay && !awaitingDisplaySwitch && !isReplacingSourceItem {
            cancelFirstFrameFallbackWatchdog()
        }
        let transitionRevealed = !isResolving && !isReplacingSourceItem && !isSwitchingSource &&
            (firstFrameFallbackUnlocked || (hasFirstFrameReadyForDisplay && !awaitingDisplaySwitch))
        if (skipDisplaySwitchWaitForContinuousNextEpisode || skipDisplaySwitchWaitForSourceSwitch) &&
            (transitionRevealed || (host?.restoreController.isRestoringFromBackground == true) || fatalError != nil) {
            skipDisplaySwitchWaitForContinuousNextEpisode = false
            skipDisplaySwitchWaitForSourceSwitch = false
            if transitionRevealed && isAwaitingDisplaySwitch {
                isAwaitingDisplaySwitch = false
            }
        }
        guard isHoldingOutgoingPicture else { return }
        if fatalError != nil || awaitingDisplaySwitch {
            releaseOutgoingPictureIfHeld()
            return
        }
        guard !isReplacingSourceItem else { return }
        if firstFrameFallbackUnlocked || (hasFirstFrameReadyForDisplay && !awaitingDisplaySwitch) {
            releaseOutgoingPictureIfHeld()
        }
    }

    var effectiveDurationSeconds: Double {
        let dur = host?.trackController.durationSeconds ?? 0
        if dur > 0 { return dur }
        return activeSession?.stream.declaredDurationSeconds ?? activeSession?.item.runtimeSeconds ?? 0
    }

    func configurePreviewPlayback(
        request: PlaybackLaunchRequest,
        session: TvPlaybackSession,
        client: LunaCoreClient?,
        audioOptions: [PlayerDrawerAudioOption],
        subtitleOptions: [PlayerDrawerSubtitleOption],
        candidates: [TvCandidateInfo]
    ) {
        guard let host else { return }
        host.bindEnginePublishersIfNeeded()
        currentRequest = request
        activeSession = session
        activeClient = client
        fatalError = nil
        isResolving = false
        hasFirstFrameReadyForDisplay = true
        isAwaitingDisplaySwitch = false
        firstFrameFallbackUnlocked = true
        host.restoreController.isRestoringFromBackground = false
        host.qosReporter.configurePreviewStats(playbackPhase: .paused)
        let declared = session.stream.declaredDurationSeconds ?? session.item.runtimeSeconds ?? 6180
        host.trackController.durationSeconds = declared
        host.scrubController.previewPlayheadOverrideSeconds = request.startPositionSeconds ?? session.stream.startPositionSeconds ?? 1122
        host.trackController.previewAudioOptions = audioOptions
        host.trackController.previewSubtitleOptions = subtitleOptions
        host.trackController.activeAudioTrackIndex = audioOptions.first?.id
        let partitionedSubtitles = PlayerDrawerSubtitleOption.partitionedForQuickPanel(subtitleOptions)
        host.trackController.activeSubtitleTrackIndex = partitionedSubtitles.pinned.first?.id
            ?? partitionedSubtitles.others.first?.id
            ?? subtitleOptions.first?.id
        alternatives = candidates
        alternativesSessionId = session.sessionId
        host.trackController.chapters = PlaybackChapter.mergeRaw(
            probeChapters: session.chapters ?? [],
            engineChapters: [],
            mediaDuration: declared
        )
    }

    func start(request: PlaybackLaunchRequest, client: LunaCoreClient?) {
        guard let host else { return }
        host.bindEnginePublishersIfNeeded()
        PlayerAudioSessionCoordinator.shared.sampleMenuRefreshRateIfIdle(hasActivePlayback: false)
        engineOwnerToken = PlayerAudioSessionCoordinator.shared.claimEngineOwnership()
        let incomingSessionId = request.preparedSession?.sessionId ?? request.prepareToken
        stopPriorLaunchArtifacts(for: request, incomingClient: client)

        resolveTask?.cancel(); resolveTask = nil
        switchSourceTask?.cancel(); switchSourceTask = nil
        renewSessionTask?.cancel(); renewSessionTask = nil
        phaseHeartbeatTask?.cancel(); phaseHeartbeatTask = nil
        alternativesLoadTask?.cancel(); alternativesLoadTask = nil
        alternativesLoadingSessionId = nil
        alternativesPrefetchTask?.cancel(); alternativesPrefetchTask = nil
        isLoadingAlternatives = false
        alternatives = []
        alternativesSessionId = nil
        resetFailureMemory(nextItemId: request.itemId)
        nowPlayingArtworkTask?.cancel(); nowPlayingArtworkTask = nil

        host.qosReporter.cancelTasks()
        host.nextEpisodePrewarmer.unregisterPrewarmSecretOnTeardown(
            discardPrewarmedBytes: request.preparedSession == nil && request.prepareToken == nil
        )
        host.remoteCommandHandler.cancelTasks()
        host.remoteCommandHandler.resetDeduplicator()
        host.scrubController.cancelTasks()
        host.scrubController.resetScrubStateOnSessionChange()
        host.restoreController.resetTransientTransitionState()
        host.trackController.resetForNewLaunch(itemId: request.itemId)
        host.restoreController.lastForegroundPlaybackWasPlaying = false
        activeSwitchGeneration &+= 1
        didRenewExpiredSession = false
        resetFailoverState()
        cancelFirstFrameFallbackWatchdog()
        isSwitchingSource = false
        isReplacingSourceItem = false
        skipDisplaySwitchWaitForContinuousNextEpisode = false
        skipDisplaySwitchWaitForSourceSwitch = false
        releaseOutgoingPictureIfHeld()
        embeddedFontRegistry.clearAndUnregisterAll()
        host.scrubController.clearServerTrickplayCache()
        isDismissing = false
        pendingStopSnapshot = nil
        activeResolveId = nil
        pendingInflightPrepareTask?.cancel()
        pendingInflightPrepareTask = request.inflightPrepareTask
        pendingInflightPrepareToken = request.inflightPrepareToken
        pendingHandedOverSessionId = incomingSessionId
        let incomingTok: String? = if let tok = request.preparedSession?.streamToken, tok.count >= 8 { tok } else { nil }
        if let oldTok = registeredStreamToken, oldTok.count >= 8, oldTok != incomingTok {
            LunaEngineSecurity.unregisterSecret(oldTok)
        }
        if let incomingTok {
            if !request.preparedStreamSecretRegistered && registeredStreamToken != incomingTok {
                _ = LunaEngineSecurity.registerSecret(incomingTok)
            }
            registeredStreamToken = incomingTok
        } else {
            registeredStreamToken = nil
        }
        didTeardown = false
        wasStoppedForHandoff = false
        fatalError = nil
        firstFrameFallbackUnlocked = false
        host.qosReporter.resetTelemetryForSession()
        currentRequest = request
        guard let client else {
            pendingInflightPrepareTask?.cancel()
            pendingInflightPrepareTask = nil
            pendingInflightPrepareToken = nil
            pendingHandedOverSessionId = nil
            activeClient = nil
            if let incomingTok, !request.preparedStreamSecretRegistered {
                LunaEngineSecurity.unregisterSecret(incomingTok)
            }
            if incomingTok != nil {
                registeredStreamToken = nil
            }
            fatalError = "Mangler tilkobling til LunaCore."
            isResolving = false
            return
        }
        activeClient = client
        resolveTask = Task { @MainActor [weak self] in
            await self?.runResolveAndLoad(request: request, client: client)
        }
    }

    func mountSessionInEngine(
        _ session: TvPlaybackSession,
        client: LunaCoreClient,
        overrideStartPosition: Double?,
        autoplay: Bool = true,
        trackIntent: PlaybackTrackIntent? = nil,
        maxAutomaticColdStartRetries: Int = ColdStartLoadPolicy.maxAutomaticRetries
    ) async throws {
        guard let host, let streamURL = client.buildAbsoluteURL(session.stream.url) else {
            throw LunaCoreError.invalidURL(session.stream.url)
        }
        if !isSpeculativeWarmMountInFlight {
            skipDisplaySwitchWaitForContinuousNextEpisode = false
        }
        PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
        host.scrubController.cancelAllSeekTasks()
        try Task.checkCancellation()

        let previousToken = registeredStreamToken
        if session.streamToken.count >= 8, session.streamToken != previousToken {
            _ = LunaEngineSecurity.registerSecret(session.streamToken)
        }

        let initialAudioDelayMs = host.trackController.prepareForEngineMount()
        let initialWirelessRoute = host.trackController.isWirelessAudioRouteActive
        let initialBinauralRoute = host.trackController.isBinauralAudioRouteActive
        let preferNorwegian = host.trackController.preferenceStore.preferNorwegianAudio(forItemId: session.item.itemId)
        host.trackController.preferNorwegianAudio = preferNorwegian

        let built = PlayerEngineConfigurator.buildLoadOptions(
            session: session, client: client, comfort: comfort,
            audioEnhancement: host.trackController.audioEnhancement,
            audioDelaySeconds: host.trackController.effectiveAudioDelaySecondsForActiveRoute(),
            autoplay: autoplay, suppressInitialSubtitleSelection: trackIntent != nil,
            preferNorwegianAudio: preferNorwegian,
            binauralAudioActive: host.trackController.isBinauralAudioRouteActive
        )
        let preferredAudioStreamIndex = OriginalLanguageTrackSelector.selectPreloadAudioStreamIndex(
            in: session.tracks,
            originalLanguage: session.item.originalLanguage,
            preferNorwegianAudio: preferNorwegian,
            effectiveSpeakerLayout: built.effectiveSpeakerLayout,
            trackIntent: trackIntent
        )
        let startPos = overrideStartPosition ?? session.stream.startPositionSeconds ?? 0
        let isFastLocalTier = PlaybackPrewarmBudgetPolicy.isFastLocalTier(
            source: session.selectedCandidate.source,
            tier: session.selectedCandidate.tier
        )
        do {
            try await PlayerColdStartLoader.loadWithRecovery(
                transport: transport,
                engine: engine,
                startupState: startupState,
                url: streamURL,
                startPosition: startPos > 0.5 ? startPos : nil,
                options: built.configuration,
                audioSourceStreamIndex: preferredAudioStreamIndex,
                isFastLocalTier: isFastLocalTier,
                isClosing: { [weak self] in
                    guard let self else { return true }
                    return self.isDismissing || self.didTeardown
                },
                maxAutomaticRetries: maxAutomaticColdStartRetries,
                timeoutOverrideNanoseconds: coldStartTimeoutOverrideNanoseconds,
                retryBackoffOverrideNanoseconds: coldStartRetryBackoffOverrideNanoseconds
            )
            try Task.checkCancellation()
            guard !didTeardown, !isDismissing else { throw CancellationError() }
        } catch {
            if session.streamToken.count >= 8, session.streamToken != previousToken {
                LunaEngineSecurity.unregisterSecret(session.streamToken)
            }
            throw error
        }

        activeSession = session
        pendingHandedOverSessionId = nil
        pendingInflightPrepareTask = nil
        host.qosReporter.resetTelemetryForSession(
            currentPhase: transport.playbackPhase,
            preserveLastReportedServerState: true
        )
        host.qosReporter.seedServerSubtitleDelayMs(session.subtitleDelayMs)
        host.qosReporter.lastReportedServerState = autoplay ? "playing" : "paused"
        registeredStreamToken = session.streamToken.count >= 8 ? session.streamToken : previousToken
        startupState.resolveHeadline = session.selectedCandidate.displayHeadline
        if let prev = previousToken, prev.count >= 8, prev != session.streamToken {
            LunaEngineSecurity.unregisterSecret(prev)
        }
        host.trackController.completeEngineMount(
            session: session, initialAudioDelayMs: initialAudioDelayMs,
            initialWirelessRoute: initialWirelessRoute, initialBinauralRoute: initialBinauralRoute,
            trackIntent: trackIntent
        )
        PlayerNowPlayingCoordinator.publish(session: session, client: client, viewModel: host)
    }

    func armFirstFrameFallbackWatchdog(
        timeoutNanoseconds: UInt64? = nil,
        isSourceSwitch: Bool = false
    ) {
        cancelFirstFrameFallbackWatchdog()
        guard !isReplacingSourceItem, !isDismissing, !didTeardown else { return }
        let effectiveSeconds = PlaybackCurtainWatchdog.effectiveFallbackTimeoutSeconds(
            isHoldingOutgoingPicture: isHoldingOutgoingPicture,
            heldPictureFrameWaitSeconds: transport.heldPictureFrameWaitSeconds,
            isSwitchingSource: isSourceSwitch
        )
        let sleepNs = timeoutNanoseconds ?? UInt64((effectiveSeconds * 1_000_000_000).rounded())
        firstFrameFallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: sleepNs)
            guard !Task.isCancelled,
                  let self,
                  !self.isReplacingSourceItem,
                  !self.isDismissing,
                  !self.didTeardown else {
                return
            }
            if !self.isPictureReadyForReveal || self.isHoldingOutgoingPicture {
                self.firstFrameFallbackUnlocked = true
                self.releaseOutgoingPictureIfHeld()
            }
        }
    }

    func cancelSessionTasks() {
        resolveTask?.cancel(); resolveTask = nil
        switchSourceTask?.cancel(); switchSourceTask = nil
        renewSessionTask?.cancel(); renewSessionTask = nil
        phaseHeartbeatTask?.cancel(); phaseHeartbeatTask = nil
        alternativesLoadTask?.cancel(); alternativesLoadTask = nil
        alternativesLoadingSessionId = nil
        alternativesPrefetchTask?.cancel(); alternativesPrefetchTask = nil
        isLoadingAlternatives = false
        cancelFirstFrameFallbackWatchdog()
        cancelHeldStillWatchdog()
        nowPlayingArtworkTask?.cancel(); nowPlayingArtworkTask = nil
        failoverTask?.cancel(); failoverTask = nil
        stopStallWatchdog()
    }
}
