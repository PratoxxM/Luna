import Foundation

/// What an episode in a season list shows, shared by tvOS, iPhone and iPad.
public struct EpisodeCardPresentation: Equatable, Sendable {
    public let percent: Double
    public let isUpcoming: Bool
    public let showsProgressBar: Bool
    /// Blur the picture and withhold the synopsis. The title stays, as does anything already begun.
    public let hidesSpoilers: Bool

    public init(episode: TvEpisodeCard, hideSpoilers: Bool) {
        let rawPercent = episode.progress?.percent ?? 0
        percent = rawPercent.isFinite ? min(100, max(0, rawPercent)) : 0
        isUpcoming = episode.isUpcoming == true
        let isUnwatched = !episode.watched && !isUpcoming
        showsProgressBar = isUnwatched && percent > 2 && percent < 95
        self.hidesSpoilers = hideSpoilers && isUnwatched && !showsProgressBar
    }

    public func synopsis(for episode: TvEpisodeCard) -> String? {
        if hidesSpoilers { return LunaCopy.episodeSpoilerHiddenCopy }
        guard let overview = episode.overview?.trimmingCharacters(in: .whitespacesAndNewlines),
              !overview.isEmpty else { return nil }
        return overview
    }
}
