import Foundation
import LunaEngine

extension PlayerQoSReporter {
    private var isUpscaleActive: Bool {
        activeUpscale != nil && activeUpscale?.disabledReason == nil
    }

    var liveQualitySummaryBadge: String? {
        if let upscaleBadge = activeUpscaleBadge {
            return upscaleBadge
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
            effectiveSpeakerLayout: effectiveSpeakerLayoutLabel
        )
    }

    var hudFormatBadges: [String] {
        guard let session = host?.sessionController.activeSession else {
            return []
        }
        let tracks = host?.trackController.audioTracks ?? []
        let activeIdx = host?.trackController.activeAudioTrackIndex
        let activeTrack = tracks.first(where: { $0.id == activeIdx })
        let previewTrack = activeTrack == nil
            ? host?.trackController.previewAudioOptions.first(where: { $0.id == activeIdx })
            : nil
        let hasActiveTrackOrStereo = (activeTrack != nil || comfort.speakerLayoutOverride == .stereo)
        return Self.makeHUDFormatBadges(
            candidate: session.selectedCandidate,
            sourceVideoHeight: sourceVideoHeight,
            videoRoute: videoRoute,
            effectiveDynamicRange: effectiveOutputVideoFormat,
            activeUpscaleBadge: activeUpscaleBadge,
            speakerLayoutOverride: comfort.speakerLayoutOverride,
            effectiveSpeakerLayout: effectiveSpeakerLayoutLabel,
            activeAudioTrackIsAtmos: activeTrack?.isAtmos ?? previewTrack?.isAtmos,
            activeAudioTrackIsDTSX: activeTrack?.isDTSX ?? previewTrack?.isDTSX,
            activeAudioTrackCodec: activeTrack?.codec ?? previewTrack?.codec,
            activePreviewAudioFormatSubtitle: previewTrack?.humanFormatSubtitle,
            resolvedAudioBadge: hasActiveTrackOrStereo ? audioFormatBadge : nil
        )
    }

    nonisolated static func makeHUDFormatBadges(
        candidate: TvCandidateInfo,
        sourceVideoHeight: Int32,
        videoRoute: LunaVideoRoute,
        effectiveDynamicRange: LunaVideoFormat,
        activeUpscaleBadge: String?,
        speakerLayoutOverride: SpeakerLayoutOverrideMode,
        effectiveSpeakerLayout: String,
        activeAudioTrackIsAtmos: Bool?,
        activeAudioTrackIsDTSX: Bool?,
        activeAudioTrackCodec: String?,
        activePreviewAudioFormatSubtitle: String? = nil,
        resolvedAudioBadge: String?
    ) -> [String] {
        var badges: [String] = []

        if let activeUpscaleBadge, !activeUpscaleBadge.isEmpty {
            badges.append(activeUpscaleBadge)
        } else {
            let resolutionPart: String? = {
                if sourceVideoHeight >= 1800 { return "4K" }
                if sourceVideoHeight > 0 { return "\(sourceVideoHeight)p" }
                return candidate.resolvedResolutionLabel
            }()
            let rangePart: String? = {
                if videoRoute != .none {
                    switch effectiveDynamicRange {
                    case .dolbyVision: return "DV"
                    case .hdr10Plus: return "HDR10+"
                    case .hdr10: return "HDR10"
                    case .hlg: return "HLG"
                    case .sdr: return nil
                    }
                }
                if candidate.dvProfile != nil {
                    return "DV"
                }
                guard let label = candidate.resolvedDynamicRangeLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !label.isEmpty else {
                    return nil
                }
                let lower = label.lowercased()
                if lower.contains("dolby") || lower.hasPrefix("dv") {
                    return "DV"
                }
                return label
            }()
            let videoBadge = [resolutionPart, rangePart]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            if !videoBadge.isEmpty {
                badges.append(videoBadge)
            }
        }

        let cleanLayout = effectiveSpeakerLayout.trimmingCharacters(in: .whitespacesAndNewlines)
        let audioBadge: String? = {
            if speakerLayoutOverride == .stereo || cleanLayout == "2.0" || cleanLayout == "Stereo 2.0" {
                return "Stereo 2.0"
            }
            if activeAudioTrackIsAtmos == true {
                let codecProbe = (activeAudioTrackCodec ?? candidate.audioCodec ?? "").lowercased()
                return codecProbe.contains("truehd") ? "TrueHD Atmos" : "Dolby Atmos"
            }
            if activeAudioTrackIsDTSX == true {
                return "DTS:X"
            }
            if let previewSubtitle = activePreviewAudioFormatSubtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
               !previewSubtitle.isEmpty {
                return previewSubtitle
            }
            if let resolvedAudioBadge,
               !resolvedAudioBadge.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return resolvedAudioBadge
            }
            return candidate.humanAudioSummary?.trimmingCharacters(in: .whitespacesAndNewlines)
        }()

        if let audioBadge, !audioBadge.isEmpty {
            badges.append(audioBadge)
        }
        return badges
    }

    private nonisolated static func qualitySummaryBadge(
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

    private var activeUpscaleBadge: String? {
        guard isUpscaleActive else { return nil }
        return Self.upscaleBadgeLabel(
            sourceVideoHeight: sourceVideoHeight,
            upscaleSourceHeight: activeUpscale.map { Double($0.sourceHeight) },
            scaler: activeUpscale?.scaler,
            usesEWA: activeUpscale?.usesEWA ?? false,
            mlScale: activeUpscale?.mlScale,
            isDegraded: activeUpscale?.isDegraded ?? false,
            lowResUpscaleMode: comfort.lowResUpscaleMode
        )
    }

    nonisolated static func upscaleBadgeLabel(
        sourceVideoHeight: Int32,
        upscaleSourceHeight: Double?,
        scaler: LunaUpscaleScaler?,
        usesEWA: Bool = false,
        mlScale: Double? = nil,
        isDegraded: Bool = false,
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
        let lanczosLabel = usesEWA ? "EWA Lanczos" : "Lanczos-3"
        if scaler == .lineArt || lowResUpscaleMode == .animeLineArt {
            return "\(sourceLabel) → 4K Anime4K"
        }
        if scaler == .lanczos {
            return "\(sourceLabel) → 4K \(lanczosLabel)"
        }
        if let mlScale, mlScale.isFinite, mlScale > 1.01, !isDegraded {
            return "\(sourceLabel) → 4K ML + \(lanczosLabel)"
        }
        if isDegraded || (scaler == .automatic && usesEWA && mlScale == nil) {
            return "\(sourceLabel) → 4K \(lanczosLabel)"
        }
        return "\(sourceLabel) → 4K ML + \(lanczosLabel)"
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

    var hudDynamicRangeSummary: String {
        VideoDynamicRangeFormatter.hudDynamicRangeSummary(
            for: dynamicRangeSnapshot,
            includeFoldDetail: true,
            includeConfirmationHint: true
        )
    }

    private var compactOutputRangeAnnotation: String? {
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

    private var videoFormatBadge: String {
        VideoDynamicRangeFormatter.hudDynamicRangeSummary(
            for: dynamicRangeSnapshot,
            includeFoldDetail: true,
            includeConfirmationHint: false
        )
    }

    private nonisolated static func outputRangeKind(_ format: LunaVideoFormat) -> VideoOutputRangeKind {
        switch format {
        case .sdr: return .sdr
        case .hdr10: return .hdr10
        case .hdr10Plus: return .hdr10Plus
        case .hlg: return .hlg
        case .dolbyVision: return .dolbyVision
        }
    }

    private nonisolated static func outputRangeState(_ state: LunaDynamicRangeState) -> VideoOutputRangeState {
        switch state {
        case .confirmed(let format):
            return .confirmed(outputRangeKind(format))
        case .unconfirmedSent(let format):
            return .unconfirmedSent(outputRangeKind(format))
        }
    }

    private nonisolated static func conversionKind(_ conversion: LunaDolbyVisionConversion?) -> VideoConversionKind {
        switch conversion {
        case .profile7ToProfile81: return .profile7ToProfile81
        case nil: return .none
        }
    }

    private nonisolated static func foldKind(_ fold: LunaDolbyVisionFoldState?) -> VideoFELFoldKind {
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

    private nonisolated static func routeKind(_ route: LunaVideoRoute) -> VideoRouteKind {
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
        let configuredLayout = effectiveSpeakerLayoutLabel
        let enhancement = host?.trackController.audioEnhancement ?? comfort.audioEnhancement
        let shapingParams = enhancement.shapingParameters(effectiveSpeakerLayout: configuredLayout)
        return Self.audioFormatSummary(
            speakerLayoutOverride: comfort.speakerLayoutOverride,
            configuredLayout: configuredLayout,
            isAtmos: activeTrack?.isAtmos,
            isDTSX: activeTrack?.isDTSX,
            codec: activeTrack?.codec,
            profile: activeTrack?.profile,
            channelLayout: activeTrack?.channelLayout,
            audioDelivery: audioDelivery,
            audioEnhancement: enhancement,
            shapingMaxChannels: shapingParams.maxChannels,
            isBinauralActive: host?.trackController.binauralStatus == .active,
            hasObjectAudioActivity: observedObjectAudioActive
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
        audioDelivery: LunaAudioDelivery,
        audioEnhancement: AudioEnhancementMode = .reference,
        shapingMaxChannels: Int? = nil,
        isBinauralActive: Bool = false,
        hasObjectAudioActivity: Bool? = nil
    ) -> String {
        _ = audioEnhancement
        if speakerLayoutOverride == .stereo || configuredLayout == "2.0" {
            return "Stereo 2.0"
        }
        let formattedLayout = PlayerDrawerAudioOption.formatChannelLayout(channelLayout)
        let shapingDisablesObjectAudio = (shapingMaxChannels != nil || isBinauralActive) && hasObjectAudioActivity == false
        if let codec {
            if isAtmos == true && !shapingDisablesObjectAudio { return "\(configuredLayout) Atmos" }
            if isDTSX == true && !shapingDisablesObjectAudio { return "\(configuredLayout) DTS:X" }
            if shapingDisablesObjectAudio && (isAtmos == true || isDTSX == true) {
                return "LPCM \(formattedLayout ?? "")".trimmingCharacters(in: .whitespaces)
            }
            let codecUpper = codec.uppercased()
            if codecUpper.contains("TRUEHD") {
                return "TrueHD \(formattedLayout ?? "7.1")"
            }
            if codecUpper.contains("DTS") || codecUpper.contains("DCA") {
                return "\(profile ?? "DTS-HD") \(formattedLayout ?? "")"
                    .trimmingCharacters(in: .whitespaces)
            }
            if audioDelivery == .bridged {
                return "LPCM \(formattedLayout ?? "")".trimmingCharacters(in: .whitespaces)
            }
            return "\(codecUpper) \(formattedLayout ?? "")".trimmingCharacters(in: .whitespaces)
        }
        return configuredLayout
    }

    var sessionRoomAutoLayout: String {
        PlayerEngineConfigurator.resolvedEffectiveSpeakerLayout(
            comfortSpeakerLayoutOverride: .auto,
            comfortEffectiveSpeakerLayout: HardwareProfilePreset.dvFel714.defaultSpeakerLayout,
            roomProfileLock: comfort.roomProfileLock,
            session: host?.sessionController.activeSession,
            displayCapabilities: LunaPlaybackEngine.displayCapabilities,
            deviceCapabilities: PlayerAudioSessionCoordinator.currentHDMIAudioCapabilities()
        )
    }

    var effectiveSpeakerLayoutLabel: String {
        switch comfort.speakerLayoutOverride {
        case .stereo: return "Stereo 2.0"
        case .atmos512: return "5.1.2"
        case .atmos714: return "7.1.4"
        case .auto: return sessionRoomAutoLayout
        }
    }
}
