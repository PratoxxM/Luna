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
    var onEpisodeFocused: ((TvEpisodeCard) -> Void)? = nil
    let onPlayEpisode: (TvEpisodeCard) -> Void
    let onPickEpisodeSource: (TvEpisodeCard) -> Void
    let onToggleEpisodeWatched: (TvEpisodeCard) -> Void
    let onDeleteEpisode: (TvEpisodeCard) -> Void

    @State private var didAutoOpenPreviewSeasonPicker: Bool = false
    @State private var episodeScrollPosition = ScrollPosition(idType: String.self)
    @FocusState private var isSeasonPickerTriggerFocused: Bool
    @Namespace private var seasonsFocusNamespace
    @Namespace private var episodesFocusNamespace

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
        let countLabel = LunaCopy.episodesCount(count)
        let validRuntimes = episodes.compactMap { ep -> Double? in
            guard let sec = ep.runtimeSeconds, sec.isFinite, sec >= 60 else { return nil }
            return sec
        }
        guard !validRuntimes.isEmpty else { return countLabel }
        let avgMins = Int((validRuntimes.reduce(0, +) / Double(validRuntimes.count) / 60.0).rounded())
        guard avgMins > 0 else { return countLabel }
        return "\(countLabel)\u{00A0}· Ca. \(avgMins) min"
    }

    nonisolated static func seasonPickerCardSubtitle(
        for season: TvSeasonSummary,
        selectedSeasonNumber: Int,
        loadedEpisodes: [TvEpisodeCard],
        seriesWatched: Bool
    ) -> String? {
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
        if let watchedCount {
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
                HStack(alignment: .center, spacing: 12) {
                    ForEach(displaySeasons) { season in
                        let selected = selectedSeasonNumber == season.seasonNumber
                        LunaUnderlineTabButton(
                            title: season.localizedName,
                            isActive: selected
                        ) {
                            guard selectedSeasonNumber != season.seasonNumber else { return }
                            selectedSeasonNumber = season.seasonNumber
                            onSelectSeason(season.seasonNumber)
                        }
                        .id(season.seasonNumber)
                        .prefersDefaultFocus(selected, in: seasonsFocusNamespace)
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
                .focusScope(seasonsFocusNamespace)
                .focusSection()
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
            }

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
                                        onEpisodeFocused?(ep)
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

private struct DetailSeasonPickerSheetView: View {
    nonisolated static let gridColumnCount: Int = 3
    nonisolated static let minimumColumnWidth: CGFloat = 280
    nonisolated static let preferredGridWidth: CGFloat = LunaTokens.Layout.sheetWideW - LunaTokens.Layout.sheetPadding * 2
    private static let scrollFadeHeight: CGFloat = 36

    let seriesTitle: String
    let seasons: [TvSeasonSummary]
    let selectedSeasonNumber: Int
    let loadedEpisodes: [TvEpisodeCard]
    let seriesWatched: Bool
    let onPickSeason: (Int) -> Void
    let onClose: () -> Void

    @State private var seasonScrollPosition = ScrollPosition(idType: Int.self)
    @State private var scrollViewportHeight: CGFloat = 0
    @State private var scrollContentHeight: CGFloat = 0
    @FocusState private var focusedSeasonNumber: Int?
    @Namespace private var seasonGridNamespace

    private let gridColumns = Array(
        repeating: GridItem(.flexible(minimum: minimumColumnWidth), spacing: 18, alignment: .leading),
        count: gridColumnCount
    )

    private var isScrollable: Bool {
        scrollViewportHeight > 10 && scrollContentHeight > scrollViewportHeight + 2
    }

    var body: some View {
        LunaSheetContainer(
            title: "Velg sesong",
            titleUsesSerif: true,
            subtitle: seriesTitle,
            trailingMeta: DetailSeasonsSectionView.seasonPickerTrailingMeta(for: seasons),
            width: .wide,
            maxHeight: 794,
            onClose: onClose
        ) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 14) {
                    ForEach(seasons) { season in
                        let isSelected = (season.seasonNumber == selectedSeasonNumber)
                        LunaSelectableRow(
                            title: season.localizedName,
                            subtitle: DetailSeasonsSectionView.seasonPickerCardSubtitle(
                                for: season,
                                selectedSeasonNumber: selectedSeasonNumber,
                                loadedEpisodes: loadedEpisodes,
                                seriesWatched: seriesWatched
                            ),
                            isSelected: isSelected,
                            externalIsFocused: focusedSeasonNumber == season.seasonNumber,
                            usesRestingCardSurface: true
                        ) {
                            onPickSeason(season.seasonNumber)
                        }
                        .id(season.seasonNumber)
                        .focused($focusedSeasonNumber, equals: season.seasonNumber)
                        .prefersDefaultFocus(isSelected, in: seasonGridNamespace)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 6)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { geo in
                    geo.size.height
                } action: { newHeight in
                    if newHeight > 10, abs(scrollContentHeight - newHeight) > 1 {
                        scrollContentHeight = newHeight
                    }
                }
            }
            .frame(idealWidth: Self.preferredGridWidth, maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { geo in
                geo.size.height
            } action: { newHeight in
                if newHeight > 10, abs(scrollViewportHeight - newHeight) > 1 {
                    scrollViewportHeight = newHeight
                }
            }
            .lunaVerticalScrollFadeMask(
                enabled: isScrollable,
                topHeight: Self.scrollFadeHeight,
                bottomHeight: Self.scrollFadeHeight
            )
            .scrollPosition($seasonScrollPosition)
            .onAppear {
                focusedSeasonNumber = selectedSeasonNumber
                seasonScrollPosition.scrollTo(id: selectedSeasonNumber, anchor: .center)
            }
            .defaultFocus($focusedSeasonNumber, selectedSeasonNumber, priority: .userInitiated)
            .focusScope(seasonGridNamespace)
        }
    }
}
