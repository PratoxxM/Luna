import SwiftUI

struct DetailSeasonsSectionView: View {
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    let detail: TvItemDetail
    let seasons: [TvSeasonSummary]
    @Binding var selectedSeasonNumber: Int
    let episodes: [TvEpisodeCard]
    let isLoadingEpisodes: Bool
    let client: LunaCoreClient?
    let detailGutter: CGFloat
    var hideEpisodeSpoilers: Bool = false
    var restoreFocusEpisodeID: String? = nil
    var restoreFocusNonce: Int = 0
    var previewAutoOpenSeasonPicker: Bool = false
    @Binding var showSeasonPickerSheet: Bool

    let onSelectSeason: (Int) -> Void
    var onMoveUpToHeroPlay: @MainActor () -> Void = {}
    var onEpisodeFocused: ((TvEpisodeCard) -> Void)? = nil
    let onPlayEpisode: (TvEpisodeCard) -> Void
    let onPickEpisodeSource: (TvEpisodeCard) -> Void
    let onToggleEpisodeWatched: (TvEpisodeCard) -> Void
    let onDeleteEpisode: (TvEpisodeCard) -> Void

    @State private var didAutoOpenPreviewSeasonPicker: Bool = false
    @State private var episodeScrollPosition = ScrollPosition(idType: String.self)
    @State private var focusedEpisodeBox = FocusedEpisodeBox()
    @FocusState private var focusedSeasonNumber: Int?
    @FocusState private var isSeasonPickerTriggerFocused: Bool
    @Namespace private var seasonsFocusNamespace
    @Namespace private var episodesFocusNamespace

    nonisolated static func isSeasonTabFocusable(
        seasonNumber: Int,
        selectedSeasonNumber: Int,
        isSeasonBarFocused: Bool
    ) -> Bool {
        isSeasonBarFocused || seasonNumber == selectedSeasonNumber
    }

    private var orderedSeasons: [TvSeasonSummary] {
        Self.orderedSeasons(seasons)
    }

    private var selectedSeasonSummary: TvSeasonSummary? {
        Self.selectedSeasonSummary(seasons: seasons, selectedSeasonNumber: selectedSeasonNumber)
    }

    private var nextEpisodeTargetID: String? {
        Self.nextEpisodeTargetID(detail: detail, episodes: episodes)
    }

    nonisolated static func usesSeasonPickerSheet(seasonCount: Int) -> Bool {
        seasonCount > 6
    }

    nonisolated static func orderedSeasons(_ seasons: [TvSeasonSummary]) -> [TvSeasonSummary] {
        let regular = seasons.filter { $0.seasonNumber > 0 }
        let specials = seasons.filter { $0.seasonNumber <= 0 }
        return regular + specials
    }

    nonisolated static func selectedSeasonSummary(
        seasons: [TvSeasonSummary],
        selectedSeasonNumber: Int
    ) -> TvSeasonSummary? {
        seasons.first { $0.seasonNumber == selectedSeasonNumber }
            ?? seasons.first { $0.seasonNumber > 0 }
            ?? seasons.first
    }

    nonisolated static func seasonPickerTrailingMeta(for seasons: [TvSeasonSummary]) -> String {
        let regularCount = seasons.filter { $0.seasonNumber > 0 }.count
        let hasSpecials = seasons.contains { $0.seasonNumber == 0 }
        if regularCount > 0 {
            return hasSpecials
                ? "\(LunaCopy.seasonsCount(regularCount)) · inkl. Spesialer"
                : LunaCopy.seasonsCount(regularCount)
        }
        return hasSpecials ? "Spesialer" : LunaCopy.seasonsCount(seasons.count)
    }

    nonisolated static func nextEpisodeTargetID(
        detail: TvItemDetail,
        episodes: [TvEpisodeCard]
    ) -> String? {
        if let next = detail.nextUp,
           let nextMatch = episodes.first(where: {
               $0.seasonNumber == next.season && $0.episodeNumber == next.episode
           }) {
            return nextMatch.id
        }
        return episodes.first(where: { !$0.watched && $0.isUpcoming != true })?.id
    }

    nonisolated static func scrollTargetEpisodeID(
        overrideID: String?,
        detail: TvItemDetail,
        episodes: [TvEpisodeCard]
    ) -> String? {
        guard let targetID = overrideID ?? nextEpisodeTargetID(detail: detail, episodes: episodes),
              episodes.contains(where: { $0.id == targetID }),
              targetID != episodes.first?.id else {
            return nil
        }
        return targetID
    }

    nonisolated static func episodesMetaText(
        episodes: [TvEpisodeCard],
        selectedSeasonSummary: TvSeasonSummary?
    ) -> String? {
        let count = !episodes.isEmpty ? episodes.count : (selectedSeasonSummary?.episodeCount ?? 0)
        guard count > 0 else { return nil }
        let watchedCount = episodes.filter(\.watched).count
        let leadingLabel: String = (!episodes.isEmpty && watchedCount > 0)
            ? "\(watchedCount) av \(count) sett"
            : LunaCopy.episodesCount(count)
        let validRuntimes = episodes.compactMap { ep -> Double? in
            guard let sec = ep.runtimeSeconds, sec.isFinite, sec >= 60 else { return nil }
            return sec
        }
        guard !validRuntimes.isEmpty else { return leadingLabel }
        let avgMins = Int((validRuntimes.reduce(0, +) / Double(validRuntimes.count) / 60.0).rounded())
        guard avgMins > 0 else { return leadingLabel }
        return "\(leadingLabel)\u{00A0}· Ca. \(avgMins) min"
    }

    nonisolated static func resolvedSeasonWatchedCounts(
        for season: TvSeasonSummary,
        selectedSeasonNumber: Int,
        loadedEpisodes: [TvEpisodeCard],
        seriesWatched: Bool
    ) -> (total: Int, watchedCount: Int?) {
        let total = season.episodeCount > 0
            ? season.episodeCount
            : (season.seasonNumber == selectedSeasonNumber ? loadedEpisodes.count : 0)
        let watchedCount: Int? = {
            if season.seasonNumber == selectedSeasonNumber, !loadedEpisodes.isEmpty {
                return loadedEpisodes.filter(\.watched).count
            }
            if let explicit = season.watchedCount {
                return explicit
            }
            if season.watched == true || (seriesWatched && season.seasonNumber > 0) {
                return total > 0 ? total : 1
            }
            return nil
        }()
        return (total, watchedCount)
    }

    nonisolated static func isSeasonFullyWatched(
        for season: TvSeasonSummary,
        selectedSeasonNumber: Int,
        loadedEpisodes: [TvEpisodeCard],
        seriesWatched: Bool
    ) -> Bool {
        let resolved = resolvedSeasonWatchedCounts(
            for: season,
            selectedSeasonNumber: selectedSeasonNumber,
            loadedEpisodes: loadedEpisodes,
            seriesWatched: seriesWatched
        )
        guard let watched = resolved.watchedCount else { return false }
        if resolved.total > 0 {
            return watched >= resolved.total
        }
        return season.watched == true || watched > 0
    }

    nonisolated static func seasonProgressFraction(
        for season: TvSeasonSummary,
        selectedSeasonNumber: Int,
        loadedEpisodes: [TvEpisodeCard],
        seriesWatched: Bool
    ) -> Double? {
        let resolved = resolvedSeasonWatchedCounts(
            for: season,
            selectedSeasonNumber: selectedSeasonNumber,
            loadedEpisodes: loadedEpisodes,
            seriesWatched: seriesWatched
        )
        guard let watched = resolved.watchedCount,
              resolved.total > 0,
              watched > 0,
              watched < resolved.total else {
            return nil
        }
        return Double(watched) / Double(resolved.total)
    }

    nonisolated static func focusedEpisodeSynopsisText(
        for episode: TvEpisodeCard?,
        hideSpoilers: Bool
    ) -> String? {
        guard let episode else { return nil }
        let pct = min(100.0, max(0.0, episode.progress?.percent ?? 0))
        let hasProgress = pct > 2 && pct < 95 && !episode.watched && episode.isUpcoming != true
        if hideSpoilers && !episode.watched && episode.isUpcoming != true && !hasProgress {
            return LunaCopy.episodeSpoilerHiddenCopy
        }
        guard let overview = episode.overview?.trimmingCharacters(in: .whitespacesAndNewlines),
              !overview.isEmpty else {
            return nil
        }
        return overview
    }

    nonisolated static func seasonPickerCardSubtitle(
        for season: TvSeasonSummary,
        selectedSeasonNumber: Int,
        loadedEpisodes: [TvEpisodeCard],
        seriesWatched: Bool
    ) -> String? {
        let resolved = resolvedSeasonWatchedCounts(
            for: season,
            selectedSeasonNumber: selectedSeasonNumber,
            loadedEpisodes: loadedEpisodes,
            seriesWatched: seriesWatched
        )
        let total = resolved.total
        if let watchedCount = resolved.watchedCount {
            if total > 0 && watchedCount >= total {
                return "\(LunaCopy.episodesCount(total))\u{00A0}· ✓"
            }
            if total == 0 && (season.watched == true || watchedCount > 0) {
                return "Sett\u{00A0}· ✓"
            }
            if watchedCount > 0 && total > 0 {
                return "\(LunaCopy.episodesCount(total))\u{00A0}· \(watchedCount) sett"
            }
        }
        return total > 0 ? LunaCopy.episodesCount(total) : nil
    }

    var body: some View {
        let displaySeasons = orderedSeasons
        let metaText = Self.episodesMetaText(episodes: episodes, selectedSeasonSummary: selectedSeasonSummary)
        VStack(alignment: .leading, spacing: 14) {
            if !Self.usesSeasonPickerSheet(seasonCount: displaySeasons.count) {
                let isSeasonBarFocused = focusedSeasonNumber != nil
                HStack(alignment: .center, spacing: 12) {
                    ForEach(displaySeasons) { season in
                        let selected = selectedSeasonNumber == season.seasonNumber
                        let canFocus = Self.isSeasonTabFocusable(
                            seasonNumber: season.seasonNumber,
                            selectedSeasonNumber: selectedSeasonNumber,
                            isSeasonBarFocused: isSeasonBarFocused
                        )
                        if canFocus {
                            LunaUnderlineTabButton(
                                title: season.localizedName,
                                isActive: selected
                            ) {
                                guard selectedSeasonNumber != season.seasonNumber else { return }
                                selectedSeasonNumber = season.seasonNumber
                                onSelectSeason(season.seasonNumber)
                            }
                            .id(season.seasonNumber)
                            .focused($focusedSeasonNumber, equals: season.seasonNumber)
                            .prefersDefaultFocus(selected, in: seasonsFocusNamespace)
                        } else {
                            LunaUnderlineTabRestingView(
                                title: season.localizedName,
                                isActive: selected
                            )
                            .id(season.seasonNumber)
                        }
                    }

                    Spacer(minLength: 16)

                    if let metaText {
                        Text(metaText)
                            .font(LunaTheme.Font.subtitle.monospacedDigit())
                            .foregroundStyle(LunaTheme.sandMuted.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                .padding(.leading, detailGutter - 18)
                .padding(.trailing, detailGutter)
                .defaultFocus($focusedSeasonNumber, selectedSeasonNumber, priority: .automatic)
                .focusScope(seasonsFocusNamespace)
                .focusSection()
                .onMoveCommand { direction in
                    if direction == .up {
                        focusedSeasonNumber = nil
                        onMoveUpToHeroPlay()
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 16) {
                    let activeName = selectedSeasonSummary?.localizedName
                        ?? LunaCopy.localizedSeasonTitle(nil, seasonNumber: selectedSeasonNumber)
                    LunaUnderlineTabButton(
                        title: activeName,
                        trailingSystemImage: "chevron.down",
                        isActive: true
                    ) {
                        showSeasonPickerSheet = true
                    }
                    .focused($isSeasonPickerTriggerFocused)
                    .prefersDefaultFocus(true, in: seasonsFocusNamespace)

                    Spacer(minLength: 16)

                    if let metaText {
                        Text(metaText)
                            .font(LunaTheme.Font.subtitle.monospacedDigit())
                            .foregroundStyle(LunaTheme.sandMuted.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, detailGutter)
                .focusScope(seasonsFocusNamespace)
                .focusSection()
                .onMoveCommand { direction in
                    if direction == .up {
                        isSeasonPickerTriggerFocused = false
                        onMoveUpToHeroPlay()
                    }
                }
            }

            #if os(tvOS)
            if !episodes.isEmpty {
                LunaDirectionalFocusBridge(
                    isEnabled: focusedSeasonNumber == nil && !isSeasonPickerTriggerFocused,
                    cooldownSeconds: 0.12
                ) {
                    if Self.usesSeasonPickerSheet(seasonCount: displaySeasons.count) {
                        isSeasonPickerTriggerFocused = true
                    } else {
                        focusedSeasonNumber = selectedSeasonSummary?.seasonNumber ?? selectedSeasonNumber
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 6, maxHeight: 6)
                .focusEffectDisabled(true)
            }
            #endif

            if isLoadingEpisodes && episodes.isEmpty {
                LunaLoadingRow(message: "Henter episoder…")
                    .padding(.horizontal, detailGutter)
            } else if episodes.isEmpty {
                let emptyLabel = selectedSeasonNumber == 0
                    ? "Ingen spesialer tilgjengelig"
                    : "Ingen episoder tilgjengelig for sesong \(selectedSeasonNumber)"
                LunaEmptyState(headline: emptyLabel)
                    .padding(.horizontal, detailGutter)
            } else {
                let nextTargetID = nextEpisodeTargetID
                let preferredEpisodeID = restoreFocusEpisodeID ?? nextTargetID
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 28) {
                        ForEach(episodes) { ep in
                            EpisodeCardView(
                                episode: ep,
                                seriesTitle: detail.title,
                                isNextForYou: ep.id == nextTargetID,
                                hideSpoilers: hideEpisodeSpoilers,
                                client: client,
                                focusRequestNonce: ep.id == restoreFocusEpisodeID ? restoreFocusNonce : 0,
                                onFocusChanged: { focused in
                                    if focused {
                                        focusedEpisodeBox.episode = ep
                                        onEpisodeFocused?(ep)
                                    } else if focusedEpisodeBox.episode?.id == ep.id {
                                        focusedEpisodeBox.episode = nil
                                    }
                                },
                                onPlay: { onPlayEpisode(ep) },
                                onPickSource: { onPickEpisodeSource(ep) },
                                onToggleWatched: { onToggleEpisodeWatched(ep) },
                                onRequestDelete: { onDeleteEpisode(ep) }
                            )
                            .id(ep.id)
                            .prefersDefaultFocus(ep.id == preferredEpisodeID, in: episodesFocusNamespace)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, detailGutter)
                    .padding(.vertical, 8)
                }
                .scrollPosition($episodeScrollPosition)
                .contentMargins(.zero, for: .scrollContent)
                .scrollClipDisabled()
                .lunaTrailingEdgeFade(width: 96, verticalBleed: 64, leadingBleed: 48)
                .focusScope(episodesFocusNamespace)
                .focusSection()
                .onAppear {
                    scrollToTargetEpisode(overrideID: restoreFocusEpisodeID)
                }
                .onChange(of: episodes) { _, _ in
                    scrollToTargetEpisode(overrideID: restoreFocusEpisodeID)
                }
                .onChange(of: restoreFocusNonce) { _, _ in
                    scrollToTargetEpisode(overrideID: restoreFocusEpisodeID)
                }

                FocusedEpisodeSynopsisLeafView(
                    box: focusedEpisodeBox,
                    hideSpoilers: hideEpisodeSpoilers,
                    detailGutter: detailGutter
                )
            }
        }
        .onAppear {
            if previewAutoOpenSeasonPicker && !didAutoOpenPreviewSeasonPicker {
                didAutoOpenPreviewSeasonPicker = true
                showSeasonPickerSheet = true
            }
        }
        .fullScreenCover(isPresented: $showSeasonPickerSheet) {
            DetailSeasonPickerSheetView(
                seriesTitle: detail.title,
                seasons: displaySeasons,
                selectedSeasonNumber: selectedSeasonNumber,
                loadedEpisodes: episodes,
                seriesWatched: detail.watched,
                onPickSeason: { num in
                    showSeasonPickerSheet = false
                    guard selectedSeasonNumber != num else { return }
                    selectedSeasonNumber = num
                    onSelectSeason(num)
                },
                onClose: {
                    showSeasonPickerSheet = false
                }
            )
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .onChange(of: selectedSeasonNumber) { _, _ in
            focusedEpisodeBox.episode = nil
            episodeScrollPosition = ScrollPosition(idType: String.self)
        }
        .onChange(of: showSeasonPickerSheet) { wasShowing, isShowing in
            if wasShowing && !isShowing && Self.usesSeasonPickerSheet(seasonCount: displaySeasons.count) {
                Task { @MainActor in
                    await Task.yield()
                    isSeasonPickerTriggerFocused = true
                }
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            showSeasonPickerSheet = false
        }
    }

    private func scrollToTargetEpisode(overrideID: String? = nil) {
        if let targetID = Self.scrollTargetEpisodeID(
            overrideID: overrideID,
            detail: detail,
            episodes: episodes
        ) {
            episodeScrollPosition.scrollTo(id: targetID, anchor: .leading)
        } else if let firstID = episodes.first?.id {
            episodeScrollPosition.scrollTo(id: firstID, anchor: .leading)
        }
    }
}

@MainActor
@Observable
private final class FocusedEpisodeBox {
    var episode: TvEpisodeCard?
}

private struct FocusedEpisodeSynopsisLeafView: View {
    let box: FocusedEpisodeBox
    let hideSpoilers: Bool
    let detailGutter: CGFloat

    var body: some View {
        let synopsisText = DetailSeasonsSectionView.focusedEpisodeSynopsisText(
            for: box.episode,
            hideSpoilers: hideSpoilers
        )
        Color.clear
            .frame(maxWidth: 1080, minHeight: 68, maxHeight: 68, alignment: .topLeading)
            .overlay(alignment: .topLeading) {
                if let synopsisText {
                    Text(synopsisText)
                        .lunaEditorialBodyStyle(opacity: 0.78)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, detailGutter)
            .allowsHitTesting(false)
    }
}
