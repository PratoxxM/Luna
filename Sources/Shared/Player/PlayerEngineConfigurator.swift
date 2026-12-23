import Foundation
import LunaEngine

/// Thin adapter delegating room, Dolby Vision, audio, and 7.85.0 buffer policy resolution
/// to `LunaRoomProfileResolver` in `LunaEngineCore`.
@MainActor
enum PlayerEngineConfigurator {
    struct BuiltLoadOptions: Equatable, Sendable {
        let configuration: LunaLoadConfiguration
        let effectiveSpeakerLayout: String
    }

    private nonisolated static func untaggedVideoColorHint(for candidate: TvCandidateInfo) -> LunaUntaggedVideoColor {
        if candidate.dvProfile != nil {
            return .standard
        }
        let range = (candidate.videoRangeType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !range.isEmpty, !range.contains("dv"), !range.contains("dolby") else {
            return .standard
        }
        if range.contains("hlg") {
            return .hlg
        }
        if range.contains("hdr10") || range == "hdr" || range.contains("pq") {
            return .hdr10
        }
        return .standard
    }

    private nonisolated static func isFastLocalTier(for session: TvPlaybackSession) -> Bool {
        let sourceLower = session.selectedCandidate.source
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let tierLower = (session.selectedCandidate.tier ?? session.selectedCandidate.source)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let forbidden = ["infinidysk", "vfs", "easynews", "archive", "remote"]
        if forbidden.contains(where: { sourceLower.contains($0) || tierLower.contains($0) }) {
            return false
        }
        return (sourceLower == "local" || sourceLower == "nvme" || sourceLower == "ssd")
            && (tierLower == "ssd" || tierLower == "nvme" || tierLower == "local")
    }

    nonisolated static func shouldSkipContainerAttachments(
        session: TvPlaybackSession?,
        isFastLocalTier: Bool
    ) -> Bool {
        if isFastLocalTier { return false }
        guard let session else { return true }
        if let embedded = session.tracks?.embeddedSubtitles,
           embedded.contains(where: {
               let codec = ($0.codec ?? "").lowercased()
               return codec.contains("ass") || codec.contains("ssa")
           }) {
            return false
        }
        let origLang = (session.item.originalLanguage ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if origLang == "ja" || origLang == "jpn" {
            return false
        }
        let combined = [
            session.item.title,
            session.item.seriesTitle ?? "",
            session.selectedCandidate.displayHeadline,
            session.selectedCandidate.releaseTitle
        ].joined(separator: " ").lowercased()
        if combined.contains("anime") || combined.contains("subsplease") || combined.contains("erai-raws") {
            return false
        }
        return true
    }

    nonisolated static func externalSubtitleTracks(
        for session: TvPlaybackSession,
        client: LunaCoreClient
    ) -> [LunaExternalSubtitleTrack] {
        (session.tracks?.externalSubtitles ?? []).compactMap { sub in
            guard let fullURL = client.buildAbsoluteURL(sub.url) else { return nil }
            return LunaExternalSubtitleTrack(
                url: fullURL,
                name: sub.name,
                language: sub.language,
                isForced: sub.isForced ?? false,
                isHearingImpaired: sub.isHearingImpaired ?? false,
                isDefault: sub.isDefault ?? false,
                httpHeaders: client.streamHTTPHeaders(for: fullURL),
                formatHint: sub.format ?? "srt"
            )
        }
    }

    private nonisolated static func parseServerHDR10PlusHandling(_ raw: String?) -> LunaHDR10PlusHandling? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "keep": return .keep
        case "strip": return .strip
        default: return nil
        }
    }

    static func buildLoadOptions(
        session: TvPlaybackSession,
        client: LunaCoreClient,
        comfort: ComfortPreferences,
        audioEnhancement: AudioEnhancementMode,
        audioDelaySeconds: Double,
        autoplay: Bool = true,
        suppressInitialSubtitleSelection: Bool = false,
        preferNorwegianAudio: Bool = false,
        binauralAudioActive: Bool = false,
        displayCapabilities: LunaDisplayCapabilities = LunaPlaybackEngine.displayCapabilities,
        deviceCapabilities: TvDeviceCapabilities? = PlayerAudioSessionCoordinator.currentHDMIAudioCapabilities(),
        memoryProfile: DeviceMemoryProfile = DeviceHardwareCapabilities.memoryProfile,
        availableMemoryBytes: UInt64 = DeviceHardwareCapabilities.availableMemoryBytes()
    ) -> BuiltLoadOptions {
        let cfg = session.aetherConfig
        let resolvedStreamURL = client.buildAbsoluteURL(session.stream.url)
        let isFastLocal = isFastLocalTier(for: session)
        let isSameOrigin = resolvedStreamURL.map { client.isSameOrigin($0) } ?? true
        let effectiveAudioEnhancement: AudioEnhancementMode = (audioEnhancement == .reference)
            ? (AudioEnhancementMode.fromServerValue(cfg.audioEnhancement) ?? audioEnhancement)
            : audioEnhancement

        let layoutInput = makeRoomProfileInput(
            roomProfileLock: comfort.roomProfileLock,
            dualLayerOverride: comfort.dualLayerOverride,
            speakerLayoutOverride: comfort.speakerLayoutOverride,
            displayCapabilities: displayCapabilities,
            deviceCapabilities: deviceCapabilities,
            session: session,
            baseAudioShaping: comfort.buildAudioShaping(
                enhancement: effectiveAudioEnhancement,
                binaural: binauralAudioActive,
                effectiveSpeakerLayoutOverride: "7.1.4"
            ),
            isBinauralRouteActive: binauralAudioActive,
            isFastLocalTier: isFastLocal,
            isSameOrigin: isSameOrigin,
            memoryProfile: memoryProfile,
            availableMemoryBytes: availableMemoryBytes
        )
        let profile = LunaRoomProfileResolver.resolve(layoutInput)

        var options = LunaLoadConfiguration()
        options.autoplay = autoplay
        options.httpHeaders = resolvedStreamURL.map { client.streamHTTPHeaders(for: $0) } ?? client.streamHTTPHeaders()
        options.matchContentEnabled = cfg.matchContentEnabled
        options.untaggedVideoColor = untaggedVideoColorHint(for: session.selectedCandidate)
        options.inverseTelecine = .auto
        options.attemptsHDRMasterOnUnprovenPanel = true
        options.panelPresentsDolbyVision = false
        options.panelIsInHDRMode = false
        options.audioBridgeMode = cfg.audioBridgeMode == "lossless" ? .lossless : .surroundCompat
        options.audioDelaySeconds = audioDelaySeconds

        if preferNorwegianAudio || session.item.originalLanguage != nil {
            options.preferredAudioLanguages = OriginalLanguageTrackSelector.preferredAudioLanguageCodes(
                forOriginalLanguage: session.item.originalLanguage,
                preferNorwegianAudio: preferNorwegianAudio
            )
        } else {
            options.preferredAudioLanguages = cfg.preferredAudioLanguages ?? ["nob", "nor", "no", "eng"]
        }

        // When smart Nordic rule is enabled or an in-place source switch carries explicit track intent,
        // evaluate/select subtitles deterministically right after load so no unwanted initial subtitle flashes.
        let effectiveSmartNordic = cfg.smartNordicSubtitleRule ?? comfort.smartNordicSubtitleRule
        options.preferredSubtitleLanguages = (effectiveSmartNordic || suppressInitialSubtitleSelection)
            ? []
            : (cfg.preferredSubtitleLanguages ?? ["nob", "nor", "no", "eng"])
        options.skipsContainerAttachments = shouldSkipContainerAttachments(
            session: session,
            isFastLocalTier: isFastLocal
        )
        options.readsContainerAttachmentsAtOpen = false
        options.recognizesBitmapSubtitleText = comfort.recognizesBitmapSubtitleText
        options.serveIFramePlaylist = false
        options.declaredDurationSeconds = cfg.declaredDurationSeconds ?? session.stream.declaredDurationSeconds
        options.sharesSourceBytes = cfg.sharesSourceBytes ?? false

        profile.apply(to: &options)

        options.generatesBackgroundScrubPreviews = BackgroundScrubPreviewPolicy.shouldGenerate(
            availableMemoryBytes: availableMemoryBytes,
            playbackMemoryShedFloorBytes: memoryProfile.playbackMemoryShedFloorBytes,
            source: session.selectedCandidate.source,
            tier: session.selectedCandidate.tier,
            supportsByteRanges: session.stream.supportsByteRanges,
            preferDualLayerDolbyVision: options.preferDualLayerDolbyVision,
            dvProfile: session.selectedCandidate.dvProfile,
            dvEnhancementLayer: session.selectedCandidate.dvEnhancementLayer,
            requiresSoftwareVideoDecode: session.selectedCandidate.requiresSoftwareVideoDecode(),
            serverConfigured: cfg.generatesBackgroundScrubPreviews
        )

        let effectiveLowResMode = LowResUpscaleMode.fromServerValue(cfg.lowResUpscaleMode) ?? comfort.lowResUpscaleMode
        applyUpscaleSettings(
            lowResMode: effectiveLowResMode,
            serverUpscalesFullHDVideo: cfg.upscalesFullHDVideo,
            to: &options
        )
        options.externalSubtitles = externalSubtitleTracks(for: session, client: client)

        return BuiltLoadOptions(
            configuration: options,
            effectiveSpeakerLayout: profile.audioPolicy.effectiveSpeakerLayout
        )
    }

    nonisolated static func makeRoomProfileInput(
        roomProfileLock: RoomProfileLockMode,
        dualLayerOverride: DualLayerOverrideMode = .auto,
        speakerLayoutOverride: SpeakerLayoutOverrideMode = .auto,
        displayCapabilities: LunaDisplayCapabilities? = nil,
        deviceCapabilities: TvDeviceCapabilities? = nil,
        session: TvPlaybackSession?,
        baseAudioShaping: LunaAudioShaping = .init(),
        isBinauralRouteActive: Bool = false,
        isFastLocalTier: Bool = true,
        isSameOrigin: Bool = true,
        memoryProfile: DeviceMemoryProfile? = nil,
        availableMemoryBytes: UInt64 = 6 * 1_073_741_824
    ) -> LunaRoomProfileInput {
        let cfg = session?.aetherConfig
        return LunaRoomProfileInput(
            roomLock: roomProfileLock.lunaRoomLock,
            dualLayerPreference: dualLayerOverride.lunaDualLayerPreference,
            speakerLayoutPreference: speakerLayoutOverride.lunaSpeakerLayoutPreference,
            manualSpeakerLayoutOverride: nil,
            displayCapabilities: displayCapabilities,
            supportsAtmosAudio: deviceCapabilities?.supportsAtmos,
            maxAudioChannels: deviceCapabilities?.maxAudioChannels,
            sessionRoomName: session?.roomName ?? "",
            sessionHardwareProfile: session?.hardwareProfile ?? "",
            serverObjectAudioMode: cfg?.objectAudioRendering?.mode,
            serverObjectAudioLayout: cfg?.objectAudioRendering?.layout,
            serverPreferDualLayerDolbyVision: cfg?.preferDualLayerDolbyVision,
            serverFoldsDolbyVisionFEL: cfg?.foldsDolbyVisionFEL,
            serverDolbyVisionHandling: cfg.map { DualLayerOverrideMode.fromServerDolbyVisionHandling($0.dolbyVisionHandling) },
            serverPreferHDR10PlusOverForcedDolbyVision: cfg?.preferHDR10PlusOverForcedDolbyVision,
            serverHDR10PlusHandling: parseServerHDR10PlusHandling(cfg?.hdr10PlusHandling),
            allowsDualLayerDolbyVision: session?.selectedCandidate.canCarryDualLayerDolbyVision ?? false,
            allowsForcedDualLayerDolbyVision: session?.selectedCandidate.allowsDualLayerDolbyVisionWhenForced ?? false,
            baseAudioShaping: baseAudioShaping,
            isBinauralRouteActive: isBinauralRouteActive,
            isFastLocalTier: isFastLocalTier,
            isSameOrigin: isSameOrigin,
            serverMaxConcurrentSourceRequests: cfg?.maxConcurrentSourceRequests,
            availableMemoryBytes: availableMemoryBytes,
            maxSessionCacheByteBudget: memoryProfile?.sessionCacheByteBudget ?? 4 * 1_073_741_824,
            sessionCacheFreeReserveBytes: memoryProfile?.sessionCacheFreeReserveBytes ?? 2 * 1_073_741_824,
            sessionCacheMemoryReserveBytes: memoryProfile?.sessionCacheMemoryReserveBytes ?? 1_024 * 1_048_576,
            retainsSessionCacheAfterStop: memoryProfile?.retainsSessionCacheAfterStop ?? false
        )
    }

    nonisolated static func resolvedEffectiveSpeakerLayout(
        comfortSpeakerLayoutOverride: SpeakerLayoutOverrideMode,
        comfortEffectiveSpeakerLayout: String,
        roomProfileLock: RoomProfileLockMode = .auto,
        session: TvPlaybackSession?,
        displayCapabilities: LunaDisplayCapabilities? = nil,
        deviceCapabilities: TvDeviceCapabilities? = nil
    ) -> String {
        if comfortSpeakerLayoutOverride != .auto {
            return comfortEffectiveSpeakerLayout
        }
        let input = makeRoomProfileInput(
            roomProfileLock: roomProfileLock,
            speakerLayoutOverride: comfortSpeakerLayoutOverride,
            displayCapabilities: displayCapabilities,
            deviceCapabilities: deviceCapabilities,
            session: session
        )
        return LunaRoomProfileResolver.resolve(input).audioPolicy.effectiveSpeakerLayout
    }

    struct ReloadComfortSnapshot {
        let lowResUpscaleMode: LowResUpscaleMode
        let recognizesBitmapSubtitleText: Bool
        let audioDelaySeconds: Double
        let baseProfileInput: LunaRoomProfileInput
    }

    static func captureReloadComfortSnapshot(
        comfort: ComfortPreferences,
        audioEnhancement: AudioEnhancementMode,
        audioDelaySeconds: Double,
        binauralAudioActive: Bool = false,
        session: TvPlaybackSession? = nil,
        displayCapabilities: LunaDisplayCapabilities = LunaPlaybackEngine.displayCapabilities,
        deviceCapabilities: TvDeviceCapabilities? = PlayerAudioSessionCoordinator.currentHDMIAudioCapabilities(),
        memoryProfile: DeviceMemoryProfile = DeviceHardwareCapabilities.memoryProfile,
        availableMemoryBytes: UInt64 = DeviceHardwareCapabilities.availableMemoryBytes()
    ) -> ReloadComfortSnapshot {
        let input = makeRoomProfileInput(
            roomProfileLock: comfort.roomProfileLock,
            dualLayerOverride: comfort.dualLayerOverride,
            speakerLayoutOverride: comfort.speakerLayoutOverride,
            displayCapabilities: displayCapabilities,
            deviceCapabilities: deviceCapabilities,
            session: session,
            baseAudioShaping: comfort.buildAudioShaping(
                enhancement: audioEnhancement,
                binaural: binauralAudioActive,
                effectiveSpeakerLayoutOverride: "7.1.4"
            ),
            isBinauralRouteActive: binauralAudioActive,
            isFastLocalTier: session.map { isFastLocalTier(for: $0) } ?? true,
            memoryProfile: memoryProfile,
            availableMemoryBytes: availableMemoryBytes
        )
        return ReloadComfortSnapshot(
            lowResUpscaleMode: comfort.lowResUpscaleMode,
            recognizesBitmapSubtitleText: comfort.recognizesBitmapSubtitleText,
            audioDelaySeconds: audioDelaySeconds,
            baseProfileInput: input
        )
    }

    nonisolated static func applyRestoreDisplayAndUpscaleOptions(
        _ snapshot: ReloadComfortSnapshot,
        session: TvPlaybackSession?,
        to options: inout LunaLoadConfiguration
    ) {
        var input = snapshot.baseProfileInput
        if let session {
            let cfg = session.aetherConfig
            input.sessionRoomName = session.roomName
            input.sessionHardwareProfile = session.hardwareProfile
            input.serverObjectAudioMode = cfg.objectAudioRendering?.mode
            input.serverObjectAudioLayout = cfg.objectAudioRendering?.layout
            input.serverPreferDualLayerDolbyVision = cfg.preferDualLayerDolbyVision
            input.serverFoldsDolbyVisionFEL = cfg.foldsDolbyVisionFEL
            input.serverDolbyVisionHandling = DualLayerOverrideMode.fromServerDolbyVisionHandling(
                cfg.dolbyVisionHandling
            )
            input.serverPreferHDR10PlusOverForcedDolbyVision = cfg.preferHDR10PlusOverForcedDolbyVision
            input.serverHDR10PlusHandling = parseServerHDR10PlusHandling(cfg.hdr10PlusHandling)
            input.allowsDualLayerDolbyVision = session.selectedCandidate.canCarryDualLayerDolbyVision
            input.allowsForcedDualLayerDolbyVision = session.selectedCandidate.allowsDualLayerDolbyVisionWhenForced
        }
        let profile = LunaRoomProfileResolver.resolve(input)
        profile.applyReloadPolicies(to: &options)

        let effectiveLowRes = LowResUpscaleMode.fromServerValue(session?.aetherConfig.lowResUpscaleMode) ?? snapshot.lowResUpscaleMode
        applyUpscaleSettings(
            lowResMode: effectiveLowRes,
            serverUpscalesFullHDVideo: session?.aetherConfig.upscalesFullHDVideo,
            to: &options
        )
        options.skipsContainerAttachments = shouldSkipContainerAttachments(
            session: session,
            isFastLocalTier: input.isFastLocalTier
        )
        options.readsContainerAttachmentsAtOpen = false
        options.recognizesBitmapSubtitleText = snapshot.recognizesBitmapSubtitleText
        options.audioDelaySeconds = snapshot.audioDelaySeconds
    }

    private nonisolated static func applyUpscaleSettings(
        lowResMode: LowResUpscaleMode,
        serverUpscalesFullHDVideo: Bool? = nil,
        to options: inout LunaLoadConfiguration
    ) {
        let policy = UpscaleLoadPolicy.resolve(lowResMode: lowResMode)
        options.upscalesLowResolutionVideo = policy.upscalesLowResolutionVideo
        options.upscaleScaler = policy.scaler
        let effectiveFullHD = (lowResMode != .off ? serverUpscalesFullHDVideo : nil) ?? policy.upscalesFullHDVideo
        options.upscalesFullHDVideo = effectiveFullHD
        let usesRadialLanczos = effectiveFullHD
            || (policy.upscalesLowResolutionVideo && policy.scaler != .lineArt)
        options.ewaLanczos = usesRadialLanczos
            ? LunaEWALanczosSettings(filter: .ewaLanczosSharp, antiringing: 0.5, sigmoid: true)
            : nil
    }
}
