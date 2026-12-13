import SwiftUI

struct EpisodeCardView: View {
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
        let runtimeBadgeHighlighted = isFocused || isNextForYou
        let runtimeBadgeShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        Button(action: onPlay) {
            ZStack {
                LunaTheme.surface

                CachedArtworkView(
                    url: stillURL,
                    client: client,
                    maxPixelSize: shouldMaskSpoilers ? 40 : ArtworkDecodeTargets.episodeCardMaxPixelSize,
                    placeholderSymbol: upcoming ? "calendar" : "play.tv",
                    contentMode: .fill
                )
                .equatable()
                .frame(width: cardWidth, height: cardHeight)
                .scaleEffect(shouldMaskSpoilers ? 1.08 : 1.0)
                .opacity(
                    shouldMaskSpoilers
                        ? 0.55
                        : (upcoming ? 0.65 : (isFocused ? 1.0 : LunaTokens.Layout.restPosterBrightness))
                )
                .frame(width: cardWidth, height: cardHeight)
                .clipped()

                if shouldMaskSpoilers {
                    LunaTheme.canvas.opacity(0.36)

                    Image(systemName: "eye.slash")
                        .font(LunaTheme.Font.cardPlaceholderIcon)
                        .foregroundStyle(LunaTheme.linen.opacity(0.75))
                }

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.26),
                        .init(color: LunaTheme.pureBlack.opacity(0.45), location: 0.52),
                        .init(color: LunaTheme.pureBlack.opacity(0.86), location: 0.78),
                        .init(color: LunaTheme.pureBlack.opacity(0.96), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(spacing: 0) {
                    HStack {
                        if upcoming {
                            LunaArtBadge(label: episode.airDateBadge ?? "Kommer")
                        } else if episode.watched {
                            LunaArtBadge.watchedCheckmark()
                        }

                        Spacer(minLength: 4)
                    }
                    .padding(14)

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 10) {
                            Text(displayTitle)
                                .font(LunaTheme.Font.subtitle.weight(.semibold))
                                .foregroundStyle(LunaTheme.linen)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .shadow(color: LunaTheme.pureBlack.opacity(0.55), radius: 3, x: 0, y: 1)

                            Spacer(minLength: 4)

                            if let runtime = episode.formattedRuntime {
                                Text(runtime)
                                    .font(LunaTheme.Font.badge.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(runtimeBadgeHighlighted ? LunaTokens.Text.onAccent : LunaTheme.moonlight)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(
                                        runtimeBadgeShape.fill(
                                            runtimeBadgeHighlighted ? LunaTheme.amber : LunaTheme.badgeDarkGlass
                                        )
                                    )
                                    .overlay(
                                        runtimeBadgeShape.strokeBorder(
                                            runtimeBadgeHighlighted ? .clear : LunaTheme.warmBorderStrong,
                                            lineWidth: 1.0
                                        )
                                    )
                            }
                        }

                        if hasProgressBar {
                            LunaCardProgressBar(percent: pct, trackWidth: cardWidth - 32)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, hasProgressBar ? 10 : 14)
                }
            }
            .frame(width: cardWidth, height: cardHeight)
            .lunaCardFocusFrame(
                cornerRadius: LunaTheme.cardRadius,
                isFocused: isFocused
            )
        }
        .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTheme.cardRadius, style: .continuous))
        .lunaCardLampGlow(isFocused: isFocused)
        .focused($isFocused)
        .lunaRequestDirectFocus(nonce: focusRequestNonce, isFocused: $isFocused)
        .onChange(of: isFocused) { _, focused in
            onFocusChanged?(focused)
        }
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
    }
}
