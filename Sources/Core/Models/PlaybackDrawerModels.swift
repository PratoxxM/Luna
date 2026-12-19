import Foundation

public enum HDRSubtitlePreset: String, CaseIterable, Identifiable, Sendable {
    case white100 = "white_100"
    case warm75 = "warm_75"
    case warm60 = "warm_60"
    case soft50 = "soft_50"

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .white100: return "Klar 100 %"
        case .warm75: return "Varm 75 %"
        case .warm60: return "Dempet 60 %"
        case .soft50: return "Kveldsro 50 %"
        }
    }

    public var displayTitle: String {
        shortTitle
    }

    public var compactPillLabel: String {
        switch self {
        case .white100: return "100 %"
        case .warm75: return "75 %"
        case .warm60: return "60 %"
        case .soft50: return "50 %"
        }
    }

    public var settingsDescription: String {
        switch self {
        case .white100:
            return "Klar 100 % — varm Lampelys-hvit uten blendende råhvit topp"
        case .warm75:
            return "Varm 75 % — anbefalt standard, behagelig varmhvit uten å blende i mørke scener"
        case .warm60:
            return "Dempet 60 % — mykere varmtone for kveldsvisning i dempet belysning"
        case .soft50:
            return "Kveldsro 50 % — maksimal øyekomfort i helt mørklagt hjemmekino"
        }
    }

    /// Warm Lampelys RGB multipliers applied consistently across both SDR and HDR/Dolby Vision
    /// (zero raw `(1.0, 1.0, 1.0)` `#FFFFFF` glare; `.white100` matches `LunaTokens.Text.primary` `#F5F0E8`).
    public var rgbComponents: (r: Double, g: Double, b: Double) {
        switch self {
        case .white100: return (245.0 / 255.0, 240.0 / 255.0, 232.0 / 255.0)
        case .warm75:   return (0.76, 0.72, 0.65)
        case .warm60:   return (0.62, 0.58, 0.52)
        case .soft50:   return (0.50, 0.47, 0.42)
        }
    }

    public func paperWhiteComponents(
        for rangeMode: SubtitleDynamicRangeMode
    ) -> (r: Double, g: Double, b: Double) {
        let base = rgbComponents
        let scale = rangeMode.luminanceScale
        return (base.r * scale, base.g * scale, base.b * scale)
    }
}

public enum SubtitleDynamicRangeMode: String, CaseIterable, Equatable, Hashable, Sendable {
    case sdr
    case hdr10
    case dolbyVision

    public var luminanceScale: Double {
        switch self {
        case .sdr: return 1.00
        case .hdr10: return 0.88
        case .dolbyVision: return 0.78
        }
    }
}

public enum QuickPanelHorizontalDirection: Sendable {
    case left
    case right
}

public enum PlayerQuickPanelTab: String, CaseIterable, Identifiable, Sendable {
    case subtitles
    case audio
    case source
    case picture

    public var id: String { rawValue }

    /// Compact pill label displayed in `PlayerBottomBarView` (`Tekst · Lyd · Utgave · Bilde`).
    public var title: String {
        switch self {
        case .subtitles: return "Tekst"
        case .audio: return "Lyd"
        case .source: return "Utgave"
        case .picture: return "Bilde"
        }
    }

    /// Header title inside the open `PlayerQuickPanelView` popover.
    public var panelHeaderTitle: String {
        switch self {
        case .source:
            return "Velg utgave"
        case .subtitles, .audio, .picture:
            return title
        }
    }

    public var systemImage: String {
        switch self {
        case .subtitles: return "captions.bubble"
        case .audio: return "waveform"
        case .source: return "film.stack"
        case .picture: return "sparkles.tv"
        }
    }

    public static var visibleTabs: [PlayerQuickPanelTab] {
        allCases
    }

    public func adjacentTab(
        direction: QuickPanelHorizontalDirection
    ) -> PlayerQuickPanelTab? {
        let tabs = Self.visibleTabs
        guard let currentIndex = tabs.firstIndex(of: self) else { return nil }
        switch direction {
        case .left:
            let prev = currentIndex - 1
            return prev >= 0 ? tabs[prev] : nil
        case .right:
            let next = currentIndex + 1
            return next < tabs.count ? tabs[next] : nil
        }
    }

    /// True when focus rests inside an inline horizontal pill/segmented strip (`Kveldslys`,
    /// `Tekstsynk`, `Lydmodus`, `Høyttaleroppsett`, `Lydsynk`, `Spillerdiagnostikk`),
    /// where Left/Right navigates horizontally within the strip rather than switching tabs.
    public static func isHorizontalPillFocusID(_ focusID: String?) -> Bool {
        guard let focusID else { return false }
        return focusID.hasPrefix("sub-kveldslys-") ||
            focusID.hasPrefix("sub-sync-") ||
            focusID.hasPrefix("aud-mode-") ||
            focusID.hasPrefix("aud-layout-") ||
            focusID.hasPrefix("aud-sync-") ||
            focusID.hasPrefix("pic-hud-")
    }

    public var fallbackTriggerMinX: Double {
        switch self {
        case .subtitles: return 90
        case .audio: return 242
        case .source: return 384
        case .picture: return 548
        }
    }
}

public enum TvCandidateTagTone: Equatable, Hashable, Sendable {
    case nvme
    case archive
    case stream
    case language
    case neutral
}

public struct TvCandidateMicroTag: Equatable, Hashable, Sendable {
    public let label: String
    public let tone: TvCandidateTagTone

    public init(label: String, tone: TvCandidateTagTone) {
        self.label = label
        self.tone = tone
    }
}

public extension TvCandidateInfo {
    var formattedSize: String? {
        guard let sizeBytes, sizeBytes > 0 else { return nil }
        let gb = Double(sizeBytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return LunaCopy.formatGigabytes(gb, decimals: 1)
        }
        let mb = Double(sizeBytes) / 1_048_576.0
        return "\(max(1, Int(mb.rounded()))) MB"
    }

    var sourceBadgeLabel: String {
        let normTier = (tier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normSource = source.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normSource.contains("easynews") {
            return "Arkiv-strøm (HTTPS)"
        }
        if normTier == "ssd" || normTier == "nvme" || normSource == "ssd" || normSource == "nvme" {
            return "På NVMe"
        }
        if normTier == "archive" || normSource == "archive" {
            return "I Arkiv"
        }
        if normTier == "vfs" || normTier == "infinidysk" || normSource.contains("infinidysk") || normSource == "vfs" {
            return "Strømmes ved start"
        }
        if normTier == "usenet" || normSource == "usenet" || normSource == "nzbfast" || normSource == "newznab" {
            return "Strømmes ved start"
        }
        if normTier == "remote" || normSource == "remote" || normSource == "http" {
            return "Strømmes ved start"
        }
        if normSource == "local" {
            return "Lokalt"
        }
        return LunaCopy.tierBenefitLabel(tier: normTier.isEmpty ? normSource : normTier)
    }

    var compactSourceStorageLabel: String {
        switch sourceBadgeLabel {
        case "Strømmes ved start":
            return "Strømmes"
        case "Arkiv-strøm (HTTPS)":
            return "Arkiv-strøm"
        default:
            return sourceBadgeLabel
        }
    }

    var resolvedResolutionLabel: String? {
        let normRes = (resolution ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normRes == "2160p" || normRes == "4k" || normRes == "uhd" || normRes == "4k uhd" {
            return "4K"
        }
        if !normRes.isEmpty && normRes != "unknown" {
            return normRes
        }
        let combined = "\(displayHeadline) \(releaseTitle)".lowercased()
        if combined.contains("2160") || combined.contains("4k") || combined.contains("uhd") {
            return "4K"
        }
        if combined.contains("1080") { return "1080p" }
        if combined.contains("720") { return "720p" }
        return nil
    }

    var resolvedSourceType: String? {
        for raw in [sourceQuality, releaseTitle, displayHeadline].compactMap({ $0 }) {
            let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !lower.isEmpty, lower != "unknown" else { continue }
            if lower.contains("remux") { return "Remux" }
            if lower.contains("web-dl") || lower.contains("webdl") { return "WEB-DL" }
            if lower.contains("webrip") || lower.contains("web-rip") { return "WEBRip" }
            if lower.contains("bluray") || lower.contains("blu-ray") || lower.contains("bdrip") { return "BluRay" }
            if lower.contains("hdtv") { return "HDTV" }
        }
        if let sq = sourceQuality?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sq.isEmpty, sq.caseInsensitiveCompare("unknown") != .orderedSame {
            let resolutionOnly: Set<String> = ["4k", "4k uhd", "uhd", "2160p", "1080p", "720p", "sd"]
            if !resolutionOnly.contains(sq.lowercased()) {
                return sq
            }
        }
        return nil
    }

    var resolvedDynamicRangeLabel: String? {
        if let dv = dvProfile {
            if dv == 7,
               let layer = dvEnhancementLayer?.trimmingCharacters(in: .whitespacesAndNewlines),
               !layer.isEmpty {
                return "DV P7 \(layer.uppercased())"
            }
            return dv == 7 ? "DV P7" : "DV P\(dv)"
        }
        guard let range = videoRangeType?.trimmingCharacters(in: .whitespacesAndNewlines),
              !range.isEmpty,
              range.caseInsensitiveCompare("SDR") != .orderedSame else {
            return nil
        }
        let lower = range.lowercased()
        if lower.contains("dolby") || lower == "dv" { return "Dolby Vision" }
        if lower.contains("hdr10+") || lower.contains("hdr10plus") { return "HDR10+" }
        if lower.contains("hdr10") { return "HDR10" }
        if lower.contains("hlg") { return "HLG" }
        return range
    }

    var humanVideoSummary: String {
        var parts: [String] = []
        if let res = resolvedResolutionLabel {
            parts.append(res)
        }
        if let range = resolvedDynamicRangeLabel {
            parts.append(range)
        }
        return parts.joined(separator: " ")
    }

    var humanAudioSummary: String? {
        let codecTrimmed = (audioCodec ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let codecLower = codecTrimmed.lowercased()
        let headlineLower = displayHeadline.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lower = codecLower.isEmpty ? headlineLower : "\(codecLower) \(headlineLower)"
        let chanLower = (channels ?? "").lowercased()
        let isStereoChannels = chanLower.contains("2.0") || chanLower.trimmingCharacters(in: .whitespacesAndNewlines) == "2"
        if lower.contains("atmos") && lower.contains("truehd") {
            return "TrueHD Atmos"
        }
        if lower.contains("atmos") {
            return "Dolby Atmos"
        }
        if lower.contains("dts:x") || lower.contains("dtsx") {
            return "DTS:X"
        }
        if lower.contains("truehd") {
            if isStereoChannels { return "TrueHD 2.0" }
            return chanLower.contains("5.1") ? "TrueHD 5.1" : "TrueHD 7.1"
        }
        if lower.contains("dts-hd") || lower.contains("dts hd") {
            if isStereoChannels { return "DTS-HD 2.0" }
            return chanLower.contains("7.1") ? "DTS-HD 7.1" : "DTS-HD"
        }
        if lower.contains("eac3") || lower.contains("eac-3") || lower.contains("ec-3") || lower.contains("ddp") || lower.contains("dd+") || lower.contains("dolby digital+") {
            if isStereoChannels { return "Dolby Digital+ 2.0" }
            return (lower.contains("5.1") || chanLower.contains("5.1")) ? "Dolby Digital+ 5.1" : "Dolby Digital+"
        }
        if lower.contains("ac3") || lower.contains("ac-3") || lower.contains("dd 5.1") {
            return isStereoChannels ? "Dolby Digital 2.0" : "Surround 5.1"
        }
        return nil
    }

    var humanQualitySummary: String {
        formattedSourceHeadline
    }

    /// Unified source headline used by both Detail `Velg utgave` and In-Player `Velg utgave`:
    /// `<Resolution> <SourceType> · <HDR/DV> · <Audio>` (never duplicates `4K` + `4K UHD`).
    var formattedSourceHeadline: String {
        let headParts = [resolvedResolutionLabel, resolvedSourceType].compactMap { val -> String? in
            guard let v = val?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
            return v
        }
        var parts: [String] = []
        if !headParts.isEmpty {
            parts.append(headParts.joined(separator: " "))
        }
        if let range = resolvedDynamicRangeLabel, !range.isEmpty {
            parts.append(range)
        }
        if let audio = humanAudioSummary?.trimmingCharacters(in: .whitespacesAndNewlines), !audio.isEmpty {
            parts.append(audio)
        }
        if !parts.isEmpty {
            return parts.joined(separator: "\u{00A0}· ")
        }
        return isNorwegian == true ? "Norsk utgave" : "Standard utgave"
    }

    func quickRowTitle(isRecommended: Bool) -> String {
        formattedSourceHeadline
    }

    private var uppercasedVideoCodec: String? {
        guard let vc = videoCodec?.trimmingCharacters(in: .whitespacesAndNewlines),
              !vc.isEmpty,
              vc.caseInsensitiveCompare("unknown") != .orderedSame else {
            return nil
        }
        return vc.uppercased()
    }

    func quickRowMetadata(activeLabel: String?) -> String {
        var parts: [String] = []
        if let size = formattedSize, !size.isEmpty { parts.append(size) }
        if let group = trimmedReleaseGroup { parts.append(group) }
        if let codec = uppercasedVideoCodec { parts.append(codec) }
        parts.append(compactSourceStorageLabel)
        if let activeLabel, !activeLabel.isEmpty { parts.append(activeLabel) }
        return parts.joined(separator: "\u{00A0}· ")
    }

    func inPlayerQuickRowSubtitle(isRecommended: Bool, activeLabel: String?) -> String {
        richRowSubtitle(isRecommended: isRecommended, activeLabel: activeLabel, compactForQuickPanel: true)
    }

    var trimmedReleaseGroup: String? {
        guard let raw = releaseGroup?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.caseInsensitiveCompare("unknown") != .orderedSame else {
            return nil
        }
        return raw
    }

    private static let redundantSourceFormatTokens: Set<String> = [
        "4k", "4k uhd", "uhd", "2160p", "1080p", "720p",
        "remux", "web-dl", "webdl", "webrip", "web-rip", "bluray", "blu-ray", "hdtv",
        "dolby vision", "dv", "dv p7", "dv p7 fel", "dv p7 mel", "dv p8", "dv p5",
        "hdr", "hdr10", "hdr10+", "hdr10plus", "hlg", "sdr",
        "atmos", "truehd", "truehd atmos", "ddp atmos", "dolby atmos",
        "dts-hd", "dts-hd ma", "dts:x", "dtsx", "eac3", "ddp", "dd+", "ac3",
        "hevc", "h.265", "h265", "x265", "avc", "h.264", "h264", "x264", "av1", "vp9",
        "på nvme", "i arkiv", "i arkivet", "strømmes", "strømmes ved start",
        "lokalt", "ssd", "nvme", "arkiv", "arkiv-strøm", "arkiv-strøm (https)"
    ]

    func deduplicatedExplanationChips(
        excluding existingLowercasedTokens: Set<String> = [],
        maxCount: Int = 2
    ) -> [String] {
        guard maxCount > 0, let rawChips = explanationChips, !rawChips.isEmpty else {
            return []
        }
        var seen = existingLowercasedTokens
        var result: [String] = []
        for raw in rawChips {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let lower = trimmed.lowercased()
            if Self.redundantSourceFormatTokens.contains(lower) || lower == sourceBadgeLabel.lowercased() || lower == compactSourceStorageLabel.lowercased() {
                continue
            }
            if existingLowercasedTokens.contains(where: { $0.contains(lower) || lower.contains($0) }) {
                continue
            }
            guard seen.insert(lower).inserted else { continue }
            result.append(trimmed)
            if result.count >= maxCount {
                break
            }
        }
        return result
    }

    var storageTagTone: TvCandidateTagTone {
        switch compactSourceStorageLabel {
        case "På NVMe", "Lokalt": return .nvme
        case "I Arkiv": return .archive
        default: return .stream
        }
    }

    var hasLosslessAudioInHeadline: Bool {
        let lower = formattedSourceHeadline.lowercased()
        return lower.contains("truehd")
            || lower.contains("dts-hd")
            || lower.contains("dts:x")
            || lower.contains("flac")
            || lower.contains("lpcm")
            || lower.contains("pcm")
    }

    func technicalSubtitle(compactForQuickPanel: Bool = false) -> String {
        var parts: [String] = []
        if let size = formattedSize, !size.isEmpty { parts.append(size) }
        if let codec = uppercasedVideoCodec { parts.append(codec) }
        if let group = trimmedReleaseGroup { parts.append(group) }
        var existingTokens = Set(parts.map { $0.lowercased() })
        for tok in ["norsk", "norwegian", "på nvme", "i arkiv", "strømmes", "strømmes ved start", "arkiv-strøm", "arkiv-strøm (https)"] {
            existingTokens.insert(tok)
        }
        if hasLosslessAudioInHeadline {
            existingTokens.insert("tapsfri lyd")
            existingTokens.insert("lossless")
        }
        let titleSources = [formattedSourceHeadline, humanVideoSummary, humanAudioSummary ?? "", resolvedResolutionLabel ?? "", resolvedSourceType ?? "", resolvedDynamicRangeLabel ?? ""]
        for source in titleSources {
            for seg in source.replacingOccurrences(of: "\u{00A0}", with: " ").components(separatedBy: " · ") {
                let norm = seg.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !norm.isEmpty { existingTokens.insert(norm) }
            }
        }
        parts.append(contentsOf: deduplicatedExplanationChips(excluding: existingTokens, maxCount: compactForQuickPanel ? 1 : 2))
        return parts.joined(separator: "\u{00A0}· ")
    }

    func structuredTrailingTags(compactForQuickPanel: Bool = false) -> [TvCandidateMicroTag] {
        var tags: [TvCandidateMicroTag] = []
        if isNorwegian == true {
            tags.append(TvCandidateMicroTag(label: "Norsk", tone: .language))
        }
        tags.append(TvCandidateMicroTag(label: compactSourceStorageLabel, tone: storageTagTone))
        return tags
    }

    func richRowSubtitle(
        isRecommended: Bool,
        activeLabel: String?,
        compactForQuickPanel: Bool
    ) -> String {
        var parts: [String] = []
        if let size = formattedSize, !size.isEmpty {
            parts.append(size)
        }
        if let group = trimmedReleaseGroup {
            parts.append(group)
        }
        if let codec = uppercasedVideoCodec {
            parts.append(codec)
        }
        parts.append(compactSourceStorageLabel)
        if isNorwegian == true {
            parts.append("Norsk")
        }

        var existingTokens = Set(
            parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        if hasLosslessAudioInHeadline {
            existingTokens.insert("tapsfri lyd")
            existingTokens.insert("lossless")
        }
        let titleSources = [
            formattedSourceHeadline,
            humanVideoSummary,
            humanAudioSummary ?? "",
            resolvedResolutionLabel ?? "",
            resolvedSourceType ?? "",
            resolvedDynamicRangeLabel ?? "",
        ]
        for source in titleSources {
            for segment in source.replacingOccurrences(of: "\u{00A0}", with: " ").components(separatedBy: " · ") {
                let normalized = segment.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !normalized.isEmpty {
                    existingTokens.insert(normalized)
                }
            }
        }
        let chips = deduplicatedExplanationChips(
            excluding: existingTokens,
            maxCount: compactForQuickPanel ? 1 : 2
        )
        parts.append(contentsOf: chips)

        if let activeLabel, !activeLabel.isEmpty {
            parts.append(activeLabel)
        } else if isRecommended {
            parts.append("Anbefalt")
        }
        return parts.joined(separator: "\u{00A0}· ")
    }
}

public struct PlayerDrawerAudioOption: Identifiable, Equatable, Sendable {
    public let id: Int
    public let languageCode: String?
    public let rawTitle: String
    public let codec: String
    public let profile: String?
    public let channelLayout: String?
    public let channels: Int
    public let isAtmos: Bool
    public let isDTSX: Bool
    public let isCommentary: Bool

    public init(
        id: Int,
        languageCode: String? = nil,
        rawTitle: String = "",
        codec: String = "",
        profile: String? = nil,
        channelLayout: String? = nil,
        channels: Int = 0,
        isAtmos: Bool = false,
        isDTSX: Bool = false,
        isCommentary: Bool = false
    ) {
        self.id = id
        self.languageCode = languageCode
        self.rawTitle = rawTitle
        self.codec = codec
        self.profile = profile
        self.channelLayout = channelLayout
        self.channels = channels
        self.isAtmos = isAtmos
        self.isDTSX = isDTSX
        self.isCommentary = isCommentary
    }

    public var humanLanguageTitle: String {
        if let lang = LunaCopy.localizedLanguageName(languageCode), lang != "Original" {
            return lang
        }
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return "Spor \(id + 1)"
    }

    public static func formatChannelLayout(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var formatted = ""
        formatted.reserveCapacity(trimmed.count + 2)
        var previousWasWhitespace = true
        for ch in trimmed {
            if ch == "(", !previousWasWhitespace {
                formatted.append(" ")
            }
            formatted.append(ch)
            previousWasWhitespace = ch.isWhitespace
        }
        return formatted
    }

    public var humanFormatSubtitle: String {
        let lowerCodec = codec.lowercased()
        let lowerProfile = (profile ?? "").lowercased()
        let layout = Self.formatChannelLayout(channelLayout) ?? ""
        let formatName: String
        if isAtmos && (lowerCodec.contains("truehd") || lowerProfile.contains("truehd")) {
            formatName = "TrueHD Atmos"
        } else if isAtmos {
            formatName = "Dolby Atmos"
        } else if isDTSX {
            formatName = "DTS:X"
        } else if lowerCodec.contains("truehd") {
            formatName = "TrueHD"
        } else if lowerCodec == "eac3"
            || lowerCodec == "eac-3"
            || lowerCodec == "ec-3"
            || lowerCodec == "ddp"
            || lowerCodec.contains("dd+") {
            formatName = "Dolby Digital+"
        } else if lowerCodec == "ac3" || lowerCodec == "ac-3" {
            formatName = "Dolby Digital"
        } else if lowerCodec == "dca" {
            formatName = "DTS"
        } else if lowerCodec.contains("aac") {
            formatName = "AAC"
        } else if !lowerCodec.isEmpty && lowerCodec != "unknown" {
            formatName = codec.uppercased()
        } else {
            formatName = "Surround"
        }

        var segments = [formatName]
        if !layout.isEmpty {
            segments.append(layout)
        } else if channels >= 8 {
            segments.append("7.1")
        } else if channels >= 6 {
            segments.append("5.1")
        } else if channels == 2 {
            segments.append("Stereo")
        }
        if isCommentary {
            segments.append("Kommentarspor")
        }
        return segments.joined(separator: " ")
    }

    public var quickPanelSingleLineTitle: String {
        let format = humanFormatSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return format.isEmpty ? humanLanguageTitle : "\(humanLanguageTitle)\u{00A0}· \(format)"
    }
}
