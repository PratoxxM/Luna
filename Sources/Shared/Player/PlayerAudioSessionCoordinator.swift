import Foundation
import AVFoundation
import LunaEngine

/// Platform hook implemented on tvOS by `TVDisplayCriteriaDriver` so shared playback
/// controllers never reference `AVDisplayCriteria` or `avDisplayManager` on iOS/iPadOS.
@MainActor
protocol DisplayCriteriaDriving: AnyObject {
    func sampleMenuRefreshRateIfIdle(hasActivePlayback: Bool, force: Bool)
    func cancelDeferredDisplayCriteriaReset()
    func applyMenu60HzHDRCriteriaIfNeeded(videoFormat: LunaVideoFormat)
    func applyMenu60HzCriteriaForMode(
        _ mode: MenuDisplayMode,
        outgoingVideoFormat: LunaVideoFormat,
        supportsDolbyVision: Bool
    )
    func holdDisplayCriteriaUntilBackground(engine: LunaPlaybackEngine)
    func flushDeferredDisplayCriteriaResetIfIdle()
    func flushDeferredDisplayCriteriaResetIfIdle(engine: LunaPlaybackEngine)
}

/// Shared audio route classification (Sonos Ace Bluetooth & USB-C, headphones, HDMI),
/// per-`portUID` binaural spatial audio preference persistence, wireless lip-sync compensation,
/// and engine ownership gating. Display-criteria switching lives strictly in the tvOS extension.
@MainActor
final class PlayerAudioSessionCoordinator {
    static let shared = PlayerAudioSessionCoordinator()

    let binauralPreferenceStore = AudioBinauralPreferenceStore()
    var displayCriteriaDriver: (any DisplayCriteriaDriving)?

    private var activeEngineOwnerToken: UInt64 = 0

    init() {
        #if os(tvOS)
        self.displayCriteriaDriver = TVDisplayCriteriaDriver()
        #endif
    }

    @discardableResult
    func claimEngineOwnership() -> UInt64 {
        activeEngineOwnerToken &+= 1
        if activeEngineOwnerToken == 0 {
            activeEngineOwnerToken = 1
        }
        return activeEngineOwnerToken
    }

    func isCurrentEngineOwner(_ token: UInt64) -> Bool {
        token == 0 || activeEngineOwnerToken == token
    }

    nonisolated static func shouldResetDisplayCriteriaOnPlayerExit(
        menuDisplayMode: MenuDisplayMode,
        videoFormat: LunaVideoFormat,
        isForegroundActive: Bool = true,
        hadMountedVideoRoute: Bool = true,
        supportsDolbyVision: Bool = true
    ) -> Bool {
        #if os(tvOS)
        guard isForegroundActive else { return true }
        if !hadMountedVideoRoute && menuDisplayMode != .sdr60Hz {
            return false
        }
        switch menuDisplayMode.effectiveMode(supportsDolbyVision: supportsDolbyVision) {
        case .sdr60Hz:
            return true
        case .preserveHDR60HzQMS:
            return videoFormat == .sdr
        case .dolbyVision60Hz:
            return false
        case .preserveExactMatch:
            return false
        }
        #else
        return true
        #endif
    }

    /// The range to keep in the menus. Leaving before the first picture, the output still reads SDR
    /// although the screen is already switching to the film's HDR mode.
    nonisolated static func menuVideoFormatOnPlayerExit(
        outputFormat: LunaVideoFormat,
        sourceFormat: LunaVideoFormat,
        capabilities: LunaDisplayCapabilities
    ) -> LunaVideoFormat {
        guard outputFormat == .sdr, sourceFormat != .sdr, capabilities.supportsHDR else { return outputFormat }
        return sourceFormat == .dolbyVision && !capabilities.supportsDolbyVision ? .hdr10 : sourceFormat
    }

    nonisolated static func shouldFlushDeferredResetOnDetailDisappear(
        isLaunchingPlayback: Bool,
        isShowingSourcePicker: Bool,
        keepDisplayModeInMenu: Bool = false
    ) -> Bool {
        !keepDisplayModeInMenu && !isLaunchingPlayback && !isShowingSourcePicker
    }

    // MARK: - Audio Route Mapping & Sonos Ace / Headphone Binaural Classification

    nonisolated static func portKind(for portType: AVAudioSession.Port) -> AudioOutputPortKind {
        switch portType {
        case .bluetoothA2DP: return .bluetoothA2DP
        case .bluetoothLE: return .bluetoothLE
        case .bluetoothHFP: return .bluetoothHFP
        case .usbAudio: return .usbAudio
        case .headphones: return .headphones
        case .airPlay: return .airPlay
        case .HDMI: return .hdmi
        case .builtInSpeaker: return .builtInSpeaker
        default: return .other
        }
    }

    nonisolated static func currentOutputRouteDescriptors(
        _ audio: AVAudioSession = .sharedInstance()
    ) -> [AudioOutputRouteDescriptor] {
        audio.currentRoute.outputs.map { output in
            AudioOutputRouteDescriptor(
                portUID: output.uid,
                portName: output.portName,
                portKind: portKind(for: output.portType)
            )
        }
    }

    nonisolated static func currentRouteClassification(
        _ audio: AVAudioSession = .sharedInstance(),
        preferenceStore: AudioBinauralPreferenceStore? = nil
    ) -> AudioRouteClassification {
        let outputs = currentOutputRouteDescriptors(audio)
        let primary = AudioRouteClassifier.preferredPrimaryOutput(from: outputs)
        let overrideMode = preferenceStore?.override(forPortUID: primary?.portUID) ?? .auto
        return AudioRouteClassifier.classify(outputs: outputs, overrideMode: overrideMode)
    }

    func activeRouteClassification() -> AudioRouteClassification {
        Self.currentRouteClassification(preferenceStore: binauralPreferenceStore)
    }

    nonisolated static func effectiveAudioDelaySeconds(
        configuredDelaySeconds: Double,
        isWirelessRoute: Bool
    ) -> Double {
        isWirelessRoute ? 0.0 : configuredDelaySeconds
    }

    nonisolated static func currentOutputUsesWirelessCompensation() -> Bool {
        currentRouteClassification().isWirelessCompensated
    }

    nonisolated static func currentOutputUsesBinauralAudio(
        preferenceStore: AudioBinauralPreferenceStore? = nil
    ) -> Bool {
        currentRouteClassification(preferenceStore: preferenceStore).effectiveBinauralEnabled
    }

    func currentOutputUsesBinauralAudioWithPreferences() -> Bool {
        activeRouteClassification().effectiveBinauralEnabled
    }

    nonisolated static func isPureHDMIOutput(portTypes: [AVAudioSession.Port]) -> Bool {
        !portTypes.isEmpty && portTypes.allSatisfy { $0 == .HDMI }
    }

    nonisolated static func isMultichannelAudioSessionReady(
        _ audio: AVAudioSession = .sharedInstance()
    ) -> Bool {
        audio.category == .playback && audio.supportsMultichannelContent
    }

    nonisolated static func currentHDMIAudioCapabilities() -> TvDeviceCapabilities? {
        #if os(iOS)
        return nil
        #else
        let audio = AVAudioSession.sharedInstance()
        let maxChannels = max(audio.maximumOutputNumberOfChannels, audio.outputNumberOfChannels)
        return DeviceHardwareCapabilities.makeHDMIAudioCapabilities(
            isAudioSessionMultichannelReady: isMultichannelAudioSessionReady(audio),
            hasPureHDMIOutput: isPureHDMIOutput(portTypes: audio.currentRoute.outputs.map(\.portType)),
            maxAudioChannels: maxChannels
        )
        #endif
    }

    nonisolated static func currentAudioRouteDiagnosticSummary() -> String? {
        let audio = AVAudioSession.sharedInstance()
        let portLabels: [String] = audio.currentRoute.outputs.map { output in
            switch output.portType {
            case .HDMI: return "HDMI"
            case .airPlay: return "AirPlay"
            case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: return "Bluetooth"
            case .usbAudio: return "USB-C"
            case .headphones: return "Hodetelefoner"
            case .builtInSpeaker: return "Høyttaler"
            default: return output.portType.rawValue
            }
        }
        let modeLabel: String? = switch audio.renderingMode {
        case .dolbyAtmos: "Dolby Atmos"
        case .dolbyAudio: "Dolby Audio"
        case .spatialAudio: "Romlyd"
        case .surround: "Surround"
        case .monoStereo: "Stereo"
        case .notApplicable: nil
        @unknown default: nil
        }
        return AudioRouteDiagnosticFormatter.summary(
            portLabels: portLabels,
            outputChannels: audio.outputNumberOfChannels,
            maxChannels: audio.maximumOutputNumberOfChannels,
            renderingModeLabel: modeLabel,
            isMultichannelReady: isMultichannelAudioSessionReady(audio)
        )
    }

    // MARK: - Display Criteria Forwarding (No-op on iOS/iPadOS)

    func sampleMenuRefreshRateIfIdle(hasActivePlayback: Bool = false, force: Bool = false) {
        displayCriteriaDriver?.sampleMenuRefreshRateIfIdle(
            hasActivePlayback: hasActivePlayback,
            force: force
        )
    }

    func cancelDeferredDisplayCriteriaReset() {
        displayCriteriaDriver?.cancelDeferredDisplayCriteriaReset()
    }

    func applyMenu60HzHDRCriteriaIfNeeded(videoFormat: LunaVideoFormat) {
        displayCriteriaDriver?.applyMenu60HzHDRCriteriaIfNeeded(videoFormat: videoFormat)
    }

    func applyMenu60HzCriteriaForMode(
        _ mode: MenuDisplayMode,
        outgoingVideoFormat: LunaVideoFormat,
        supportsDolbyVision: Bool = true
    ) {
        displayCriteriaDriver?.applyMenu60HzCriteriaForMode(
            mode,
            outgoingVideoFormat: outgoingVideoFormat,
            supportsDolbyVision: supportsDolbyVision
        )
    }

    func holdDisplayCriteriaUntilBackground(engine: LunaPlaybackEngine) {
        displayCriteriaDriver?.holdDisplayCriteriaUntilBackground(engine: engine)
    }

    func handleDetailDisappear(
        isLaunchingPlayback: Bool,
        isShowingSourcePicker: Bool,
        keepDisplayModeInMenu: Bool = false
    ) {
        guard Self.shouldFlushDeferredResetOnDetailDisappear(
            isLaunchingPlayback: isLaunchingPlayback,
            isShowingSourcePicker: isShowingSourcePicker,
            keepDisplayModeInMenu: keepDisplayModeInMenu
        ) else {
            return
        }
        flushDeferredDisplayCriteriaResetIfIdle()
    }

    func flushDeferredDisplayCriteriaResetIfIdle() {
        displayCriteriaDriver?.flushDeferredDisplayCriteriaResetIfIdle()
    }

    func flushDeferredDisplayCriteriaResetIfIdle(engine: LunaPlaybackEngine) {
        displayCriteriaDriver?.flushDeferredDisplayCriteriaResetIfIdle(engine: engine)
    }
}
