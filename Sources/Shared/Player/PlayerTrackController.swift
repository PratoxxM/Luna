import Foundation
import Observation
import LunaEngine

/// Owns audio/subtitle track selection, `originalLanguage` + «Norsk tale», per-candidate
/// `subtitleDelayMs` memory, live upscale/speaker reloads, and chapter merging.
@MainActor
@Observable
final class PlayerTrackController {
    nonisolated static let liveOptionsReloadDebounceNs: UInt64 = 150_000_000

    var durationSeconds: Double = 0
    var audioTracks: [LunaTrackInfo] = []
    var activeAudioTrackIndex: Int?
    var audioDelayMs: Int {
        get { comfort.audioDelayMs }
        set {
            if comfort.audioDelayMs != newValue {
                comfort.audioDelayMs = newValue
            }
        }
    }
    var audioEnhancement: AudioEnhancementMode
    var subtitleTracks: [LunaTrackInfo] = []
    var activeSubtitleTrackIndex: Int?
    var subtitleDelayMs: Int = 0
    var subtitleDelaySeconds: Double { Double(subtitleDelayMs) / 1000.0 }
    var preferNorwegianAudio: Bool = false
    var isSearchingSubtitles: Bool = false
    var isAutoAligningSubtitles: Bool = false
    var subtitleActionStatusMessage: String?
    var subtitleSearchStatusMessage: String?
    var subtitleAutoAlignStatusMessage: String?

    var previewAudioOptions: [PlayerDrawerAudioOption] = []
    var previewSubtitleOptions: [PlayerDrawerSubtitleOption] = []
    var chapters: [PlaybackChapter] = []

    @ObservationIgnored weak var host: PlayerViewModel?
    @ObservationIgnored let engine: LunaPlaybackEngine
    @ObservationIgnored let comfort: ComfortPreferences
    @ObservationIgnored let transport: any PlayerTransportControlling
    @ObservationIgnored let preferenceStore: PlaybackPreferenceStore

    @ObservationIgnored var engineChapters: [LunaChapterInfo] = []
    @ObservationIgnored var userManuallySelectedSubtitle: Bool = false
    @ObservationIgnored var didApplyInitialSmartRule: Bool = false
    @ObservationIgnored var smartRuleTask: Task<Void, Never>?
    @ObservationIgnored var audioDelayCommitTask: Task<Void, Never>?
    @ObservationIgnored var hasPendingAudioDelayCommit: Bool = false
    @ObservationIgnored var isWirelessAudioRouteActive: Bool = false
    var isBinauralAudioRouteActive: Bool = false
    var audioRouteClassification: AudioRouteClassification
    var audioBinauralOverride: AudioBinauralOverrideMode
    @ObservationIgnored var upscaleReloadTask: Task<Void, Never>?
    @ObservationIgnored var upscaleReloadGeneration: UInt64 = 0
    @ObservationIgnored var hdrBaseLayerSwitchTask: Task<Void, Never>?
    @ObservationIgnored var hdrBaseLayerSwitchGeneration: UInt64 = 0
    @ObservationIgnored var hdrBaseLayerPreSwitchOverride: DualLayerOverrideMode?
    @ObservationIgnored var subtitleActionTask: Task<Void, Never>?
    @ObservationIgnored var subtitleActionGeneration: UInt64 = 0
    @ObservationIgnored var lateSubtitlesAttachTask: Task<Void, Never>?
    @ObservationIgnored var lateSubtitlesAttachGeneration: UInt64 = 0
    @ObservationIgnored var pendingTrackIntent: PlaybackTrackIntent?
    @ObservationIgnored var pendingTrackIntentAppliedAudio: Bool = false
    @ObservationIgnored var pendingTrackIntentAppliedSubtitle: Bool = false
    @ObservationIgnored var pendingTrackIntentSawSubtitlePublish: Bool = false

    var hasInFlightReload: Bool {
        upscaleReloadTask != nil || hdrBaseLayerSwitchTask != nil || subtitleActionTask != nil || lateSubtitlesAttachTask != nil
    }

    init(
        engine: LunaPlaybackEngine,
        comfort: ComfortPreferences,
        transport: any PlayerTransportControlling,
        preferenceStore: PlaybackPreferenceStore = PlaybackPreferenceStore()
    ) {
        self.engine = engine
        self.comfort = comfort
        self.audioEnhancement = comfort.audioEnhancement
        self.transport = transport
        self.preferenceStore = preferenceStore
        let classification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        self.audioRouteClassification = classification
        self.audioBinauralOverride = classification.overrideMode
        self.isWirelessAudioRouteActive = classification.isWirelessCompensated
        self.isBinauralAudioRouteActive = classification.effectiveBinauralEnabled
    }

    func bindHost(_ host: PlayerViewModel) { self.host = host }

    func effectiveAudioDelaySecondsForActiveRoute() -> Double {
        PlayerAudioSessionCoordinator.effectiveAudioDelaySeconds(
            configuredDelaySeconds: Double(audioDelayMs) / 1000.0,
            isWirelessRoute: isWirelessAudioRouteActive
        )
    }

    func resetForNewLaunch(itemId: String) {
        durationSeconds = 0
        audioTracks = []
        activeAudioTrackIndex = nil
        subtitleTracks = []
        activeSubtitleTrackIndex = nil
        engineChapters = []
        chapters = []
        audioEnhancement = comfort.audioEnhancement
        subtitleDelayMs = 0
        preferNorwegianAudio = preferenceStore.preferNorwegianAudio(forItemId: itemId)
        userManuallySelectedSubtitle = false
        didApplyInitialSmartRule = false
        subtitleActionStatusMessage = nil
        subtitleSearchStatusMessage = nil
        subtitleAutoAlignStatusMessage = nil
        clearPendingTrackIntent()
    }

    func resetFlagsForResolve() {
        userManuallySelectedSubtitle = false
        didApplyInitialSmartRule = false
        subtitleActionStatusMessage = nil
        subtitleSearchStatusMessage = nil
        subtitleAutoAlignStatusMessage = nil
        clearPendingTrackIntent()
    }

    func setSubtitleSearchStatus(_ message: String?) {
        subtitleSearchStatusMessage = message
        subtitleActionStatusMessage = message
    }

    func setSubtitleAutoAlignStatus(_ message: String?) {
        subtitleAutoAlignStatusMessage = message
        subtitleActionStatusMessage = message
    }

    @discardableResult
    func takeAndCancelPendingUpscaleReloadTask() -> Task<Void, Never>? {
        upscaleReloadGeneration &+= 1
        let prior = upscaleReloadTask
        prior?.cancel()
        upscaleReloadTask = nil
        return prior
    }

    @discardableResult
    func takeAndCancelPendingHDRSwitchTask(clearPreSwitchOverride: Bool = true) -> Task<Void, Never>? {
        hdrBaseLayerSwitchGeneration &+= 1
        if clearPreSwitchOverride {
            if hdrBaseLayerSwitchTask != nil, let priorOverride = hdrBaseLayerPreSwitchOverride {
                comfort.dualLayerOverride = priorOverride
            }
            hdrBaseLayerPreSwitchOverride = nil
        }
        let prior = hdrBaseLayerSwitchTask
        prior?.cancel()
        hdrBaseLayerSwitchTask = nil
        return prior
    }

    @discardableResult
    func takeAndCancelPendingSubtitleActionTask(clearBusyFlags: Bool = true) -> Task<Void, Never>? {
        subtitleActionGeneration &+= 1
        let prior = subtitleActionTask
        prior?.cancel()
        subtitleActionTask = nil
        if clearBusyFlags {
            isSearchingSubtitles = false
            isAutoAligningSubtitles = false
            if subtitleActionStatusMessage == LunaCopy.searchingSubtitlesTitle
                || subtitleActionStatusMessage == LunaCopy.autoAligningSubtitlesTitle {
                subtitleActionStatusMessage = nil
            }
            if subtitleSearchStatusMessage == LunaCopy.searchingSubtitlesTitle {
                subtitleSearchStatusMessage = nil
            }
            if subtitleAutoAlignStatusMessage == LunaCopy.autoAligningSubtitlesTitle {
                subtitleAutoAlignStatusMessage = nil
            }
        }
        return prior
    }

    @discardableResult
    func takeAndCancelPendingLateSubtitlesAttachTask() -> Task<Void, Never>? {
        lateSubtitlesAttachGeneration &+= 1
        let prior = lateSubtitlesAttachTask
        prior?.cancel()
        lateSubtitlesAttachTask = nil
        return prior
    }

    func prepareForEngineMount() -> Int {
        audioDelayCommitTask?.cancel(); audioDelayCommitTask = nil
        hasPendingAudioDelayCommit = false
        _ = takeAndCancelPendingUpscaleReloadTask()
        _ = takeAndCancelPendingHDRSwitchTask()
        _ = takeAndCancelPendingSubtitleActionTask(clearBusyFlags: true)
        _ = takeAndCancelPendingLateSubtitlesAttachTask()
        clearPendingTrackIntent()
        let classification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        audioRouteClassification = classification
        audioBinauralOverride = classification.overrideMode
        isWirelessAudioRouteActive = classification.isWirelessCompensated
        isBinauralAudioRouteActive = classification.effectiveBinauralEnabled
        let initialAudioDelayMs = comfort.audioDelayMs
        audioDelayMs = initialAudioDelayMs
        audioEnhancement = comfort.audioEnhancement
        return initialAudioDelayMs
    }

    func completeEngineMount(
        session: TvPlaybackSession,
        initialAudioDelayMs: Int,
        initialWirelessRoute: Bool,
        initialBinauralRoute: Bool = false,
        trackIntent: PlaybackTrackIntent?
    ) {
        engineChapters = engine.mediaChapters
        let currentClassification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        audioRouteClassification = currentClassification
        audioBinauralOverride = currentClassification.overrideMode
        let currentWirelessRoute = currentClassification.isWirelessCompensated
        isWirelessAudioRouteActive = currentWirelessRoute
        let currentBinauralRoute = currentClassification.effectiveBinauralEnabled
        let binauralChanged = currentBinauralRoute != initialBinauralRoute
        isBinauralAudioRouteActive = currentBinauralRoute
        if comfort.audioDelayMs != initialAudioDelayMs || currentWirelessRoute != initialWirelessRoute {
            audioDelayMs = comfort.audioDelayMs
            transport.setAudioDelay(effectiveAudioDelaySecondsForActiveRoute())
        } else {
            audioDelayMs = initialAudioDelayMs
        }
        if binauralChanged {
            applyCurrentAudioShaping()
        }

        if !engine.audioTracks.isEmpty || transport.audioTrackDescriptors.isEmpty {
            audioTracks = engine.audioTracks
        }
        activeAudioTrackIndex = transport.activeAudioTrackIndex ?? engine.activeAudioTrackIndex
        if !engine.subtitleTracks.isEmpty || transport.subtitleTrackDescriptors.isEmpty {
            subtitleTracks = engine.subtitleTracks
        }
        activeSubtitleTrackIndex = transport.activeSubtitleTrackIndex ?? engine.activeSubtitleTrackIndex
        rebuildMergedChapters()

        if let trackIntent {
            didApplyInitialSmartRule = true
            pendingTrackIntent = trackIntent
            pendingTrackIntentAppliedAudio = false
            pendingTrackIntentAppliedSubtitle = false
            pendingTrackIntentSawSubtitlePublish = false
            _ = reapplyPendingTrackIntentIfNeeded()
            return
        }
        clearPendingTrackIntent()

        let candidateId = session.selectedCandidate.candidateId
        subtitleDelayMs = PlaybackSessionPolicy.resolvedInitialSubtitleDelayMs(
            candidateId: candidateId, sessionDelayMs: session.subtitleDelayMs,
            preferenceStore: preferenceStore
        )
        transport.setSoftwareSubtitleDelay(subtitleDelaySeconds)

        let audioDescriptors = effectiveAudioDescriptors()
        if !audioDescriptors.isEmpty,
           let preferredAudio = OriginalLanguageTrackSelector.selectPreferredAudioTrack(
               in: audioDescriptors, originalLanguage: session.item.originalLanguage,
               preferNorwegianAudio: preferNorwegianAudio, effectiveSpeakerLayout: resolvedEffectiveSpeakerLayout
           ),
           preferredAudio.id != activeAudioTrackIndex {
            activeAudioTrackIndex = preferredAudio.id
            transport.selectAudioTrack(index: preferredAudio.id)
        }

        if (comfort.smartNordicSubtitleRule || preferNorwegianAudio) && !didApplyInitialSmartRule {
            didApplyInitialSmartRule = true
            applySmartSubtitleRule()
        }
    }

    func selectAudioTrack(_ index: Int) {
        clearPendingTrackIntent()
        activeAudioTrackIndex = index
        guard previewAudioOptions.isEmpty else { return }
        transport.selectAudioTrack(index: index)
        if comfort.smartNordicSubtitleRule && !userManuallySelectedSubtitle {
            smartRuleTask?.cancel()
            smartRuleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled else { return }
                self?.applySmartSubtitleRule()
            }
        }
    }

    func adjustAudioDelay(byMs deltaMs: Int) {
        let nextMs = PlaybackSyncTimingPolicy.stepAudioDelayMs(from: audioDelayMs, deltaMs: deltaMs)
        applyAudioDelayMs(nextMs, debounceEngineCommit: true)
    }

    func resetAudioDelay() { applyAudioDelayMs(0, debounceEngineCommit: false) }

    var canCommitLiveTrackAdjustment: Bool {
        guard let host else { return false }
        let sc = host.sessionController
        return !sc.isResolving && !sc.isSwitchingSource && !sc.isDismissing && !sc.isTeardownCompleted
    }

    private func applyCurrentAudioShaping() {
        let effectiveLayout = resolvedEffectiveSpeakerLayout
        let isMobileProfile = host?.sessionController.activeSession?.hardwareProfile
            == HardwareProfilePreset.mobileOledBinaural.rawValue
        let effectiveBinaural: Bool = (isMobileProfile || audioBinauralOverride == .alwaysOn)
            ? isBinauralAudioRouteActive
            : AudioBinauralPolicy.effectiveBinauralFlag(
                isBinauralRouteActive: isBinauralAudioRouteActive,
                effectiveSpeakerLayout: effectiveLayout
            )
        transport.setAudioShaping(
            comfort.buildAudioShaping(
                enhancement: audioEnhancement,
                binaural: effectiveBinaural,
                effectiveSpeakerLayoutOverride: effectiveLayout
            )
        )
    }

    func setBinauralOverrideForActiveOutput(_ mode: AudioBinauralOverrideMode) {
        let portUID = audioRouteClassification.primaryOutput?.portUID
        PlayerAudioSessionCoordinator.shared.binauralPreferenceStore.setOverride(mode, forPortUID: portUID)
        let nextClassification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        audioRouteClassification = nextClassification
        audioBinauralOverride = mode
        isBinauralAudioRouteActive = nextClassification.effectiveBinauralEnabled
        isWirelessAudioRouteActive = nextClassification.isWirelessCompensated
        if canCommitLiveTrackAdjustment {
            applyCurrentAudioShaping()
        }
    }

    private func applyAudioDelayMs(_ targetMs: Int, debounceEngineCommit: Bool) {
        let clamped = ComfortPreferences.clampAudioDelayMs(targetMs)
        audioDelayMs = clamped
        comfort.audioDelayMs = clamped
        audioDelayCommitTask?.cancel(); audioDelayCommitTask = nil
        guard canCommitLiveTrackAdjustment else {
            hasPendingAudioDelayCommit = false
            return
        }
        let targetSeconds = effectiveAudioDelaySecondsForActiveRoute()
        if !debounceEngineCommit {
            hasPendingAudioDelayCommit = false
            transport.setAudioDelay(targetSeconds)
            return
        }
        hasPendingAudioDelayCommit = true
        audioDelayCommitTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: PlayerViewModel.audioDelayDebounceNs)
            guard !Task.isCancelled, let self else { return }
            self.flushPendingAudioDelayCommitIfNeeded()
        }
    }

    func flushPendingAudioDelayCommitIfNeeded() {
        audioDelayCommitTask?.cancel(); audioDelayCommitTask = nil
        guard hasPendingAudioDelayCommit else { return }
        hasPendingAudioDelayCommit = false
        guard canCommitLiveTrackAdjustment else { return }
        transport.setAudioDelay(effectiveAudioDelaySecondsForActiveRoute())
    }

    func handleAudioRouteChange(isWirelessOverride: Bool? = nil, isBinauralOverride: Bool? = nil) {
        let nextClassification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
        audioRouteClassification = nextClassification
        audioBinauralOverride = nextClassification.overrideMode
        let nextWireless = isWirelessOverride ?? nextClassification.isWirelessCompensated
        let nextBinaural = isBinauralOverride ?? nextClassification.effectiveBinauralEnabled
        let wirelessChanged = nextWireless != isWirelessAudioRouteActive
        let binauralChanged = nextBinaural != isBinauralAudioRouteActive
        guard wirelessChanged || binauralChanged else { return }
        isWirelessAudioRouteActive = nextWireless
        isBinauralAudioRouteActive = nextBinaural
        guard canCommitLiveTrackAdjustment else { return }
        if wirelessChanged {
            audioDelayCommitTask?.cancel(); audioDelayCommitTask = nil
            hasPendingAudioDelayCommit = false
            transport.setAudioDelay(effectiveAudioDelaySecondsForActiveRoute())
        }
        if binauralChanged { applyCurrentAudioShaping() }
    }

    func handleSystemCaptionRequest(_ request: LunaSystemCaptionRequest) {
        guard canCommitLiveTrackAdjustment else { return }
        if subtitleTracks.isEmpty, !engine.subtitleTracks.isEmpty { subtitleTracks = engine.subtitleTracks }
        let descriptors = !transport.subtitleTrackDescriptors.isEmpty
            ? transport.subtitleTrackDescriptors
            : subtitleTracks.map(SmartTrackDescriptor.init(track:))
        guard !descriptors.isEmpty,
              activeSubtitleTrackIndex == nil && transport.activeSubtitleTrackIndex == nil,
              let matchID = SmartTrackRuleEngine.selectBestSubtitleID(forLanguage: request.language, in: descriptors) else {
            return
        }
        activeSubtitleTrackIndex = matchID
        if previewSubtitleOptions.isEmpty { transport.selectSubtitleTrack(index: matchID) }
    }

    func handleNativeSubtitleSelectionState(_ selectionState: LunaNativeSubtitleSelectionState) {
        guard case .refused = selectionState, canCommitLiveTrackAdjustment else { return }
        let liveIndex = transport.activeSubtitleTrackIndex ?? engine.activeSubtitleTrackIndex
        if activeSubtitleTrackIndex != liveIndex {
            activeSubtitleTrackIndex = liveIndex
        }
        host?.qosReporter.showTransientBanner("Kunne ikke aktivere valgt undertekstspor.")
    }

    func setAudioEnhancement(_ mode: AudioEnhancementMode) {
        audioEnhancement = mode
        if comfort.audioEnhancement != mode { comfort.audioEnhancement = mode }
        applyCurrentAudioShaping()
    }

    func selectSubtitleManually(_ index: Int) {
        clearPendingTrackIntent()
        userManuallySelectedSubtitle = true
        activeSubtitleTrackIndex = index
        guard previewSubtitleOptions.isEmpty else { return }
        transport.selectSubtitleTrack(index: index)
    }

    func clearSubtitleManually() {
        clearPendingTrackIntent()
        userManuallySelectedSubtitle = true
        activeSubtitleTrackIndex = nil
        guard previewSubtitleOptions.isEmpty else { return }
        transport.clearSubtitle()
    }

    func adjustSubtitleDelay(byMs deltaMs: Int) {
        applyAndPersistSubtitleDelayMs(
            PlaybackSyncTimingPolicy.stepSubtitleDelayMs(from: subtitleDelayMs, deltaMs: deltaMs)
        )
    }

    func resetSubtitleDelay() { applyAndPersistSubtitleDelayMs(0) }

    func applyAndPersistSubtitleDelayMs(_ delayMs: Int, syncToServer: Bool = true) {
        let clamped = PlaybackSyncTimingPolicy.clampSubtitleDelayMs(delayMs)
        subtitleDelayMs = clamped
        updatePendingTrackIntentSubtitleDelay(clamped)
        if let candidateId = host?.sessionController.activeSession?.selectedCandidate.candidateId {
            preferenceStore.setSubtitleDelayMs(clamped, forCandidateId: candidateId)
        }
        syncSoftwareSubtitleDelayToTransport()
        if syncToServer {
            host?.qosReporter.scheduleSubtitleDelaySyncIfNeeded()
        } else {
            host?.qosReporter.recordServerSyncedSubtitleDelayMs(clamped)
        }
    }

    func applySmartSubtitleRule(
        publishedAudioTracks: [LunaTrackInfo]? = nil,
        publishedSubtitleTracks: [LunaTrackInfo]? = nil
    ) {
        guard (comfort.smartNordicSubtitleRule || preferNorwegianAudio), !userManuallySelectedSubtitle else { return }
        if let publishedAudioTracks {
            if audioTracks != publishedAudioTracks { audioTracks = publishedAudioTracks }
        } else if audioTracks.isEmpty && !engine.audioTracks.isEmpty {
            audioTracks = engine.audioTracks
        }
        if let publishedSubtitleTracks {
            if subtitleTracks != publishedSubtitleTracks { subtitleTracks = publishedSubtitleTracks }
        } else if subtitleTracks.isEmpty && !engine.subtitleTracks.isEmpty {
            subtitleTracks = engine.subtitleTracks
        }
        let liveAudioDescriptors = publishedAudioTracks.map { $0.map(PlaybackAudioTrackDescriptor.init(track:)) }
            ?? effectiveAudioDescriptors()
        let liveAudioIdx = transport.activeAudioTrackIndex ?? activeAudioTrackIndex
        let liveSubtitleDescriptors = publishedSubtitleTracks.map { $0.map(SmartTrackDescriptor.init(track:)) }
            ?? effectiveSubtitleDescriptors()
        let liveSubIdx = transport.activeSubtitleTrackIndex ?? activeSubtitleTrackIndex

        activeAudioTrackIndex = liveAudioIdx
        activeSubtitleTrackIndex = liveSubIdx

        let activeAudio = liveAudioDescriptors.first(where: { $0.id == liveAudioIdx }) ?? liveAudioDescriptors.first
        switch SmartTrackRuleEngine.evaluate(activeAudio: activeAudio?.asSmartDescriptor, subtitleTracks: liveSubtitleDescriptors) {
        case .clearSubtitles:
            if liveSubIdx != nil {
                transport.clearSubtitle()
                activeSubtitleTrackIndex = nil
            }
        case .selectTrack(let trackID):
            if liveSubIdx != trackID {
                transport.selectSubtitleTrack(index: trackID)
                activeSubtitleTrackIndex = trackID
            }
        case .keepCurrent:
            break
        }
    }

    var kveldslysLockReason: String? {
        guard let activeSubtitleTrackIndex else { return "Slå på undertekst for å justere" }
        if subtitleTracks.first(where: { $0.id == activeSubtitleTrackIndex })?.isNativelyRenderedSubtitle == true {
            return "Gjelder kun overleggstekst"
        }
        return nil
    }

    var resolvedEffectiveSpeakerLayout: String {
        PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(
            comfortSpeakerLayoutOverride: comfort.speakerLayoutOverride,
            comfortEffectiveSpeakerLayout: comfort.effectiveSpeakerLayout,
            roomProfileLock: comfort.roomProfileLock, session: host?.sessionController.activeSession,
            displayCapabilities: LunaPlaybackEngine.displayCapabilities,
            deviceCapabilities: PlayerAudioSessionCoordinator.currentHDMIAudioCapabilities()
        )
    }

    var binauralStatus: AudioBinauralStatus {
        AudioBinauralPolicy.resolveStatus(
            isBinauralRouteActive: isBinauralAudioRouteActive,
            effectiveSpeakerLayout: resolvedEffectiveSpeakerLayout
        )
    }

    var binauralAudioStatusNotice: String? {
        AudioBinauralPolicy.quickPanelNotice(for: binauralStatus)
    }

    var wirelessAudioDelayNotice: String? {
        isWirelessAudioRouteActive ? "Automatisk trådløs synk aktiv (AirPlay / Bluetooth)" : nil
    }

    func setSpeakerLayoutLive(_ targetMode: SpeakerLayoutOverrideMode) {
        guard comfort.speakerLayoutOverride != targetMode else { return }
        comfort.speakerLayoutOverride = targetMode
        applyCurrentAudioShaping()
        scheduleLiveEngineOptionsReload()
    }

    func setUpscaleModeLive(_ targetMode: LowResUpscaleMode) {
        guard comfort.lowResUpscaleMode != targetMode else { return }
        comfort.lowResUpscaleMode = targetMode
        scheduleLiveEngineOptionsReload()
    }

    func reloadEngineWithCurrentComfort(
        session: TvPlaybackSession?,
        autoplayOverride: Bool? = nil,
        externalSubtitlesOverride: [LunaExternalSubtitleTrack]? = nil
    ) async throws {
        let snapshot = PlayerEngineConfigurator.captureReloadComfortSnapshot(
            comfort: comfort,
            audioEnhancement: audioEnhancement,
            audioDelaySeconds: effectiveAudioDelaySecondsForActiveRoute(),
            binauralAudioActive: isBinauralAudioRouteActive,
            session: session
        )
        let extSubs: [LunaExternalSubtitleTrack]? = externalSubtitlesOverride ?? {
            guard let session, let client = host?.sessionController.activeClient else { return nil }
            return PlayerEngineConfigurator.externalSubtitleTracks(for: session, client: client)
        }()
        let resolvedAutoplay = autoplayOverride
            ?? (transport.state != .paused && host?.qosReporter.playbackPhase != .paused)
        try await transport.reloadAtCurrentPosition { options in
            options.autoplay = resolvedAutoplay
            PlayerEngineConfigurator.applyRestoreDisplayAndUpscaleOptions(snapshot, session: session, to: &options)
            if let extSubs { options.externalSubtitles = extSubs }
        }
    }

    private func scheduleLiveEngineOptionsReload() {
        guard canCommitLiveTrackAdjustment, previewAudioOptions.isEmpty else { return }
        let priorHDRTask = takeAndCancelPendingHDRSwitchTask()
        let priorSubtitleTask = takeAndCancelPendingSubtitleActionTask(clearBusyFlags: true)
        let priorLateTask = takeAndCancelPendingLateSubtitlesAttachTask()
        let priorUpscaleTask = takeAndCancelPendingUpscaleReloadTask()
        let expectedGeneration = upscaleReloadGeneration
        upscaleReloadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.liveOptionsReloadDebounceNs)
            await priorHDRTask?.value
            await priorUpscaleTask?.value
            await priorSubtitleTask?.value
            await priorLateTask?.value
            guard !Task.isCancelled, let self, self.upscaleReloadGeneration == expectedGeneration else { return }
            await self.performLiveEngineOptionsReload(expectedGeneration: expectedGeneration)
            if self.upscaleReloadGeneration == expectedGeneration {
                self.upscaleReloadTask = nil
            }
        }
    }

    internal func performLiveEngineOptionsReload(expectedGeneration: UInt64? = nil) async {
        guard !Task.isCancelled,
              expectedGeneration == nil || upscaleReloadGeneration == expectedGeneration,
              canCommitLiveTrackAdjustment,
              let host,
              !host.restoreController.isRestoringFromBackground,
              previewAudioOptions.isEmpty else { return }
        let session = host.sessionController.activeSession
        do {
            try await reloadEngineWithCurrentComfort(session: session)
            guard !Task.isCancelled, expectedGeneration == nil || upscaleReloadGeneration == expectedGeneration else { return }
            syncSoftwareSubtitleDelayToTransport()
        } catch where LunaCoreError.isCancellation(error) || Task.isCancelled {
            return
        } catch {
            guard !Task.isCancelled, expectedGeneration == nil || upscaleReloadGeneration == expectedGeneration else { return }
            host.qosReporter.showTransientBanner(
                PlayerResolvePipeline.friendlyEngineFailure(
                    error, engineErrorInfo: engine.errorInfo, fallback: "Kunne ikke oppdatere avspillingsinnstillinger."
                )
            )
        }
    }

    func cancelTasks() {
        smartRuleTask?.cancel(); smartRuleTask = nil
        audioDelayCommitTask?.cancel(); audioDelayCommitTask = nil
        hasPendingAudioDelayCommit = false
        _ = takeAndCancelPendingUpscaleReloadTask()
        _ = takeAndCancelPendingHDRSwitchTask()
        _ = takeAndCancelPendingSubtitleActionTask(clearBusyFlags: true)
        _ = takeAndCancelPendingLateSubtitlesAttachTask()
        clearPendingTrackIntent()
    }
}
