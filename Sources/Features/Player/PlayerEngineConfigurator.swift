import Foundation
import AetherBridge

/// Pure `AetherEngine` `LoadOptions`, speaker-layout, MetalFX, and capability helpers.
@MainActor
enum PlayerEngineConfigurator {
    nonisolated static func untaggedVideoColorHint(for candidate: TvCandidateInfo) -> UntaggedVideoColor {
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

    nonisolated static func externalSubtitleTracks(
        for session: TvPlaybackSession,
        client: LunaCoreClient
    ) -> [ExternalSubtitleTrack] {
        (session.tracks?.externalSubtitles ?? []).compactMap { sub in
            guard let fullURL = client.buildAbsoluteURL(sub.url) else { return nil }
            return ExternalSubtitleTrack(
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
        displayCapabilities: DisplayCapabilities = AetherEngine.displayCapabilities,
        deviceCapabilities: TvDeviceCapabilities? = PlayerAudioSessionCoordinator.currentHDMIAudioCapabilities(),
        memoryProfile: DeviceMemoryProfile = DeviceHardwareCapabilities.memoryProfile,
        availableMemoryBytes: UInt64 = DeviceHardwareCapabilities.availableMemoryBytes()
    ) -> LoadOptions {
        let cfg = session.aetherConfig
        var options = LoadOptions()

        let resolvedStreamURL = client.buildAbsoluteURL(session.stream.url)
        options.autoplay = autoplay
        options.httpHeaders = resolvedStreamURL.map { client.streamHTTPHeaders(for: $0) } ?? client.streamHTTPHeaders()

        applyDolbyVisionAndRoomPolicy(
            roomProfileLock: comfort.roomProfileLock,
            dualLayerOverride: comfort.dualLayerOverride,
            supportsHDR: displayCapabilities.supportsHDR,
            supportsDolbyVision: displayCapabilities.supportsDolbyVision,
            supportsHDR10: displayCapabilities.supportsHDR10,
            fallbackRoomName: session.roomName,
            fallbackHardwareProfile: session.hardwareProfile,
            allowsDualLayer: session.selectedCandidate.canCarryDualLayerDolbyVision,
            allowsForcedDualLayer: session.selectedCandidate.allowsDualLayerDolbyVisionWhenForced,
            cfgPreferDualLayer: cfg.preferDualLayerDolbyVision,
            cfgFoldsFEL: cfg.foldsDolbyVisionFEL ?? true,
            cfgDolbyVisionHandling: cfg.dolbyVisionHandling,
            cfgConfirmAtmos: cfg.confirmAtmos ?? true,
            to: &options
        )

        options.dualLayerRoute = .softwareHost
        options.matchContentEnabled = cfg.matchContentEnabled
        options.displayCriteriaOwner = .engine
        options.untaggedVideoColor = untaggedVideoColorHint(for: session.selectedCandidate)
        options.inverseTelecine = .auto
        options.attemptsHDRMasterOnUnprovenPanel = cfg.attemptsHDRMasterOnUnprovenPanel ?? true

        // Let AetherEngine inspect HDMI capabilities directly via AVPlayer.availableHDRModes
        options.panelPresentsDolbyVision = false
        options.panelIsInHDRMode = false

        options.audioBridgeMode = cfg.audioBridgeMode == "lossless" ? .lossless : .surroundCompat
        options.audioDelaySeconds = audioDelaySeconds
        let effectiveLayout = resolvedEffectiveSpeakerLayout(
            comfortSpeakerLayoutOverride: comfort.speakerLayoutOverride,
            comfortEffectiveSpeakerLayout: comfort.effectiveSpeakerLayout,
            roomProfileLock: comfort.roomProfileLock,
            session: session,
            displayCapabilities: displayCapabilities,
            deviceCapabilities: deviceCapabilities
        )
        let effectiveBinaural = AudioBinauralPolicy.effectiveBinauralFlag(
            isBinauralRouteActive: binauralAudioActive,
            effectiveSpeakerLayout: effectiveLayout
        )
        options.audioShaping = comfort.buildAudioShaping(
            enhancement: audioEnhancement,
            binaural: effectiveBinaural,
            effectiveSpeakerLayoutOverride: effectiveLayout
        )
        applySpeakerLayoutOverride(
            comfort.speakerLayoutOverride,
            effectiveSpeakerLayout: effectiveLayout,
            roomProfileLock: comfort.roomProfileLock,
            session: session,
            to: &options
        )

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
        options.preferredSubtitleLanguages = (comfort.smartNordicSubtitleRule || suppressInitialSubtitleSelection)
            ? []
            : (cfg.preferredSubtitleLanguages ?? ["nob", "nor", "no", "eng"])
        options.skipsContainerAttachments = false
        options.readsContainerAttachmentsAtOpen = false
        options.recognizesBitmapSubtitleText = comfort.effectiveRecognizesBitmapSubtitleText()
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
        options.serveIFramePlaylist = cfg.serveIFramePlaylist ?? false

        let sourceLower = session.selectedCandidate.source
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let isEasynews = sourceLower.contains("easynews")
        let tierLower = (session.selectedCandidate.tier ?? session.selectedCandidate.source)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let isFastLocalTier = !isEasynews && (tierLower == "ssd" || tierLower == "nvme" || tierLower == "local")
        let isSameOrigin = resolvedStreamURL.map { client.isSameOrigin($0) } ?? true
        options.maxConcurrentSourceRequests = memoryProfile.maxConcurrentSourceRequests(
            isFastLocalTier: isFastLocalTier,
            isSameOrigin: isSameOrigin,
            serverConfigured: cfg.maxConcurrentSourceRequests
        )
        options.progressiveSegmentDelivery = true
        options.sessionCacheByteBudget = memoryProfile.sessionCacheByteBudget(
            availableMemoryBytes: availableMemoryBytes
        )
        options.sessionCacheFreeReserveBytes = memoryProfile.sessionCacheFreeReserveBytes
        options.retainsSessionCacheAfterStop = memoryProfile.retainsSessionCacheAfterStop
        options.forwardBufferSegments = memoryProfile.forwardBufferSegments(
            availableMemoryBytes: availableMemoryBytes
        )
        options.declaredDurationSeconds = cfg.declaredDurationSeconds ?? session.stream.declaredDurationSeconds

        applyUpscaleSettings(
            lowResMode: comfort.lowResUpscaleMode,
            upscalesFullHDVideo: comfort.upscalesFullHDVideo,
            to: &options
        )
        options.externalSubtitles = externalSubtitleTracks(for: session, client: client)

        return options
    }

    private nonisolated static func applyDolbyVisionAndRoomPolicy(
        roomProfileLock: RoomProfileLockMode,
        dualLayerOverride: DualLayerOverrideMode,
        supportsHDR: Bool,
        supportsDolbyVision: Bool,
        supportsHDR10: Bool,
        fallbackRoomName: String,
        fallbackHardwareProfile: String,
        allowsDualLayer: Bool,
        allowsForcedDualLayer: Bool,
        cfgPreferDualLayer: Bool,
        cfgFoldsFEL: Bool,
        cfgDolbyVisionHandling: String,
        cfgConfirmAtmos: Bool,
        to options: inout LoadOptions
    ) {
        let resolvedRoom = roomProfileLock.resolveEffectiveRoomProfile(
            supportsHdr: supportsHDR,
            supportsDolbyVision: supportsDolbyVision,
            supportsHdr10: supportsHDR10,
            fallbackRoomName: fallbackRoomName,
            fallbackHardwareProfile: fallbackHardwareProfile
        )
        let isLockedStua = (roomProfileLock == .stua)
        let isLockedKjellerstua = (roomProfileLock == .kjellerstua)
        let overridesSessionToKjellerstua = isLockedKjellerstua
            || (!isLockedStua
                && resolvedRoom.hardwareProfile == HardwareProfilePreset.dvFel714.rawValue
                && fallbackHardwareProfile != HardwareProfilePreset.dvFel714.rawValue)

        switch dualLayerOverride {
        case .auto:
            options.preferDualLayerDolbyVision = (overridesSessionToKjellerstua || cfgPreferDualLayer) && allowsDualLayer
            options.foldsDolbyVisionFEL = (overridesSessionToKjellerstua || cfgFoldsFEL) && allowsDualLayer
            options.dolbyVisionHandling = (!overridesSessionToKjellerstua && cfgDolbyVisionHandling == "baseLayerOnly")
                ? .baseLayerOnly
                : .automatic
        case .forceOn:
            options.preferDualLayerDolbyVision = allowsForcedDualLayer
            options.foldsDolbyVisionFEL = allowsForcedDualLayer
            options.dolbyVisionHandling = .automatic
        case .forceOff:
            options.preferDualLayerDolbyVision = false
            options.foldsDolbyVisionFEL = false
            options.dolbyVisionHandling = .baseLayerOnly
        }

        let hasValidHDRReport = supportsHDR || supportsDolbyVision || supportsHDR10
        let panelLacksDolbyVision = isLockedStua
            || (!isLockedKjellerstua && ((hasValidHDRReport && !supportsDolbyVision)
                || resolvedRoom.hardwareProfile == HardwareProfilePreset.hdr10512.rawValue))
        if panelLacksDolbyVision {
            options.preferDualLayerDolbyVision = false
            options.foldsDolbyVisionFEL = false
            options.dolbyVisionHandling = .baseLayerOnly
        }

        options.preferHDR10PlusOverForcedDolbyVision = isLockedStua
            || (!isLockedKjellerstua && (resolvedRoom.hardwareProfile == HardwareProfilePreset.hdr10512.rawValue
                || (!supportsDolbyVision && supportsHDR10)))
        options.confirmAtmos = (resolvedRoom.hardwareProfile == HardwareProfilePreset.dvFel714.rawValue)
            ? true
            : cfgConfirmAtmos
    }

    nonisolated static func resolvedEffectiveSpeakerLayout(
        comfortSpeakerLayoutOverride: SpeakerLayoutOverrideMode,
        comfortEffectiveSpeakerLayout: String,
        roomProfileLock: RoomProfileLockMode = .auto,
        session: TvPlaybackSession?,
        displayCapabilities: DisplayCapabilities? = nil,
        deviceCapabilities: TvDeviceCapabilities? = nil
    ) -> String {
        if comfortSpeakerLayoutOverride == .auto {
            switch roomProfileLock {
            case .stua:
                return HardwareProfilePreset.hdr10512.defaultSpeakerLayout
            case .kjellerstua:
                return HardwareProfilePreset.dvFel714.defaultSpeakerLayout
            case .auto:
                let cfgObj = session?.aetherConfig.objectAudioRendering
                let cfgLayout = cfgObj?.layout?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let cfgMode = cfgObj?.mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                let hasLiveAudioCap = deviceCapabilities?.supportsAtmos != nil
                    || (deviceCapabilities?.maxAudioChannels ?? 0) > 0
                if deviceCapabilities?.supportsAtmos == false {
                    return "2.0"
                }
                if let maxCh = deviceCapabilities?.maxAudioChannels, maxCh > 0, maxCh <= 6 {
                    return HardwareProfilePreset.hdr10512.defaultSpeakerLayout
                }
                if !hasLiveAudioCap && (cfgLayout == "2.0" || cfgMode == "off") {
                    return "2.0"
                }
                let sessionProfile = session?.hardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let hasLive8ChAtmos = deviceCapabilities?.supportsAtmos != false && (deviceCapabilities?.maxAudioChannels ?? 0) > 6
                let isBaseStale = cfgLayout == "2.0" || cfgMode == "off"
                if let caps = displayCapabilities {
                    let resolvedRoom = roomProfileLock.resolveEffectiveRoomProfile(
                        supportsHdr: caps.supportsHDR, supportsDolbyVision: caps.supportsDolbyVision, supportsHdr10: caps.supportsHDR10,
                        fallbackRoomName: session?.roomName ?? "", fallbackHardwareProfile: sessionProfile
                    )
                    if !sessionProfile.isEmpty, resolvedRoom.hardwareProfile != sessionProfile {
                        return resolvedRoom.speakerLayout
                    }
                    let isStale512 = hasLive8ChAtmos && cfgLayout == "5.1.2" && resolvedRoom.hardwareProfile == HardwareProfilePreset.dvFel714.rawValue
                    return (isBaseStale || isStale512 || cfgLayout.isEmpty) ? resolvedRoom.speakerLayout : cfgLayout
                }
                let isStale512 = hasLive8ChAtmos && cfgLayout == "5.1.2" && sessionProfile == HardwareProfilePreset.dvFel714.rawValue
                if !isBaseStale && !isStale512 && !cfgLayout.isEmpty {
                    return cfgLayout
                }
                if let preset = HardwareProfilePreset(rawValue: sessionProfile) {
                    return preset.defaultSpeakerLayout
                }
            }
        }
        return comfortEffectiveSpeakerLayout
    }

    nonisolated static func applySpeakerLayoutOverride(
        _ overrideMode: SpeakerLayoutOverrideMode,
        effectiveSpeakerLayout: String? = nil,
        roomProfileLock: RoomProfileLockMode = .auto,
        session: TvPlaybackSession?,
        to options: inout LoadOptions
    ) {
        let resolvedLayout = effectiveSpeakerLayout
            ?? (overrideMode == .auto ? session?.aetherConfig.objectAudioRendering?.layout : nil)
        let cleanResolvedLayout = resolvedLayout?.trimmingCharacters(in: .whitespacesAndNewlines)
        if overrideMode == .stereo
            || (overrideMode == .auto && cleanResolvedLayout == "2.0") {
            options.objectAudioRendering = .off
            return
        }
        let cfgObj = session?.aetherConfig.objectAudioRendering
        let targetLayout: SpatialSpeakerLayout = {
            switch overrideMode {
            case .atmos512:
                return .l512
            case .atmos714:
                return .l714
            case .auto, .stereo:
                if let cleanResolvedLayout, !cleanResolvedLayout.isEmpty {
                    return mapSpeakerLayout(cleanResolvedLayout)
                }
                if let explicit = cfgObj?.layout, !explicit.isEmpty {
                    return mapSpeakerLayout(explicit)
                }
                return session?.hardwareProfile == HardwareProfilePreset.hdr10512.rawValue ? .l512 : .l714
            }
        }()
        if let cfgObj {
            switch cfgObj.mode.lowercased() {
            case "off" where overrideMode == .auto && roomProfileLock == .auto && (cleanResolvedLayout == nil || cleanResolvedLayout == "2.0"):
                options.objectAudioRendering = .off
            case "apac":
                options.objectAudioRendering = .apac(targetLayout)
            case "lpcm":
                options.objectAudioRendering = .lpcm(targetLayout)
            default:
                options.objectAudioRendering = .render(targetLayout)
            }
        } else {
            options.objectAudioRendering = .render(targetLayout)
        }
    }

    struct ReloadComfortSnapshot {
        let lowResUpscaleMode: LowResUpscaleMode
        let upscalesFullHDVideo: Bool
        let speakerLayoutOverride: SpeakerLayoutOverrideMode
        let roomProfileLock: RoomProfileLockMode
        let effectiveSpeakerLayout: String
        let dualLayerOverride: DualLayerOverrideMode
        let supportsHDR: Bool
        let supportsDolbyVision: Bool
        let supportsHDR10: Bool
        let fallbackRoomName: String
        let fallbackHardwareProfile: String
        let allowsDualLayerDolbyVision: Bool
        let allowsForcedDualLayerDolbyVision: Bool
        let basePreferDualLayerDolbyVision: Bool
        let baseFoldsDolbyVisionFEL: Bool
        let baseDolbyVisionHandling: String
        let baseConfirmAtmos: Bool
        let recognizesBitmapSubtitleText: Bool
        let audioDelaySeconds: Double
        let audioShaping: AudioShaping
    }

    static func captureReloadComfortSnapshot(
        comfort: ComfortPreferences,
        audioEnhancement: AudioEnhancementMode,
        audioDelaySeconds: Double,
        binauralAudioActive: Bool = false,
        session: TvPlaybackSession? = nil,
        displayCapabilities: DisplayCapabilities = AetherEngine.displayCapabilities,
        deviceCapabilities: TvDeviceCapabilities? = PlayerAudioSessionCoordinator.currentHDMIAudioCapabilities()
    ) -> ReloadComfortSnapshot {
        let effectiveLayout = resolvedEffectiveSpeakerLayout(
            comfortSpeakerLayoutOverride: comfort.speakerLayoutOverride,
            comfortEffectiveSpeakerLayout: comfort.effectiveSpeakerLayout,
            roomProfileLock: comfort.roomProfileLock,
            session: session,
            displayCapabilities: displayCapabilities,
            deviceCapabilities: deviceCapabilities
        )
        let effectiveBinaural = AudioBinauralPolicy.effectiveBinauralFlag(
            isBinauralRouteActive: binauralAudioActive,
            effectiveSpeakerLayout: effectiveLayout
        )
        return ReloadComfortSnapshot(
            lowResUpscaleMode: comfort.lowResUpscaleMode,
            upscalesFullHDVideo: comfort.upscalesFullHDVideo,
            speakerLayoutOverride: comfort.speakerLayoutOverride,
            roomProfileLock: comfort.roomProfileLock,
            effectiveSpeakerLayout: effectiveLayout,
            dualLayerOverride: comfort.dualLayerOverride,
            supportsHDR: displayCapabilities.supportsHDR,
            supportsDolbyVision: displayCapabilities.supportsDolbyVision,
            supportsHDR10: displayCapabilities.supportsHDR10,
            fallbackRoomName: session?.roomName ?? "",
            fallbackHardwareProfile: session?.hardwareProfile ?? "",
            allowsDualLayerDolbyVision: session?.selectedCandidate.canCarryDualLayerDolbyVision ?? false,
            allowsForcedDualLayerDolbyVision: session?.selectedCandidate.allowsDualLayerDolbyVisionWhenForced ?? false,
            basePreferDualLayerDolbyVision: session?.aetherConfig.preferDualLayerDolbyVision ?? false,
            baseFoldsDolbyVisionFEL: session?.aetherConfig.foldsDolbyVisionFEL ?? true,
            baseDolbyVisionHandling: session?.aetherConfig.dolbyVisionHandling ?? "automatic",
            baseConfirmAtmos: session?.aetherConfig.confirmAtmos ?? true,
            recognizesBitmapSubtitleText: comfort.effectiveRecognizesBitmapSubtitleText(),
            audioDelaySeconds: audioDelaySeconds,
            audioShaping: comfort.buildAudioShaping(
                enhancement: audioEnhancement,
                binaural: effectiveBinaural,
                effectiveSpeakerLayoutOverride: effectiveLayout
            )
        )
    }

    nonisolated static func applyRestoreDisplayAndUpscaleOptions(
        _ snapshot: ReloadComfortSnapshot,
        session: TvPlaybackSession?,
        to options: inout LoadOptions
    ) {
        applyUpscaleSettings(
            lowResMode: snapshot.lowResUpscaleMode,
            upscalesFullHDVideo: snapshot.upscalesFullHDVideo,
            to: &options
        )
        applySpeakerLayoutOverride(
            snapshot.speakerLayoutOverride,
            effectiveSpeakerLayout: snapshot.effectiveSpeakerLayout,
            roomProfileLock: snapshot.roomProfileLock,
            session: session,
            to: &options
        )
        applyDolbyVisionAndRoomPolicy(
            roomProfileLock: snapshot.roomProfileLock,
            dualLayerOverride: snapshot.dualLayerOverride,
            supportsHDR: snapshot.supportsHDR,
            supportsDolbyVision: snapshot.supportsDolbyVision,
            supportsHDR10: snapshot.supportsHDR10,
            fallbackRoomName: session?.roomName ?? snapshot.fallbackRoomName,
            fallbackHardwareProfile: session?.hardwareProfile ?? snapshot.fallbackHardwareProfile,
            allowsDualLayer: session?.selectedCandidate.canCarryDualLayerDolbyVision ?? snapshot.allowsDualLayerDolbyVision,
            allowsForcedDualLayer: session?.selectedCandidate.allowsDualLayerDolbyVisionWhenForced ?? snapshot.allowsForcedDualLayerDolbyVision,
            cfgPreferDualLayer: session?.aetherConfig.preferDualLayerDolbyVision ?? snapshot.basePreferDualLayerDolbyVision,
            cfgFoldsFEL: session?.aetherConfig.foldsDolbyVisionFEL ?? snapshot.baseFoldsDolbyVisionFEL,
            cfgDolbyVisionHandling: session?.aetherConfig.dolbyVisionHandling ?? snapshot.baseDolbyVisionHandling,
            cfgConfirmAtmos: session?.aetherConfig.confirmAtmos ?? snapshot.baseConfirmAtmos,
            to: &options
        )
        options.skipsContainerAttachments = false
        options.readsContainerAttachmentsAtOpen = false
        options.recognizesBitmapSubtitleText = snapshot.recognizesBitmapSubtitleText
        options.audioDelaySeconds = snapshot.audioDelaySeconds
        options.audioShaping = snapshot.audioShaping
    }

    nonisolated static func applyUpscaleSettings(
        lowResMode: LowResUpscaleMode,
        upscalesFullHDVideo: Bool,
        to options: inout LoadOptions
    ) {
        let policy = UpscaleLoadPolicy.resolve(
            lowResMode: lowResMode,
            upscalesFullHDVideo: upscalesFullHDVideo
        )
        options.upscalesLowResolutionVideo = policy.upscalesLowResolutionVideo
        options.upscaleScaler = policy.scaler.aetherScaler
        options.upscalesFullHDVideo = policy.upscalesFullHDVideo
    }

    nonisolated static func applyLowResUpscaleMode(_ mode: LowResUpscaleMode, to options: inout LoadOptions) {
        applyUpscaleSettings(lowResMode: mode, upscalesFullHDVideo: false, to: &options)
    }

    nonisolated static func mapSpeakerLayout(_ raw: String?) -> SpatialSpeakerLayout {
        switch raw {
        case "5.1.2": return .l512
        case "5.1.4": return .l514
        case "7.1.2": return .l712
        case "9.1.6": return .l916
        default: return .l714
        }
    }

    nonisolated static func isLikelyHeavySoftwareSession(
        _ session: TvPlaybackSession?,
        dualLayerOverride: DualLayerOverrideMode = .auto,
        lowResUpscaleMode: LowResUpscaleMode = .off,
        upscalesFullHDVideo: Bool = false,
        supportsHardwareAV1: Bool = DeviceHardwareCapabilities.supportsHardwareAV1
    ) -> Bool {
        guard let session else { return false }
        let candidate = session.selectedCandidate
        if candidate.requiresSoftwareVideoDecode(supportsHardwareAV1: supportsHardwareAV1) {
            return true
        }
        let forceBaseLayerOnly = (dualLayerOverride == .forceOff)
            || (session.aetherConfig.dolbyVisionHandling == "baseLayerOnly" && dualLayerOverride != .forceOn)
        if !forceBaseLayerOnly {
            let layerUpper = (candidate.dvEnhancementLayer ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if dualLayerOverride == .forceOn && candidate.allowsDualLayerDolbyVisionWhenForced {
                if candidate.dvProfile == 7
                    || layerUpper == "FEL"
                    || (candidate.dvProfile == nil && candidate.canCarryDualLayerDolbyVision) {
                    return true
                }
            } else if session.aetherConfig.preferDualLayerDolbyVision && candidate.canCarryDualLayerDolbyVision {
                if candidate.dvProfile == 7 || layerUpper == "FEL" {
                    return true
                }
            }
        }
        if lowResUpscaleMode != .off && candidate.isLikelySub1080pSDRForUpscale {
            return true
        }
        if (lowResUpscaleMode == .animeLineArt || upscalesFullHDVideo) && candidate.isLikelyFullHDSDRForUpscale {
            return true
        }
        return false
    }

    nonisolated static func shouldUpgradePlaybackMemoryMode(
        alreadyHadPreparedSession: Bool,
        initialHeavyStream: Bool,
        resolvedHeavyStream: Bool
    ) -> Bool {
        !alreadyHadPreparedSession && !initialHeavyStream && resolvedHeavyStream
    }

    nonisolated static func errorCategory(for kind: PlaybackErrorKind) -> PlaybackErrorCategory {
        switch kind {
        case .sourceOpenFailed: return .sourceOpenFailed
        case .sourceRefused: return .sourceRefused
        case .sourceCertificateRejected: return .sourceCertificateRejected
        case .sourceFabricatesRanges: return .sourceFabricatesRanges
        case .noPlayableTrackWithinBudget: return .noPlayableTrackWithinBudget
        case .vodSourceFailed: return .vodSourceFailed
        case .sourceRateLimited: return .sourceRateLimited
        case .audioBridgeProducedNoOutput: return .audioBridgeProducedNoOutput
        case .storageExhausted: return .storageExhausted
        default: return .unknown
        }
    }

    nonisolated static func friendlyEngineErrorMessage(
        rawMessage: String,
        errorInfo: PlaybackErrorInfo?
    ) -> String {
        guard let errorInfo else {
            return LunaCopy.friendlyEngineErrorMessage(rawMessage)
        }
        let effectiveRaw = errorInfo.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? rawMessage
            : errorInfo.message
        return PlaybackErrorGuidancePolicy.userMessage(
            category: errorCategory(for: errorInfo.kind),
            underlyingCode: errorInfo.underlyingCode,
            ffmpegErrorCode: errorInfo.ffmpegErrorCode,
            rawMessage: effectiveRaw
        )
    }

    nonisolated static func friendlyEngineFailure(
        _ error: Error,
        engineErrorInfo: PlaybackErrorInfo?,
        fallback: String = "Kunne ikke nå LunaCore akkurat nå. Prøv igjen om litt."
    ) -> String {
        if error is LunaCoreError || error is URLError {
            return LunaCopy.friendlyErrorMessage(error, fallback: fallback)
        }
        if let engineErrorInfo {
            return friendlyEngineErrorMessage(
                rawMessage: error.localizedDescription,
                errorInfo: engineErrorInfo
            )
        }
        return LunaCopy.friendlyErrorMessage(error, fallback: fallback)
    }

    nonisolated static func canDirectMountPreparedSession(
        _ request: PlaybackLaunchRequest,
        candidateSession: TvPlaybackSession? = nil
    ) -> Bool {
        guard request.candidateId == nil,
              let prep = candidateSession ?? request.preparedSession,
              !prep.sessionId.isEmpty,
              !prep.stream.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        if let reqStart = request.startPositionSeconds,
           let prepStart = prep.stream.startPositionSeconds {
            return abs(max(0, reqStart) - max(0, prepStart)) <= 1.5
        }
        return true
    }

    nonisolated static func curtainPreservedURLs(
        request: PlaybackLaunchRequest,
        session: TvPlaybackSession?,
        client: LunaCoreClient
    ) -> [URL] {
        let backdropRaw = request.backdropUrl ?? session?.item.backdropUrl ?? request.preparedSession?.item.backdropUrl
        let logoRaw = session?.item.logoUrl ?? request.logoUrl ?? request.preparedSession?.item.logoUrl
        return [
            client.resolveArtworkURL(backdropRaw, target: .hero4K),
            client.resolveArtworkURL(logoRaw),
        ].compactMap { $0 }
    }

    nonisolated static func shouldPauseEngineOnDismiss(
        engineState: PlaybackState,
        playbackPhase: PlaybackPhase
    ) -> Bool {
        switch engineState {
        case .playing, .loading, .seeking:
            return true
        case .paused, .idle, .ended, .error:
            break
        }
        switch playbackPhase {
        case .playing, .loading, .seeking, .rebuffering, .stalled:
            return true
        case .paused, .idle, .ended, .error:
            return false
        }
    }
}

extension PlayerViewModel {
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
        displayCapabilities: DisplayCapabilities = AetherEngine.displayCapabilities,
        deviceCapabilities: TvDeviceCapabilities? = PlayerAudioSessionCoordinator.currentHDMIAudioCapabilities(),
        memoryProfile: DeviceMemoryProfile = DeviceHardwareCapabilities.memoryProfile,
        availableMemoryBytes: UInt64 = DeviceHardwareCapabilities.availableMemoryBytes()
    ) -> LoadOptions {
        PlayerEngineConfigurator.buildLoadOptions(
            session: session, client: client, comfort: comfort,
            audioEnhancement: audioEnhancement, audioDelaySeconds: audioDelaySeconds,
            autoplay: autoplay, suppressInitialSubtitleSelection: suppressInitialSubtitleSelection,
            preferNorwegianAudio: preferNorwegianAudio, binauralAudioActive: binauralAudioActive,
            displayCapabilities: displayCapabilities, deviceCapabilities: deviceCapabilities,
            memoryProfile: memoryProfile, availableMemoryBytes: availableMemoryBytes
        )
    }

    nonisolated static func isLikelyHeavySoftwareSession(
        _ session: TvPlaybackSession?,
        dualLayerOverride: DualLayerOverrideMode = .auto,
        lowResUpscaleMode: LowResUpscaleMode = .off,
        upscalesFullHDVideo: Bool = false,
        supportsHardwareAV1: Bool = DeviceHardwareCapabilities.supportsHardwareAV1
    ) -> Bool {
        PlayerEngineConfigurator.isLikelyHeavySoftwareSession(
            session,
            dualLayerOverride: dualLayerOverride,
            lowResUpscaleMode: lowResUpscaleMode,
            upscalesFullHDVideo: upscalesFullHDVideo,
            supportsHardwareAV1: supportsHardwareAV1
        )
    }

    nonisolated static func canDirectMountPreparedSession(
        _ request: PlaybackLaunchRequest,
        candidateSession: TvPlaybackSession? = nil
    ) -> Bool {
        PlayerEngineConfigurator.canDirectMountPreparedSession(request, candidateSession: candidateSession)
    }

    nonisolated static func shouldPauseEngineOnDismiss(
        engineState: PlaybackState,
        playbackPhase: PlaybackPhase
    ) -> Bool {
        PlayerEngineConfigurator.shouldPauseEngineOnDismiss(engineState: engineState, playbackPhase: playbackPhase)
    }
}
