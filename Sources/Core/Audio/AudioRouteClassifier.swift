import Foundation

/// Platform-agnostic classification of active audio output ports so `PlayerAudioSessionCoordinator`
/// and `LunaMobile` share exact Sonos Ace (Bluetooth & USB-C) and headphone binaural logic
/// without importing `AVFoundation` into `LunaCore`.
public enum AudioOutputPortKind: String, Codable, Equatable, Sendable {
    case bluetoothA2DP
    case bluetoothLE
    case bluetoothHFP
    case usbAudio
    case headphones
    case airPlay
    case hdmi
    case builtInSpeaker
    case other

    public var isHeadphoneEligible: Bool {
        switch self {
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio, .headphones:
            return true
        case .airPlay, .hdmi, .builtInSpeaker, .other:
            return false
        }
    }

    public var isWirelessCompensated: Bool {
        switch self {
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .airPlay:
            return true
        case .usbAudio, .headphones, .hdmi, .builtInSpeaker, .other:
            return false
        }
    }
}

public enum AudioBinauralOverrideMode: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case auto
    case alwaysOn
    case alwaysOff

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .auto: return "Auto"
        case .alwaysOn: return "På"
        case .alwaysOff: return "Av"
        }
    }
}

public struct AudioOutputRouteDescriptor: Codable, Equatable, Sendable {
    public let portUID: String
    public let portName: String
    public let portKind: AudioOutputPortKind

    public init(portUID: String, portName: String, portKind: AudioOutputPortKind) {
        self.portUID = portUID
        self.portName = portName
        self.portKind = portKind
    }

    public var isSonosAce: Bool {
        portName.range(of: "sonos ace", options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

public struct AudioRouteClassification: Equatable, Sendable {
    public let primaryOutput: AudioOutputRouteDescriptor?
    public let isSonosAce: Bool
    public let isHeadphoneOutput: Bool
    public let isWirelessCompensated: Bool
    public let autoBinauralEligible: Bool
    public let overrideMode: AudioBinauralOverrideMode
    public let effectiveBinauralEnabled: Bool
    public let shortBadgeLabel: String
    public let routeSummaryLabel: String

    /// The built-in speaker is the default and not worth a badge.
    public var isWorthAnnouncing: Bool {
        guard let primaryOutput else { return false }
        return primaryOutput.portKind != .builtInSpeaker
    }

    public init(
        primaryOutput: AudioOutputRouteDescriptor?,
        isSonosAce: Bool,
        isHeadphoneOutput: Bool,
        isWirelessCompensated: Bool,
        autoBinauralEligible: Bool,
        overrideMode: AudioBinauralOverrideMode,
        effectiveBinauralEnabled: Bool,
        shortBadgeLabel: String,
        routeSummaryLabel: String
    ) {
        self.primaryOutput = primaryOutput
        self.isSonosAce = isSonosAce
        self.isHeadphoneOutput = isHeadphoneOutput
        self.isWirelessCompensated = isWirelessCompensated
        self.autoBinauralEligible = autoBinauralEligible
        self.overrideMode = overrideMode
        self.effectiveBinauralEnabled = effectiveBinauralEnabled
        self.shortBadgeLabel = shortBadgeLabel
        self.routeSummaryLabel = routeSummaryLabel
    }
}

public enum AudioRouteClassifier: Sendable {
    public static func classify(
        outputs: [AudioOutputRouteDescriptor],
        overrideMode: AudioBinauralOverrideMode = .auto
    ) -> AudioRouteClassification {
        let primary = preferredPrimaryOutput(from: outputs)
        let isSonosAce = outputs.contains(where: \.isSonosAce)
        let isHeadphoneOutput = isSonosAce || outputs.contains { $0.portKind.isHeadphoneEligible }
        let isWirelessCompensated = outputs.contains { $0.portKind.isWirelessCompensated }
        let autoBinauralEligible = isHeadphoneOutput
        let effectiveBinaural = resolveEffectiveBinaural(
            autoEligible: autoBinauralEligible,
            overrideMode: overrideMode
        )
        let badge = makeBadgeLabel(
            primary: primary,
            isSonosAce: isSonosAce,
            isHeadphoneOutput: isHeadphoneOutput,
            binauralEnabled: effectiveBinaural
        )
        let summary = makeSummaryLabel(
            primary: primary,
            isSonosAce: isSonosAce,
            isHeadphoneOutput: isHeadphoneOutput,
            binauralEnabled: effectiveBinaural
        )
        return AudioRouteClassification(
            primaryOutput: primary,
            isSonosAce: isSonosAce,
            isHeadphoneOutput: isHeadphoneOutput,
            isWirelessCompensated: isWirelessCompensated,
            autoBinauralEligible: autoBinauralEligible,
            overrideMode: overrideMode,
            effectiveBinauralEnabled: effectiveBinaural,
            shortBadgeLabel: badge,
            routeSummaryLabel: summary
        )
    }

    public static func resolveEffectiveBinaural(
        autoEligible: Bool,
        overrideMode: AudioBinauralOverrideMode
    ) -> Bool {
        switch overrideMode {
        case .auto: return autoEligible
        case .alwaysOn: return true
        case .alwaysOff: return false
        }
    }

    public static func preferredPrimaryOutput(
        from outputs: [AudioOutputRouteDescriptor]
    ) -> AudioOutputRouteDescriptor? {
        if let ace = outputs.first(where: \.isSonosAce) {
            return ace
        }
        if let headphone = outputs.first(where: { $0.portKind.isHeadphoneEligible }) {
            return headphone
        }
        if let hdmi = outputs.first(where: { $0.portKind == .hdmi }) {
            return hdmi
        }
        if let airPlay = outputs.first(where: { $0.portKind == .airPlay }) {
            return airPlay
        }
        return outputs.first
    }

    private static func makeBadgeLabel(
        primary: AudioOutputRouteDescriptor?,
        isSonosAce: Bool,
        isHeadphoneOutput: Bool,
        binauralEnabled: Bool
    ) -> String {
        let suffix = binauralEnabled ? " · Romlyd" : ""
        if isSonosAce {
            let link = primary?.portKind == .usbAudio ? "USB-C" : "BT"
            return "Sonos Ace · \(link)\(suffix)"
        }
        if isHeadphoneOutput {
            return "Hodetelefoner\(suffix)"
        }
        switch primary?.portKind {
        case .hdmi: return "HDMI"
        case .airPlay: return "AirPlay"
        case .builtInSpeaker: return "Høyttaler"
        default: return binauralEnabled ? "Romlyd" : "Lyd"
        }
    }

    private static func makeSummaryLabel(
        primary: AudioOutputRouteDescriptor?,
        isSonosAce: Bool,
        isHeadphoneOutput: Bool,
        binauralEnabled: Bool
    ) -> String {
        let name = primary?.portName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if isSonosAce {
            let transport = primary?.portKind == .usbAudio ? "USB-C" : "Bluetooth"
            return binauralEnabled
                ? "Sonos Ace (\(transport)) · Binaural romlyd"
                : "Sonos Ace (\(transport)) · Stereo"
        }
        if isHeadphoneOutput {
            let label = name.isEmpty ? "Hodetelefoner" : name
            return binauralEnabled ? "\(label) · Binaural romlyd" : "\(label) · Stereo"
        }
        if !name.isEmpty {
            return binauralEnabled ? "\(name) · Binaural romlyd" : name
        }
        return makeBadgeLabel(
            primary: primary,
            isSonosAce: isSonosAce,
            isHeadphoneOutput: isHeadphoneOutput,
            binauralEnabled: binauralEnabled
        )
    }

    public static func sonosAceRouteTransitionToast(
        from previous: AudioRouteClassification,
        to next: AudioRouteClassification
    ) -> String? {
        if !previous.isSonosAce && next.isSonosAce {
            return next.shortBadgeLabel
        }
        if previous.isSonosAce && next.isSonosAce
            && previous.primaryOutput?.portKind != next.primaryOutput?.portKind {
            return next.shortBadgeLabel
        }
        if previous.isSonosAce && !next.isSonosAce {
            return "Sonos Ace frakoblet · \(next.shortBadgeLabel)"
        }
        return nil
    }
}
