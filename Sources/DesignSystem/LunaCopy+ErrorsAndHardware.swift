import Foundation

extension LunaCopy {
    public nonisolated static func tierBenefitLabel(tier: String?, state: String? = nil) -> String {
        if state == "upcoming" { return "Kommer" }
        let norm = (tier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if norm == "ssd" || norm == "nvme" || norm == "ssd_archive" || norm == "nvme_archive" || norm == "split" {
            return "Starter umiddelbart"
        }
        if norm == "archive" { return "Fra arkivet" }
        if norm == "local" { return "Lokalt" }
        return "Strømmes ved start"
    }

    public nonisolated static func friendlyEngineErrorMessage(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return "Avspillingsfeil i strømmen."
        }
        let lower = cleaned.lowercased()
        if lower.contains("401") || lower.contains("credentials") || lower.contains("unauthorized") {
            return "Strømmen utløp eller ble avvist (HTTP 401). Prøv igjen eller velg en annen utgave."
        }
        if lower.contains("403") || lower.contains("forbidden") {
            return "Ingen tilgang til videostrømmen (HTTP 403). Prøv igjen."
        }
        if lower.contains("404") || lower.contains("not found") {
            return "Fant ikke videostrømmen på serveren (HTTP 404). Prøv en annen utgave."
        }
        if lower.contains("timed out") || lower.contains("timeout") {
            return "Tidsavbrudd mot videokilden. Prøv igjen eller velg en annen utgave."
        }
        if lower.contains("connection") && (lower.contains("lost") || lower.contains("refused") || lower.contains("reset")) {
            return "Mistet forbindelsen til videostrømmen på lokalnettet. Prøv igjen."
        }
        return cleaned
    }

    public nonisolated static func friendlyErrorMessage(
        _ error: Error,
        fallback: String = "Kunne ikke nå LunaCore akkurat nå. Prøv igjen om litt."
    ) -> String {
        if let lcError = error as? LunaCoreError {
            switch lcError {
            case .unauthorized:
                return "TV-paringen er utløpt. Par på nytt i LunaCore."
            case .serverMessage(_, let msg):
                let trimmed = msg.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? fallback : trimmed
            case .decodingFailed:
                return "Kunne ikke lese svaret fra LunaCore akkurat nå."
            case .invalidURL:
                return "Ugyldig serveradresse. Sjekk tilkoblingen under Innstillinger."
            }
        }
        if let urlErr = error as? URLError {
            switch urlErr.code {
            case .timedOut:
                return "LunaCore svarte ikke i tide. Prøv igjen om et øyeblikk."
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                return "Får ikke kontakt med LunaCore på lokalnettet."
            case .serverCertificateUntrusted, .secureConnectionFailed, .clientCertificateRejected:
                return "Sikker tilkobling feilet. Sjekk sertifikatvalget under Innstillinger."
            default:
                return fallback
            }
        }
        return fallback
    }

    public nonisolated static func roomEquipmentLabel(hardwareProfile: String) -> String {
        roomEquipmentLabel(hardwareProfile: hardwareProfile, roomName: nil, serverLabel: nil)
    }

    public nonisolated static func roomEquipmentLabel(
        hardwareProfile: String,
        roomName: String? = nil,
        serverLabel: String? = nil
    ) -> String {
        if let serverLabel {
            let trimmed = serverLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        let clean = hardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if clean == "hdr10-512" || clean == "stua" {
            return "Samsung Frame Pro · HDR10+ · Sonos 5.1.2"
        }
        if clean == "dv-fel-714" || clean == "kjellerstua" {
            return "LG OLED · Dolby Vision · Sonos 7.1.4"
        }
        let roomClean = (roomName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if roomClean.contains("stua") && !roomClean.contains("kjeller") {
            return "Samsung Frame Pro · HDR10+ · Sonos 5.1.2"
        }
        if roomClean.contains("kjeller") || roomClean.contains("kino") {
            return "LG OLED · Dolby Vision · Sonos 7.1.4"
        }
        return "Apple TV 4K · Direkte avspilling"
    }

    public nonisolated static func roomProfileStatusSubtitle(
        lockMode: RoomProfileLockMode,
        supportsDolbyVision: Bool,
        supportsHDR10: Bool,
        supportsHLG: Bool,
        activeRoomName: String,
        speakerLayout: String
    ) -> String {
        let hdmiLabel: String = {
            if supportsDolbyVision {
                return "Dolby Vision"
            }
            if supportsHDR10 {
                return "HDR10+ / HDR10"
            }
            if supportsHLG {
                return "HLG"
            }
            return "SDR"
        }()
        let room = activeRoomName.trimmingCharacters(in: .whitespacesAndNewlines)
        let roomLabel = room.isEmpty ? "Standard" : room
        let layout = speakerLayout.trimmingCharacters(in: .whitespacesAndNewlines)
        let layoutLabel = layout.isEmpty ? "Auto" : layout
        switch lockMode {
        case .auto:
            return "HDMI: \(hdmiLabel) · Aktiv: \(roomLabel) (\(layoutLabel))"
        case .stua, .kjellerstua:
            return "Låst til \(lockMode.displayTitle) · HDMI: \(hdmiLabel) · Aktiv: \(roomLabel) (\(layoutLabel))"
        }
    }

    public nonisolated static func a19HardwareSummary(
        physicalMemoryGB: Int,
        supportsHardwareAV1: Bool
    ) -> String {
        let av1 = supportsHardwareAV1 ? "Maskinvare-AV1" : "Programvare-AV1"
        return "Apple TV 4K (A19) · \(physicalMemoryGB) GB RAM · \(av1)"
    }

    public nonisolated static func humanHardwareProfileLabel(_ hardwareProfile: String) -> String? {
        let clean = hardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch clean {
        case "hdr10-512", "hdr10_512", "stua":
            return "HDR10+"
        case "dv-fel-714", "dv_fel_714", "kjellerstua":
            return "DV P7 FEL"
        default:
            return nil
        }
    }

    public nonisolated static func activeAVChainSummary(
        roomName: String,
        hardwareProfile: String,
        speakerLayout: String,
        supportsDolbyVision: Bool,
        supportsHDR10: Bool,
        supportsHLG: Bool = false,
        supportsAtmos: Bool?,
        maxAudioChannels: Int?
    ) -> String {
        let videoLabel = supportsDolbyVision
            ? "Dolby Vision"
            : (supportsHDR10 ? "HDR10+" : (supportsHLG ? "HLG" : "SDR"))
        let audioLabel: String = {
            if supportsAtmos == true {
                if let maxAudioChannels, maxAudioChannels > 0 {
                    return "Atmos (\(maxAudioChannels) kan.)"
                }
                return "Atmos"
            }
            if let maxAudioChannels, maxAudioChannels > 0 {
                return "\(maxAudioChannels) kan."
            }
            return "Auto lyd"
        }()
        let profileLabel = humanHardwareProfileLabel(hardwareProfile)
        var parts: [String] = []
        let cleanRoom = roomName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanRoom.isEmpty {
            parts.append(cleanRoom)
        }
        if let profileLabel {
            parts.append(profileLabel)
        }
        let cleanLayout = speakerLayout.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanLayout.isEmpty {
            parts.append(cleanLayout)
        }
        if profileLabel == nil || profileLabel?.caseInsensitiveCompare(videoLabel) != .orderedSame {
            parts.append(videoLabel)
        }
        parts.append(audioLabel)
        return parts.joined(separator: " · ")
    }
}
