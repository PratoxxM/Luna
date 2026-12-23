import Foundation
import UIKit
import LunaEngine

enum MobileOfflinePlaybackAdapter {
    static let sessionPrefix = "offline:"

    static func isOfflineSession(_ session: TvPlaybackSession?) -> Bool {
        session?.sessionId.hasPrefix(sessionPrefix) == true
    }

    static func localExternalSubtitles(
        for manifest: OfflineDownloadManifest,
        storage: OfflineStorageStore
    ) -> [LunaExternalSubtitleTrack] {
        manifest.subtitles.compactMap { entry in
            guard let localName = entry.localFilename, !localName.isEmpty else { return nil }
            let url = storage.subtitleFileURL(for: manifest.downloadId, localFilename: localName)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return LunaExternalSubtitleTrack(
                url: url,
                name: entry.label,
                language: entry.lang,
                isForced: entry.forced ?? false,
                isHearingImpaired: entry.hearingImpaired ?? false,
                isDefault: entry.index == 0,
                httpHeaders: nil,
                formatHint: "srt"
            )
        }
    }

    static func makeLocalPlaybackSession(
        manifest: OfflineDownloadManifest,
        localVideoURL: URL,
        resumePositionSeconds: Double
    ) -> TvPlaybackSession {
        let meta = manifest.mediaMetadata
        let extSubs = manifest.subtitles.compactMap { sub -> TvExternalSubtitle? in
            guard let localName = sub.localFilename, !localName.isEmpty else { return nil }
            return TvExternalSubtitle(
                id: "offline-sub-\(sub.index)",
                url: "file://\(localName)",
                format: "srt",
                language: sub.lang,
                name: sub.label,
                isForced: sub.forced,
                isHearingImpaired: sub.hearingImpaired,
                isDefault: sub.index == 0
            )
        }
        let duration = meta.runtimeSeconds ?? 0
        let container = localVideoURL.pathExtension.isEmpty ? "mkv" : localVideoURL.pathExtension.lowercased()
        let isUhd = manifest.qualityProfile == .oledHdr
        return TvPlaybackSession(
            sessionId: "\(sessionPrefix)\(manifest.downloadId)",
            streamToken: "",
            roomName: "",
            hardwareProfile: HardwareProfilePreset.mobileOledBinaural.rawValue,
            item: TvPlaybackItemContext(
                itemId: meta.itemId,
                mediaType: meta.mediaType,
                ids: TvMediaIds(tmdb: meta.tmdbId, imdb: meta.imdbId, tvdb: meta.tvdbId),
                title: meta.title,
                seriesTitle: meta.seriesTitle,
                season: meta.season,
                episode: meta.episode,
                year: meta.year,
                runtimeSeconds: duration > 0 ? duration : nil,
                originalLanguage: meta.originalLanguage,
                posterUrl: meta.posterUrl,
                backdropUrl: meta.backdropUrl
            ),
            selectedCandidate: TvCandidateInfo(
                candidateId: manifest.sourceId,
                displayHeadline: manifest.qualitySummary,
                releaseTitle: manifest.filename,
                source: "local",
                tier: "nvme",
                resolution: isUhd ? "2160p" : "1080p",
                videoRangeType: isUhd ? "HDR10" : "SDR",
                dvProfile: nil,
                dvEnhancementLayer: nil,
                audioCodec: nil,
                sizeBytes: manifest.sizeBytes,
                tvScore: 0,
                isActive: true,
                explanationChips: ["Offline", manifest.qualityProfile.compactLabel],
                releaseGroup: nil,
                isNorwegian: nil
            ),
            stream: TvStreamEndpoint(
                url: localVideoURL.absoluteString,
                container: container,
                supportsByteRanges: true,
                zeroCopyMode: "file",
                canClientPrewarmBytes: false,
                startPositionSeconds: resumePositionSeconds > 15 ? resumePositionSeconds : 0,
                declaredDurationSeconds: duration > 0 ? duration : nil
            ),
            tracks: TvSessionTracks(
                probeConfidence: "high",
                video: nil,
                audio: nil,
                embeddedSubtitles: nil,
                externalSubtitles: extSubs
            ),
            chapters: meta.chapters,
            subtitleDelayMs: 0,
            aetherConfig: TvAetherConfig(
                preferDualLayerDolbyVision: false,
                dolbyVisionHandling: "automatic",
                matchContentEnabled: true,
                objectAudioRendering: TvObjectAudioConfig(mode: "render", layout: "7.1.4"),
                audioBridgeMode: "surroundCompat",
                preferredSubtitleLanguages: ["nob", "nor", "no", "eng"],
                generatesBackgroundScrubPreviews: false,
                maxConcurrentSourceRequests: 2,
                declaredDurationSeconds: duration > 0 ? duration : nil
            ),
            heartbeatIntervalSeconds: 60
        )
    }

    @MainActor
    static func buildLoadConfiguration(
        manifest: OfflineDownloadManifest,
        session: TvPlaybackSession,
        storage: OfflineStorageStore,
        comfort: ComfortPreferences,
        audioEnhancement: AudioEnhancementMode,
        audioDelaySeconds: Double,
        binauralAudioActive: Bool,
        displayCapabilities: LunaDisplayCapabilities = LunaPlaybackEngine.displayCapabilities,
        externalSubtitlesOverride: [LunaExternalSubtitleTrack]? = nil
    ) -> LunaLoadConfiguration {
        let input = PlayerEngineConfigurator.makeRoomProfileInput(
            roomProfileLock: comfort.roomProfileLock,
            dualLayerOverride: comfort.dualLayerOverride,
            speakerLayoutOverride: comfort.speakerLayoutOverride,
            displayCapabilities: displayCapabilities,
            deviceCapabilities: nil,
            session: session,
            baseAudioShaping: comfort.buildAudioShaping(
                enhancement: audioEnhancement,
                binaural: binauralAudioActive,
                effectiveSpeakerLayoutOverride: "7.1.4"
            ),
            isBinauralRouteActive: binauralAudioActive,
            isFastLocalTier: true,
            isSameOrigin: true
        )
        let profile = LunaRoomProfileResolver.resolve(input)

        var options = LunaLoadConfiguration()
        options.autoplay = true
        options.matchContentEnabled = true
        options.audioBridgeMode = .surroundCompat
        options.audioDelaySeconds = audioDelaySeconds
        options.declaredDurationSeconds = manifest.mediaMetadata.runtimeSeconds
        options.recognizesBitmapSubtitleText = comfort.recognizesBitmapSubtitleText
        options.skipsContainerAttachments = false
        options.readsContainerAttachmentsAtOpen = false
        options.generatesBackgroundScrubPreviews = false
        options.serveIFramePlaylist = false
        profile.apply(to: &options)

        // Strictly enforce local file:// offline budget & headers after profile application.
        options.httpHeaders = [:]
        options.sessionCacheByteBudget = 0
        options.sourceTailPrefetchBytes = 65_536
        options.retainsSessionCacheAfterStop = false
        options.externalSubtitles = externalSubtitlesOverride
            ?? localExternalSubtitles(for: manifest, storage: storage)
        if comfort.smartNordicSubtitleRule {
            options.preferredSubtitleLanguages = []
        } else {
            options.preferredSubtitleLanguages = ["nob", "nor", "no", "eng"]
        }
        return options
    }
}

@MainActor
final class MobileOfflinePlaybackController {
    private let manifest: OfflineDownloadManifest
    private let storage: OfflineStorageStore
    private let queue: OfflineProgressQueue
    private let syncCoordinator: OfflineSyncCoordinator
    private let clientProvider: () -> LunaCoreClient?

    private var periodicSaveTask: Task<Void, Never>?
    private var didStart = false
    private var didFinalize = false

    init(
        manifest: OfflineDownloadManifest,
        storage: OfflineStorageStore,
        queue: OfflineProgressQueue,
        syncCoordinator: OfflineSyncCoordinator,
        clientProvider: @escaping () -> LunaCoreClient?
    ) {
        self.manifest = manifest
        self.storage = storage
        self.queue = queue
        self.syncCoordinator = syncCoordinator
        self.clientProvider = clientProvider
    }

    func start(viewModel: PlayerViewModel, engine: LunaPlaybackEngine, comfort: ComfortPreferences) {
        guard !didStart else { return }
        didStart = true
        viewModel.bindEnginePublishersIfNeeded()
        viewModel.sessionController.engineOwnerToken = PlayerAudioSessionCoordinator.shared.claimEngineOwnership()
        viewModel.qosReporter.cancelHeartbeatOnly()
        viewModel.activeClient = nil

        let videoURL = storage.videoFileURL(for: manifest)
        guard FileManager.default.fileExists(atPath: videoURL.path) else {
            viewModel.isResolving = false
            viewModel.fatalError = "Den nedlastede videofilen mangler på enheten."
            return
        }

        let localProgress = queue.localProgress(for: manifest.mediaMetadata)
        let resumePos = (localProgress?.completed == false && (localProgress?.positionSeconds ?? 0) > 15)
            ? (localProgress?.positionSeconds ?? 0)
            : 0
        let localSession = MobileOfflinePlaybackAdapter.makeLocalPlaybackSession(
            manifest: manifest,
            localVideoURL: videoURL,
            resumePositionSeconds: resumePos
        )
        ArtworkPipeline.shared.enterPlaybackMemoryMode()
        viewModel.activeSession = localSession
        viewModel.isResolving = true
        viewModel.fatalError = nil
        viewModel.trackController.resetForNewLaunch(itemId: manifest.mediaMetadata.itemId)

        let declaredDur = manifest.mediaMetadata.runtimeSeconds ?? 0
        viewModel.trackController.durationSeconds = declaredDur
        viewModel.trackController.chapters = PlaybackChapter.mergeRaw(
            probeChapters: manifest.mediaMetadata.chapters,
            engineChapters: [],
            mediaDuration: declaredDur
        )

        let initialDelayMs = viewModel.trackController.prepareForEngineMount()
        let initialWireless = viewModel.trackController.isWirelessAudioRouteActive
        let initialBinaural = viewModel.trackController.isBinauralAudioRouteActive
        let config = MobileOfflinePlaybackAdapter.buildLoadConfiguration(
            manifest: manifest,
            session: localSession,
            storage: storage,
            comfort: comfort,
            audioEnhancement: viewModel.trackController.audioEnhancement,
            audioDelaySeconds: viewModel.trackController.effectiveAudioDelaySecondsForActiveRoute(),
            binauralAudioActive: initialBinaural
        )

        Task { @MainActor [weak self, weak viewModel] in
            guard let self, let viewModel else { return }
            do {
                try await engine.load(
                    url: videoURL,
                    startPosition: resumePos > 15 ? resumePos : nil,
                    configuration: config
                )
                viewModel.isResolving = false
                viewModel.hasFirstFrameReadyForDisplay = true
                viewModel.trackController.completeEngineMount(
                    session: localSession,
                    initialAudioDelayMs: initialDelayMs,
                    initialWirelessRoute: initialWireless,
                    initialBinauralRoute: initialBinaural,
                    trackIntent: nil
                )
                self.startPeriodicProgressLoop(viewModel: viewModel, engine: engine)
            } catch {
                viewModel.isResolving = false
                viewModel.fatalError = "Kunne ikke spille av lokal fil: \(error.localizedDescription)"
            }
        }
    }

    /// An end of stream well before the end of the file means the download is incomplete or damaged,
    /// so it must not be saved (and synced) as watched.
    func isInterruptedEnd(viewModel: PlayerViewModel, engine: LunaPlaybackEngine) -> Bool {
        NextEpisodeAutoAdvancePolicy.isPrematureEnd(
            lastPositionSeconds: lastPosition(viewModel: viewModel, engine: engine),
            engineDurationSeconds: engine.duration
        )
    }

    private func lastPosition(viewModel: PlayerViewModel, engine: LunaPlaybackEngine) -> Double {
        let observed = viewModel.sessionController.lastObservedPosition
            .flatMap { $0.sessionId == viewModel.activeSession?.sessionId ? $0.seconds : nil }
        return max(0, observed ?? engine.currentTime)
    }

    func recordPhaseChange(_ phase: LunaPlaybackPhase, viewModel: PlayerViewModel, engine: LunaPlaybackEngine) {
        if phase == .paused {
            recordCurrentProgress(engine: engine, viewModel: viewModel, completed: false)
        } else if phase == .ended {
            let interrupted = isInterruptedEnd(viewModel: viewModel, engine: engine)
            recordCurrentProgress(engine: engine, viewModel: viewModel, completed: !interrupted)
            if interrupted {
                viewModel.fatalError = "Den nedlastede filen stoppet før slutt. Slett den og last ned på nytt."
            }
        }
    }

    func flushProgress(viewModel: PlayerViewModel, engine: LunaPlaybackEngine, completed: Bool) {
        recordCurrentProgress(engine: engine, viewModel: viewModel, completed: completed, isPeriodic: false)
        if syncCoordinator.isServerReachable, let client = clientProvider() {
            let coordinator = syncCoordinator
            Task { @MainActor in
                await coordinator.flushIfPossible(transport: client)
            }
        }
    }

    func finalizeAndStop(viewModel: PlayerViewModel, engine: LunaPlaybackEngine) {
        guard !didFinalize else { return }
        didFinalize = true
        periodicSaveTask?.cancel()
        periodicSaveTask = nil
        let completed = viewModel.playbackPhase == .ended
            && !isInterruptedEnd(viewModel: viewModel, engine: engine)
        recordCurrentProgress(engine: engine, viewModel: viewModel, completed: completed)
        UIApplication.shared.isIdleTimerDisabled = false
        viewModel.cancelAllSessionTasks()
        viewModel.cancellables.removeAll()
        viewModel.didBindEnginePublishers = false
        viewModel.transport.stop(resetDisplayCriteria: false, finalTeardown: true)
        if PlayerAudioSessionCoordinator.shared.isCurrentEngineOwner(viewModel.sessionController.engineOwnerToken) {
            ArtworkPipeline.shared.exitPlaybackMemoryMode()
        }

        if syncCoordinator.isServerReachable, let client = clientProvider() {
            let coordinator = syncCoordinator
            Task { @MainActor in
                await coordinator.flushIfPossible(transport: client)
            }
        }
    }

    private func startPeriodicProgressLoop(viewModel: PlayerViewModel, engine: LunaPlaybackEngine) {
        periodicSaveTask?.cancel()
        periodicSaveTask = Task { @MainActor [weak self, weak viewModel] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled, let self, let viewModel else { return }
                if viewModel.playbackPhase == .playing {
                    self.recordCurrentProgress(engine: engine, viewModel: viewModel, completed: false, isPeriodic: true)
                }
            }
        }
    }

    private func recordCurrentProgress(
        engine: LunaPlaybackEngine,
        viewModel: PlayerViewModel,
        completed: Bool,
        isPeriodic: Bool = false
    ) {
        // After an end of stream the clock can already have jumped to the full duration.
        let pos = viewModel.playbackPhase == .ended && !completed
            ? lastPosition(viewModel: viewModel, engine: engine)
            : max(0, engine.currentTime)
        let dur = max(0, max(viewModel.trackController.durationSeconds, manifest.mediaMetadata.runtimeSeconds ?? 0))
        guard completed || pos > 5 else { return }
        queue.recordProgress(
            metadata: manifest.mediaMetadata,
            positionSeconds: pos,
            durationSeconds: dur,
            completed: completed,
            isPeriodic: isPeriodic
        )
    }
}
