import Foundation
import Observation
import SwiftUI
import UIKit
import LunaEngine

/// Owns one playback on iPhone and iPad for as long as it runs, also after Picture in Picture
/// has removed the player view: starting, end of stream, sleep timer and teardown live here.
@MainActor
final class MobilePlayerSession {
    let viewModel: PlayerViewModel
    let request: PlaybackLaunchRequest?
    let offlineManifest: OfflineDownloadManifest?
    let target: MobilePlayerLaunchTarget
    private(set) var offlineController: MobileOfflinePlaybackController?
    private(set) lazy var handoff = TVHandoffController(
        transport: { [weak store = self.store] in store?.makeClient() },
        prepare: { [weak self] in self?.prepareHandoff() },
        onHandedOff: { [weak self] subject, message in self?.completeHandoff(subject, message: message) }
    )

    private let store: AppSessionStore
    private let engine: LunaPlaybackEngine
    private weak var pipCoordinator: MobilePiPCoordinator?
    private let downloadManager: OfflineDownloadManager
    private let progressQueue: OfflineProgressQueue
    private let syncCoordinator: OfflineSyncCoordinator
    private let onDismiss: @MainActor () -> Void
    private let onPlayNextOffline: (@MainActor (OfflineDownloadManifest) -> Void)?
    private let eventToken = UUID()
    private var handledPhase: LunaPlaybackPhase = .idle
    private var didStart = false
    private var didTeardown = false

    var isOfflineMode: Bool { offlineManifest != nil }

    init(
        target: MobilePlayerLaunchTarget,
        request: PlaybackLaunchRequest?,
        offlineManifest: OfflineDownloadManifest?,
        store: AppSessionStore,
        engine: LunaPlaybackEngine,
        pipCoordinator: MobilePiPCoordinator,
        downloadManager: OfflineDownloadManager,
        progressQueue: OfflineProgressQueue,
        syncCoordinator: OfflineSyncCoordinator,
        onDismiss: @escaping @MainActor () -> Void,
        onPlayNextOffline: (@MainActor (OfflineDownloadManifest) -> Void)? = nil
    ) {
        self.target = target
        self.request = request
        self.offlineManifest = offlineManifest
        self.store = store
        self.engine = engine
        self.pipCoordinator = pipCoordinator
        self.downloadManager = downloadManager
        self.progressQueue = progressQueue
        self.syncCoordinator = syncCoordinator
        self.onDismiss = onDismiss
        self.onPlayNextOffline = onPlayNextOffline
        // Views create throwaway instances on every re-evaluation, so publishers bind in `start`.
        self.viewModel = PlayerViewModel(engine: engine, comfort: store.comfort, bindOnInit: false)
    }

    func start(scenePhase: ScenePhase) {
        guard !didStart else { return }
        didStart = true
        configureSleepTimer()
        if let manifest = offlineManifest {
            let controller = MobileOfflinePlaybackController(
                manifest: manifest,
                storage: downloadManager.storage,
                queue: progressQueue,
                syncCoordinator: syncCoordinator,
                clientProvider: { [weak store] in store?.makeClient() }
            )
            offlineController = controller
            viewModel.updateInitialScenePhase(scenePhase)
            controller.start(viewModel: viewModel, engine: engine, comfort: store.comfort)
        } else if let request {
            startOnline(request: request, scenePhase: scenePhase)
        }
        observePlaybackPhase()
    }

    private func startOnline(request: PlaybackLaunchRequest, scenePhase: ScenePhase) {
        viewModel.bindEnginePublishersIfNeeded()
        viewModel.updateInitialScenePhase(scenePhase)
        viewModel.onUnauthorized = { [weak self] in
            guard let self else { return }
            self.pipCoordinator?.forceStopPiPForRemoteHandoff()
            self.viewModel.prepareForDismissal()
            self.store.unpairDevice()
            self.onDismiss()
        }
        viewModel.onServerUnreachable = { [weak store] in
            _ = await store?.probeAndFailoverServerURLIfNeeded()
            return store?.makeClient()
        }
        viewModel.remoteCommandHandler.onRemoteDismissRequested = { [weak self] in
            self?.pipCoordinator?.forceStopPiPForRemoteHandoff()
            self?.close()
        }
        store.core.registerActivePlayerEventHandler(token: eventToken) { [weak viewModel] event in
            viewModel?.handleDeviceSocketEvent(event) ?? false
        }
        viewModel.start(request: request, client: store.makeClient())
    }

    // MARK: - Phase and End of Stream

    private func observePlaybackPhase() {
        withObservationTracking {
            _ = viewModel.playbackPhase
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.didTeardown else { return }
                self.handlePhase(self.viewModel.playbackPhase)
                self.observePlaybackPhase()
            }
        }
    }

    private func handlePhase(_ phase: LunaPlaybackPhase) {
        guard phase != handledPhase else { return }
        handledPhase = phase
        updateBackgroundLink()
        offlineController?.recordPhaseChange(phase, viewModel: viewModel, engine: engine)
        if phase == .ended { handleEndOfStream() }
    }

    private var needsServerLink: Bool {
        BackgroundPlaybackPolicy.needsServerLink(
            phase: viewModel.playbackPhase,
            isPictureInPictureActive: pipCoordinator?.isPictureInPictureActive == true
        )
    }

    private func updateBackgroundLink() {
        guard !isOfflineMode, !didTeardown else { return }
        store.core.setBackgroundPlaybackActive(needsServerLink)
    }

    /// Scene changes while the player view is on screen.
    func handleScenePhaseChange(_ phase: ScenePhase) {
        updateBackgroundLink()
        // Local files need this too: the picture is rebuilt when the app returns.
        viewModel.handleScenePhaseChange(phase)
        // The shared player stops heartbeats in the background, as on a TV. A phone keeps
        // playing behind the lock screen, so the server must keep hearing from it.
        if phase == .background, !isOfflineMode, needsServerLink {
            viewModel.qosReporter.startHeartbeatLoop()
        }
    }

    private func handleEndOfStream() {
        let next = isOfflineMode ? nil : viewModel.activeSession?.nextEpisode
        let nextOffline = nextDownloadedEpisode
        let action = PlaybackEndPolicy.resolve(
            isTransitionInFlight: viewModel.isResolving || viewModel.isSwitchingSource,
            isRestoringFromBackground: viewModel.isRestoringFromBackground,
            endedPrematurely: viewModel.didPlaybackEndPrematurely
                || offlineController?.isInterruptedEnd(viewModel: viewModel, engine: engine) == true,
            sleepsAfterEpisode: viewModel.sleepTimer.suppressesAutoPlayNextEpisode,
            autoPlayEnabled: store.comfort.autoPlayNextEpisode,
            hasNextEpisode: next != nil || nextOffline != nil
        )
        switch action {
        case .stay:
            return
        case .completeForSleepTimer:
            _ = viewModel.sleepTimer.consumeEpisodeEnd()
            UIApplication.shared.isIdleTimerDisabled = false
            saveProgress(completed: true)
            close()
        case .playNext:
            if let next {
                viewModel.playNextEpisode(next)
            } else if let nextOffline, let onPlayNextOffline {
                saveProgress(completed: true)
                close()
                onPlayNextOffline(nextOffline)
            }
        case .close:
            close()
        }
    }

    /// Only while the player is on screen: Picture in Picture has no view to open the next file.
    private var nextDownloadedEpisode: OfflineDownloadManifest? {
        guard let offlineManifest, onPlayNextOffline != nil,
              pipCoordinator?.didDismissFullscreenForPiP != true else { return nil }
        return OfflineLibraryLookup.nextEpisode(after: offlineManifest, in: downloadManager.completedManifests)
    }

    // MARK: - Sleep Timer and Progress

    private func configureSleepTimer() {
        viewModel.sleepTimer.onTimedExpiration = { [weak self] in
            guard let self else { return }
            UIApplication.shared.isIdleTimerDisabled = false
            if let offline = self.offlineController {
                offline.flushProgress(viewModel: self.viewModel, engine: self.engine, completed: false)
            } else {
                self.recordStopReceipt(completed: false)
            }
        }
    }

    private func saveProgress(completed: Bool) {
        if let offlineController {
            offlineController.flushProgress(viewModel: viewModel, engine: engine, completed: completed)
            return
        }
        recordStopReceipt(completed: completed)
        Task { @MainActor [viewModel] in
            _ = await viewModel.qosReporter.sendHeartbeatOnce(
                overrideState: completed ? "stopped" : "paused",
                completed: completed
            )
        }
    }

    private func recordStopReceipt(completed: Bool) {
        let snapshot = viewModel.sessionController.captureStopSnapshot()
        guard let itemId = snapshot.itemId, !itemId.isEmpty else { return }
        store.recordPlaybackStopReceipt(PlaybackStopReceipt(
            itemId: itemId,
            tmdbId: snapshot.tmdbId,
            mediaType: snapshot.mediaType,
            seasonNumber: snapshot.seasonNumber,
            episodeNumber: snapshot.episodeNumber,
            positionSeconds: completed ? max(snapshot.finalPos, snapshot.finalDur) : snapshot.finalPos,
            durationSeconds: snapshot.finalDur,
            completed: completed,
            recordedAt: Date()
        ))
    }

    /// The Picture in Picture window was closed without returning to the app.
    func flushForBackgroundClose() {
        if let offlineController {
            let ended = viewModel.playbackPhase == .ended
                && !offlineController.isInterruptedEnd(viewModel: viewModel, engine: engine)
            offlineController.flushProgress(viewModel: viewModel, engine: engine, completed: ended)
        } else {
            Task { @MainActor [viewModel] in
                _ = await viewModel.qosReporter.sendHeartbeatOnce(overrideState: "paused")
            }
        }
    }

    // MARK: - Send to TV

    /// Pauses and saves here first, so the position survives even if the transfer fails.
    private func prepareHandoff() -> TVHandoffSubject? {
        let item = viewModel.activeSession?.item
        let meta = offlineManifest?.mediaMetadata
        guard let itemId = meta?.itemId ?? item?.itemId ?? request?.itemId else { return nil }
        viewModel.transport.pause()
        saveProgress(completed: false)
        return TVHandoffSubject(
            itemId: itemId,
            sessionId: viewModel.activeSession?.sessionId,
            mediaType: meta?.mediaType ?? item?.mediaType,
            tmdbId: meta?.tmdbId ?? item?.ids.tmdb,
            imdbId: meta?.imdbId ?? item?.ids.imdb,
            tvdbId: meta?.tvdbId ?? item?.ids.tvdb,
            season: meta?.season ?? item?.season,
            episode: meta?.episode ?? item?.episode,
            title: meta?.title ?? item?.title,
            seriesTitle: meta?.seriesTitle ?? item?.seriesTitle,
            positionSeconds: max(0, viewModel.transport.currentTime),
            durationSeconds: viewModel.effectiveDurationSeconds
        )
    }

    private func completeHandoff(_ subject: TVHandoffSubject, message: String) {
        // The TV owns the position now; this teardown must not report over it.
        if let sessionId = subject.serverSessionId {
            viewModel.sessionController.markStoppedForHandoff(sessionId: sessionId)
        }
        viewModel.remoteCommandHandler.showRemoteCommandToast(message)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !self.didTeardown else { return }
            self.close()
        }
    }

    // MARK: - Close and Teardown

    func close() {
        guard let pipCoordinator else {
            onDismiss()
            return
        }
        guard !pipCoordinator.isStartingPictureInPicture else { return }
        if pipCoordinator.didDismissFullscreenForPiP {
            pipCoordinator.stopAndFinalizeActivePiPIfNeeded(ifDifferentFrom: nil)
            return
        }
        pipCoordinator.prepareForExplicitClose(targetID: target.id)
        if !isOfflineMode {
            viewModel.prepareForDismissal()
        }
        onDismiss()
    }

    func teardown() {
        guard !didTeardown else { return }
        didTeardown = true
        viewModel.sleepTimer.cancelTasks()
        UIApplication.shared.isIdleTimerDisabled = false
        if let offlineController {
            offlineController.finalizeAndStop(viewModel: viewModel, engine: engine)
            return
        }
        store.core.unregisterActivePlayerEventHandler(token: eventToken)
        store.core.setBackgroundPlaybackActive(false)
        let store = store
        let epochAtDisappear = store.pairingEpoch
        let invalidatedItemId = viewModel.activeSession?.item.itemId ?? request?.itemId
        let invalidatedTmdbId = viewModel.activeSession?.item.ids.tmdb ?? request?.preparedSession?.item.ids.tmdb
        let hadActiveSession = viewModel.activeSession != nil
        if hadActiveSession {
            ItemDetailMemoryCache.invalidate(itemId: invalidatedItemId, tmdbId: invalidatedTmdbId)
        }
        viewModel.teardownAndStop(
            forceResetDisplayCriteria: true,
            onComplete: {
                guard store.pairingEpoch == epochAtDisappear, hadActiveSession else { return }
                ItemDetailMemoryCache.invalidate(itemId: invalidatedItemId, tmdbId: invalidatedTmdbId)
                store.notifyContentMutated()
            },
            onStopReceipt: { receipt in
                guard store.pairingEpoch == epochAtDisappear else { return }
                store.recordPlaybackStopReceipt(receipt)
            }
        )
    }
}
