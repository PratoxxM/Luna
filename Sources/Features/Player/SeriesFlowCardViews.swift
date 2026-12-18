import SwiftUI

struct SeriesSkipPromptPillView: View {
    static let shadowRadius: CGFloat = 14
    static let shadowY: CGFloat = 6
    static let chevronWidth: CGFloat = 24

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let chapter: PlaybackChapter
    let isPromptFocused: Bool
    var labelOverride: String? = nil
    let focusBinding: FocusState<SeriesPromptControl?>.Binding
    let onSkip: () -> Void

    static func resolvedLabel(for kind: TvChapterKind, override: String? = nil) -> String {
        if let override, !override.isEmpty {
            return override
        }
        return LunaCopy.skipToPostCreditsTitle
    }

    var body: some View {
        let baseLabel = Self.resolvedLabel(for: chapter.kind, override: labelOverride)

        HStack(spacing: 10) {
            Image(systemName: "chevron.up")
                .font(LunaTheme.Font.caption)
                .foregroundStyle(LunaTheme.muted)
                .frame(width: Self.chevronWidth)
                .opacity(isPromptFocused ? 0 : 1)
                .accessibilityHidden(isPromptFocused)
                .animation(
                    LunaFocusStyle.calmEaseOut(duration: 0.16, reduceMotion: reduceMotion),
                    value: isPromptFocused
                )

            LunaPillButton(
                baseLabel,
                systemImage: "forward.end.fill",
                prominence: .glassPill,
                hdrSafe: true,
                action: onSkip
            )
            .focused(focusBinding, equals: .skipToPostCredits)
        }
        .shadow(
            color: LunaTheme.pureBlack.opacity(0.56),
            radius: Self.shadowRadius,
            x: 0,
            y: Self.shadowY
        )
    }
}

struct SeriesNextEpisodeCardView: View {
    nonisolated static let cardBorderColor: Color = LunaTheme.playerCardBorderColor
    static let cardWidth: CGFloat = 548
    static let thumbnailWidth: CGFloat = 152
    static let thumbnailHeight: CGFloat = 86
    static let thumbnailCornerRadius: CGFloat = 10
    static let playButtonMinWidthWithCountdown: CGFloat = 244
    static let shadowRadius: CGFloat = 14
    static let shadowY: CGFloat = 6

    let next: TvNextEpisodeSummary
    let seriesTitle: String?
    let client: LunaCoreClient?
    let autoPlayEnabled: Bool
    let remainingCountdownSeconds: Int?
    let focusBinding: FocusState<SeriesPromptControl?>.Binding
    let onPlayNow: () -> Void
    let onDismiss: () -> Void

    private var trimmedStillPath: String? {
        guard let raw = next.stillUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private var resolvedStillURL: URL? {
        guard let raw = trimmedStillPath else { return nil }
        return client?.resolveArtworkURL(raw, target: .landscape2x) ?? URL(string: raw)
    }

    var body: some View {
        let epLabel = "Neste episode · S\(next.season) E\(next.episode)"
        let cleanTitle = EpisodeTitleFormatter.nonGenericEpisodeTitle(
            next.title,
            seriesTitle: seriesTitle,
            season: next.season,
            episode: next.episode
        )
        let primaryLabel = SeriesFlowPolicy.primaryNextButtonTitle(
            autoPlayEnabled: autoPlayEnabled,
            remainingSeconds: remainingCountdownSeconds
        )

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                if trimmedStillPath != nil {
                    CachedArtworkView(
                        url: resolvedStillURL,
                        client: client,
                        maxPixelSize: 480,
                        placeholderSymbol: "play.tv",
                        contentMode: .fill,
                        reuseAnyCachedSize: true,
                        retainDuringPlayback: true
                    )
                    .equatable()
                    .frame(width: Self.thumbnailWidth, height: Self.thumbnailHeight)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: Self.thumbnailCornerRadius,
                            style: .continuous
                        )
                    )
                    .lunaTopLightEdge(cornerRadius: Self.thumbnailCornerRadius)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(epLabel)
                        .font(LunaTheme.Font.caption.monospacedDigit())
                        .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let cleanTitle, !cleanTitle.isEmpty {
                        Text(cleanTitle)
                            .font(LunaTheme.Font.cardTitle)
                            .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 12) {
                LunaPillButton(
                    primaryLabel,
                    systemImage: "play.fill",
                    prominence: .primary,
                    size: .compact,
                    minWidth: autoPlayEnabled ? Self.playButtonMinWidthWithCountdown : nil,
                    hdrSafe: true,
                    action: onPlayNow
                )
                .focused(focusBinding, equals: .playNext)

                LunaPillButton(
                    "Skjul",
                    prominence: .glassPill,
                    size: .compact,
                    hdrSafe: true,
                    action: onDismiss
                )
                .focused(focusBinding, equals: .dismissNext)
            }
        }
        .padding(20)
        .frame(width: Self.cardWidth, alignment: .leading)
        .lunaGlassSurface(
            cornerRadius: LunaTokens.Radius.panel,
            tintColor: LunaTheme.surfacePanel,
            opaqueBaseOpacity: LunaGlassStyle.modalBaseOpacity,
            specularOpacity: 0.025,
            borderColor: nil,
            borderGradient: LunaTheme.playerOverlayRimGradient,
            borderWidth: 1.0,
            showsShadow: true,
            clipsContent: true
        )
        .focusSection()
    }
}

struct SeriesResumeBannerView: View {
    static let standardTopPadding: CGFloat = 64
    static let shiftedBelowStatusToastTopPadding: CGFloat = 132

    let seconds: Double
    let focusBinding: FocusState<SeriesPromptControl?>.Binding
    let onRestart: () -> Void

    var body: some View {
        let timeText = TimelineScrubberLeafView.formatSeconds(seconds)
        HStack(spacing: 20) {
            Text("Fortsetter fra \(timeText)")
                .font(LunaTheme.Font.subtitle.monospacedDigit())
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)

            HStack(spacing: 8) {
                Image(systemName: "chevron.up")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
                    .frame(width: 20)

                LunaPillButton(
                    "Start på nytt",
                    systemImage: "arrow.counterclockwise",
                    prominence: .glassPill,
                    size: .compact,
                    hdrSafe: true,
                    action: onRestart
                )
                .focused(focusBinding, equals: .restartFromBeginning)
            }
        }
        .padding(.leading, 26)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .lunaGlassSurface(
            cornerRadius: LunaTokens.Radius.pill,
            tintColor: LunaTheme.surfacePanel,
            opaqueBaseOpacity: 0.90,
            specularOpacity: 0.025,
            borderColor: nil,
            borderGradient: LunaTheme.playerOverlayRimGradient,
            borderWidth: 1.0,
            showsShadow: true,
            clipsContent: true
        )
    }
}
