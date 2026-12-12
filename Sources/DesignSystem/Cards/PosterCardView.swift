import SwiftUI

/// Poster artwork card (`280×420` shelf / `260×390` grid).
/// Shelves hide resting titles (`showRestingTitle: false`) for calm artwork rows,
/// whereas catalog, library, and search grids display resting titles (`showRestingTitle: true`).
struct PosterCardView: View {
    let card: TvMediaCard
    let client: LunaCoreClient?
    let width: CGFloat
    let showStorageBadge: Bool
    let showStorageLabel: Bool
    let showRestingTitle: Bool
    let focusRequestNonce: Int
    var onFocusChanged: ((Bool) -> Void)? = nil
    let onSelect: () -> Void
    let onPlayShortcut: (() -> Void)?

    static let shelfCaptionSpacing: CGFloat = 18
    static let shelfCaptionHeight: CGFloat = 52
    static let gridCaptionSpacing: CGFloat = 18
    static let gridCaptionHeight: CGFloat = 60

    @State private var urlMemo = ArtworkURLMemoBox()

    init(
        card: TvMediaCard,
        client: LunaCoreClient?,
        width: CGFloat = LunaTokens.Layout.posterW,
        showStorageBadge: Bool = false,
        showStorageLabel: Bool = false,
        showRestingTitle: Bool = false,
        focusRequestNonce: Int = 0,
        onFocusChanged: ((Bool) -> Void)? = nil,
        onSelect: @escaping () -> Void,
        onPlayShortcut: (() -> Void)? = nil
    ) {
        self.card = card
        self.client = client
        self.width = width
        self.showStorageBadge = showStorageBadge
        self.showStorageLabel = showStorageLabel
        self.showRestingTitle = showRestingTitle
        self.focusRequestNonce = focusRequestNonce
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
            showStorageBadge: showStorageBadge,
            showStorageLabel: showStorageLabel,
            showRestingTitle: showRestingTitle,
            focusRequestNonce: focusRequestNonce,
            onFocusChanged: onFocusChanged,
            onSelect: onSelect,
            onPlayShortcut: onPlayShortcut
        )
    }
}

private struct PosterCardFocusContentView: View {
    let card: TvMediaCard
    let client: LunaCoreClient?
    let posterURL: URL?
    let width: CGFloat
    let height: CGFloat
    let showStorageBadge: Bool
    let showStorageLabel: Bool
    let showRestingTitle: Bool
    let focusRequestNonce: Int
    let onFocusChanged: ((Bool) -> Void)?
    let onSelect: () -> Void
    let onPlayShortcut: (() -> Void)?

    @FocusState private var isFocused: Bool

    var body: some View {
        let captionHeight: CGFloat = showRestingTitle ? PosterCardView.gridCaptionHeight : PosterCardView.shelfCaptionHeight
        let outerSpacing: CGFloat = showRestingTitle ? PosterCardView.gridCaptionSpacing : PosterCardView.shelfCaptionSpacing
        let showCaption = showRestingTitle || isFocused

        VStack(alignment: .leading, spacing: outerSpacing) {
            Button(action: onSelect) {
                ZStack {
                    LunaTheme.surface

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
                    .opacity(isFocused ? 1.0 : LunaTokens.Layout.restPosterBrightness)
                    .clipped()

                    VStack {
                        HStack(alignment: .top, spacing: 6) {
                            if card.progress?.watched == true {
                                LunaArtBadge.watchedCheckmark()
                            }
                            Spacer(minLength: 4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)

                        Spacer()

                        LunaCardProgressBar(percent: card.progress?.percent, trackWidth: width - 28)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 12)
                    }
                }
                .frame(width: width, height: height)
                .lunaCardFocusFrame(
                    cornerRadius: LunaTheme.posterRadius,
                    isFocused: isFocused
                )
            }
            .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTheme.posterRadius, style: .continuous))
            .lunaCardLampGlow(isFocused: isFocused, cornerRadius: LunaTheme.posterRadius)
            .focused($isFocused)
            .onChange(of: isFocused) { _, focused in
                onFocusChanged?(focused)
            }
            .lunaRequestDirectFocus(nonce: focusRequestNonce, isFocused: $isFocused)
            .accessibilityLabel(card.title)
            .onPlayPauseCommand {
                onPlayShortcut?()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .font(showRestingTitle ? LunaTheme.Font.subtitle : LunaTheme.Font.cardTitle)
                    .foregroundStyle(isFocused ? LunaTheme.linen : (showRestingTitle ? LunaTheme.moonlight : LunaTheme.linen))
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 6) {
                    if showCaption && showStorageBadge,
                       let avail = card.availability,
                       avail.isPhysicalLocal {
                        LunaTierDotView(availability: avail)
                            .opacity(isFocused ? 1.0 : 0.88)
                    }

                    Text(subtitleText)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.cardSubtitleColor(isFocused: isFocused))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: width, idealWidth: width, maxWidth: width, minHeight: captionHeight, maxHeight: captionHeight, alignment: .topLeading)
            .lunaFocusCaptionReveal(isVisible: showCaption, isFocused: isFocused, animate: !showRestingTitle)
        }
    }

    private var subtitleText: String {
        let meta = card.compactMetaLine
        let base: String = {
            if !meta.isEmpty {
                return meta
            }
            if let year = card.year {
                return String(year)
            }
            return ""
        }()
        if showStorageLabel, let storageLabel = card.availability?.compactStorageLabel {
            return base.isEmpty ? storageLabel : "\(storageLabel) · \(base)"
        }
        return base
    }
}
