import SwiftUI

enum BackdropCardVariant: Sendable {
    case continueWatching
    case upcomingEpisode
    case standard
}

struct BackdropCardView: View {
    static let captionSpacing: CGFloat = 12
    nonisolated static let focusedTitleColor: Color = LunaTheme.linenPrimary
    nonisolated static let restingTitleColor: Color = LunaTheme.restingCardTitleColor
    nonisolated static let artworkFocusedZIndex: Double = 1
    nonisolated static let captionFocusedZIndex: Double = 2
    nonisolated static let progressScrimStartLocation: Double = 0.76
    nonisolated static let continuePlayTriangleColor: Color = LunaTheme.continuePlayTriangleColor
    nonisolated static let continuePlayTriangleOffsetX: CGFloat = 1.5

    let card: TvMediaCard
    let client: LunaCoreClient?
    let variant: BackdropCardVariant
    let width: CGFloat
    let explicitHeight: CGFloat?
    let isSiblingDimmed: Bool
    let focusRequestNonce: Int
    let zoomTransitionID: String?
    let zoomTransitionNamespace: Namespace.ID?
    var onFocusChanged: ((Bool) -> Void)? = nil
    let onPrimaryAction: () -> Void
    let onPlayShortcut: (() -> Void)?

    @State private var urlMemo = ArtworkURLMemoBox()

    init(
        card: TvMediaCard,
        client: LunaCoreClient?,
        variant: BackdropCardVariant,
        width: CGFloat = LunaTokens.Layout.backdropW,
        height: CGFloat? = nil,
        isSiblingDimmed: Bool = false,
        focusRequestNonce: Int = 0,
        zoomTransitionID: String? = nil,
        zoomTransitionNamespace: Namespace.ID? = nil,
        onFocusChanged: ((Bool) -> Void)? = nil,
        onPrimaryAction: @escaping () -> Void,
        onPlayShortcut: (() -> Void)? = nil
    ) {
        self.card = card
        self.client = client
        self.variant = variant
        self.width = width
        self.explicitHeight = height
        self.isSiblingDimmed = isSiblingDimmed
        self.focusRequestNonce = focusRequestNonce
        self.zoomTransitionID = zoomTransitionID
        self.zoomTransitionNamespace = zoomTransitionNamespace
        self.onFocusChanged = onFocusChanged
        self.onPrimaryAction = onPrimaryAction
        self.onPlayShortcut = onPlayShortcut
    }

    nonisolated static func showsFocusedContinuePlayBadge(
        variant: BackdropCardVariant,
        isFocused: Bool
    ) -> Bool {
        variant == .continueWatching && isFocused
    }

    nonisolated static func resolvedContinueTopBadge(
        for card: TvMediaCard
    ) -> (label: String, showsAmberDot: Bool)? {
        guard let badge = card.continueTopBadge else { return nil }
        if badge.label.caseInsensitiveCompare("Neste episode") == .orderedSame,
           card.cleanContinueSubtitle.localizedCaseInsensitiveContains("Neste episode") {
            return nil
        }
        return badge
    }

    private var height: CGFloat {
        explicitHeight ?? (width * 9.0 / 16.0).rounded()
    }

    var body: some View {
        let artworkURL = urlMemo.resolve(
            path: card.preferredLandscapePath,
            client: client,
            target: .landscape2x
        )

        BackdropCardFocusContentView(
            card: card,
            client: client,
            artworkURL: artworkURL,
            variant: variant,
            width: width,
            height: height,
            isSiblingDimmed: isSiblingDimmed,
            focusRequestNonce: focusRequestNonce,
            zoomTransitionID: zoomTransitionID,
            zoomTransitionNamespace: zoomTransitionNamespace,
            onFocusChanged: onFocusChanged,
            onPrimaryAction: onPrimaryAction,
            onPlayShortcut: onPlayShortcut
        )
    }
}

private struct BackdropCardFocusContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let card: TvMediaCard
    let client: LunaCoreClient?
    let artworkURL: URL?
    let variant: BackdropCardVariant
    let width: CGFloat
    let height: CGFloat
    let isSiblingDimmed: Bool
    let focusRequestNonce: Int
    let zoomTransitionID: String?
    let zoomTransitionNamespace: Namespace.ID?
    let onFocusChanged: ((Bool) -> Void)?
    let onPrimaryAction: () -> Void
    let onPlayShortcut: (() -> Void)?

    @FocusState private var isFocused: Bool

    var body: some View {
        let effectivePercent: Double? = variant == .upcomingEpisode ? nil : card.progress?.percent
        let progressBar = LunaCardProgressBar(percent: effectivePercent, trackWidth: width - 36)
        let isCompactWidth = width < 400
        let showsFocusedPlayBadge = BackdropCardView.showsFocusedContinuePlayBadge(variant: variant, isFocused: isFocused)

        VStack(alignment: .leading, spacing: BackdropCardView.captionSpacing) {
            Button(action: onPrimaryAction) {
                ZStack {
                    LunaTheme.surfaceCard

                    CachedArtworkView(
                        url: artworkURL,
                        client: client,
                        maxPixelSize: ArtworkDecodeTargets.backdropCardMaxPixelSize,
                        blurHash: card.blurHash,
                        dominantColor: card.dominantColor,
                        placeholderSymbol: variant == .upcomingEpisode ? "calendar.badge.clock" : "play.tv",
                        contentMode: .fill
                    )
                    .equatable()
                    .frame(width: width, height: height)
                    .opacity(isFocused ? 1.0 : 0.96)
                    .clipped()

                    if progressBar.isVisible {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: BackdropCardView.progressScrimStartLocation),
                                .init(color: LunaTheme.espressoBase.opacity(0.72), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } else if variant == .continueWatching {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.50),
                                .init(color: LunaTheme.espressoBase.opacity(0.62), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } else {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.68),
                                .init(color: LunaTheme.espressoBase.opacity(0.28), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            if variant == .continueWatching,
                               let badge = BackdropCardView.resolvedContinueTopBadge(for: card) {
                                LunaArtBadge(label: badge.label)
                            } else if variant == .upcomingEpisode {
                                LunaArtBadge(label: card.upcomingPillText)
                            }

                            Spacer(minLength: 4)
                        }
                        .padding(14)

                        Spacer(minLength: 0)

                        if variant == .continueWatching {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Spacer(minLength: 0)

                                    Image(systemName: "play.fill")
                                        .font(LunaTheme.Font.pillIcon)
                                        .foregroundStyle(BackdropCardView.continuePlayTriangleColor)
                                        .offset(x: BackdropCardView.continuePlayTriangleOffsetX)
                                        .frame(
                                            width: LunaTokens.Layout.playBadgeSize,
                                            height: LunaTokens.Layout.playBadgeSize
                                        )
                                        .background {
                                            ZStack {
                                                Circle().fill(LunaTheme.espressoBase.opacity(0.68))
                                                Circle().fill(LunaTheme.surfaceCard.opacity(0.32))
                                            }
                                        }
                                        .overlay(
                                            Circle()
                                                .strokeBorder(
                                                    LinearGradient(
                                                        stops: [
                                                            .init(color: LunaTheme.specularRimTop.opacity(0.68), location: 0.0),
                                                            .init(color: LunaTheme.specularRimMid.opacity(0.34), location: 0.50),
                                                            .init(color: LunaTheme.specularRimBottom.opacity(0.20), location: 1.0),
                                                        ],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    ),
                                                    lineWidth: 1.0
                                                )
                                                .allowsHitTesting(false)
                                        )
                                        .shadow(color: Color.black.opacity(0.45), radius: 8, x: 0, y: 4)
                                        .opacity(showsFocusedPlayBadge ? 1.0 : 0.0)
                                }

                                progressBar
                            }
                            .padding(.horizontal, 18)
                            .padding(.bottom, 16)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: LunaTheme.cardRadius, style: .continuous))
                .lunaOptionalZoomTransitionSource(id: zoomTransitionID, in: zoomTransitionNamespace)
                .lunaCardFocusFrame(
                    cornerRadius: LunaTheme.cardRadius,
                    isFocused: isFocused
                )
            }
            .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTheme.cardRadius, style: .continuous))
            .focused($isFocused)
            .onChange(of: isFocused) { _, focused in
                onFocusChanged?(focused)
            }
            .lunaRequestDirectFocus(nonce: focusRequestNonce, isFocused: $isFocused)
            .zIndex(isFocused ? BackdropCardView.artworkFocusedZIndex : 0)
            .accessibilityLabel(card.title)
            .onPlayPauseCommand {
                switch variant {
                case .continueWatching, .upcomingEpisode:
                    onPrimaryAction()
                case .standard:
                    onPlayShortcut?()
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(card.title)
                    .font(isCompactWidth ? LunaTheme.Font.subtitle.weight(.semibold) : LunaTheme.Font.cardTitle)
                    .foregroundStyle(isFocused ? BackdropCardView.focusedTitleColor : BackdropCardView.restingTitleColor)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if variant == .standard {
                    LunaCardMetaTextView(
                        year: card.year,
                        rating: card.imdbRating,
                        fallbackTypeLabel: card.mediaType == "series" ? "Serie" : "Film",
                        showsWatchedCheckmark: card.isCardWatched,
                        isFocused: isFocused,
                        font: isCompactWidth ? LunaTheme.Font.caption : LunaTheme.Font.subtitle
                    )
                } else {
                    Text(subtitleLine)
                        .font(LunaTheme.Font.subtitle.monospacedDigit())
                        .foregroundStyle(LunaTheme.cardSubtitleColor(isFocused: isFocused))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(width: width, alignment: .leading)
            .zIndex(isFocused ? BackdropCardView.captionFocusedZIndex : 0)
        }
        .zIndex(isFocused ? 1 : 0)
        .opacity((isSiblingDimmed && !isFocused) ? 0.90 : 1.0)
        .animation(LunaFocusStyle.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: isSiblingDimmed && !isFocused)
    }

    private var subtitleLine: String {
        switch variant {
        case .continueWatching:
            return card.cleanContinueSubtitle
        case .upcomingEpisode:
            return card.cleanUpcomingSubtitle
        case .standard:
            let meta = card.compactMetaLine
            if !meta.isEmpty {
                return meta
            }
            if let year = card.year {
                return String(year)
            }
            return ""
        }
    }
}
