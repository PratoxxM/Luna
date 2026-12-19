import AVFoundation
import SwiftUI
import LunaEngine

/// Isolated 1 Hz diagnostic HUD (`740 pt` wide, `208 pt` single-line key column)
/// observing `engine.diagnostics.liveTelemetryPublisher` & `sessionCacheStatusPublisher` in a leaf view
/// so telemetry ticks never re-render the video player shell.
struct NerdHUDView: View {
    static let cardWidth: CGFloat = 740
    static let keyColumnWidth: CGFloat = 208
    static let glassBaseOpacity: Double = 0.84

    let engine: LunaPlaybackEngine
    let viewModel: PlayerViewModel

    @State private var telemetry: LunaTelemetrySnapshot?
    @State private var cacheStatus: LunaSessionCacheSnapshot = .inactive
    @State private var audioRouteSummary: String?

    static func formatSessionCacheBytes(_ currentForwardBytes: Int64, isInactive: Bool = false) -> String? {
        guard !isInactive, currentForwardBytes > 0 else { return nil }
        return "+\(LunaByteFormatter.formatBinaryMebibytes(bytes: currentForwardBytes)) \(LunaCopy.ramBufferTitle)"
    }

    static func localizedVideoRouteLabel(_ route: LunaVideoRoute) -> String {
        switch route {
        case .none: return "inaktiv"
        case .loopback: return "maskinvare"
        case .remoteBypass: return "maskinvare (direkte)"
        case .software: return "programvare"
        case .audio: return "kun lyd"
        }
    }

    static func localizedAudioDeliveryLabel(_ delivery: LunaAudioDelivery) -> String {
        switch delivery {
        case .none: return "inaktiv"
        case .noAudioInSource: return "uten lydspor"
        case .streamCopy: return "direktestrøm"
        case .bridged: return "lydbro"
        case .decoded: return "dekodet PCM"
        case .droppedNoPipeline: return "uten lydkjede"
        case .playerManaged: return "avspillerstyrt"
        }
    }

    static func formatSessionCacheLabel(_ status: LunaSessionCacheSnapshot) -> String? {
        formatSessionCacheBytes(status.currentForwardBytes, isInactive: !status.isActive)
    }

    var body: some View {
        let qos = viewModel.qosReporter
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(LunaTheme.emerald)
                    .frame(width: 8, height: 8)
                Text("Teknisk oversikt")
                    .font(LunaTheme.Font.badge)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                    .lineLimit(1)
            }

            hudRow("Video", value: videoSummary)
            hudRow("HDR / Utgang", value: "\(qos.hudDynamicRangeSummary) · \(Self.localizedVideoRouteLabel(qos.videoRoute))")
            hudRow("Dekoder", value: decoderSummary)
            hudRow("Skalering", value: upscaleSummary)
            hudRow("Lydkjede", value: audioSummary)
            if let obj = telemetry?.objectAudio {
                hudRow("Objektlyd", value: "\(obj.layout.rawValue) · \(obj.activeObjects)/\(obj.objects) obj (\(obj.elevatedObjects) høyde)")
            }
            if let audioRouteSummary {
                hudRow("Lydutgang", value: audioRouteSummary)
            }
            hudRow("Bitrate", value: bitrateSummary)
            hudRow("Nett / Buffer", value: bufferAndNetworkSummary)
            hudRow("Utgave / Minne", value: editionAndMemorySummary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(width: Self.cardWidth, alignment: .leading)
        .lunaGlassSurface(
            cornerRadius: LunaTokens.Radius.poster,
            tintColor: LunaTheme.surfacePanel,
            opaqueBaseOpacity: Self.glassBaseOpacity,
            specularOpacity: 0.025,
            borderColor: nil,
            borderGradient: LunaTheme.playerOverlayRimGradient,
            borderWidth: 1.0,
            showsShadow: true,
            clipsContent: true
        )
        .allowsHitTesting(false)
        .onAppear {
            audioRouteSummary = PlayerAudioSessionCoordinator.currentAudioRouteDiagnosticSummary()
            let initialTelemetry = engine.diagnostics.liveTelemetry
            if telemetry != initialTelemetry {
                telemetry = initialTelemetry
            }
            let initialCacheStatus = engine.diagnostics.sessionCacheStatus
            if cacheStatus != initialCacheStatus {
                cacheStatus = initialCacheStatus
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
            let nextRouteSummary = PlayerAudioSessionCoordinator.currentAudioRouteDiagnosticSummary()
            if audioRouteSummary != nextRouteSummary {
                audioRouteSummary = nextRouteSummary
            }
        }
        .onReceive(engine.diagnostics.liveTelemetryPublisher) { nextTelemetry in
            if telemetry != nextTelemetry {
                telemetry = nextTelemetry
            }
        }
        .onReceive(engine.diagnostics.sessionCacheStatusPublisher) { nextStatus in
            if cacheStatus != nextStatus {
                cacheStatus = nextStatus
            }
        }
    }

    private var videoSummary: String {
        let qos = viewModel.qosReporter
        let codec = (qos.sourceVideoCodecName ?? "hevc").uppercased()
        let w = qos.sourceVideoWidth
        let h = qos.sourceVideoHeight
        let res = (w > 0 && h > 0) ? "\(w)×\(h)" : "Auto"
        let fpsVal = telemetry?.observedFps ?? qos.sourceVideoFrameRate
        if let fpsVal, fpsVal.isFinite, fpsVal > 0 {
            let fps = String(format: "%.3g fps", locale: Locale(identifier: "en_US_POSIX"), fpsVal).replacingOccurrences(of: ".", with: ",")
            return "\(codec) · \(res) @ \(fps)"
        }
        return "\(codec) · \(res)"
    }

    private var decoderSummary: String {
        let qos = viewModel.qosReporter
        let vDec = qos.activeVideoDecoder ?? (qos.videoRoute == .software ? "FFmpeg SW" : "VideoToolbox HW")
        let dropped = telemetry?.droppedFrameCount ?? 0
        return "\(vDec) · \(dropped) tapte bilder"
    }

    static func upscaleSummary(
        activeUpscale: LunaUpscaleStatus?,
        lowResUpscaleMode: LowResUpscaleMode,
        upscalesFullHDVideo: Bool,
        videoFormat: LunaVideoFormat,
        sourceVideoWidth: Int32,
        sourceVideoHeight: Int32
    ) -> String {
        let activeInfo: ActiveUpscaleSummaryInfo? = activeUpscale.map { up in
            let scalerPolicy: UpscaleScalerPolicy
            if up.scaler == .lineArt {
                scalerPolicy = .lineArt
            } else if up.scaler == .lanczos {
                scalerPolicy = .lanczos
            } else {
                scalerPolicy = .automatic
            }
            return ActiveUpscaleSummaryInfo(
                sourceWidth: up.sourceWidth,
                sourceHeight: up.sourceHeight,
                targetWidth: up.targetWidth,
                targetHeight: up.targetHeight,
                scaler: scalerPolicy,
                mlScale: up.mlScale,
                isDegraded: up.isDegraded,
                usesEWA: up.usesEWA
            )
        }
        return UpscaleSummaryFormatter.summary(
            activeUpscale: activeInfo,
            disabledReason: activeUpscale?.disabledReason,
            lowResUpscaleMode: lowResUpscaleMode,
            upscalesFullHDVideo: upscalesFullHDVideo,
            isSDR: videoFormat == .sdr,
            sourceVideoWidth: Int(sourceVideoWidth),
            sourceVideoHeight: Int(sourceVideoHeight)
        )
    }

    private var upscaleSummary: String {
        let qos = viewModel.qosReporter
        let effectivePolicy = UpscaleLoadPolicy.resolve(
            lowResMode: viewModel.comfort.lowResUpscaleMode,
            upscalesFullHDVideo: viewModel.comfort.upscalesFullHDVideo
        )
        return Self.upscaleSummary(
            activeUpscale: qos.activeUpscale,
            lowResUpscaleMode: viewModel.comfort.lowResUpscaleMode,
            upscalesFullHDVideo: effectivePolicy.upscalesFullHDVideo,
            videoFormat: qos.effectiveOutputVideoFormat,
            sourceVideoWidth: qos.sourceVideoWidth,
            sourceVideoHeight: qos.sourceVideoHeight
        )
    }

    static func audioSummary(
        speakerLayoutOverride: SpeakerLayoutOverrideMode,
        sessionRoomAutoLayout: String,
        audioFormatBadge: String,
        audioDecoderLabel: String,
        audioEnhancement: AudioEnhancementMode,
        audioDelayMs: Int,
        binauralStatus: AudioBinauralStatus
    ) -> String {
        let delayDisplay = audioDelayMs == 0 ? nil : ComfortPreferences.displayAudioDelayMs(audioDelayMs)
        return AudioChainSummaryFormatter.summary(
            speakerLayoutOverride: speakerLayoutOverride,
            sessionRoomAutoLayout: sessionRoomAutoLayout,
            audioFormatBadge: audioFormatBadge,
            audioDecoderLabel: audioDecoderLabel,
            audioEnhancement: audioEnhancement,
            audioDelayDisplay: delayDisplay,
            binauralStatus: binauralStatus
        )
    }

    private var audioSummary: String {
        let qos = viewModel.qosReporter
        let track = viewModel.trackController
        return Self.audioSummary(
            speakerLayoutOverride: viewModel.comfort.speakerLayoutOverride,
            sessionRoomAutoLayout: qos.sessionRoomAutoLayout,
            audioFormatBadge: qos.audioFormatBadge,
            audioDecoderLabel: qos.activeAudioDecoder ?? Self.localizedAudioDeliveryLabel(qos.audioDelivery),
            audioEnhancement: track.audioEnhancement,
            audioDelayMs: track.audioDelayMs,
            binauralStatus: track.binauralStatus
        )
    }

    nonisolated static func formatBitrateSummary(
        instantMbps: Double?,
        averageMbps: Double?
    ) -> String {
        let validInst = instantMbps.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
        let validAvg = averageMbps.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
        guard let inst = validInst else {
            if let avg = validAvg {
                return "snitt \(LunaCopy.formatDecimal(avg)) Mbps"
            }
            return "Måler…"
        }
        let instText = "\(LunaCopy.formatDecimal(inst)) Mbps"
        if let avg = validAvg {
            return "\(instText) (snitt \(LunaCopy.formatDecimal(avg)) Mbps)"
        }
        return instText
    }

    nonisolated static func formatBufferAndNetworkSummary(
        throughputMbps: Double?,
        forwardBufferSeconds: Double,
        readerWindowAheadBytes: Int64?,
        sessionCacheForwardBytes: Int64
    ) -> String {
        let validLink = throughputMbps.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
        let safeFwd = (forwardBufferSeconds.isFinite && forwardBufferSeconds > 0) ? forwardBufferSeconds : 0
        let aheadBytes = (readerWindowAheadBytes ?? 0) > 0 ? (readerWindowAheadBytes ?? 0) : 0
        let cacheBytes = sessionCacheForwardBytes > 0 ? sessionCacheForwardBytes : 0

        if validLink == nil && safeFwd < 0.05 && aheadBytes == 0 && cacheBytes == 0 {
            return "Måler…"
        }

        var parts: [String] = []
        if let link = validLink {
            parts.append(String(format: "%.0f Mbps", link))
        }
        parts.append("\(LunaCopy.formatDecimal(safeFwd)) s buffer")
        if aheadBytes > 0 {
            parts.append("+\(LunaByteFormatter.formatBinaryMebibytes(bytes: aheadBytes)) vindu")
        } else if cacheBytes > 0 {
            parts.append("+\(LunaByteFormatter.formatBinaryMebibytes(bytes: cacheBytes)) \(LunaCopy.quickBufferTitle)")
        }
        return parts.joined(separator: " · ")
    }

    nonisolated static func formatEditionAndMemorySummary(
        tierLabel: String,
        rssMb: Int?,
        sessionCacheLabel: String?
    ) -> String {
        var parts = [tierLabel]
        if let rssMb, rssMb > 0 {
            parts.append("\(rssMb) MB RAM")
        }
        if let sessionCacheLabel, !sessionCacheLabel.isEmpty {
            parts.append(sessionCacheLabel)
        }
        return parts.joined(separator: " · ")
    }

    private var bitrateSummary: String {
        Self.formatBitrateSummary(
            instantMbps: telemetry?.instantBitrateMbps,
            averageMbps: telemetry?.averageBitrateMbps
        )
    }

    private var bufferAndNetworkSummary: String {
        let fwdSeconds: Double = {
            if let f = telemetry?.forwardBufferSeconds {
                return f
            }
            return max(0, engine.bufferedPosition - engine.currentTime)
        }()
        return Self.formatBufferAndNetworkSummary(
            throughputMbps: telemetry?.networkThroughputMbps,
            forwardBufferSeconds: fwdSeconds,
            readerWindowAheadBytes: telemetry?.readerWindowAheadBytes,
            sessionCacheForwardBytes: cacheStatus.isActive ? cacheStatus.currentForwardBytes : 0
        )
    }

    private var editionAndMemorySummary: String {
        let session = viewModel.sessionController.activeSession
        let vfs = viewModel.qosReporter.lastVfsTelemetry
        let rawSource = (session?.selectedCandidate.source ?? vfs?.streamSource ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let tier: String
        if rawSource.contains("easynews") {
            tier = "Easynews HTTPS"
        } else {
            tier = session?.selectedCandidate.sourceBadgeLabel
                ?? vfs?.streamSource
                ?? "Direkte"
        }
        return Self.formatEditionAndMemorySummary(
            tierLabel: tier,
            rssMb: telemetry?.rssMb,
            sessionCacheLabel: Self.formatSessionCacheLabel(cacheStatus)
        )
    }

    private func hudRow(_ key: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(key)
                .font(LunaTheme.Font.badge.monospaced())
                .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: Self.keyColumnWidth, alignment: .leading)
            Text(value)
                .font(LunaTheme.Font.badge.monospacedDigit())
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
    }
}
