import SwiftUI

struct EpisodeCardView: View {
    static let captionSpacing: CGFloat = 10
    static let spoilerBlurRadius: CGFloat = 24
    static let spoilerOverlayOpacity: Double = 0.30
    nonisolated static let focusedTitleColor: Color = LunaTheme.linenPrimary
    nonisolated static let restingTitleColor: Color = LunaTheme.restingCardTitleColor
    nonisolated static let artworkFocusedZIndex: Double = 1
    nonisolated static let captionFocusedZIndex: Double = 2
    nonisolated static let progressScrimStartLocation: Double = 0.76

    nonisolated static func showsNextForYouRestingContour(isNextForYou: Bool, isFocused: Bool) -> Bool {
        isNextForYou && !isFocused
    }

    nonisolated static var nextForYouRestingRimGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: LunaTheme.pairingDigitChampagne.opacity(0.46), location: 0.0),
                .init(color: LunaTheme.specularRimMid.opacity(0.28), location: 0.55),
                .init(color: LunaTheme.specularRimBottom.opacity(0.20), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    let episode: TvEpisodeCard
    var seriesTitle: String? = nil
    var isNextForYou: Bool = false
    var hideSpoilers: Bool = false
    let client: LunaCoreClient?
    var focusRequestNonce: Int = 0
    var onFocusChanged: ((Bool) -> Void)? = nil
    let onPlay: () -> Void
    let onPickSource: () -> Void
    let onToggleWatched: () -> Void
    var onRequestDelete: (() -> Void)? = nil

    @FocusState private var isFocused: Bool

    var body: some View {
        let cardWidth = LunaTokens.Layout.episodeW
        let cardHeight = LunaTokens.Layout.episodeH
        let stillURL = client?.resolveArtworkURL(episode.stillUrl, target: .landscape2x)
        let pct = min(100.0, max(0.0, episode.progress?.percent ?? 0))
        let upcoming = episode.isUpcoming == true
        let hasProgressBar = pct > 2 && pct < 95 && !episode.watched && !upcoming
        let shouldMaskSpoilers = hideSpoilers && !episode.watched && !upcoming && !hasProgressBar
        let displayTitle = EpisodeTitleFormatter.numberedEpisodeCardTitle(episode: episode, seriesTitle: seriesTitle)

        VStack(alignment: .leading, spacing: Self.captionSpacing) {
            Button(action: onPlay) {
                ZStack {
                    LunaTheme.surfaceCard

                    CachedArtworkView(
                        url: stillURL,
                        client: client,
                        maxPixelSize: shouldMaskSpoilers ? 240 : ArtworkDecodeTargets.episodeCardMaxPixelSize,
                        placeholderSymbol: upcoming ? "calendar" : "play.tv",
                        contentMode: .fill
                    )
                    .equatable()
                    .frame(width: cardWidth, height: cardHeight)
                    .scaleEffect(shouldMaskSpoilers ? 1.12 : 1.0)
                    .blur(radius: shouldMaskSpoilers ? Self.spoilerBlurRadius : 0)
                    .opacity(
                        shouldMaskSpoilers
                            ? 0.85
                            : (upcoming ? 0.65 : (isFocused ? 1.0 : 0.96))
                    )
                    .frame(width: cardWidth, height: cardHeight)
                    .clipped()

                    if shouldMaskSpoilers {
                        LunaTheme.espressoBase.opacity(Self.spoilerOverlayOpacity)
                    }

                    if hasProgressBar {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: Self.progressScrimStartLocation),
                                .init(color: LunaTheme.espressoBase.opacity(0.72), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } else {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.72),
                                .init(color: LunaTheme.espressoBase.opacity(0.24), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                    VStack(spacing: 0) {
                        HStack {
                            if upcoming {
                                LunaArtBadge(label: episode.airDateBadge ?? "Kommer")
                            }

                            Spacer(minLength: 4)
                        }
                        .padding(14)

                        Spacer(minLength: 0)

                        if hasProgressBar {
                            LunaCardProgressBar(percent: pct, trackWidth: cardWidth - 32, height: 4.5)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 15)
                        }
                    }
                }
                .frame(width: cardWidth, height: cardHeight)
                .lunaCardFocusFrame(
                    cornerRadius: LunaTheme.cardRadius,
                    isFocused: isFocused
                )
                .overlay {
                    if Self.showsNextForYouRestingContour(isNextForYou: isNextForYou, isFocused: isFocused) {
                        RoundedRectangle(cornerRadius: LunaTheme.cardRadius, style: .continuous)
                            .strokeBorder(Self.nextForYouRestingRimGradient, lineWidth: 1.25)
                            .allowsHitTesting(false)
                    }
                }
            }
            .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTheme.cardRadius, style: .continuous))
            .focused($isFocused)
            .focusEffectDisabled(true)
            .lunaRequestDirectFocus(nonce: focusRequestNonce, isFocused: $isFocused)
            .onChange(of: isFocused) { _, focused in
                onFocusChanged?(focused)
            }
            .zIndex(isFocused ? Self.artworkFocusedZIndex : 0)
            .accessibilityLabel(displayTitle)
            .onPlayPauseCommand {
                if !upcoming {
                    onPlay()
                }
            }
            .contextMenu {
                Button(action: onToggleWatched) {
                    Label(
                        episode.watched ? "Marker som usett" : "Marker som sett",
                        systemImage: episode.watched ? "circle" : "checkmark.circle"
                    )
                }
                if !upcoming {
                    Button(action: onPlay) {
                        Label("Spill av", systemImage: "play.fill")
                    }
                    Button(action: onPickSource) {
                        Label("Velg utgave…", systemImage: "arrow.triangle.2.circlepath")
                    }
                    if let onRequestDelete, episode.availability?.isPhysicalLocal == true {
                        Button(role: .destructive, action: onRequestDelete) {
                            Label("Slett episode…", systemImage: "trash")
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(displayTitle)
                    .font(LunaTheme.Font.subtitle.weight(.semibold))
                    .foregroundStyle(isFocused ? Self.focusedTitleColor : Self.restingTitleColor)
                    .lineLimit(1)
                    .truncationMode(.tail)

                episodeMetaRow(runtime: episode.cardMetaDurationLabel)
            }
            .frame(width: cardWidth, alignment: .leading)
            .zIndex(isFocused ? Self.captionFocusedZIndex : 0)
        }
        .zIndex(isFocused ? 1 : 0)
    }

    @ViewBuilder
    private func episodeMetaRow(runtime: String?) -> some View {
        let secondaryColor = isFocused ? LunaTheme.sandMuted : LunaTheme.sandMuted.opacity(0.72)
        let hasRuntime = !(runtime?.isEmpty ?? true)
        if hasRuntime || episode.watched {
            HStack(spacing: 0) {
                if let runtime, !runtime.isEmpty {
                    Text(runtime)
                        .foregroundStyle(secondaryColor)
                }
                if episode.watched {
                    if hasRuntime {
                        Text("\u{00A0}· ")
                            .foregroundStyle(secondaryColor)
                    }
                    Text("✓")
                        .foregroundStyle(LunaTheme.champagneLight.opacity(isFocused ? 0.95 : 0.72))
                }
            }
            .font(LunaTheme.Font.caption.monospacedDigit())
            .lineLimit(1)
            .truncationMode(.tail)
        }
    }
}
