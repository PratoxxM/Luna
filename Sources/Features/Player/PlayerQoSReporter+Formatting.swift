import Foundation
import AetherBridge

extension PlayerQoSReporter {
    var isMetalFXActive: Bool {
        activeUpscale != nil && activeUpscale?.disabledReason == nil
    }

    var liveQualitySummaryBadge: String? {
        if let metalBadge = activeMetalFXBadge {
            return metalBadge
        }
        guard let session = host?.sessionController.activeSession else {
            return nil
        }
        let tracks = host?.trackController.audioTracks ?? []
        let activeIdx = host?.trackController.activeAudioTrackIndex
        let activeTrack = tracks.first(where: { $0.id == activeIdx })
        let hasActiveTrackOrStereo = (activeTrack != nil || comfort.speakerLayoutOverride == .stereo)
        return Self.qualitySummaryBadge(
            candidate: session.selectedCandidate,
            fallbackVideoBadge: videoRoute != .none ? videoFormatBadge : nil,
            outputRangeAnnotation: compactOutputRangeAnnotation,
            resolvedAudioBadge: hasActiveTrackOrStereo ? audioFormatBadge : nil,
            humanAudioSummary: session.selectedCandidate.humanAudioSummary,
            effectiveSpeakerLayout: effectiveSpeakerLayoutLabel(isDTSX: activeTrack?.isDTSX == true)
        )
    }

    nonisolated static func qualitySummaryBadge(
        candidate: TvCandidateInfo,
        fallbackVideoBadge: String?,
        outputRangeAnnotation: String? = nil,
        resolvedAudioBadge: String?,
        humanAudioSummary: String?,
        effectiveSpeakerLayout: String
    ) -> String? {
        let trimmedVideo = candidate.humanVideoSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseVideoPart = !trimmedVideo.isEmpty ? trimmedVideo : (fallbackVideoBadge ?? "")
        let videoPart: String = {
            guard !baseVideoPart.isEmpty,
                  let annotation = outputRangeAnnotation?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !annotation.isEmpty,
                  !baseVideoPart.localizedCaseInsensitiveContains(annotation) else {
                return baseVideoPart
            }
            return "\(baseVideoPart) → \(annotation)"
        }()
        let cleanLayout = effectiveSpeakerLayout.trimmingCharacters(in: .whitespacesAndNewlines)

        let audioPart: String?
        if let resolvedAudioBadge, !resolvedAudioBadge.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            audioPart = resolvedAudioBadge
        } else if cleanLayout == "2.0" || cleanLayout == "Stereo 2.0" {
            audioPart = "Stereo 2.0"
        } else if let rawAudio = humanAudioSummary?.trimmingCharacters(in: .whitespacesAndNewlines), !rawAudio.isEmpty {
            if rawAudio.localizedCaseInsensitiveContains("atmos") {
                audioPart = cleanLayout.isEmpty ? rawAudio : "\(cleanLayout) Atmos"
            } else if rawAudio.localizedCaseInsensitiveContains("dts:x") || rawAudio.localizedCaseInsensitiveContains("dtsx") {
                audioPart = cleanLayout.isEmpty ? rawAudio : "\(cleanLayout) DTS:X"
            } else {
                audioPart = rawAudio
            }
        } else {
            audioPart = nil
        }

        let parts = [videoPart, audioPart]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var activeMetalFXBadge: String? {
        guard isMetalFXActive else { return nil }
        return Self.metalFXBadgeLabel(
            sourceVideoHeight: sourceVideoHeight,
            upscaleSourceHeight: activeUpscale.map { Double($0.sourceSize.height) },
            scaler: activeUpscale?.scaler,
            lowResUpscaleMode: comfort.lowResUpscaleMode
        )
    }

    nonisolated static func metalFXBadgeLabel(
        sourceVideoHeight: Int32,
        upscaleSourceHeight: Double?,
        scaler: UpscaleScaler?,
        lowResUpscaleMode: LowResUpscaleMode
    ) -> String {
        let rawH: Int = {
            if sourceVideoHeight > 0 {
                return Int(sourceVideoHeight)
            }
            let upscaleHeight = upscaleSourceHeight ?? 1080
            guard upscaleHeight.isFinite else { return 0 }
            return Int(exactly: upscaleHeight.rounded()) ?? 0
        }()
        let sourceLabel = rawH > 0 ? "\(rawH)p" : "SD/HD"
        if scaler == .lineArt {
            return "\(sourceLabel) → 4K MetalFX (Animasjon)"
        }
        if scaler == .lanczos {
            return "\(sourceLabel) → 4K EWA Lanczos"
        }
        if lowResUpscaleMode == .animeLineArt {
            return "\(sourceLabel) → 4K MetalFX (Animasjon)"
        }
        return "\(sourceLabel) → 4K MetalFX"
    }

    var dynamicRangeSnapshot: VideoDynamicRangeFormatter.Snapshot {
        let candidate = host?.sessionController.activeSession?.selectedCandidate
        return VideoDynamicRangeFormatter.Snapshot(
            sourceDVProfile: sourceDVProfile,
            sourceDVEnhancementLayer: candidate?.dvEnhancementLayer,
            sourceVideoRangeType: candidate?.videoRangeType,
            sourceVideoHeight: sourceVideoHeight,
            conversion: Self.conversionKind(dolbyVisionConversion),
            foldState: Self.foldKind(dolbyVisionFoldState),
            route: Self.routeKind(videoRoute),
            dynamicRangeState: Self.outputRangeState(effectiveDynamicRangeState)
        )
    }

    var sourceVideoProfileBadge: String {
        VideoDynamicRangeFormatter.sourceProfileBadge(for: dynamicRangeSnapshot)
    }

    var outputDynamicRangeBadge: String {
        VideoDynamicRangeFormatter.outputRangeBadge(
            for: dynamicRangeSnapshot,
            includeFoldDetail: true,
            includeConfirmationHint: false
        )
    }

    var hudDynamicRangeSummary: String {
        VideoDynamicRangeFormatter.hudDynamicRangeSummary(
            for: dynamicRangeSnapshot,
            includeFoldDetail: true,
            includeConfirmationHint: true
        )
    }

    var compactOutputRangeAnnotation: String? {
        VideoDynamicRangeFormatter.compactOutputAnnotation(for: dynamicRangeSnapshot)
    }

    var videoFormatSummaryLine: String {
        var parts: [String] = []
        if sourceVideoHeight > 0 {
            parts.append(sourceVideoHeight >= 1800 ? "4K" : "\(sourceVideoHeight)p")
        }
        parts.append(
            VideoDynamicRangeFormatter.hudDynamicRangeSummary(
                for: dynamicRangeSnapshot,
                includeFoldDetail: false,
                includeConfirmationHint: false
            )
        )
        if let fps = sourceVideoFrameRate, fps.isFinite, fps > 0 {
            let rounded = (fps * 100).rounded() / 100
            if rounded.isFinite, rounded == rounded.rounded(), let intFps = Int(exactly: rounded) {
                parts.append("\(intFps)p")
            } else if rounded.isFinite {
                parts.append("\(LunaCopy.formatDecimal(rounded, decimals: 2))p")
            }
        }
        if let dec = activeVideoDecoder, !dec.isEmpty {
            parts.append(dec)
        }
        return parts.isEmpty ? "Video: Avspillingsklar" : "Video: " + parts.joined(separator: " · ")
    }

    var videoFormatBadge: String {
        VideoDynamicRangeFormatter.hudDynamicRangeSummary(
            for: dynamicRangeSnapshot,
            includeFoldDetail: true,
            includeConfirmationHint: false
        )
    }

    nonisolated static func outputRangeKind(_ format: VideoFormat) -> VideoOutputRangeKind {
        switch format {
        case .sdr: return .sdr
        case .hdr10: return .hdr10
        case .hdr10Plus: return .hdr10Plus
        case .hlg: return .hlg
        case .dolbyVision: return .dolbyVision
        }
    }

    nonisolated static func outputRangeState(_ state: VideoDynamicRangeState) -> VideoOutputRangeState {
        switch state {
        case .confirmed(let format):
            return .confirmed(outputRangeKind(format))
        case .unconfirmedSent(let format):
            return .unconfirmedSent(outputRangeKind(format))
        }
    }

    nonisolated static func conversionKind(_ conversion: DolbyVisionConversion?) -> VideoConversionKind {
        switch conversion {
        case .profile7ToProfile81: return .profile7ToProfile81
        case nil: return .none
        }
    }

    nonisolated static func foldKind(_ fold: DolbyVisionFoldState?) -> VideoFELFoldKind {
        switch fold {
        case nil: return .none
        case .active: return .active
        case .paused: return .paused
        case .off: return .off
        case .notApplicable: return .notApplicable
        case .failed: return .failed
        case .notBuilt: return .notBuilt
        }
    }

    nonisolated static func routeKind(_ route: VideoRoute) -> VideoRouteKind {
        switch route {
        case .none: return .none
        case .loopback: return .loopback
        case .remoteBypass: return .remoteBypass
        case .software: return .software
        case .audio: return .audio
        }
    }

    var audioFormatBadge: String {
        let tracks = host?.trackController.audioTracks ?? []
        let activeIdx = host?.trackController.activeAudioTrackIndex
        let activeTrack = tracks.first(where: { $0.id == activeIdx })
        let configuredLayout = effectiveSpeakerLayoutLabel(isDTSX: activeTrack?.isDTSX == true)
        return Self.audioFormatSummary(
            speakerLayoutOverride: comfort.speakerLayoutOverride,
            configuredLayout: configuredLayout,
            isAtmos: activeTrack?.isAtmos,
            isDTSX: activeTrack?.isDTSX,
            codec: activeTrack?.codec,
            profile: activeTrack?.profile,
            channelLayout: activeTrack?.channelLayout,
            audioDelivery: audioDelivery,
            audioEnhancement: host?.trackController.audioEnhancement ?? comfort.audioEnhancement,
            hasObjectAudioActivity: lastTelemetrySnapshot?.objectAudio != nil
        )
    }

    nonisolated static func audioFormatSummary(
        speakerLayoutOverride: SpeakerLayoutOverrideMode,
        configuredLayout: String,
        isAtmos: Bool?,
        isDTSX: Bool?,
        codec: String?,
        profile: String?,
        channelLayout: String?,
        audioDelivery: AudioDelivery,
        audioEnhancement: AudioEnhancementMode = .reference,
        hasObjectAudioActivity: Bool? = nil
    ) -> String {
        if speakerLayoutOverride == .stereo || configuredLayout == "2.0" {
            return "Stereo 2.0"
        }
        let shapingOverridesObjectAudio = (audioEnhancement != .reference && hasObjectAudioActivity != true)
        if let codec {
            if isAtmos == true && !shapingOverridesObjectAudio { return "\(configuredLayout) Atmos" }
            if isDTSX == true && !shapingOverridesObjectAudio { return "\(configuredLayout) DTS:X" }
            if shapingOverridesObjectAudio && (isAtmos == true || isDTSX == true) {
                return "LPCM \(channelLayout ?? "")".trimmingCharacters(in: .whitespaces)
            }
            let codecUpper = codec.uppercased()
            if codecUpper.contains("TRUEHD") {
                return "TrueHD \(channelLayout ?? "7.1")"
            }
            if codecUpper.contains("DTS") || codecUpper.contains("DCA") {
                return "\(profile ?? "DTS-HD") \(channelLayout ?? "")"
                    .trimmingCharacters(in: .whitespaces)
            }
            if audioDelivery == .bridged {
                return "LPCM \(channelLayout ?? "")".trimmingCharacters(in: .whitespaces)
            }
            return "\(codecUpper) \(channelLayout ?? "")".trimmingCharacters(in: .whitespaces)
        }
        return configuredLayout
    }

    var sessionRoomAutoLayout: String {
        PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(
            comfortSpeakerLayoutOverride: .auto,
            comfortEffectiveSpeakerLayout: HardwareProfilePreset.dvFel714.defaultSpeakerLayout,
            roomProfileLock: comfort.roomProfileLock,
            session: host?.sessionController.activeSession,
            displayCapabilities: AetherEngine.displayCapabilities,
            deviceCapabilities: PlayerAudioSessionCoordinator.currentHDMIAudioCapabilities()
        )
    }

    func effectiveSpeakerLayoutLabel(isDTSX _: Bool) -> String {
        switch comfort.speakerLayoutOverride {
        case .stereo: return "Stereo 2.0"
        case .atmos512: return "5.1.2"
        case .atmos714: return "7.1.4"
        case .auto: return sessionRoomAutoLayout
        }
    }
}
