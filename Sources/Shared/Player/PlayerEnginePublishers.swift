import Foundation
import AVFoundation
import Combine
import LunaEngine

extension PlayerViewModel {
    private func bindSessionEquatable<P: Publisher>(
        _ publisher: P,
        to keyPath: ReferenceWritableKeyPath<PlayerSessionController, P.Output>
    ) where P.Failure == Never, P.Output: Equatable {
        publisher
            .sink { [weak self] value in
                guard let self, self.sessionController[keyPath: keyPath] != value else { return }
                self.sessionController[keyPath: keyPath] = value
            }
            .store(in: &cancellables)
    }

    private func bindQoSEquatable<P: Publisher>(
        _ publisher: P,
        to keyPath: ReferenceWritableKeyPath<PlayerQoSReporter, P.Output>
    ) where P.Failure == Never, P.Output: Equatable {
        publisher
            .sink { [weak self] value in
                guard let self, self.qosReporter[keyPath: keyPath] != value else { return }
                self.qosReporter[keyPath: keyPath] = value
            }
            .store(in: &cancellables)
    }

    func bindEnginePublishers() {
        engine.$playbackPhase
            .sink { [weak self] phase in
                guard let self else { return }
                self.sessionController.handleObservedPlaybackPhaseChange(
                    phase,
                    errorInfo: self.engine.errorInfo
                )
            }
            .store(in: &cancellables)

        engine.clock.currentTimePublisher
            .sink { [weak self] time in
                self?.sessionController.observePlaybackClockTick(time)
            }
            .store(in: &cancellables)

        bindSessionEquatable(engine.$hasFirstFrameReadyForDisplay, to: \.hasFirstFrameReadyForDisplay)
        bindSessionEquatable(engine.$isAwaitingDisplaySwitch, to: \.isAwaitingDisplaySwitch)
        engine.$startupProgress
            .sink { [weak self] progress in
                self?.sessionController.startupState.updateEngineStartupFraction(progress?.fraction)
            }
            .store(in: &cancellables)

        engine.$duration
            .sink { [weak self] dur in
                guard let self, self.trackController.durationSeconds != dur else { return }
                self.trackController.durationSeconds = dur
                self.trackController.rebuildMergedChapters()
            }
            .store(in: &cancellables)

        engine.$mediaChapters
            .sink { [weak self] ch in
                guard let self, self.trackController.engineChapters != ch else { return }
                self.trackController.engineChapters = ch
                self.trackController.rebuildMergedChapters()
            }
            .store(in: &cancellables)

        bindQoSEquatable(engine.$videoFormat, to: \.videoFormat)
        bindQoSEquatable(engine.$dynamicRangeState, to: \.dynamicRangeState)
        bindQoSEquatable(engine.$sourceDVProfile, to: \.sourceDVProfile)
        bindQoSEquatable(engine.$dolbyVisionConversion, to: \.dolbyVisionConversion)
        bindQoSEquatable(engine.$dolbyVisionFoldState, to: \.dolbyVisionFoldState)
        bindQoSEquatable(engine.$videoRoute, to: \.videoRoute)
        bindQoSEquatable(engine.$audioDelivery, to: \.audioDelivery)
        bindQoSEquatable(engine.$sourceVideoCodecName, to: \.sourceVideoCodecName)
        bindQoSEquatable(engine.$sourceVideoWidth, to: \.sourceVideoWidth)
        bindQoSEquatable(engine.$sourceVideoHeight, to: \.sourceVideoHeight)
        bindQoSEquatable(engine.$sourceVideoFrameRate, to: \.sourceVideoFrameRate)
        bindQoSEquatable(engine.$activeVideoDecoder, to: \.activeVideoDecoder)
        bindQoSEquatable(engine.$activeAudioDecoder, to: \.activeAudioDecoder)
        bindQoSEquatable(engine.$activeUpscale, to: \.activeUpscale)

        engine.diagnostics.liveTelemetryPublisher
            .sink { [weak self] telemetry in
                self?.qosReporter.ingestDiagnosticsTelemetry(telemetry)
            }
            .store(in: &cancellables)

        engine.$audioTracks
            .sink { [weak self] tracks in
                self?.handlePublishedAudioTracks(tracks)
            }
            .store(in: &cancellables)
        engine.$activeAudioTrackIndex
            .sink { [weak self] idx in
                guard let self, self.trackController.activeAudioTrackIndex != idx else { return }
                self.trackController.activeAudioTrackIndex = idx
            }
            .store(in: &cancellables)

        engine.$subtitleTracks
            .sink { [weak self] tracks in
                self?.handlePublishedSubtitleTracks(tracks)
            }
            .store(in: &cancellables)
        engine.$activeSubtitleTrackIndex
            .sink { [weak self] idx in
                guard let self, self.trackController.activeSubtitleTrackIndex != idx else { return }
                self.trackController.activeSubtitleTrackIndex = idx
            }
            .store(in: &cancellables)

        engine.$nativeSubtitleSelectionState
            .sink { [weak self] selectionState in
                self?.trackController.handleNativeSubtitleSelectionState(selectionState)
            }
            .store(in: &cancellables)

        engine.$fontAttachments
            .sink { [weak self] attachments in
                guard let self,
                      !self.sessionController.isDismissing,
                      !self.sessionController.isTeardownCompleted else {
                    return
                }
                self.sessionController.embeddedFontRegistry.ingest(attachments: attachments)
            }
            .store(in: &cancellables)

        engine.systemCaptionRequest
            .sink { [weak self] request in
                self?.trackController.handleSystemCaptionRequest(request)
            }
            .store(in: &cancellables)

        engine.remoteSkipInterval = comfort.skipStep.stepSeconds
        engine.setNowPlayingCommandObserver { [weak self] command in
            guard let self else { return false }
            if command == .pause || command == .togglePlayPause {
                Task { @MainActor [weak self] in
                    await self?.qosReporter.sendHeartbeatOnce(overrideState: nil)
                }
            }
            return false
        }

        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .sink { [weak self] notification in
                let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                let reason = rawReason.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    #if os(iOS)
                    if reason == .oldDeviceUnavailable, self.transport.state == .playing {
                        let wasSonosAce = self.trackController.audioRouteClassification.isSonosAce
                        self.transport.pause()
                        self.qosReporter.showTransientBanner(
                            wasSonosAce ? "Sonos Ace frakoblet · Pauset" : "Hodetelefoner frakoblet · Pauset"
                        )
                        Task { @MainActor [weak self] in
                            await self?.qosReporter.sendHeartbeatOnce(overrideState: "paused")
                        }
                    }
                    #endif
                    self.trackController.handleAudioRouteChange()
                }
            }
            .store(in: &cancellables)
    }

    func handlePublishedAudioTracks(_ tracks: [LunaTrackInfo]) {
        if trackController.audioTracks != tracks {
            trackController.audioTracks = tracks
        }
        if trackController.reapplyPendingTrackIntentIfNeeded(publishedAudioTracks: tracks) {
            return
        }
        if comfort.smartNordicSubtitleRule &&
            !sessionController.isResolving &&
            !sessionController.isSpeculativeWarmMountInFlight &&
            !sessionController.isSwitchingSource &&
            !trackController.userManuallySelectedSubtitle &&
            !trackController.subtitleTracks.isEmpty {
            trackController.applySmartSubtitleRule(publishedAudioTracks: tracks)
        }
    }

    func handlePublishedSubtitleTracks(_ tracks: [LunaTrackInfo]) {
        if trackController.subtitleTracks != tracks {
            trackController.subtitleTracks = tracks
        }
        if trackController.reapplyPendingTrackIntentIfNeeded(
            publishedSubtitleTracks: tracks,
            subtitleTracksPublished: true
        ) {
            return
        }
        if comfort.smartNordicSubtitleRule &&
            !sessionController.isResolving &&
            !sessionController.isSpeculativeWarmMountInFlight &&
            !sessionController.isSwitchingSource &&
            !trackController.userManuallySelectedSubtitle &&
            !tracks.isEmpty {
            trackController.applySmartSubtitleRule(publishedSubtitleTracks: tracks)
        }
    }
}
