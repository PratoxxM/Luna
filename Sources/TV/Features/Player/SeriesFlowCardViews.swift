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
    static let cardWidth: CGFloat = 672
    static let compactCardWidthWithoutThumbnail: CGFloat = 440
    static let thumbnailWidth: CGFloat = 236
    static let thumbnailHeight: CGFloat = 133
    static let thumbnailCornerRadius: CGFloat = 12
    static let playButtonMinWidthWithCountdown: CGFloat = 248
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

    @State private var urlMemo = ArtworkURLMemoBox()

    private var trimmedStillPath: String? {
        guard let raw = next.stillUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private func resolvedStillURL(rawPath: String?) -> URL? {
        guard let rawPath else { return nil }
        return urlMemo.resolve(path: rawPath, baseURL: client?.baseURL, target: .landscape2x) {
            client?.resolveArtworkURL(rawPath, target: .landscape2x) ?? URL(string: rawPath)
        }
    }

    nonisolated static func headerMetadataLabel(for next: TvNextEpisodeSummary) -> String {
        var parts = ["Neste episode"]
        if let code = EpisodeTitleFormatter.displayCode(season: next.season, episode: next.episode) {
            parts.append(code)
        }
        if let runtime = next.runtimeSeconds, runtime.isFinite, runtime >= 60 {
            let mins = Int((runtime / 60.0).rounded())
            parts.append("\(mins) min")
        }
        return parts.joined(separator: "\u{00A0}· ")
    }

    var body: some View {
        let epLabel = Self.headerMetadataLabel(for: next)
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
        let fillProgress = SeriesFlowPolicy.nextEpisodeCountdownFillProgress(
            autoPlayEnabled: autoPlayEnabled,
            remainingSeconds: remainingCountdownSeconds
        )
        let hasThumb = (trimmedStillPath != nil)
        let stillURL = resolvedStillURL(rawPath: trimmedStillPath)

        HStack(alignment: .center, spacing: 20) {
            if hasThumb {
                ZStack(alignment: .bottom) {
                    CachedArtworkView(
                        url: stillURL,
                        client: client,
                        maxPixelSize: 640,
                        placeholderSymbol: "play.tv",
                        contentMode: .fill,
                        reuseAnyCachedSize: true,
                        retainDuringPlayback: true
                    )
                    .equatable()
                    .frame(width: Self.thumbnailWidth, height: Self.thumbnailHeight)

                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.55),
                            .init(color: LunaTheme.pureBlack.opacity(0.32), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(width: Self.thumbnailWidth, height: Self.thumbnailHeight)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: Self.thumbnailCornerRadius,
                        style: .continuous
                    )
                )
                .lunaTopLightEdge(cornerRadius: Self.thumbnailCornerRadius)
            }

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(epLabel)
                        .accessibilityLabel(EpisodeTitleFormatter.spoken(epLabel))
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

                HStack(spacing: 12) {
                    NextEpisodeCountdownPlayButton(
                        title: primaryLabel,
                        fillProgress: fillProgress,
                        minWidth: autoPlayEnabled ? Self.playButtonMinWidthWithCountdown : nil,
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
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .frame(width: hasThumb ? Self.cardWidth : Self.compactCardWidthWithoutThumbnail, alignment: .leading)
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

private struct NextEpisodeCountdownPlayButton: View {
    let title: String
    let fillProgress: Double
    let minWidth: CGFloat?
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            NextEpisodeCountdownPlayLabel(
                title: title,
                fillProgress: fillProgress,
                minWidth: minWidth,
                externalFocused: isFocused
            )
        }
        .lunaChromelessButton(Capsule())
        .focused($isFocused)
        .focusEffectDisabled(true)
    }
}

private struct NextEpisodeCountdownPlayLabel: View {
    @Environment(\.isFocused) private var envFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    let fillProgress: Double
    let minWidth: CGFloat?
    let externalFocused: Bool

    private var effectiveFocused: Bool {
        envFocused || externalFocused
    }

    var body: some View {
        let clampedProgress = max(0, min(1, fillProgress))
        HStack(spacing: 8) {
            Image(systemName: "play.fill")
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(effectiveFocused ? LunaTheme.hdrSafeTextPrimary : LunaTheme.primaryRestingIconColor)
            Text(title)
                .font(LunaTheme.Font.pillLabel.weight(.semibold).monospacedDigit())
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 20)
        .frame(minWidth: minWidth, minHeight: LunaTokens.Layout.compactControlH, maxHeight: LunaTokens.Layout.compactControlH)
        .background {
            ZStack(alignment: .leading) {
                if effectiveFocused {
                    Capsule().fill(LunaTheme.primaryCTAFocusedMahoganyGradient)
                } else {
                    Capsule().fill(LunaTheme.primaryCTARestingFill)
                }

                if clampedProgress > 0 {
                    GeometryReader { geo in
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        LunaTheme.toggleOnTrackFocused.opacity(0.62),
                                        LunaTheme.ctaBronzeDeep.opacity(0.46),
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * CGFloat(clampedProgress))
                            .animation(reduceMotion ? nil : .linear(duration: 1.0), value: clampedProgress)
                    }
                    .clipShape(Capsule())
                }
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    effectiveFocused ? LunaTheme.primaryCTAFocusedRimGradient : LunaTheme.primaryRestingRimGradient,
                    lineWidth: effectiveFocused ? LunaTheme.primaryCTAFocusedBorderWidth : 1.0
                )
                .allowsHitTesting(false)
        }
        .lunaFocusSurface(
            .control,
            isFocused: effectiveFocused,
            cornerRadius: LunaTokens.Radius.pill,
            accentColor: LunaTheme.champagneLight,
            prominentGlow: true
        )
    }
}

struct SeriesResumeBannerView: View {
    static let standardTopPadding: CGFloat = 64
    static let shiftedBelowStatusToastTopPadding: CGFloat = 132
    nonisolated static let softShadowOpacity: Double = 0.32
    nonisolated static let softShadowRadius: CGFloat = 18.0
    nonisolated static let innerActionFillColor = Color(red: 43.0 / 255.0, green: 34.0 / 255.0, blue: 25.0 / 255.0)

    let seconds: Double
    let focusBinding: FocusState<SeriesPromptControl?>.Binding
    let onRestart: () -> Void

    var body: some View {
        let timeText = PlayerTimelinePolicy.formatSeconds(seconds)
        HStack(spacing: 18) {
            Text("Fortsetter fra \(timeText)")
                .font(LunaTheme.Font.subtitle.monospacedDigit())
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                .lineLimit(1)

            Button(action: onRestart) {
                SeriesResumeActionPillLabel()
            }
            .lunaChromelessButton(Capsule())
            .focused(focusBinding, equals: .restartFromBeginning)
        }
        .padding(.leading, 24)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        .lunaGlassSurface(
            cornerRadius: LunaTokens.Radius.pill,
            tintColor: LunaTheme.surfacePanel,
            opaqueBaseOpacity: 0.90,
            specularOpacity: 0.025,
            borderColor: nil,
            borderGradient: LunaTheme.playerOverlayRimGradient,
            borderWidth: 1.0,
            showsShadow: false,
            clipsContent: true
        )
        .shadow(
            color: LunaTheme.pureBlack.opacity(Self.softShadowOpacity),
            radius: Self.softShadowRadius,
            x: 0,
            y: 6
        )
    }
}

private struct SeriesResumeActionPillLabel: View {
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.up")
                .font(LunaTheme.Font.badge.weight(.semibold))
                .foregroundStyle(isFocused ? LunaTheme.champagneLight : LunaTheme.sandMuted.opacity(0.76))

            Image(systemName: "arrow.counterclockwise")
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(isFocused ? LunaTheme.hdrSafeTextPrimary : LunaTheme.primaryRestingIconColor)

            Text("Start på nytt")
                .font(LunaTheme.Font.compactPillLabel.weight(.semibold))
                .foregroundStyle(isFocused ? LunaTheme.hdrSafeTextPrimary : LunaTheme.sandMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: LunaTokens.Layout.compactControlH, maxHeight: LunaTokens.Layout.compactControlH)
        .background {
            if isFocused {
                Capsule().fill(LunaTheme.primaryCTAFocusedMahoganyGradient)
            } else {
                Capsule().fill(SeriesResumeBannerView.innerActionFillColor)
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    isFocused ? LunaTheme.primaryCTAFocusedRimGradient : LunaTheme.primaryRestingRimGradient,
                    lineWidth: isFocused ? LunaTheme.primaryCTAFocusedBorderWidth : 0.9
                )
                .allowsHitTesting(false)
        }
        .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.controlScale)
        .transaction { @Sendable in $0.animation = nil }
    }
}
