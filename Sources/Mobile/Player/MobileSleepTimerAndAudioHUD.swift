import Foundation
import Observation
import SwiftUI
import UIKit
import LunaEngine

@MainActor
@Observable
final class MobileSleepTimerController {
    private(set) var stateMachine = SleepTimerStateMachine()
    private(set) var remainingBadgeText: String? = nil

    @ObservationIgnored var onTimedExpiration: (@MainActor () -> Void)?
    @ObservationIgnored var onAfterEpisodeCompleted: (@MainActor () -> Void)?
    @ObservationIgnored var setIdleTimerDisabled: @MainActor (Bool) -> Void = {
        UIApplication.shared.isIdleTimerDisabled = $0
    }
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    var selection: SleepTimerOption { stateMachine.selection }
    var isActive: Bool { stateMachine.isActive }
    var suppressesAutoPlayNextEpisode: Bool { stateMachine.suppressesAutoPlayNextEpisode }

    func select(_ option: SleepTimerOption, now: Date = Date()) {
        stopTicker()
        stateMachine.select(option, now: now)
        remainingBadgeText = stateMachine.formattedRemainingBadge(at: now)
        if option.durationSeconds != nil {
            startTicker()
        }
    }

    @discardableResult
    func evaluateTick(now: Date = Date()) -> SleepTimerExpirationAction {
        let action = stateMachine.evaluateTick(now: now)
        remainingBadgeText = stateMachine.formattedRemainingBadge(at: now)
        if action == .pauseAndFlushProgress {
            stopTicker()
            setIdleTimerDisabled(false)
            onTimedExpiration?()
        }
        return action
    }

    @discardableResult
    func handlePlaybackEnded() -> SleepTimerExpirationAction {
        let action = stateMachine.evaluatePlaybackEnded()
        if action == .completeEpisodeAndDismiss {
            stopTicker()
            remainingBadgeText = nil
            setIdleTimerDisabled(false)
            onAfterEpisodeCompleted?()
        }
        return action
    }

    func syncIdleTimer(
        for phase: LunaPlaybackPhase,
        isForegroundActive: Bool,
        isResolving: Bool,
        isScrubbing: Bool,
        isPiPActive: Bool
    ) {
        guard isForegroundActive && !isPiPActive else {
            setIdleTimerDisabled(false)
            return
        }
        switch phase {
        case .playing, .loading, .seeking, .rebuffering, .stalled:
            setIdleTimerDisabled(true)
        case .paused, .idle, .ended, .error:
            setIdleTimerDisabled(isResolving || isScrubbing)
        }
    }

    func cancel() {
        stopTicker()
        stateMachine.cancel()
        remainingBadgeText = nil
    }

    private func startTicker() {
        stopTicker()
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                let action = self.evaluateTick(now: Date())
                if action != .none || !self.stateMachine.isActive {
                    return
                }
            }
        }
    }

    private func stopTicker() {
        tickTask?.cancel()
        tickTask = nil
    }
}

struct MobileSleepTimerSection: View {
    let controller: MobileSleepTimerController

    private let columns = [
        GridItem(.adaptive(minimum: 94), spacing: 8),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Sovetimer", systemImage: "moon.zzz.fill")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(controller.isActive ? LunaTheme.champagneLight : LunaTheme.linenPrimary)
                Spacer()
                if let badge = controller.remainingBadgeText {
                    Text(badge)
                        .font(LunaTheme.Font.roundedTimeBadge)
                        .foregroundStyle(LunaTheme.champagneLight)
                }
            }

            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(SleepTimerOption.allCases) { option in
                    let isSelected = controller.selection == option && (option == .off ? !controller.isActive : controller.isActive)
                    MobileFilterPill(title: option.displayTitle, isSelected: isSelected) {
                        controller.select(option)
                    }
                }
            }

            Text(helperText)
                .font(LunaTheme.Font.caption)
                .foregroundStyle(LunaTheme.sandMuted)
        }
    }

    private var helperText: String {
        switch controller.selection {
        case .afterEpisode:
            if controller.isActive {
                return "Stopper automatisk når denne episoden er ferdig, lagrer fremdrift og lar skjermen slukke."
            }
        case .minutes15, .minutes30, .minutes45, .minutes60:
            if controller.isActive {
                return "Pauser avspillingen mykt, lagrer fremdrift og slipper skjermdvalen når tiden er ute."
            }
        case .off:
            break
        }
        return "Velg tid eller «Etter episoden» for rolig leggetid."
    }
}

struct MobileSleepTimerBadge: View {
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "moon.zzz.fill")
                .font(LunaTheme.Font.badge)
            Text(text)
                .font(LunaTheme.Font.roundedTimeBadge)
                .lineLimit(1)
        }
        .foregroundStyle(LunaTheme.champagneLight)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Capsule(style: .continuous).fill(LunaTheme.surfacePanel.opacity(0.88)))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(LunaTheme.champagneLight.opacity(0.42), lineWidth: 0.8)
        )
    }
}

struct MobileSonosAceToastView: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform.and.person.filled")
                .font(LunaTheme.Font.badge)
                .foregroundStyle(LunaTheme.champagneLight)
            Text(message)
                .font(LunaTheme.Font.caption)
                .foregroundStyle(LunaTheme.linenPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule(style: .continuous).fill(LunaTheme.surfacePanel.opacity(0.92)))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(LunaTheme.champagneLight.opacity(0.38), lineWidth: 0.8)
        )
        .allowsHitTesting(false)
    }
}

/// Leaf diagnostic HUD observing `engine.diagnostics` publishers strictly in this view
/// so 1 Hz telemetry updates never re-render the video player shell.
struct MobileNerdHUDView: View {
    let engine: LunaPlaybackEngine
    let viewModel: PlayerViewModel
    let isOfflineMode: Bool

    @State private var telemetry: LunaTelemetrySnapshot?
    @State private var cacheStatus: LunaSessionCacheSnapshot = .inactive

    var body: some View {
        let qos = viewModel.qosReporter
        let tc = viewModel.trackController
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(LunaTheme.emerald)
                    .frame(width: 7, height: 7)
                Text("Strømmediagnostikk")
                    .font(LunaTheme.Font.badge)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
            }
            hudRow("Rute", routeLabel(qos: qos))
            hudRow("Kodek", codecLabel(qos: qos))
            hudRow("HDR / EDR", qos.hudDynamicRangeSummary)
            hudRow("Lyd", audioLabel(tc: tc, qos: qos))
            hudRow("Kilde", sourceLabel(qos: qos))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: 320, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LunaTheme.surfacePanel.opacity(0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(LunaTheme.champagneLight.opacity(0.28), lineWidth: 0.8)
        )
        .allowsHitTesting(false)
        .onAppear {
            telemetry = engine.diagnostics.liveTelemetry
            cacheStatus = engine.diagnostics.sessionCacheStatus
        }
        .onReceive(engine.diagnostics.liveTelemetryPublisher) { next in
            if telemetry != next { telemetry = next }
        }
        .onReceive(engine.diagnostics.sessionCacheStatusPublisher) { next in
            if cacheStatus != next { cacheStatus = next }
        }
    }

    private func hudRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(key)
                .font(LunaTheme.Font.badge)
                .foregroundStyle(LunaTheme.sandMuted.opacity(0.82))
                .frame(width: 66, alignment: .leading)
            Text(value)
                .font(LunaTheme.Font.roundedTimeBadge)
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                .lineLimit(2)
        }
    }

    private func routeLabel(qos: PlayerQoSReporter) -> String {
        let route: String = switch qos.videoRoute {
        case .none: "inaktiv"
        case .loopback: "HW"
        case .remoteBypass: "HW direkte"
        case .software: "SW"
        case .audio: "kun lyd"
        }
        let decoder = qos.activeVideoDecoder ?? (qos.videoRoute == .software ? "FFmpeg SW" : "VideoToolbox")
        let dropped = telemetry?.droppedFrameCount ?? 0
        return "\(route) · \(decoder) · \(dropped) tapt"
    }

    private func codecLabel(qos: PlayerQoSReporter) -> String {
        let codec = (qos.sourceVideoCodecName ?? "hevc").uppercased()
        let res = (qos.sourceVideoWidth > 0 && qos.sourceVideoHeight > 0)
            ? "\(qos.sourceVideoWidth)×\(qos.sourceVideoHeight)"
            : "Auto"
        if let fps = telemetry?.observedFps ?? qos.sourceVideoFrameRate, fps.isFinite, fps > 0 {
            let fpsStr = String(format: "%.3g", locale: Locale(identifier: "en_US_POSIX"), fps)
                .replacingOccurrences(of: ".", with: ",")
            return "\(codec) · \(res) @ \(fpsStr) fps"
        }
        return "\(codec) · \(res)"
    }

    private func audioLabel(tc: PlayerTrackController, qos: PlayerQoSReporter) -> String {
        let binaural = tc.isBinauralAudioRouteActive ? "Binaural" : "Stereo"
        let shaping: String = switch engine.audioShapingState {
        case .applied: "Shaping aktiv"
        case .unavailable: "Shaping utilgj."
        case .off: "Shaping av"
        }
        return "\(tc.audioRouteClassification.shortBadgeLabel) · \(binaural) · \(tc.audioEnhancement.displayTitle) · \(qos.audioFormatBadge) (\(shaping))"
    }

    private func sourceLabel(qos: PlayerQoSReporter) -> String {
        var parts: [String] = []
        if isOfflineMode {
            parts.append("Lokal fil (Offline)")
        } else {
            let raw = (viewModel.activeSession?.selectedCandidate.source ?? qos.lastVfsTelemetry?.streamSource ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if raw.contains("easynews") {
                parts.append("Easynews HTTPS")
            } else if raw.contains("nvme") || raw.contains("ssd") || raw == "local" {
                parts.append("NVMe")
            } else {
                parts.append("Infinidysk VFS")
            }
        }
        if let avg = telemetry?.averageBitrateMbps, avg.isFinite, avg > 0 {
            parts.append("\(LunaCopy.formatDecimal(avg)) Mbps")
        }
        if let fwd = telemetry?.forwardBufferSeconds, fwd.isFinite, fwd > 0 {
            parts.append("\(LunaCopy.formatDecimal(fwd)) s buf")
        }
        if let rss = telemetry?.rssMb, rss > 0 {
            parts.append("\(rss) MB")
        }
        if cacheStatus.isActive, cacheStatus.currentForwardBytes > 0 {
            parts.append("+\(LunaByteFormatter.formatBinaryMebibytes(bytes: cacheStatus.currentForwardBytes))")
        }
        return parts.joined(separator: " · ")
    }
}
