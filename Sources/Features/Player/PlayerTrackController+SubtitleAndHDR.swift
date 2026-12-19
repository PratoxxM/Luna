import Foundation

extension PlayerTrackController {
    var hasNorwegianAudioTrack: Bool {
        let descriptors = effectiveAudioDescriptors()
        guard !descriptors.isEmpty else { return false }
        return OriginalLanguageTrackSelector.containsNorwegianTrack(in: descriptors)
    }

    func togglePreferNorwegianAudio() {
        clearPendingTrackIntent()
        let next = !preferNorwegianAudio
        preferNorwegianAudio = next
        if let itemId = host?.sessionController.activeSession?.item.itemId ?? host?.sessionController.currentRequest?.itemId {
            preferenceStore.setPreferNorwegianAudio(next, forItemId: itemId)
        }
        let descriptors = effectiveAudioDescriptors()
        if let picked = OriginalLanguageTrackSelector.selectPreferredAudioTrack(
            in: descriptors,
            originalLanguage: host?.sessionController.activeSession?.item.originalLanguage,
            preferNorwegianAudio: next,
            effectiveSpeakerLayout: resolvedEffectiveSpeakerLayout
        ) {
            userManuallySelectedSubtitle = false
            activeAudioTrackIndex = picked.id
            if previewAudioOptions.isEmpty {
                transport.selectAudioTrack(index: picked.id)
            }
            applySmartSubtitleRule()
        }
    }

    func searchAndAttachSubtitles() {
        let priorHDRTask = takeAndCancelPendingHDRSwitchTask()
        let priorUpscaleTask = takeAndCancelPendingUpscaleReloadTask()
        let priorLateTask = takeAndCancelPendingLateSubtitlesAttachTask()
        let priorSubtitleTask = takeAndCancelPendingSubtitleActionTask(clearBusyFlags: false)
        let expectedGeneration = subtitleActionGeneration
        subtitleActionTask = Task { @MainActor [weak self] in
            await priorHDRTask?.value; await priorUpscaleTask?.value
            await priorLateTask?.value; await priorSubtitleTask?.value
            guard !Task.isCancelled, let self, self.subtitleActionGeneration == expectedGeneration else { return }
            if priorSubtitleTask != nil { isSearchingSubtitles = false; isAutoAligningSubtitles = false }
            _ = await self.performSearchAndAttachSubtitles(expectedGeneration: expectedGeneration)
            if self.subtitleActionGeneration == expectedGeneration { self.subtitleActionTask = nil }
        }
    }

    @discardableResult
    func performSearchAndAttachSubtitles(expectedGeneration: UInt64? = nil) async -> Bool {
        guard let session = activeSubtitleActionSession(expectedGeneration: expectedGeneration),
              let client = host?.sessionController.activeClient else { return false }
        isSearchingSubtitles = true
        setSubtitleSearchStatus(LunaCopy.searchingSubtitlesTitle)
        defer { finishSubtitleActionTask(expectedGeneration: expectedGeneration, isSearch: true) }
        do {
            let langs = PlaybackSubtitleSyncActionPolicy.preferredSearchLanguages(originalLanguage: session.item.originalLanguage)
            let res = try await client.searchAndAttachSubtitles(sessionId: session.sessionId, languages: langs, forced: false, cleanSdh: true)
            try Task.checkCancellation()
            guard let currentSession = activeSubtitleActionSession(expectedGeneration: expectedGeneration, requiredSessionId: session.sessionId) else {
                return false
            }
            let mergedExternals = PlaybackSubtitleSyncActionPolicy.mergedExternalSubtitles(
                existing: currentSession.tracks?.externalSubtitles ?? [], response: res
            )
            guard res.attached || !mergedExternals.isEmpty else {
                setSubtitleSearchStatus(LunaCopy.noSubtitlesFoundStatus)
                return false
            }
            let updatedSession = updatingSessionTracks(currentSession, externalSubtitles: mergedExternals, subtitleDelayMs: res.subtitleDelayMs ?? currentSession.subtitleDelayMs)
            host?.sessionController.activeSession = updatedSession
            if let delayMs = res.subtitleDelayMs { applyAndPersistSubtitleDelayMs(delayMs, syncToServer: false) }
            try await reloadExternalSubtitlesInPlace(session: updatedSession, client: client)
            try Task.checkCancellation()
            guard activeSubtitleActionSession(expectedGeneration: expectedGeneration, requiredSessionId: session.sessionId) != nil else {
                return false
            }
            if !engine.subtitleTracks.isEmpty { subtitleTracks = engine.subtitleTracks }
            let descriptors = effectiveSubtitleDescriptors()
            let targetID = SmartTrackRuleEngine.selectBestSubtitleID(forLanguage: "nob", in: descriptors)
                ?? descriptors.last(where: { $0.isExternal })?.id ?? descriptors.last?.id
            if let targetID { selectSubtitleManually(targetID) }
            setSubtitleSearchStatus(LunaCopy.subtitleAttachedStatus)
            return true
        } catch {
            handleSubtitleActionError(error, expectedGeneration: expectedGeneration, sessionId: session.sessionId, fallback: LunaCopy.noSubtitlesFoundStatus, isSearch: true)
            return false
        }
    }

    func autoAlignActiveSubtitle() {
        let priorHDRTask = takeAndCancelPendingHDRSwitchTask()
        let priorUpscaleTask = takeAndCancelPendingUpscaleReloadTask()
        let priorLateTask = takeAndCancelPendingLateSubtitlesAttachTask()
        let priorSubtitleTask = takeAndCancelPendingSubtitleActionTask(clearBusyFlags: false)
        let expectedGeneration = subtitleActionGeneration
        subtitleActionTask = Task { @MainActor [weak self] in
            await priorHDRTask?.value; await priorUpscaleTask?.value
            await priorLateTask?.value; await priorSubtitleTask?.value
            guard !Task.isCancelled, let self, self.subtitleActionGeneration == expectedGeneration else { return }
            if priorSubtitleTask != nil { isSearchingSubtitles = false; isAutoAligningSubtitles = false }
            _ = await self.performAutoAlignActiveSubtitle(expectedGeneration: expectedGeneration)
            if self.subtitleActionGeneration == expectedGeneration { self.subtitleActionTask = nil }
        }
    }

    @discardableResult
    func performAutoAlignActiveSubtitle(expectedGeneration: UInt64? = nil) async -> Bool {
        guard let session = activeSubtitleActionSession(expectedGeneration: expectedGeneration),
              let client = host?.sessionController.activeClient else { return false }
        let descriptors = effectiveSubtitleDescriptors()
        guard let activeSubID = activeSubtitleTrackIndex ?? transport.activeSubtitleTrackIndex else {
            setSubtitleAutoAlignStatus(LunaCopy.autoAlignSelectTrackFirst)
            return false
        }
        let activeSub = descriptors.first(where: { $0.id == activeSubID })
        let matchedExt = PlaybackSubtitleSyncActionPolicy.matchingExternalSubtitle(for: activeSub, in: session.tracks?.externalSubtitles ?? [])
        let resolvedTrackIndex: Int? = matchedExt != nil ? activeSub?.id : PlaybackSubtitleSyncActionPolicy.resolvedEmbeddedTrackIndex(
            for: activeSub, embeddedSubtitles: session.tracks?.embeddedSubtitles ?? [], allDescriptors: descriptors
        )
        isAutoAligningSubtitles = true
        setSubtitleAutoAlignStatus(LunaCopy.autoAligningSubtitlesTitle)
        defer { finishSubtitleActionTask(expectedGeneration: expectedGeneration, isSearch: false) }
        do {
            let res = try await client.autoAlignSubtitles(
                sessionId: session.sessionId, subtitleId: matchedExt?.id, trackIndex: resolvedTrackIndex,
                language: activeSub?.language, applyToFile: matchedExt != nil
            )
            try Task.checkCancellation()
            guard let currentSession = activeSubtitleActionSession(expectedGeneration: expectedGeneration, requiredSessionId: session.sessionId) else {
                return false
            }
            guard res.applied else {
                setSubtitleAutoAlignStatus(PlaybackSubtitleSyncActionPolicy.friendlyAlignReasonMessage(res.reason))
                return false
            }
            applyAndPersistSubtitleDelayMs(res.subtitleDelayMs, syncToServer: false)
            if let updatedSub = res.subtitle, res.appliedToFile != false {
                let merged = PlaybackSubtitleSyncActionPolicy.mergedAlignedSubtitle(existing: currentSession.tracks?.externalSubtitles ?? [], updated: updatedSub)
                let updatedSession = updatingSessionTracks(currentSession, externalSubtitles: merged, subtitleDelayMs: res.subtitleDelayMs)
                host?.sessionController.activeSession = updatedSession
                try await reloadExternalSubtitlesInPlace(session: updatedSession, client: client)
                try Task.checkCancellation()
                guard activeSubtitleActionSession(expectedGeneration: expectedGeneration, requiredSessionId: session.sessionId) != nil else {
                    return false
                }
                if !engine.subtitleTracks.isEmpty { subtitleTracks = engine.subtitleTracks }
                if let targetID = PlaybackSubtitleSyncActionPolicy.resolveReSelectionSubtitleID(
                    updatedSubtitle: updatedSub,
                    previousActiveTrack: activeSub,
                    in: effectiveSubtitleDescriptors()
                ) {
                    selectSubtitleManually(targetID)
                }
            }
            let formattedOffset = PlaybackSubtitleSyncActionPolicy.formatAlignedOffsetMs(
                offsetMs: res.offsetMs,
                resultingDelayMs: subtitleDelayMs
            )
            setSubtitleAutoAlignStatus("\(LunaCopy.subtitlesAlignedStatus) · \(formattedOffset)")
            return true
        } catch {
            handleSubtitleActionError(error, expectedGeneration: expectedGeneration, sessionId: session.sessionId, fallback: LunaCopy.subtitlesAlignFailedStatus, isSearch: false)
            return false
        }
    }

    func attachLateExternalSubtitles(sessionId: String, externalSubtitles: [TvExternalSubtitle]) {
        guard !externalSubtitles.isEmpty,
              let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted,
              let currentSession = host.sessionController.activeSession,
              currentSession.sessionId == sessionId else {
            return
        }
        let existing = currentSession.tracks?.externalSubtitles ?? []
        let merged = PlaybackSubtitleSyncActionPolicy.mergedExternalSubtitles(existing: existing, incoming: externalSubtitles)
        guard merged != existing else { return }

        host.sessionController.activeSession = updatingSessionTracks(
            currentSession, externalSubtitles: merged, subtitleDelayMs: currentSession.subtitleDelayMs
        )
        guard !isSearchingSubtitles, !isAutoAligningSubtitles else { return }

        let priorLateTask = takeAndCancelPendingLateSubtitlesAttachTask()
        let activeUpscaleTask = upscaleReloadTask
        let activeHDRTask = hdrBaseLayerSwitchTask
        let activeSubTask = subtitleActionTask
        let expectedGeneration = lateSubtitlesAttachGeneration
        lateSubtitlesAttachTask = Task { @MainActor [weak self] in
            await priorLateTask?.value
            await activeUpscaleTask?.value
            await activeHDRTask?.value
            await activeSubTask?.value
            guard !Task.isCancelled, let self, self.lateSubtitlesAttachGeneration == expectedGeneration else { return }
            _ = await self.performAttachLateExternalSubtitles(sessionId: sessionId, expectedGeneration: expectedGeneration)
            if self.lateSubtitlesAttachGeneration == expectedGeneration {
                self.lateSubtitlesAttachTask = nil
            }
        }
    }

    @discardableResult
    func performAttachLateExternalSubtitles(sessionId: String, expectedGeneration: UInt64? = nil) async -> Bool {
        guard !Task.isCancelled,
              expectedGeneration == nil || lateSubtitlesAttachGeneration == expectedGeneration,
              canCommitLiveTrackAdjustment,
              let host,
              !host.restoreController.isRestoringFromBackground,
              !isSearchingSubtitles, !isAutoAligningSubtitles,
              previewSubtitleOptions.isEmpty,
              let client = host.sessionController.activeClient,
              let currentSession = host.sessionController.activeSession,
              currentSession.sessionId == sessionId else {
            return false
        }
        do {
            try await reloadExternalSubtitlesInPlace(session: currentSession, client: client)
            try Task.checkCancellation()
            guard expectedGeneration == nil || lateSubtitlesAttachGeneration == expectedGeneration,
                  !host.sessionController.isDismissing,
                  !host.sessionController.isTeardownCompleted,
                  host.sessionController.activeSession?.sessionId == sessionId else {
                return false
            }
            if !engine.subtitleTracks.isEmpty { subtitleTracks = engine.subtitleTracks }
            if !userManuallySelectedSubtitle && (comfort.smartNordicSubtitleRule || preferNorwegianAudio) {
                applySmartSubtitleRule()
            }
            return true
        } catch {
            return false
        }
    }

    private func activeSubtitleActionSession(expectedGeneration: UInt64?, requiredSessionId: String? = nil) -> TvPlaybackSession? {
        guard !Task.isCancelled,
              expectedGeneration == nil || subtitleActionGeneration == expectedGeneration,
              let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted,
              let session = host.sessionController.activeSession else {
            return nil
        }
        if let requiredSessionId {
            return session.sessionId == requiredSessionId ? session : nil
        }
        guard !isSearchingSubtitles, !isAutoAligningSubtitles else { return nil }
        return session
    }

    private func finishSubtitleActionTask(expectedGeneration: UInt64?, isSearch: Bool) {
        guard expectedGeneration == nil || subtitleActionGeneration == expectedGeneration else { return }
        if isSearch { isSearchingSubtitles = false } else { isAutoAligningSubtitles = false }
        subtitleActionTask = nil
    }

    private func handleSubtitleActionError(_ error: Error, expectedGeneration: UInt64?, sessionId: String, fallback: String, isSearch: Bool) {
        guard expectedGeneration == nil || subtitleActionGeneration == expectedGeneration,
              let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted,
              host.sessionController.activeSession?.sessionId == sessionId else {
            return
        }
        let message: String? = (LunaCoreError.isCancellation(error) || Task.isCancelled)
            ? nil
            : LunaCopy.friendlyErrorMessage(error, fallback: fallback)
        if isSearch {
            setSubtitleSearchStatus(message)
        } else {
            setSubtitleAutoAlignStatus(message)
        }
    }

    func switchToHDR10BaseLayer() {
        if hdrBaseLayerPreSwitchOverride == nil {
            hdrBaseLayerPreSwitchOverride = comfort.dualLayerOverride
        }
        if comfort.dualLayerOverride != .forceOff {
            comfort.dualLayerOverride = .forceOff
        }
        let priorUpscaleTask = takeAndCancelPendingUpscaleReloadTask()
        let priorSubtitleTask = takeAndCancelPendingSubtitleActionTask(clearBusyFlags: true)
        let priorLateTask = takeAndCancelPendingLateSubtitlesAttachTask()
        let priorHDRTask = takeAndCancelPendingHDRSwitchTask(clearPreSwitchOverride: false)
        let expectedGeneration = hdrBaseLayerSwitchGeneration
        hdrBaseLayerSwitchTask = Task { @MainActor [weak self] in
            await priorUpscaleTask?.value
            await priorHDRTask?.value
            await priorSubtitleTask?.value
            await priorLateTask?.value
            guard !Task.isCancelled, let self, self.hdrBaseLayerSwitchGeneration == expectedGeneration else { return }
            await self.performSwitchToHDR10BaseLayer(expectedGeneration: expectedGeneration)
        }
    }

    func performSwitchToHDR10BaseLayer(expectedGeneration: UInt64? = nil) async {
        let fallbackPrevious = comfort.dualLayerOverride
        let previousOverride = hdrBaseLayerPreSwitchOverride ?? fallbackPrevious
        if comfort.dualLayerOverride != .forceOff {
            comfort.dualLayerOverride = .forceOff
        }
        defer {
            if expectedGeneration == nil || hdrBaseLayerSwitchGeneration == expectedGeneration {
                hdrBaseLayerPreSwitchOverride = nil
                hdrBaseLayerSwitchTask = nil
            }
        }
        guard let host,
              !host.sessionController.isResolving,
              !host.sessionController.isSwitchingSource,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted else {
            if expectedGeneration == nil || hdrBaseLayerSwitchGeneration == expectedGeneration {
                comfort.dualLayerOverride = previousOverride
            }
            return
        }
        let session = host.sessionController.activeSession
        do {
            try await reloadEngineWithCurrentComfort(session: session)
            guard !Task.isCancelled,
                  expectedGeneration == nil || hdrBaseLayerSwitchGeneration == expectedGeneration else {
                return
            }
            host.qosReporter.resetDolbyVisionFallback()
            syncSoftwareSubtitleDelayToTransport()
            host.qosReporter.showTransientBanner(LunaCopy.switchToHDR10BaseLayerTitle)
        } catch where LunaCoreError.isCancellation(error) || Task.isCancelled {
            if expectedGeneration == nil || hdrBaseLayerSwitchGeneration == expectedGeneration {
                comfort.dualLayerOverride = previousOverride
            }
            return
        } catch {
            if expectedGeneration == nil || hdrBaseLayerSwitchGeneration == expectedGeneration {
                comfort.dualLayerOverride = previousOverride
            }
            guard !Task.isCancelled,
                  expectedGeneration == nil || hdrBaseLayerSwitchGeneration == expectedGeneration else {
                return
            }
            host.qosReporter.showTransientBanner(
                PlayerResolvePipeline.friendlyEngineFailure(
                    error,
                    engineErrorInfo: engine.errorInfo,
                    fallback: "Kunne ikke bytte til HDR10-baselag."
                )
            )
        }
    }

    private func reloadExternalSubtitlesInPlace(
        session: TvPlaybackSession,
        client: LunaCoreClient
    ) async throws {
        if pendingTrackIntentAppliedAudio {
            clearPendingTrackIntent()
        }
        let extTracks = PlayerEngineConfigurator.externalSubtitleTracks(for: session, client: client)
        try await reloadEngineWithCurrentComfort(
            session: session,
            autoplayOverride: nil,
            externalSubtitlesOverride: extTracks
        )
        try Task.checkCancellation()
        guard let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted,
              host.sessionController.activeSession?.sessionId == session.sessionId else {
            return
        }
        syncSoftwareSubtitleDelayToTransport()
    }

    private func updatingSessionTracks(
        _ session: TvPlaybackSession,
        externalSubtitles: [TvExternalSubtitle],
        subtitleDelayMs: Int?
    ) -> TvPlaybackSession {
        let updatedTracks = TvSessionTracks(
            probeConfidence: session.tracks?.probeConfidence,
            video: session.tracks?.video,
            audio: session.tracks?.audio,
            embeddedSubtitles: session.tracks?.embeddedSubtitles,
            externalSubtitles: externalSubtitles
        )
        return TvPlaybackSession(
            sessionId: session.sessionId,
            streamToken: session.streamToken,
            roomName: session.roomName,
            hardwareProfile: session.hardwareProfile,
            item: session.item,
            selectedCandidate: session.selectedCandidate,
            stream: session.stream,
            tracks: updatedTracks,
            chapters: session.chapters,
            subtitleDelayMs: subtitleDelayMs ?? session.subtitleDelayMs,
            aetherConfig: session.aetherConfig,
            heartbeatIntervalSeconds: session.heartbeatIntervalSeconds,
            nextEpisode: session.nextEpisode
        )
    }

    func effectiveAudioDescriptors() -> [PlaybackAudioTrackDescriptor] {
        let live = transport.audioTrackDescriptors
        if !live.isEmpty { return live }
        return drawerAudioOptions.map {
            PlaybackAudioTrackDescriptor(
                id: $0.id, name: $0.rawTitle, codec: $0.codec, language: $0.languageCode,
                channels: $0.channels, isAtmos: $0.isAtmos, isDTSX: $0.isDTSX, isCommentary: $0.isCommentary
            )
        }
    }

    func effectiveSubtitleDescriptors() -> [SmartTrackDescriptor] {
        let live = transport.subtitleTrackDescriptors
        if !live.isEmpty { return live }
        return drawerSubtitleOptions.map {
            SmartTrackDescriptor(
                id: $0.id, name: $0.rawTitle, codec: "srt", language: $0.languageCode,
                isForced: $0.isForced, isHearingImpaired: $0.isHearingImpaired, isExternal: $0.isExternal
            )
        }
    }

    func captureCurrentTrackIntent() -> PlaybackTrackIntent {
        PlaybackTrackIntent.capture(
            audioTracks: effectiveAudioDescriptors(),
            activeAudioTrackID: activeAudioTrackIndex ?? transport.activeAudioTrackIndex,
            subtitleTracks: effectiveSubtitleDescriptors(),
            activeSubtitleTrackID: activeSubtitleTrackIndex ?? transport.activeSubtitleTrackIndex,
            userManuallySelectedSubtitle: userManuallySelectedSubtitle,
            subtitleDelayMs: subtitleDelayMs,
            audioDelayMs: comfort.audioDelayMs
        )
    }

    func clearPendingTrackIntent() {
        pendingTrackIntent = nil
        pendingTrackIntentAppliedAudio = false
        pendingTrackIntentAppliedSubtitle = false
        pendingTrackIntentSawSubtitlePublish = false
    }

    func updatePendingTrackIntentSubtitleDelay(_ delayMs: Int) {
        guard let existing = pendingTrackIntent else { return }
        pendingTrackIntent = PlaybackTrackIntent(
            audioIntent: existing.audioIntent,
            subtitleIntent: existing.subtitleIntent,
            subtitleDelayMs: delayMs,
            audioDelayMs: existing.audioDelayMs
        )
    }

    func syncSoftwareSubtitleDelayToTransport() {
        transport.setSoftwareSubtitleDelay(subtitleDelaySeconds)
    }

    @discardableResult
    func reapplyPendingTrackIntentIfNeeded(
        publishedAudioTracks: [LunaTrackInfo]? = nil,
        publishedSubtitleTracks: [LunaTrackInfo]? = nil,
        subtitleTracksPublished: Bool = false
    ) -> Bool {
        guard let intent = pendingTrackIntent else { return false }
        if subtitleTracksPublished {
            pendingTrackIntentSawSubtitlePublish = true
        }
        let subtitleStreamReported = subtitleTracksPublished || pendingTrackIntentSawSubtitlePublish
        let liveAudio = publishedAudioTracks.map { $0.map(PlaybackAudioTrackDescriptor.init(track:)) }
            ?? (!transport.audioTrackDescriptors.isEmpty
                ? transport.audioTrackDescriptors
                : audioTracks.map(PlaybackAudioTrackDescriptor.init(track:)))
        let currentAudioID = transport.activeAudioTrackIndex ?? activeAudioTrackIndex
        let liveSubtitles = publishedSubtitleTracks.map { $0.map(SmartTrackDescriptor.init(track:)) }
            ?? (!transport.subtitleTrackDescriptors.isEmpty
                ? transport.subtitleTrackDescriptors
                : subtitleTracks.map(SmartTrackDescriptor.init(track:)))

        subtitleDelayMs = intent.subtitleDelayMs
        syncSoftwareSubtitleDelayToTransport()

        let resolution = intent.resolve(
            audioTracks: liveAudio,
            currentActiveAudioID: currentAudioID,
            subtitleTracks: liveSubtitles,
            smartNordicRuleEnabled: comfort.smartNordicSubtitleRule,
            effectiveSpeakerLayout: resolvedEffectiveSpeakerLayout
        )

        if !liveAudio.isEmpty {
            if let targetAudioID = resolution.selectedAudioTrackID {
                if currentAudioID != targetAudioID {
                    transport.selectAudioTrack(index: targetAudioID)
                }
                activeAudioTrackIndex = targetAudioID
            }
            pendingTrackIntentAppliedAudio = true
        }

        if intent.subtitleIntent == .off {
            if (transport.activeSubtitleTrackIndex ?? activeSubtitleTrackIndex) != nil {
                transport.clearSubtitle()
            }
            activeSubtitleTrackIndex = nil
            userManuallySelectedSubtitle = true
            if !liveSubtitles.isEmpty || (subtitleStreamReported && pendingTrackIntentAppliedAudio) {
                pendingTrackIntentAppliedSubtitle = true
            }
        } else if !liveSubtitles.isEmpty {
            switch resolution.subtitleResolution {
            case .clear:
                if (transport.activeSubtitleTrackIndex ?? activeSubtitleTrackIndex) != nil {
                    transport.clearSubtitle()
                }
                activeSubtitleTrackIndex = nil
            case .select(let targetSubID):
                if (transport.activeSubtitleTrackIndex ?? activeSubtitleTrackIndex) != targetSubID {
                    transport.selectSubtitleTrack(index: targetSubID)
                }
                activeSubtitleTrackIndex = targetSubID
            case .keepCurrent:
                activeSubtitleTrackIndex = transport.activeSubtitleTrackIndex ?? activeSubtitleTrackIndex
            }
            userManuallySelectedSubtitle = resolution.preserveManualSubtitleLock

            let isExplicitOrDirectMatch: Bool = {
                if resolution.preserveManualSubtitleLock { return true }
                if case .matching = intent.subtitleIntent {
                    if case .select = resolution.subtitleResolution { return true }
                }
                return false
            }()
            if !liveAudio.isEmpty || isExplicitOrDirectMatch {
                pendingTrackIntentAppliedSubtitle = true
            }
        } else {
            if case .matching(_, _, _, let wasExplicit) = intent.subtitleIntent {
                userManuallySelectedSubtitle = wasExplicit
            }
            if subtitleStreamReported && pendingTrackIntentAppliedAudio {
                pendingTrackIntentAppliedSubtitle = true
            }
        }

        if pendingTrackIntentAppliedAudio && pendingTrackIntentAppliedSubtitle {
            clearPendingTrackIntent()
        }
        return true
    }

    var drawerAudioOptions: [PlayerDrawerAudioOption] {
        if !previewAudioOptions.isEmpty { return previewAudioOptions }
        return audioTracks.map {
            PlayerDrawerAudioOption(
                id: $0.id, languageCode: $0.language, rawTitle: $0.name, codec: $0.codec,
                profile: $0.profile, channelLayout: $0.channelLayout, channels: Int($0.channels),
                isAtmos: $0.isAtmos, isDTSX: $0.isDTSX, isCommentary: $0.isCommentary
            )
        }
    }

    var drawerSubtitleOptions: [PlayerDrawerSubtitleOption] {
        if !previewSubtitleOptions.isEmpty { return previewSubtitleOptions }
        let useBitmapOCR = comfort.recognizesBitmapSubtitleText
        return subtitleTracks.map {
            PlayerDrawerSubtitleOption(
                id: $0.id,
                languageCode: $0.language,
                rawTitle: $0.name,
                codec: $0.codec,
                isForced: $0.isForced,
                isHearingImpaired: $0.isHearingImpaired,
                isExternal: $0.isExternal,
                isOCRConverted: useBitmapOCR && PlayerDrawerSubtitleOption.isBitmapCodec($0.codec)
            )
        }
    }

    func activeChapter(at timeSeconds: Double) -> PlaybackChapter? {
        guard !chapters.isEmpty, timeSeconds.isFinite else { return nil }
        return chapters.first { timeSeconds >= $0.startSeconds && timeSeconds < $0.endSeconds }
            ?? chapters.last { timeSeconds >= $0.startSeconds }
    }

    func rebuildMergedChapters() {
        let probeCh = host?.sessionController.activeSession?.chapters ?? []
        let dur = host?.sessionController.effectiveDurationSeconds ?? durationSeconds
        let merged = PlaybackChapter.merge(probeChapters: probeCh, engineChapters: engineChapters, mediaDuration: dur)
        if chapters != merged { chapters = merged }
    }
}
