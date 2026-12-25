import Foundation

/// The one episode code people see and hear. `S02E05` stays the machine form in file names, keys and
/// API fields; screens show `S2 E5` and `Spesial 2`, and VoiceOver reads the words in full.
public extension EpisodeTitleFormatter {
    /// `S2 E5`, `Spesial 2` for season 0, or `Episode 5` when the season is unknown.
    static func displayCode(season: Int?, episode: Int?) -> String? {
        guard let episode, episode > 0 else { return nil }
        guard let season else { return "Episode \(episode)" }
        guard season >= 0 else { return nil }
        return season == 0 ? "Spesial \(episode)" : "S\(season) E\(episode)"
    }

    /// Display form of a code from the server. Text that is not an episode code is kept as it is.
    static func displayCode(_ rawCode: String?) -> String? {
        let trimmed = (rawCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let parsed = parseEpisodeCode(trimmed) else { return trimmed }
        return displayCode(season: parsed.season, episode: parsed.episode) ?? trimmed
    }

    /// `S2 E5 · Trojas hest`, without repeating the code when the title is only a placeholder.
    static func episodeLine(title: String?, seriesTitle: String?, season: Int?, episode: Int?) -> String? {
        let clean = nonGenericEpisodeTitle(
            title,
            seriesTitle: seriesTitle,
            season: season,
            episode: episode,
            episodeCode: formatEpisodeCode(season: season, episode: episode)
        )
        let parts = [displayCode(season: season, episode: episode), clean].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Air date without the trailing code, for cards that already show the episode number.
    static func airDate(fromBadge badge: String?) -> String? {
        let parts = (badge ?? "").components(separatedBy: " · ").filter { parseEpisodeCode($0) == nil }
        let text = parts.joined(separator: " · ").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// VoiceOver text for a line that holds a display code: `Sesong 2, episode 5`, `Spesialepisode 2`.
    static func spoken(_ line: String) -> String {
        line
            .replacing(#/\bS(\d+) E(\d+)\b/#) { "Sesong \($0.output.1), episode \($0.output.2)" }
            .replacing(#/\bSpesial (\d+)\b/#) { "Spesialepisode \($0.output.1)" }
    }
}
