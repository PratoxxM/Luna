import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Canonical Norwegian copy, pluralization, decimal formatting & glossary helpers (`LunaCopy`).
public enum LunaCopy: Sendable {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let norwegianLocale = Locale(identifier: "nb")

    #if canImport(Darwin)
    private nonisolated static func localizedCount(
        _ value: String.LocalizationValue,
        fallbackCount: Int,
        singular: String,
        pluralForm: String
    ) -> String {
        let resolved = String(localized: value, bundle: .main, locale: norwegianLocale)
        if resolved.contains("%lld") || resolved.contains("_count") || resolved.contains("_total") {
            return plural(fallbackCount, singular, pluralForm)
        }
        return resolved
    }

    private nonisolated static func localized(
        _ value: String.LocalizationValue,
        keyPrefix: String,
        fallback: String
    ) -> String {
        let resolved = String(localized: value, bundle: .main, locale: norwegianLocale)
        if resolved.contains("%lld") || resolved.hasPrefix(keyPrefix) {
            return fallback
        }
        return resolved
    }
    #else
    private nonisolated static func localizedCount(
        _ _: String,
        fallbackCount: Int,
        singular: String,
        pluralForm: String
    ) -> String {
        plural(fallbackCount, singular, pluralForm)
    }

    private nonisolated static func localized(
        _ _: String,
        keyPrefix _: String,
        fallback: String
    ) -> String {
        fallback
    }
    #endif

    public nonisolated static func plural(_ count: Int, _ singular: String, _ pluralForm: String) -> String {
        count.magnitude == 1 ? "\(count) \(singular)" : "\(count) \(pluralForm)"
    }

    public nonisolated static func formatDecimal(_ value: Double, decimals: Int = 1) -> String {
        let safeDecimals = max(0, min(4, decimals))
        let formatted = String(format: "%.\(safeDecimals)f", locale: posixLocale, value)
        return formatted.replacingOccurrences(of: ".", with: ",")
    }

    public nonisolated static func formatRating(_ rating: Double, prefix: String = "★") -> String {
        "\(prefix) \(formatDecimal(rating, decimals: 1))"
    }

    public nonisolated static func formatGigabytes(_ gb: Double, decimals: Int = 1) -> String {
        "\(formatDecimal(gb, decimals: decimals)) GB"
    }

    public nonisolated static func formatMegabytes(_ mb: Double, decimals: Int = 1) -> String {
        "\(formatDecimal(mb, decimals: decimals)) MB"
    }

    public nonisolated static func searchHits(_ count: Int) -> String {
        localizedCount(
            "search_hits_total \(Int64(count))",
            fallbackCount: count,
            singular: "treff",
            pluralForm: "treff"
        )
    }

    public nonisolated static func episodesCount(_ count: Int) -> String {
        localizedCount(
            "episodes_count \(Int64(count))",
            fallbackCount: count,
            singular: "episode",
            pluralForm: "episoder"
        )
    }

    public nonisolated static func seasonsCount(_ count: Int) -> String {
        localizedCount(
            "seasons_count \(Int64(count))",
            fallbackCount: count,
            singular: "sesong",
            pluralForm: "sesonger"
        )
    }

    public static var libraryHideWatchedLabel: String {
        localized("library_hide_watched", keyPrefix: "library_hide_watched", fallback: "Skjul sette")
    }
    public nonisolated static func markSeasonWatched(_ season: Int) -> String {
        if season == 0 {
            return "Marker Spesialer som sett"
        }
        return localized(
            "mark_season_watched \(Int64(season))",
            keyPrefix: "mark_season_watched",
            fallback: "Marker sesong \(season) som sett"
        )
    }
    public nonisolated static func markSeasonUnwatched(_ season: Int) -> String {
        if season == 0 {
            return "Marker Spesialer som usett"
        }
        return localized(
            "mark_season_unwatched \(Int64(season))",
            keyPrefix: "mark_season_unwatched",
            fallback: "Marker sesong \(season) som usett"
        )
    }
    public static let libraryTierAllLabel = "Alle"
    public static let libraryTierNvmeLabel = "NVMe"
    public static let libraryTierArchiveLabel = "Arkiv"
    public static let storageCompactNvmeLabel = "NVMe"
    public static let storageCompactArchiveLabel = "Arkiv"
    public static let storageCompactSplitLabel = "NVMe/Arkiv"
    public static let searchPlaceholder = "Film, serie eller person"
    public static let searchClearActionTitle = "Tøm søk"
    public static let searchPeopleSectionTitle = "Personer"
    public static let searchTitlesSectionTitle = "Titler"
    public static let searchRecentSectionTitle = "Tidligere søk"
    public static let personFilterAllTitle = "Alle"
    public static let personFilterMoviesTitle = "Filmer"
    public static let personFilterSeriesTitle = "Serier"
    public static let personFilmographyEmptyHeadline = "Ingen titler funnet for denne personen"
    public static let castSectionTitle = "Medvirkende"
    public static let episodeSpoilerHiddenCopy = "Handling skjult for usett episode"
    public static let settingsTabAudioAndVideoTitle = "Lyd og bilde"
    public static let settingsTabSubtitlesTitle = "Undertekster"
    public static let settingsTabAdvancedTitle = "Avansert"
    public static let settingsTabSystemTitle = "System"
    public static let skipStepSettingTitle = "Spoling ved klikk"
    public static let skipStepSettingSubtitle = "Hopp frem eller tilbake med venstre og høyre på Siri Remote"
    public static let skipStepTenTitle = "10 sek"
    public static let skipStepFifteenTitle = "15 sek"
    public static let skipStepThirtyTitle = "30 sek"
    public static let hideEpisodeSpoilersTitle = "Skjul episode-spoilere"
    public static let hideEpisodeSpoilersSubtitle = "Skjuler episodebilde og handling for usette episoder"
    public static let subtitlePlacementTitle = "Tekstplassering"
    public static let subtitlePlacementSubtitle = "Plassering av undertekster når spillerkontrollene er skjult"
    public static let subtitlePlacementStandardTitle = "Standard"
    public static let subtitlePlacementCinemaLowTitle = "Lavt i kinofelt"
    public static let playerDiagnosticsHUDTitle = "Spiller-diagnostikk (HUD)"
    public static let audioSyncResetTitle = "Nullstill"
    public static let inlineKeyClear = "Tøm"
    public static let norwegianAudioTitle = "Norsk tale"
    public static let fetchSubtitlesTitle = "Hent undertekst…"
    public static let autoAlignSubtitlesTitle = "Synk automatisk"
    public static let skipToPostCreditsTitle = "Hopp til etter rulletekst"
    public static let switchToHDR10BaseLayerTitle = "Bytt til HDR10-baselag"
    public static let ramBufferTitle = "RAM-buffer"
    public static let quickBufferTitle = "Hurtigbuffer"
    public static let norwegianAudioActiveSubtitle = "Husket for denne tittelen · Trykk for originalspråk"
    public static let norwegianAudioInactiveSubtitle = "Bytt til norsk lyd og skjul full tekst"
    public static let searchingSubtitlesTitle = "Henter undertekst…"
    public static let subtitleAttachedStatus = "Undertekst lagt til"
    public static let noSubtitlesFoundStatus = "Ingen undertekst funnet"
    public static let autoAligningSubtitlesTitle = "Synkroniserer undertekst…"
    public static let autoAlignSubtitleIdle = "Justerer timing automatisk"
    public static let autoAlignSelectTrackFirst = "Velg en undertekst først"
    public static let subtitlesAlignedStatus = "Undertekst synkronisert"
    public static let subtitlesAlignFailedStatus = "Kunne ikke synkronisere"
    public static let hdr10FallbackRecommendedSubtitle = "Mistede bilder oppdaget på P7 FEL — anbefalt for jevnere flyt"
    public static let hdr10FallbackHintSubtitle = "Deaktiver Dolby Vision P7 FEL for jevnere avspilling"

    public nonisolated static func mediaFilesCount(_ count: Int) -> String {
        localizedCount(
            "media_files_count \(Int64(count))",
            fallbackCount: count,
            singular: "mediefil",
            pluralForm: "mediefiler"
        )
    }

    public nonisolated static func titlesCount(_ count: Int) -> String {
        localizedCount(
            "titles_count \(Int64(count))",
            fallbackCount: count,
            singular: "tittel",
            pluralForm: "titler"
        )
    }

    public nonisolated static func localizedSeasonTitle(_ rawName: String?, seasonNumber: Int) -> String {
        let trimmed = (rawName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if seasonNumber == 0 || lower == "specials" || lower == "season 0" || lower == "spesialer" {
            return "Spesialer"
        }
        if lower.hasPrefix("season ") {
            let tail = String(trimmed.dropFirst("season ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if let num = Int(tail), num > 0 {
                return "Sesong \(num)"
            }
        }
        if !trimmed.isEmpty {
            return trimmed
        }
        return seasonNumber > 0 ? "Sesong \(seasonNumber)" : "Spesialer"
    }

    private static let norwegianLanguageNamesByCode: [String: String] = [
        "nob": "Norsk",
        "nor": "Norsk",
        "no": "Norsk",
        "nb": "Norsk",
        "nno": "Norsk nynorsk",
        "nn": "Norsk nynorsk",
        "swe": "Svensk",
        "sv": "Svensk",
        "dan": "Dansk",
        "da": "Dansk",
        "eng": "Engelsk",
        "en": "Engelsk",
        "ara": "Arabisk",
        "ar": "Arabisk",
        "bul": "Bulgarsk",
        "bg": "Bulgarsk",
        "fin": "Finsk",
        "fi": "Finsk",
        "isl": "Islandsk",
        "ice": "Islandsk",
        "is": "Islandsk",
        "deu": "Tysk",
        "ger": "Tysk",
        "de": "Tysk",
        "fra": "Fransk",
        "fre": "Fransk",
        "fr": "Fransk",
        "spa": "Spansk",
        "es": "Spansk",
        "ita": "Italiensk",
        "it": "Italiensk",
        "por": "Portugisisk",
        "pt": "Portugisisk",
        "nld": "Nederlandsk",
        "dut": "Nederlandsk",
        "nl": "Nederlandsk",
        "pol": "Polsk",
        "pl": "Polsk",
        "rus": "Russisk",
        "ru": "Russisk",
        "ukr": "Ukrainsk",
        "uk": "Ukrainsk",
        "tur": "Tyrkisk",
        "tr": "Tyrkisk",
        "jpn": "Japansk",
        "ja": "Japansk",
        "kor": "Koreansk",
        "ko": "Koreansk",
        "zho": "Kinesisk",
        "chi": "Kinesisk",
        "zh": "Kinesisk",
        "hin": "Hindi",
        "hi": "Hindi",
        "tha": "Thai",
        "th": "Thai",
        "vie": "Vietnamesisk",
        "vi": "Vietnamesisk",
        "ell": "Gresk",
        "gre": "Gresk",
        "el": "Gresk",
        "ces": "Tsjekkisk",
        "cze": "Tsjekkisk",
        "cs": "Tsjekkisk",
        "hun": "Ungarsk",
        "hu": "Ungarsk",
        "ron": "Rumensk",
        "rum": "Rumensk",
        "ro": "Rumensk",
        "hrv": "Kroatisk",
        "hr": "Kroatisk",
        "lav": "Latvisk",
        "lv": "Latvisk",
        "lit": "Litauisk",
        "lt": "Litauisk",
        "srp": "Serbisk",
        "sr": "Serbisk",
        "heb": "Hebraisk",
        "he": "Hebraisk",
        "und": "Original",
    ]

    public nonisolated static func localizedLanguageName(_ rawCode: String?) -> String? {
        guard let rawCode else { return nil }
        let cleaned = rawCode
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
        guard !cleaned.isEmpty else { return nil }
        let primary = cleaned.split(separator: "-").first.map(String.init) ?? cleaned
        if let mapped = norwegianLanguageNamesByCode[primary] {
            return mapped
        }
        if let localized = norwegianLocale.localizedString(forLanguageCode: primary) {
            let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
            }
        }
        return rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public nonisolated static func formatListEpisodeCode(season: Int?, episode: Int?) -> String? {
        guard let season, let episode, season >= 0, episode > 0 else { return nil }
        return "S\(season) · E\(episode)"
    }

    public nonisolated static func formatListEpisodeCode(_ rawCode: String?) -> String? {
        guard let rawCode else { return nil }
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let parsed = EpisodeTitleFormatter.parseEpisodeCode(trimmed) {
            return "S\(parsed.season) · E\(parsed.episode)"
        }
        return trimmed
    }

    public nonisolated static func formatCompactEpisodeCode(season: Int?, episode: Int?) -> String? {
        guard let season, let episode, season >= 0, episode > 0 else { return nil }
        return "S\(season)E\(episode)"
    }

    public nonisolated static func formatCompactEpisodeCode(_ rawCode: String?) -> String? {
        guard let rawCode else { return nil }
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let parsed = EpisodeTitleFormatter.parseEpisodeCode(trimmed) {
            return "S\(parsed.season)E\(parsed.episode)"
        }
        return trimmed
    }

    private static let norwegianShortMonths: [String] = [
        "jan.", "feb.", "mar.", "apr.", "mai", "jun.",
        "jul.", "aug.", "sep.", "okt.", "nov.", "des."
    ]

    private static let norwegianMonthToShort: [String: String] = [
        "jan": "jan.", "januar": "jan.", "feb": "feb.", "februar": "feb.",
        "mar": "mar.", "mars": "mar.", "apr": "apr.", "april": "apr.",
        "mai": "mai", "jun": "jun.", "juni": "jun.", "jul": "jul.", "juli": "jul.",
        "aug": "aug.", "august": "aug.", "sep": "sep.", "sept": "sep.", "september": "sep.",
        "okt": "okt.", "oktober": "okt.", "nov": "nov.", "november": "nov.",
        "des": "des.", "desember": "des."
    ]

    public nonisolated static func formatShortNorwegianDate(_ raw: String) -> String {
        let basePart = raw.components(separatedBy: " · ").first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !basePart.isEmpty else { return "" }

        // ISO date: YYYY-MM-DD
        let isoParts = basePart.split(separator: "-")
        if isoParts.count == 3,
           isoParts[0].count == 4,
           let month = Int(isoParts[1]),
           let day = Int(isoParts[2].prefix(2)),
           (1...12).contains(month),
           (1...31).contains(day) {
            return "\(day). \(norwegianShortMonths[month - 1])"
        }

        // Norwegian day + month like "14. des", "14 des.", "20. desember"
        let tokens = basePart.split(whereSeparator: { $0.isWhitespace })
        if tokens.count == 2 {
            let dayToken = tokens[0].trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if let day = Int(dayToken), (1...31).contains(day) {
                let rawMonth = tokens[1].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if let normalizedMonth = norwegianMonthToShort[rawMonth] {
                    return "\(day). \(normalizedMonth)"
                }
            }
        }
        return basePart
    }

    private static let norwegianGenreTranslations: [String: String] = [
        "action": "Action",
        "adventure": "Eventyr",
        "animation": "Animasjon",
        "comedy": "Komedie",
        "crime": "Krim",
        "documentary": "Dokumentar",
        "drama": "Drama",
        "family": "Familie",
        "kids": "Barn og familie",
        "fantasy": "Fantasy",
        "history": "Historie",
        "horror": "Skrekk",
        "music": "Musikk",
        "mystery": "Mystikk",
        "news": "Nyheter",
        "reality": "Reality",
        "romance": "Romantikk",
        "science fiction": "Sci-Fi",
        "sci-fi": "Sci-Fi",
        "soap": "Såpe",
        "talk": "Underholdning",
        "talk show": "Underholdning",
        "game show": "Underholdning",
        "thriller": "Spenning",
        "tv movie": "TV-film",
        "war": "Krig",
        "western": "Western",
        "action & adventure": "Action og eventyr",
        "action & eventyr": "Action og eventyr",
        "action og eventyr": "Action og eventyr",
        "sci-fi & fantasy": "Sci-Fi og fantasy",
        "science fiction & fantasy": "Sci-Fi og fantasy",
        "sci-fi og fantasy": "Sci-Fi og fantasy",
        "crime & thriller": "Krim og spenning",
        "krim & spenning": "Krim og spenning",
        "krim og spenning": "Krim og spenning",
        "crime & mystery": "Krim og mysterier",
        "krim & mysterier": "Krim og mysterier",
        "krim og mysterier": "Krim og mysterier",
        "thriller & spenning": "Thriller og spenning",
        "thriller og spenning": "Thriller og spenning",
        "thriller & mysterium": "Thriller og spenning",
        "war & politics": "Krig og politikk",
        "war & politikk": "Krig og politikk",
        "krig og politikk": "Krig og politikk",
        "history & war": "Historie og krig",
        "historie & krig": "Historie og krig",
        "historie og krig": "Historie og krig",
        "family & animation": "Familie og animasjon",
        "familie & animasjon": "Familie og animasjon",
        "familie og animasjon": "Familie og animasjon",
        "reality & lifestyle": "Reality og livsstil",
        "reality & livsstil": "Reality og livsstil",
        "reality og livsstil": "Reality og livsstil",
        "kids & family": "Barn og familie",
        "barn & familie": "Barn og familie",
        "barn og familie": "Barn og familie",
        "home & garden": "Oppussing og hjem",
        "home and garden": "Oppussing og hjem",
        "oppussing og hjem": "Oppussing og hjem",
    ]

    public nonisolated static func localizedGenreLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let key = trimmed.lowercased()
        if let mapped = norwegianGenreTranslations[key] {
            return mapped
        }
        if let range = trimmed.range(of: " & ") {
            let lhs = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let rhs = trimmed[range.upperBound...].trimmingCharacters(in: .whitespaces)
            let normalizedRhs: String = {
                guard let first = rhs.first else { return "" }
                if rhs == rhs.uppercased() && rhs.count <= 3 {
                    return rhs
                }
                return first.lowercased() + rhs.dropFirst()
            }()
            return "\(lhs) og \(normalizedRhs)"
        }
        return trimmed
    }

    public nonisolated static func localizedGenres(_ rawGenres: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in rawGenres {
            let label = localizedGenreLabel(raw)
            let dedupKey = label.lowercased()
            guard !label.isEmpty, seen.insert(dedupKey).inserted else { continue }
            result.append(label)
        }
        return result
    }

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
            return "Strømmen utløp eller ble avvist (HTTP 401). Prøv på nytt eller velg en annen utgave."
        }
        if lower.contains("403") || lower.contains("forbidden") {
            return "Ingen tilgang til videostrømmen (HTTP 403). Prøv på nytt."
        }
        if lower.contains("404") || lower.contains("not found") {
            return "Fant ikke videostrømmen på serveren (HTTP 404). Prøv en annen utgave."
        }
        if lower.contains("timed out") || lower.contains("timeout") {
            return "Tidsavbrudd mot videokilden. Prøv på nytt eller velg en annen utgave."
        }
        if lower.contains("connection") && (lower.contains("lost") || lower.contains("refused") || lower.contains("reset")) {
            return "Mistet forbindelsen til videostrømmen på lokalnettet. Prøv på nytt."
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
        return "\(roomName) (\(hardwareProfile)) · \(speakerLayout) · \(videoLabel) · \(audioLabel)"
    }
}
