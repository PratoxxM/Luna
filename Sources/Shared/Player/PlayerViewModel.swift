import Foundation
import Observation
import SwiftUI
import Combine
import LunaEngine

@MainActor
@Observable
final class PlayerViewModel {
    nonisolated static let audioDelayDebounceNs: UInt64 = 220_000_000
    nonisolated static let relativeSeekDebounceNs: UInt64 = 150_000_000

    let engine: LunaPlaybackEngine
    let comfort: ComfortPreferences
    let transport: any PlayerTransportControlling

    let sessionController: PlayerSessionController
    let trackController: PlayerTrackController
    let scrubController: PlayerScrubController
    let restoreController: PlayerRestoreController
    let qosReporter: PlayerQoSReporter
    let remoteCommandHandler: PlayerRemoteCommandHandler
    let nextEpisodePrewarmer: PlayerNextEpisodePrewarmer
    let sleepTimer = PlayerSleepTimerController()

    @ObservationIgnored var cancellables = Set<AnyCancellable>()
    @ObservationIgnored var didBindEnginePublishers: Bool = false

    init(
        engine: LunaPlaybackEngine,
        comfort: ComfortPreferences,
        transport: (any PlayerTransportControlling)? = nil,
        preferenceStore: PlaybackPreferenceStore = PlaybackPreferenceStore(),
        streamPrewarmer: any NextEpisodeStreamPrewarming = LunaNextEpisodeStreamPrewarmer(),
        bindOnInit: Bool = true
    ) {
        let resolvedTransport = transport ?? LunaEngineTransport(engine: engine)
        self.engine = engine
        self.comfort = comfort
        self.transport = resolvedTransport

        self.sessionController = PlayerSessionController(
            engine: engine, comfort: comfort, transport: resolvedTransport
        )
        self.trackController = PlayerTrackController(
            engine: engine, comfort: comfort, transport: resolvedTransport, preferenceStore: preferenceStore
        )
        self.scrubController = PlayerScrubController(
            engine: engine, transport: resolvedTransport
        )
        self.restoreController = PlayerRestoreController(
            comfort: comfort, transport: resolvedTransport
        )
        self.qosReporter = PlayerQoSReporter(
            comfort: comfort, transport: resolvedTransport
        )
        self.remoteCommandHandler = PlayerRemoteCommandHandler(
            transport: resolvedTransport
        )
        self.nextEpisodePrewarmer = PlayerNextEpisodePrewarmer(
            streamPrewarmer: streamPrewarmer
        )

        self.sessionController.bindHost(self)
        self.trackController.bindHost(self)
        self.scrubController.bindHost(self)
        self.restoreController.bindHost(self)
        self.qosReporter.bindHost(self)
        self.remoteCommandHandler.bindHost(self)
        self.nextEpisodePrewarmer.bindHost(self)
        self.sleepTimer.host = self

        if bindOnInit { bindEnginePublishersIfNeeded() }
    }

    func bindEnginePublishersIfNeeded() {
        guard !didBindEnginePublishers else { return }
        didBindEnginePublishers = true
        bindEnginePublishers()
    }

    // MARK: - Session Controller Forwarders

    var isResolving: Bool { get { sessionController.isResolving } set { sessionController.isResolving = newValue } }
    var startupState: PlayerStartupState { sessionController.startupState }
    var failureKind: PlaybackFailureKind { sessionController.failureKind }
    var failedCandidateIds: Set<String> { sessionController.failedCandidateIds }
    var fatalError: String? { get { sessionController.fatalError } set { sessionController.fatalError = newValue } }
    var currentRequest: PlaybackLaunchRequest? { get { sessionController.currentRequest } set { sessionController.currentRequest = newValue } }
    var activeSession: TvPlaybackSession? { get { sessionController.activeSession } set { sessionController.activeSession = newValue } }
    var alternatives: [TvCandidateInfo] { get { sessionController.alternatives } set { sessionController.alternatives = newValue } }
    var alternativesSessionId: String? { sessionController.alternativesSessionId }
    var isLoadingAlternatives: Bool { get { sessionController.isLoadingAlternatives } set { sessionController.isLoadingAlternatives = newValue } }
    var isSwitchingSource: Bool { get { sessionController.isSwitchingSource } set { sessionController.isSwitchingSource = newValue } }
    var isAutomaticFailoverInProgress: Bool { sessionController.isAutomaticFailoverInProgress }
    var hasFirstFrameReadyForDisplay: Bool { get { sessionController.hasFirstFrameReadyForDisplay } set { sessionController.hasFirstFrameReadyForDisplay = newValue } }
    var isAwaitingDisplaySwitch: Bool { get { sessionController.isAwaitingDisplaySwitch } set { sessionController.isAwaitingDisplaySwitch = newValue } }
    var activeClient: LunaCoreClient? { get { sessionController.activeClient } set { sessionController.activeClient = newValue } }
    var isPictureReadyForReveal: Bool { sessionController.isPictureReadyForReveal }
    var isItemTransitionInFlight: Bool {
        sessionController.isResolving ||
            sessionController.isReplacingSourceItem ||
            sessionController.isHoldingOutgoingPicture
    }
    var effectiveDurationSeconds: Double { sessionController.effectiveDurationSeconds }
    var onUnauthorized: (() -> Void)? { get { sessionController.onUnauthorized } set { sessionController.onUnauthorized = newValue } }
    var onServerUnreachable: (@MainActor () async -> LunaCoreClient?)? { get { sessionController.onServerUnreachable } set { sessionController.onServerUnreachable = newValue } }

    func configurePreviewPlayback(
        request: PlaybackLaunchRequest, session: TvPlaybackSession, client: LunaCoreClient?,
        audioOptions: [PlayerDrawerAudioOption] = PreviewMockFixtures.previewAudioOptions,
        subtitleOptions: [PlayerDrawerSubtitleOption] = PreviewMockFixtures.previewSubtitleOptions,
        candidates: [TvCandidateInfo] = PreviewMockFixtures.previewCandidates
    ) {
        sessionController.configurePreviewPlayback(
            request: request, session: session, client: client,
            audioOptions: audioOptions, subtitleOptions: subtitleOptions, candidates: candidates
        )
    }
    func start(request: PlaybackLaunchRequest, client: LunaCoreClient?) { sessionController.start(request: request, client: client) }
    func playNextEpisode(_ next: TvNextEpisodeSummary) { sessionController.playNextEpisode(next) }
    var didPlaybackEndPrematurely: Bool { sessionController.didPlaybackEndPrematurely }
    func loadAlternatives(forceRefresh: Bool = false) async {
        await sessionController.loadAlternatives(forceRefresh: forceRefresh)
    }
    func triggerSourceSwitch(to candidateId: String) { sessionController.triggerSourceSwitch(to: candidateId) }
    func prepareForDismissal() { sessionController.prepareForDismissal() }
    func teardownAndStop(
        forceResetDisplayCriteria: Bool = false,
        onComplete: (@MainActor @Sendable () -> Void)? = nil,
        onStopReceipt: (@MainActor @Sendable (PlaybackStopReceipt) -> Void)? = nil
    ) {
        sessionController.teardownAndStop(
            forceResetDisplayCriteria: forceResetDisplayCriteria,
            onComplete: onComplete,
            onStopReceipt: onStopReceipt
        )
    }

    // MARK: - Track Controller Forwarders

    var durationSeconds: Double { get { trackController.durationSeconds } set { trackController.durationSeconds = newValue } }
    var activeAudioTrackIndex: Int? { get { trackController.activeAudioTrackIndex } set { trackController.activeAudioTrackIndex = newValue } }
    var audioDelayMs: Int { get { trackController.audioDelayMs } set { trackController.audioDelayMs = newValue } }
    var audioEnhancement: AudioEnhancementMode { get { trackController.audioEnhancement } set { trackController.audioEnhancement = newValue } }
    var activeSubtitleTrackIndex: Int? { get { trackController.activeSubtitleTrackIndex } set { trackController.activeSubtitleTrackIndex = newValue } }
    var subtitleDelaySeconds: Double { trackController.subtitleDelaySeconds }
    var chapters: [PlaybackChapter] { get { trackController.chapters } set { trackController.chapters = newValue } }

    func flushPendingAudioDelayCommitIfNeeded() { trackController.flushPendingAudioDelayCommitIfNeeded() }
    func switchToHDR10BaseLayer() { trackController.switchToHDR10BaseLayer() }

    // MARK: - Scrub Controller Forwarders

    var previewPlayheadOverrideSeconds: Double? { get { scrubController.previewPlayheadOverrideSeconds } set { scrubController.previewPlayheadOverrideSeconds = newValue } }
    var coalescedSeekDelta: Double { get { scrubController.coalescedSeekDelta } set { scrubController.coalescedSeekDelta = newValue } }
    var coalescedSeekPreviewTarget: Double? { get { scrubController.coalescedSeekPreviewTarget } set { scrubController.coalescedSeekPreviewTarget = newValue } }
    var activeSeekTargetSeconds: Double? { scrubController.activeSeekTargetSeconds }
    var seekGeneration: UInt64 { scrubController.seekGeneration }
    var isScrubbing: Bool { get { scrubController.isScrubbing } set { scrubController.isScrubbing = newValue } }
    var scrubState: PlayerScrubState { scrubController.scrubState }
    var scrubCommitTask: Task<Void, Never>? { scrubController.scrubCommitTask }

    func beginTouchScrub() { scrubController.beginTouchScrub() }
    func configurePreviewScrub(originSeconds: Double = 1122, targetSeconds: Double = 2145, previewImage: CGImage?) {
        scrubController.configurePreviewScrub(originSeconds: originSeconds, targetSeconds: targetSeconds, previewImage: previewImage)
    }
    func updateTouchScrub(deltaSeconds: Double) { scrubController.updateTouchScrub(deltaSeconds: deltaSeconds) }
    func stepTouchScrub(by deltaSeconds: Double) { scrubController.stepTouchScrub(by: deltaSeconds) }
    func beginRingHoldScrub(direction: Int) { scrubController.beginRingHoldScrub(direction: direction) }
    func endRingHoldScrub(cancelled: Bool = false) { scrubController.endRingHoldScrub(cancelled: cancelled) }
    func commitTouchScrub() { scrubController.commitTouchScrub() }
    func commitTouchScrubPaused() { scrubController.commitTouchScrubPaused() }
    func cancelTouchScrub() { scrubController.cancelTouchScrub() }
    func coalesceRelativeSeek(delta: Double) { scrubController.coalesceRelativeSeek(delta: delta) }
    func seekToChapter(_ chapter: PlaybackChapter) { scrubController.seekToChapter(chapter) }
    func seekToPosition(_ rawTargetSeconds: Double, exact: Bool = true) { scrubController.seekToPosition(rawTargetSeconds, exact: exact) }

    // MARK: - Restore & QoS Forwarders

    var isRestoringFromBackground: Bool { get { restoreController.isRestoringFromBackground } set { restoreController.isRestoringFromBackground = newValue } }
    var playbackPhase: LunaPlaybackPhase { get { qosReporter.playbackPhase } set { qosReporter.playbackPhase = newValue } }
    var videoFormat: LunaVideoFormat { get { qosReporter.effectiveOutputVideoFormat } set { qosReporter.videoFormat = newValue } }
    var remoteCommandToastMessage: String? { remoteCommandHandler.remoteCommandToastMessage }

    func updateInitialScenePhase(_ phase: ScenePhase) { restoreController.updateInitialScenePhase(phase) }
    func handleScenePhaseChange(_ phase: ScenePhase) { restoreController.handleScenePhaseChange(phase) }
    func togglePlayPause() { restoreController.togglePlayPause() }

    @discardableResult
    func handleDeviceSocketEvent(_ event: TvDeviceSocketEvent, alreadyClaimed: Bool = false) -> Bool {
        switch event {
        case .playbackCommand(let sessionId, let commandId, let command, _):
            switch remoteCommandHandler.evaluateSocketCommand(command, expectedSessionId: sessionId) {
            case .ignore:
                return false
            case .deferUntilMounted:
                remoteCommandHandler.bufferSocketCommand(command, commandId: commandId, sessionId: sessionId)
                return false
            case .executeNow:
                let pos = max(0, transport.currentTime)
                let client = activeClient
                if command.type == "stop_for_handoff" {
                    sessionController.markStoppedForHandoff(sessionId: sessionId)
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.remoteCommandHandler.handleRemoteCommand(
                        command,
                        expectedSessionId: sessionId,
                        client: client,
                        currentPosition: pos,
                        alreadyClaimed: alreadyClaimed
                    )
                }
                return true
            }
        case .prewarmReady(let sessionId, let parentSessionId, _, let prewarmInfo, _):
            guard let client = activeClient else { return false }
            nextEpisodePrewarmer.handlePrewarmReadyEvent(
                parentSessionId: parentSessionId ?? sessionId,
                prewarmInfo: prewarmInfo,
                client: client
            )
            return true
        case .subtitlesAttached(let sessionId, let externalSubtitles, _):
            trackController.attachLateExternalSubtitles(
                sessionId: sessionId,
                externalSubtitles: externalSubtitles
            )
            return true
        case .hello, .pong, .profileUpdated, .commandAcked, .contentInvalidated, .unknown:
            return false
        }
    }

    func cancelAllSessionTasks() {
        restoreController.cancelTasks()
        scrubController.cancelTasks()
        trackController.cancelTasks()
        sessionController.cancelSessionTasks()
        qosReporter.cancelTasks()
        remoteCommandHandler.cancelTasks()
        nextEpisodePrewarmer.cancelTasks()
        sleepTimer.cancelTasks()
    }

    // MARK: - Static Restore Helpers

    nonisolated static func isActiveTransportIntent(playbackPhase: LunaPlaybackPhase, engineState: LunaPlaybackState) -> Bool {
        PlayerRestoreController.isActiveTransportIntent(playbackPhase: playbackPhase, engineState: engineState)
    }
}
