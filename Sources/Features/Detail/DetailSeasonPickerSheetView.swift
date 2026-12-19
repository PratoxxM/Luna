import SwiftUI

struct DetailSeasonPickerSheetView: View {
    nonisolated static let gridColumnCount: Int = 3
    nonisolated static let minimumColumnWidth: CGFloat = 280
    nonisolated static let preferredGridWidth: CGFloat = LunaTokens.Layout.sheetWideW - LunaTokens.Layout.sheetPadding * 2
    nonisolated static let scrollFadeHeight: CGFloat = 40
    nonisolated static let scrollIndicatorTrackWidth: CGFloat = 4

    nonisolated static func scrollIndicatorThumbMetrics(
        viewportHeight: CGFloat,
        contentHeight: CGFloat,
        offsetY: CGFloat,
        trackHeight: CGFloat
    ) -> (height: CGFloat, offsetY: CGFloat)? {
        guard viewportHeight > 10,
              contentHeight > viewportHeight + 2,
              trackHeight > 20 else {
            return nil
        }
        let ratio = min(1.0, max(0.14, viewportHeight / contentHeight))
        let thumbHeight = max(44, (trackHeight * ratio).rounded())
        let maxScroll = max(1, contentHeight - viewportHeight)
        let progress = min(1.0, max(0.0, offsetY / maxScroll))
        let maxThumbOffset = max(0, trackHeight - thumbHeight)
        return (thumbHeight, (maxThumbOffset * progress).rounded())
    }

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
    @State private var scrollOffsetY: CGFloat = 0
    @FocusState private var focusedSeasonNumber: Int?
    @Namespace private var seasonGridNamespace

    private let gridColumns = Array(
        repeating: GridItem(.flexible(minimum: minimumColumnWidth), spacing: 18, alignment: .leading),
        count: gridColumnCount
    )

    private var isScrollable: Bool {
        scrollViewportHeight > 10 && scrollContentHeight > scrollViewportHeight + 2
    }

    private var hasMoreContentAbove: Bool {
        isScrollable && scrollOffsetY > 6
    }

    private var hasMoreContentBelow: Bool {
        isScrollable && (scrollContentHeight - (scrollOffsetY + scrollViewportHeight)) > 6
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
            ZStack(alignment: .trailing) {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 14) {
                        ForEach(seasons) { season in
                            let isSelected = (season.seasonNumber == selectedSeasonNumber)
                            let isFullyWatched = DetailSeasonsSectionView.isSeasonFullyWatched(
                                for: season,
                                selectedSeasonNumber: selectedSeasonNumber,
                                loadedEpisodes: loadedEpisodes,
                                seriesWatched: seriesWatched
                            )
                            let progressFraction = DetailSeasonsSectionView.seasonProgressFraction(
                                for: season,
                                selectedSeasonNumber: selectedSeasonNumber,
                                loadedEpisodes: loadedEpisodes,
                                seriesWatched: seriesWatched
                            )
                            let subtitle = DetailSeasonsSectionView.seasonPickerCardSubtitle(
                                for: season,
                                selectedSeasonNumber: selectedSeasonNumber,
                                loadedEpisodes: loadedEpisodes,
                                seriesWatched: seriesWatched
                            )

                            DetailSeasonTileButton(
                                title: season.localizedName,
                                subtitle: subtitle,
                                isFullyWatched: isFullyWatched,
                                progressFraction: progressFraction,
                                isSelected: isSelected,
                                isFocused: focusedSeasonNumber == season.seasonNumber
                            ) {
                                onPickSeason(season.seasonNumber)
                            }
                            .id(season.seasonNumber)
                            .focused($focusedSeasonNumber, equals: season.seasonNumber)
                            .prefersDefaultFocus(isSelected, in: seasonGridNamespace)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.leading, 6)
                    .padding(.trailing, isScrollable ? 22 : 6)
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
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    geo.contentOffset.y + geo.contentInsets.top
                } action: { _, newOffset in
                    if abs(scrollOffsetY - newOffset) > 1 {
                        scrollOffsetY = newOffset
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
                    enabled: hasMoreContentAbove || hasMoreContentBelow,
                    topHeight: hasMoreContentAbove ? Self.scrollFadeHeight : 0,
                    bottomHeight: hasMoreContentBelow ? Self.scrollFadeHeight : 0,
                    softBottomFade: true
                )
                .scrollPosition($seasonScrollPosition)

                if let metrics = Self.scrollIndicatorThumbMetrics(
                    viewportHeight: scrollViewportHeight,
                    contentHeight: scrollContentHeight,
                    offsetY: scrollOffsetY,
                    trackHeight: max(0, scrollViewportHeight - 36)
                ) {
                    ZStack(alignment: .top) {
                        Capsule()
                            .fill(LunaTheme.warmSpecular.opacity(0.10))
                        Capsule()
                            .fill(LunaTheme.pairingDigitChampagne.opacity(0.68))
                            .frame(height: metrics.height)
                            .offset(y: metrics.offsetY)
                    }
                    .frame(width: Self.scrollIndicatorTrackWidth, height: max(0, scrollViewportHeight - 36))
                    .padding(.vertical, 18)
                    .padding(.trailing, 2)
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                focusedSeasonNumber = selectedSeasonNumber
                seasonScrollPosition.scrollTo(id: selectedSeasonNumber, anchor: .center)
            }
            .defaultFocus($focusedSeasonNumber, selectedSeasonNumber, priority: .userInitiated)
            .focusScope(seasonGridNamespace)
        }
    }
}

private struct DetailSeasonTileButton: View {
    let title: String
    let subtitle: String?
    let isFullyWatched: Bool
    let progressFraction: Double?
    let isSelected: Bool
    let isFocused: Bool
    let action: () -> Void

    private var subtitleAttributed: AttributedString? {
        guard let subtitle, !subtitle.isEmpty else { return nil }
        var attr = AttributedString(subtitle)
        if isFullyWatched, let range = attr.range(of: "✓") {
            attr[range].foregroundColor = LunaTheme.pairingDigitChampagne
        }
        return attr
    }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(LunaTheme.Font.cardTitle)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if let subtitleAttributed {
                            Text(subtitleAttributed)
                                .font(LunaTheme.Font.subtitle.monospacedDigit())
                                .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(LunaTheme.Font.listRowIcon)
                            .foregroundStyle(LunaTheme.champagneLight)
                            .fixedSize()
                    }
                }
                .padding(.horizontal, LunaTokens.Layout.listRowPadX)
                .padding(.vertical, LunaTokens.Layout.listRowPadY)
                .frame(minHeight: LunaTokens.Layout.listRowMinH)

                if let frac = progressFraction, frac > 0.02, frac < 0.99 {
                    GeometryReader { geo in
                        let trackWidth = max(0, geo.size.width - LunaTokens.Layout.listRowPadX * 2)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(LunaTheme.warmSpecular.opacity(0.12))
                            Capsule()
                                .fill(LunaTheme.progressBronze.opacity(0.92))
                                .frame(width: trackWidth * CGFloat(frac))
                        }
                        .frame(width: trackWidth, height: 2.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 5)
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(
            LunaSelectableRowButtonStyle(
                isSelected: isSelected,
                isDestructive: false,
                hdrSafe: false,
                externalIsFocused: isFocused,
                cornerRadius: LunaTheme.modalRowRadius,
                usesRestingCardSurface: true
            )
        )
        .focusEffectDisabled(true)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}
