import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Canonical Norwegian copy, pluralization, decimal formatting & glossary helpers (`LunaCopy`).
public enum LunaCopy: Sendable {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    internal static let norwegianLocale = Locale(identifier: "nb")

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
            return "Marker spesialer som sett"
        }
        return localized(
            "mark_season_watched \(Int64(season))",
            keyPrefix: "mark_season_watched",
            fallback: "Marker sesong \(season) som sett"
        )
    }
    public nonisolated static func markSeasonUnwatched(_ season: Int) -> String {
        if season == 0 {
            return "Marker spesialer som usett"
        }
        return localized(
            "mark_season_unwatched \(Int64(season))",
            keyPrefix: "mark_season_unwatched",
            fallback: "Marker sesong \(season) som usett"
        )
    }
    public static let storageCompactNvmeLabel = "NVMe"
    public static let storageCompactArchiveLabel = "Arkiv"
    public static let storageCompactSplitLabel = "NVMe/Arkiv"
    public static let searchPlaceholder = "Film, serie eller person"
    public static let searchDictationHint = "Hold inne taleknappen for å søke"
    public static let searchClearActionTitle = "Tøm søk"
    public static let searchClearHistoryActionTitle = "Tøm historikk"
    public static let searchPeopleSectionTitle = "Personer"
    public nonisolated static func searchResultsSectionTitle(query: String) -> String {
        "Treff på «\(query)»"
    }
    public static let popularNowTitle = "Populært nå"
    public static let searchRecentSectionTitle = "Tidligere søk"
    public static let autoPlayNextEpisodeTitle = "Spill neste episode automatisk"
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
    public static let hideEpisodeSpoilersTitle = "Skjul episodespoilere"
    public static let hideEpisodeSpoilersSubtitle = "Skjuler episodebilde og handling for usette episoder"
    public static let subtitlePlacementTitle = "Tekstplassering"
    public static let subtitlePlacementSubtitle = "Plassering av undertekster når spillerkontrollene er skjult"
    public static let subtitlePlacementStandardTitle = "Standard"
    public static let subtitlePlacementCinemaLowTitle = "Lavt i kinofelt"
    public static let playerDiagnosticsHUDTitle = "Spillerdiagnostikk (HUD)"
    public static let autoPlayNextEpisodeSubtitle = "Viser nedtelling ved rulletekst og starter neste episode automatisk"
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
}
