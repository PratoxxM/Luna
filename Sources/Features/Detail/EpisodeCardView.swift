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
        let shouldMaskSpoilers = hideSpoilers && !episode.watched && !upcoming
        let displayTitle = EpisodeTitleFormatter.episodeCardTitle(episode: episode, seriesTitle: seriesTitle)
        let rawOverview = (episode.overview ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let overviewText = shouldMaskSpoilers ? LunaCopy.episodeSpoilerHiddenCopy : rawOverview

        VStack(alignment: .leading, spacing: 12) {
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
                            ? 0.72
                            : (upcoming ? 0.65 : (isFocused ? 1.0 : LunaTokens.Layout.restPosterBrightness))
                    )
                    .frame(width: cardWidth, height: cardHeight)
                    .clipped()

                    if shouldMaskSpoilers {
                        LunaTheme.canvas.opacity(0.32)
                    }

                    LinearGradient(
                        colors: [.clear, LunaTheme.canvas.opacity(0.78)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                    VStack {
                        HStack {
                            if upcoming {
                                LunaArtBadge(label: episode.airDateBadge ?? "Kommer")
                            } else if episode.watched {
                                LunaArtBadge.watchedCheckmark()
                            } else if isNextForYou {
                                LunaArtBadge(label: "Neste")
                            }

                            Spacer()

                            if shouldMaskSpoilers {
                                Image(systemName: "eye.slash")
                                    .font(LunaTheme.Font.badge)
                                    .foregroundStyle(LunaTheme.moonlight)
                                    .frame(width: 30, height: 30)
                                    .background(LunaTokens.Surface.badgeScrim, in: Circle())
                            }
                        }
                        .padding(14)

                        Spacer()

                        if pct > 2 && pct < 95 && !episode.watched && !upcoming {
                            LunaCardProgressBar(percent: pct, trackWidth: cardWidth - 28)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 10)
                        }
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
                    if let onRequestDelete,
                       episode.availability?.isPhysicalLocal == true || episode.availability?.isLocalVfs == true {
                        Button(role: .destructive, action: onRequestDelete) {
                            Label("Slett episode…", systemImage: "trash")
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(displayTitle)
                        .font(LunaTheme.Font.cardTitle)
                        .foregroundStyle(LunaTheme.cardTitleColor())
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 6)

                    if let runtime = episode.formattedRuntime {
                        Text(runtime)
                            .font(LunaTheme.Font.caption.monospacedDigit())
                            .foregroundStyle(LunaTheme.muted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }
                }
                .frame(width: cardWidth)

                Text(overviewText.isEmpty ? " " : overviewText)
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.muted)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(width: cardWidth, height: 56, alignment: .topLeading)
                    .lunaFocusCaptionReveal(isVisible: isFocused && !overviewText.isEmpty, isFocused: isFocused)
            }
        }
    }
}
