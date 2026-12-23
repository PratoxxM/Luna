internal import AetherEngine
import Foundation

internal enum LunaLoadOptionsBuilder {
    static func makeLoadOptions(from config: LunaLoadConfiguration) -> LoadOptions {
        var options = LoadOptions()
        apply(config, to: &options)
        return options
    }

    static func apply(_ config: LunaLoadConfiguration, to options: inout LoadOptions) {
        options.autoplay = config.autoplay
        options.httpHeaders = config.httpHeaders
        options.preferDualLayerDolbyVision = config.preferDualLayerDolbyVision
        options.foldsDolbyVisionFEL = config.foldsDolbyVisionFEL
        switch config.dolbyVisionHandling {
        case .automatic:
            options.dolbyVisionHandling = .automatic
        case .baseLayerOnly:
            options.dolbyVisionHandling = .baseLayerOnly
        case .baseLayerOnlyForProfile7:
            options.dolbyVisionHandling = .baseLayerOnlyForProfile7
        }
        options.dualLayerRoute = config.dualLayerRoute == .avPlayerOutput ? .avPlayerOutput : .softwareHost
        options.matchContentEnabled = config.matchContentEnabled
        options.displayCriteriaOwner = .engine
        options.attemptsHDRMasterOnUnprovenPanel = config.attemptsHDRMasterOnUnprovenPanel
        options.panelPresentsDolbyVision = config.panelPresentsDolbyVision
        options.panelIsInHDRMode = config.panelIsInHDRMode
        options.audioBridgeMode = config.audioBridgeMode == .lossless ? .lossless : .surroundCompat
        // Keep experimental tvOS HDMI bitstream passthrough OFF so Sonos Arc Ultra preserves
        // lossless TrueHD Atmos / DTS:X height-channel reconstruction and AudioShaping.
        options.audioBitstreamPassthroughCodecs = []
        options.audioBitstreamDTSHDHighBitRate = false
        options.sharesSourceBytes = config.sharesSourceBytes
        options.audioDelaySeconds = config.audioDelaySeconds
        options.audioShaping = config.audioShaping.toAether()
        switch config.objectAudioRendering {
        case .off:
            options.objectAudioRendering = .off
        case .render(let layout):
            options.objectAudioRendering = .render(layout.toAether())
        case .apac(let layout):
            options.objectAudioRendering = .apac(layout.toAether())
        case .lpcm(let layout):
            options.objectAudioRendering = .lpcm(layout.toAether())
        }
        options.preferredAudioLanguages = config.preferredAudioLanguages
        options.preferredSubtitleLanguages = config.preferredSubtitleLanguages
        options.skipsContainerAttachments = config.skipsContainerAttachments
        options.readsContainerAttachmentsAtOpen = config.readsContainerAttachmentsAtOpen
        options.generatesBackgroundScrubPreviews = config.generatesBackgroundScrubPreviews
        options.serveIFramePlaylist = config.serveIFramePlaylist
        options.confirmAtmos = config.confirmAtmos
        options.maxConcurrentSourceRequests = config.maxConcurrentSourceRequests
        options.declaredDurationSeconds = config.declaredDurationSeconds
        switch config.untaggedVideoColor {
        case .standard:
            options.untaggedVideoColor = .standard
        case .hdr10:
            options.untaggedVideoColor = .hdr10
        case .hlg:
            options.untaggedVideoColor = .hlg
        }
        options.inverseTelecine = config.inverseTelecine == .auto ? .auto : .off
        options.upscalesLowResolutionVideo = config.upscalesLowResolutionVideo
        options.upscaleScaler = config.upscaleScaler.toAether()
        options.upscalesFullHDVideo = config.upscalesFullHDVideo
        options.ewaLanczos = config.ewaLanczos.map { settings in
            let filter: EWALanczosSettings.Filter
            switch settings.filter {
            case .ewaLanczos:
                filter = .ewaLanczos
            case .ewaLanczosSharp:
                filter = .ewaLanczosSharp
            case .ewaLanczos4Sharpest:
                filter = .ewaLanczos4Sharpest
            }
            return EWALanczosSettings(
                filter: filter,
                antiringing: settings.antiringing,
                sigmoid: settings.sigmoid
            )
        }
        options.deinterlaceDecomb = config.deinterlaceDecomb
        options.hdr10PlusHandling = config.hdr10PlusHandling == .strip ? .strip : .keep
        options.sourceOpenPolicy = SourceOpenPolicy(
            firstByteTimeout: config.sourceOpenPolicy.firstByteTimeout,
            sizeProbeTimeout: config.sourceOpenPolicy.sizeProbeTimeout
        )
        options.forwardBufferSegments = config.forwardBufferSegments
        options.sessionCacheByteBudget = config.sessionCacheByteBudget
        options.sessionCacheHardLimitBytes = config.sessionCacheHardLimitBytes
        options.sessionCacheFreeReserveBytes = config.sessionCacheFreeReserveBytes
        options.progressiveSegmentDelivery = config.progressiveSegmentDelivery
        options.externalSubtitles = config.externalSubtitles.map { sub in
            ExternalSubtitleTrack(
                url: sub.url,
                name: sub.name,
                language: sub.language,
                isForced: sub.isForced,
                isHearingImpaired: sub.isHearingImpaired,
                isDefault: sub.isDefault,
                httpHeaders: sub.httpHeaders,
                formatHint: sub.formatHint,
                sourceStreamIndex: sub.sourceStreamIndex
            )
        }
        options.retainsSessionCacheAfterStop = config.retainsSessionCacheAfterStop
        options.preferHDR10PlusOverForcedDolbyVision = config.preferHDR10PlusOverForcedDolbyVision
        options.recognizesBitmapSubtitleText = config.recognizesBitmapSubtitleText
        options.sourceTailPrefetchBytes = config.sourceTailPrefetchBytes
        options.boundsResumedHeadFetch = config.boundsResumedHeadFetch
    }
}
