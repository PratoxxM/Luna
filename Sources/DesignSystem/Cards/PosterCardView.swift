import SwiftUI

/// Poster artwork card (`280×420` shelf / `260×390` grid).
/// Shelves hide resting titles (`showRestingTitle: false`) for calm artwork rows,
/// whereas catalog, library, and search grids display resting titles (`showRestingTitle: true`).
struct PosterCardView: View {
    let card: TvMediaCard
    let client: LunaCoreClient?
    let width: CGFloat
    let showTechnicalMeta: Bool
    let showRestingTitle: Bool
    let preferEpisodeMeta: Bool
    let hideNewEpisodeCornerBadge: Bool
    let suppressNewLabelInMeta: Bool
    let isSiblingDimmed: Bool
    let focusRequestNonce: Int
    let zoomTransitionID: String?
    let zoomTransitionNamespace: Namespace.ID?
    var hideNewEpisodeCornerBadge: Bool = false
    var suppressNewLabelInMeta: Bool = false
    var onFocusChanged: ((Bool) -> Void)? = nil
    let onSelect: () -> Void
    let onPlayShortcut: (() -> Void)?

    nonisolated static let focusedTitleColor: Color = LunaTheme.linenPrimary
    nonisolated static let restingTitleColor: Color = LunaTheme.restingCardTitleColor
    nonisolated static let artworkFocusedZIndex: Double = 1
    nonisolated static let captionFocusedZIndex: Double = 2
    nonisolated static let progressScrimStartLocation: Double = 0.76
    static let minimumCaptionHeight: CGFloat = 46
    static let shelfCaptionSpacing: CGFloat = 14
    static let shelfCaptionHeight: CGFloat = 56
    static let gridCaptionSpacing: CGFloat = 14
    static let gridCaptionHeight: CGFloat = 62

    nonisolated static func resolvedLeadingMetaPrefix(
        for card: TvMediaCard,
        showTechnicalMeta: Bool,
        preferEpisodeMeta: Bool,
        suppressNewLabel: Bool = false
    ) -> String? {
        if showTechnicalMeta {
            return card.libraryTechnicalMetaLine
        }
        guard preferEpisodeMeta, card.mediaType == "series" else {
            return nil
        }
        if suppressNewLabel {
            return LunaCopy.formatListEpisodeCode(card.episodeCode)
                ?? LunaCopy.formatListEpisodeCode(season: card.nextUp?.season, episode: card.nextUp?.episode)
        }
        let compactCode = LunaCopy.formatCompactEpisodeCode(card.episodeCode)
            ?? LunaCopy.formatCompactEpisodeCode(season: card.nextUp?.season, episode: card.nextUp?.episode)
        if card.hasNewEpisode == true {
            if let compactCode {
                return "Ny · \(compactCode)"
            }
            return "Ny episode"
        }
        return compactCode
    }

    @State private var urlMemo = ArtworkURLMemoBox()

    init(
        card: TvMediaCard,
        client: LunaCoreClient?,
        width: CGFloat = LunaTokens.Layout.posterW,
        showTechnicalMeta: Bool = false,
        showRestingTitle: Bool = false,
        preferEpisodeMeta: Bool = false,
        hideNewEpisodeCornerBadge: Bool = false,
        suppressNewLabelInMeta: Bool = false,
        isSiblingDimmed: Bool = false,
        focusRequestNonce: Int = 0,
        zoomTransitionID: String? = nil,
        zoomTransitionNamespace: Namespace.ID? = nil,
        onFocusChanged: ((Bool) -> Void)? = nil,
        onSelect: @escaping () -> Void,
        onPlayShortcut: (() -> Void)? = nil
    ) {
        self.card = card
        self.client = client
        self.width = width
        self.showTechnicalMeta = showTechnicalMeta
        self.showRestingTitle = showRestingTitle
        self.preferEpisodeMeta = preferEpisodeMeta
        self.hideNewEpisodeCornerBadge = hideNewEpisodeCornerBadge
        self.suppressNewLabelInMeta = suppressNewLabelInMeta
        self.isSiblingDimmed = isSiblingDimmed
        self.focusRequestNonce = focusRequestNonce
        self.zoomTransitionID = zoomTransitionID
        self.zoomTransitionNamespace = zoomTransitionNamespace
        self.onFocusChanged = onFocusChanged
        self.onSelect = onSelect
        self.onPlayShortcut = onPlayShortcut
    }

    private var height: CGFloat {
        (width * 1.5).rounded()
    }

    var body: some View {
        let posterURL = urlMemo.resolve(
            path: card.preferredPosterPath,
            client: client,
            target: .poster2x
        )

        PosterCardFocusContentView(
            card: card,
            client: client,
            posterURL: posterURL,
            width: width,
            height: height,
            showTechnicalMeta: showTechnicalMeta,
            showRestingTitle: showRestingTitle,
            preferEpisodeMeta: preferEpisodeMeta,
            hideNewEpisodeCornerBadge: hideNewEpisodeCornerBadge,
            suppressNewLabelInMeta: suppressNewLabelInMeta,
            isSiblingDimmed: isSiblingDimmed,
            focusRequestNonce: focusRequestNonce,
            zoomTransitionID: zoomTransitionID,
            zoomTransitionNamespace: zoomTransitionNamespace,
            onFocusChanged: onFocusChanged,
            onSelect: onSelect,
            onPlayShortcut: onPlayShortcut
        )
    }
}

private struct PosterCardFocusContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let card: TvMediaCard
    let client: LunaCoreClient?
    let posterURL: URL?
    let width: CGFloat
    let height: CGFloat
    let showTechnicalMeta: Bool
    let showRestingTitle: Bool
    let preferEpisodeMeta: Bool
    let hideNewEpisodeCornerBadge: Bool
    let suppressNewLabelInMeta: Bool
    let isSiblingDimmed: Bool
    let focusRequestNonce: Int
    let zoomTransitionID: String?
    let zoomTransitionNamespace: Namespace.ID?
    let onFocusChanged: ((Bool) -> Void)?
    let onSelect: () -> Void
    let onPlayShortcut: (() -> Void)?

    @FocusState private var isFocused: Bool

    var body: some View {
        let captionHeight: CGFloat = showRestingTitle ? PosterCardView.gridCaptionHeight : PosterCardView.shelfCaptionHeight
        let outerSpacing: CGFloat = showRestingTitle ? PosterCardView.gridCaptionSpacing : PosterCardView.shelfCaptionSpacing
        let showCaption = showRestingTitle || isFocused
        let progressBar = LunaCardProgressBar(
            percent: card.progress?.percent,
            trackWidth: width - 28,
            height: 4.5
        )

        VStack(alignment: .leading, spacing: outerSpacing) {
            Button(action: onSelect) {
                ZStack {
                    LunaTheme.surfaceCard

                    CachedArtworkView(
                        url: posterURL,
                        client: client,
                        maxPixelSize: ArtworkDecodeTargets.posterCardMaxPixelSize,
                        blurHash: card.blurHash,
                        dominantColor: card.dominantColor,
                        placeholderSymbol: card.mediaType == "series" ? "tv" : "film",
                        contentMode: .fill
                    )
                    .equatable()
                    .frame(width: width, height: height)
                    .opacity(isFocused ? 1.0 : 0.96)
                    .clipped()

                    if progressBar.isVisible {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: PosterCardView.progressScrimStartLocation),
                                .init(color: LunaTheme.espressoBase.opacity(0.68), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                    VStack {
                        HStack(alignment: .top, spacing: 6) {
                            Spacer(minLength: 4)
                            if !showTechnicalMeta && !hideNewEpisodeCornerBadge && card.hasNewEpisode == true {
                                LunaNewEpisodeCornerBadge()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)

                        Spacer()

                        progressBar
                            .padding(.horizontal, 14)
                            .padding(.bottom, 15)
                    }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: LunaTheme.posterRadius, style: .continuous))
                .lunaOptionalZoomTransitionSource(id: zoomTransitionID, in: zoomTransitionNamespace)
                .lunaCardFocusFrame(
                    cornerRadius: LunaTheme.posterRadius,
                    isFocused: isFocused
                )
            }
            .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTheme.posterRadius, style: .continuous))
            .focused($isFocused)
            .onChange(of: isFocused) { _, focused in
                onFocusChanged?(focused)
            }
            .lunaRequestDirectFocus(nonce: focusRequestNonce, isFocused: $isFocused)
            .zIndex(isFocused ? PosterCardView.artworkFocusedZIndex : 0)
            .accessibilityLabel(card.title)
            .onPlayPauseCommand {
                onPlayShortcut?()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(card.title)
                    .font(showRestingTitle ? LunaTheme.Font.subtitle : LunaTheme.Font.cardTitle)
                    .foregroundStyle(isFocused ? PosterCardView.focusedTitleColor : PosterCardView.restingTitleColor)
                    .lineLimit(1)
                    .truncationMode(.tail)

                LunaCardMetaTextView(
                    leadingMetaPrefix: PosterCardView.resolvedLeadingMetaPrefix(
                        for: card,
                        showTechnicalMeta: showTechnicalMeta,
                        preferEpisodeMeta: preferEpisodeMeta,
                        suppressNewLabel: suppressNewLabelInMeta
                    ),
                    year: card.year,
                    rating: card.imdbRating,
                    fallbackTypeLabel: card.mediaType == "series" ? "Serie" : "Film",
                    showsWatchedCheckmark: card.isCardWatched,
                    isFocused: isFocused,
                    font: showTechnicalMeta ? LunaTheme.Font.badge : LunaTheme.Font.caption
                )
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(
                minWidth: width,
                idealWidth: width,
                maxWidth: width,
                minHeight: max(PosterCardView.minimumCaptionHeight, captionHeight),
                maxHeight: captionHeight,
                alignment: .topLeading
            )
            .lunaFocusCaptionReveal(isVisible: showCaption, isFocused: isFocused, animate: !showRestingTitle)
            .zIndex(isFocused ? PosterCardView.captionFocusedZIndex : 0)
        }
        .zIndex(isFocused ? 1 : 0)
        .opacity((isSiblingDimmed && !isFocused) ? 0.90 : 1.0)
        .animation(LunaFocusStyle.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: isSiblingDimmed && !isFocused)
    }
}
