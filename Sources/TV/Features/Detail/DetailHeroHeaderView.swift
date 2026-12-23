import SwiftUI

struct DetailHeroHeaderView: View {
    enum HeroActionFocus: Hashable, Sendable {
        case play
        case edition
        case restart
        case watchlist
        case watched
        case more
    }

    nonisolated static let heroActionOrder: [HeroActionFocus] = [
        .play, .edition, .watchlist, .watched, .more
    ]
    nonisolated static let heroActionHeight: CGFloat = LunaTokens.Layout.controlH
    nonisolated static let watchlistSavedIconColor: Color = LunaTheme.primaryCTARimTop
    nonisolated static let synopsisMoreAccentColor: Color = LunaTheme.pairingDigitChampagne

    nonisolated static func editionButtonTitle(sourceCount: Int?) -> String {
        guard let sourceCount, sourceCount > 1 else {
            return "Utgave"
        }
        return "Utgave\u{00A0}· \(sourceCount)"
    }

    nonisolated static func formattedSynopsisAttributedText(
        previewText: String,
        isTruncated: Bool,
        canOpenOverview: Bool
    ) -> AttributedString {
        var result = AttributedString(previewText)
        if isTruncated && canOpenOverview {
            var more = AttributedString(" Mer")
            more.foregroundColor = synopsisMoreAccentColor
            result.append(more)
        }
        return result
    }

    nonisolated static func synopsisMaxCharacters(isMovie: Bool) -> Int {
        isMovie ? 192 : 128
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let item: TvItemDetail
    let client: LunaCoreClient?
    let primaryPlayTitle: String
    var episodes: [TvEpisodeCard] = []
    var primaryPlayProgressFraction: Double? = nil
    var availableSourceCount: Int? = nil
    var referenceDate: Date? = nil
    var referenceTimeZone: TimeZone? = nil
    var horizontalGutter: CGFloat = LunaTheme.horizontalGutter
    let focusNamespace: Namespace.ID
    var prefersDefaultPlayFocus: Bool = true
    var focusPlayNonce: Int = 0
    var onHeroInteracted: (() -> Void)? = nil

    let onPlay: () -> Void
    var onRestartFromBeginning: (() -> Void)? = nil
    let onToggleWatchlist: () -> Void
    var onToggleWatched: () -> Void = {}
    var onPickSource: () -> Void = {}
    var onOpenMore: () -> Void = {}
    var onOpenOverview: (() -> Void)? = nil

    @State private var backdropURLMemo = ArtworkURLMemoBox()
    @State private var fallbackPosterURLMemo = ArtworkURLMemoBox()
    @State private var logoURLMemo = ArtworkURLMemoBox()
    @State private var overviewFocusResetBox = OverviewFocusResetBox()

    private var heroMinHeight: CGFloat {
        Self.heroMinHeight(for: item.mediaType)
    }

    nonisolated static func heroMinHeight(for mediaType: String) -> CGFloat {
        mediaType == "movie" ? 1080 : 648
    }

    nonisolated static func heroBackdropHeight(for mediaType: String, contentHeight: CGFloat) -> CGFloat {
        mediaType == "movie" ? contentHeight : max(contentHeight + 152, 800)
    }

    nonisolated static func formattedBadgeLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.caseInsensitiveCompare("4K") == .orderedSame {
            return "4K UHD"
        }
        return trimmed
    }

    nonisolated static func isAccentFormatBadge(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.contains("dolby vision")
            || lower == "dv"
            || lower.hasPrefix("dv ")
            || lower == "dovi"
            || lower.contains("hdr")
    }

    nonisolated static func watchlistIconName(inWatchlist: Bool) -> String {
        inWatchlist ? "bookmark.fill" : "bookmark"
    }

    nonisolated static func watchedIconName(watched: Bool) -> String {
        watched ? "eye.fill" : "eye"
    }

    nonisolated static func iconHelperText(
        for focusedAction: HeroActionFocus?,
        item: TvItemDetail
    ) -> String? {
        switch focusedAction {
        case .restart:
            return "Start fra begynnelsen"
        case .watchlist:
            return item.inWatchlist ? "I huskeliste" : "Legg i huskeliste"
        case .watched:
            return item.watched ? "Marker som usett" : "Marker som sett"
        case .more:
            return "Flere valg"
        case .play, .edition, .none:
            return nil
        }
    }

    var body: some View {
        let landscapeURL = backdropURLMemo.resolve(
            path: item.backdropUrl ?? item.cardBackdropUrl,
            client: client,
            target: .backdrop
        )
        let fallbackPosterURL = landscapeURL == nil
            ? fallbackPosterURLMemo.resolve(path: item.posterUrl, client: client, target: .poster2x)
            : nil
        let logoURL = logoURLMemo.resolve(path: item.logoUrl, client: client, target: .preserve)
        let isMovie = (item.mediaType == "movie")
        let formatBadges = Array(displayedBadges.prefix(4))
        let originalTitleLine = Self.distinctOriginalTitle(for: item)
        // A series hero shares the screen with its episodes; the overview sheet still lists the credits.
        let creditsLine = isMovie ? item.compactCreditsLine : nil

        VStack(alignment: .leading, spacing: isMovie ? 16 : 12) {
            DetailHeroTitleLogoView(
                logoURL: logoURL,
                fallbackTitle: item.title,
                fallbackOriginalTitle: originalTitleLine,
                client: client,
                maxWidth: isMovie ? 640 : 540,
                maxHeight: isMovie ? 150 : 112
            )

            // What the title is; time and status sit in `heroStatusLine` above the buttons
            heroMetadataView
                .frame(maxWidth: 1360, alignment: .leading)

            // Sleek, frameless 6 pt cinema format micro-rectangles
            if !formatBadges.isEmpty {
                HStack(spacing: 10) {
                    ForEach(formatBadges, id: \.self) { badge in
                        LunaSmokedBadge(
                            text: Self.formattedBadgeLabel(badge),
                            textColor: Self.isAccentFormatBadge(badge) ? LunaTheme.champagneLight : LunaTheme.sandMuted,
                            cornerRadius: LunaTheme.cinemaTagRadius,
                            isCapsule: false,
                            isUppercase: true,
                            horizontalPadding: 10,
                            verticalPadding: 4,
                            tracking: LunaTheme.techBadgeTracking
                        )
                    }
                }
                .padding(.vertical, 3)
                .frame(maxWidth: 960, alignment: .leading)
            }

            // Word-boundary overview preview in regular editorial body styling (clickable when truncated)
            if let overview = item.preferredOverview {
                let preview = TvItemDetail.synopsisPreviewResult(
                    overview,
                    maxCharacters: Self.synopsisMaxCharacters(isMovie: isMovie)
                )
                let synopsisText = Text(
                    Self.formattedSynopsisAttributedText(
                        previewText: preview.text,
                        isTruncated: preview.isTruncated,
                        canOpenOverview: onOpenOverview != nil
                    )
                )
                .lunaEditorialBodyStyle()
                .lineLimit(isMovie ? 3 : 2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 960, alignment: .leading)

                if preview.isTruncated, let onOpenOverview {
                    DetailSynopsisExpandButtonView(
                        attributedText: Self.formattedSynopsisAttributedText(
                            previewText: preview.text,
                            isTruncated: preview.isTruncated,
                            canOpenOverview: true
                        ),
                        isMovie: isMovie,
                        focusNamespace: focusNamespace,
                        resetBox: overviewFocusResetBox,
                        onAction: {
                            onHeroInteracted?()
                            onOpenOverview()
                        }
                    )
                } else {
                    synopsisText
                }
            }

            if let creditsLine {
                Text(creditsLine)
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 960, alignment: .leading)
            }

            heroStatusLine
                .padding(.top, isMovie ? 8 : 4)

            DetailHeroActionsRow(
                item: item,
                primaryPlayTitle: primaryPlayTitle,
                primaryPlayProgressFraction: primaryPlayProgressFraction,
                availableSourceCount: availableSourceCount,
                focusNamespace: focusNamespace,
                prefersDefaultPlayFocus: prefersDefaultPlayFocus,
                focusPlayNonce: focusPlayNonce,
                onClearOverviewFocus: {
                    overviewFocusResetBox.clearIfFocused?()
                },
                onHeroInteracted: onHeroInteracted,
                onPlay: onPlay,
                onRestartFromBeginning: onRestartFromBeginning,
                onToggleWatchlist: onToggleWatchlist,
                onToggleWatched: onToggleWatched,
                onPickSource: onPickSource,
                onOpenMore: onOpenMore
            )
            .padding(.top, isMovie ? 4 : 2)
        }
        .padding(.top, isMovie ? 120 : 132)
        .padding(.bottom, isMovie ? 44 : 0)
        .padding(.horizontal, horizontalGutter)
        .frame(maxWidth: .infinity, minHeight: heroMinHeight, alignment: .bottomLeading)
        .background(alignment: .top) {
            GeometryReader { geo in
                let backdropHeight = Self.heroBackdropHeight(for: item.mediaType, contentHeight: geo.size.height)
                ZStack(alignment: .top) {
                    LunaTheme.espressoBase

                    if let landscapeURL {
                        CachedArtworkView(
                            url: landscapeURL,
                            client: client,
                            maxPixelSize: ArtworkDecodeTargets.detailHeroMaxPixelSize,
                            blurHash: item.blurHash,
                            dominantColor: item.dominantColor,
                            placeholderSymbol: "film.stack",
                            contentMode: .fill,
                            progressiveFallback: true
                        )
                        .equatable()
                        .frame(width: geo.size.width, height: backdropHeight, alignment: .center)
                        .clipped()
                    } else if let fallbackPosterURL {
                        CachedArtworkView(
                            url: fallbackPosterURL,
                            client: client,
                            maxPixelSize: 1280,
                            blurHash: item.blurHash,
                            dominantColor: item.dominantColor,
                            placeholderSymbol: "film.stack",
                            contentMode: .fill
                        )
                        .equatable()
                        .frame(width: geo.size.width * 0.76, height: backdropHeight)
                        .opacity(0.22)
                        .clipped()
                    }

                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.espressoBase, location: 0.0),
                            .init(color: LunaTheme.espressoBase.opacity(0.90), location: 0.22),
                            .init(color: LunaTheme.espressoBase.opacity(0.56), location: 0.44),
                            .init(color: LunaTheme.espressoBase.opacity(0.18), location: 0.66),
                            .init(color: .clear, location: 0.84),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )

                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.espressoBase.opacity(0.34), location: 0.0),
                            .init(color: .clear, location: 0.18),
                            .init(color: .clear, location: 0.44),
                            .init(color: LunaTheme.espressoBase.opacity(0.68), location: 0.70),
                            .init(color: LunaTheme.espressoBase.opacity(0.92), location: 0.88),
                            .init(color: LunaTheme.espressoBase, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(width: geo.size.width, height: backdropHeight, alignment: .top)
                .clipped()
            }
            .allowsHitTesting(false)
        }
    }

    private var displayedBadges: [String] {
        Self.displayedBadges(for: item)
    }

    nonisolated static func detailLeadingMetadataParts(for item: TvItemDetail) -> [String] {
        var parts: [String] = []
        if let year = item.year {
            parts.append(String(year))
        }
        if let genres = item.genres, !genres.isEmpty {
            let localized = LunaCopy.localizedGenres(genres)
            if !localized.isEmpty {
                parts.append(localized.prefix(2).joined(separator: ", "))
            }
        }
        if let seasons = item.seasons, !seasons.isEmpty {
            let regularCount = seasons.filter { $0.seasonNumber > 0 }.count
            parts.append(LunaCopy.seasonsCount(regularCount > 0 ? regularCount : seasons.count))
        } else if let runtime = item.formattedRuntime, !runtime.isEmpty {
            parts.append(runtime)
        }
        return parts
    }

    nonisolated static func detailTrailingMetadataParts(
        for item: TvItemDetail,
        episodes: [TvEpisodeCard] = [],
        referenceDate: Date? = nil,
        timeZone: TimeZone? = nil
    ) -> [String] {
        var parts: [String] = []
        if let info = TvItemDetail.activeProgressRemainingAndEndTime(
            item: item,
            episodes: episodes,
            referenceDate: referenceDate ?? Date(),
            timeZone: timeZone ?? .current
        ) {
            parts.append(info.remainingLabel)
            if referenceDate != nil {
                parts.append(info.endTimeLabel)
            }
        } else if let endTime = unstartedMovieEndTime(for: item, referenceDate: referenceDate, timeZone: timeZone) {
            parts.append(endTime)
        }
        if let upcomingBadge = item.nextAirDateBadge, !upcomingBadge.isEmpty {
            let formatted = LunaCopy.formatShortNorwegianDate(upcomingBadge)
            let normalizedLeading: String = {
                guard let first = formatted.first, first.isLetter else { return formatted }
                return first.lowercased() + formatted.dropFirst()
            }()
            parts.append("Ny episode \(normalizedLeading)")
        }
        return parts
    }

    /// "Slutter …" for a playable movie that has not been started. The caller owns the clock.
    nonisolated static func unstartedMovieEndTime(
        for item: TvItemDetail,
        referenceDate: Date?,
        timeZone: TimeZone?
    ) -> String? {
        guard item.mediaType == "movie",
              item.availability?.state.lowercased() != "upcoming",
              let referenceDate,
              let runtime = item.runtimeSeconds, runtime.isFinite, runtime >= 60 else {
            return nil
        }
        return PlayerTimelinePolicy.formatFinishTimeText(
            remainingSeconds: runtime,
            now: referenceDate,
            timeZone: timeZone ?? .current
        )
    }

    nonisolated static func distinctOriginalTitle(for item: TvItemDetail) -> String? {
        guard let raw = item.originalTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.caseInsensitiveCompare(item.title.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame else {
            return nil
        }
        return raw
    }

    nonisolated static func displayedBadges(for item: TvItemDetail) -> [String] {
        let rawList = item.badges ?? []
        let hdrRankFor: (String) -> Int = { lower in
            if lower == "dolby vision" || lower == "dv" || lower == "dovi" || lower.hasPrefix("dolby vision ") || lower.hasPrefix("dv ") {
                return 3
            }
            if lower == "hdr10+" || lower == "hdr10plus" || lower == "hdr10p" {
                return 2
            }
            if lower == "hdr10" || lower == "hdr" {
                return 1
            }
            return 0
        }
        let highestHdrRank = rawList.reduce(0) { best, raw in
            max(best, hdrRankFor(raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()))
        }

        var seen: Set<String> = [
            "klar i vfs",
            "på nvme",
            "i arkiv",
            "strømmes",
            "strømmes ved start",
            "starter umiddelbart",
            "kommer",
        ]
        if let upcomingBadge = item.nextAirDateBadge, !upcomingBadge.isEmpty {
            seen.insert("kommer: \(upcomingBadge.lowercased())")
        }
        var result: [String] = []
        var emittedHdr = false
        for raw in rawList {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            let rank = hdrRankFor(lower)
            if rank > 0 {
                if rank < highestHdrRank || emittedHdr { continue }
                emittedHdr = true
            }
            guard !trimmed.isEmpty, seen.insert(lower).inserted else { continue }
            result.append(trimmed)
            if result.count >= 4 { break }
        }
        return result
    }

    private var heroMetadataView: some View {
        let baseParts = Self.detailLeadingMetadataParts(for: item)
        return HStack(spacing: 0) {
            if !baseParts.isEmpty {
                Text(baseParts.joined(separator: "\u{00A0}· "))
            }
            if let disp = item.displayRating {
                if !baseParts.isEmpty {
                    Text("\u{00A0}· ")
                }
                Text("★")
                    .foregroundStyle(LunaTheme.champagneLight)
                Text(" \(LunaCopy.formatDecimal(disp.value, decimals: 1))")
            }
        }
        .font(LunaTheme.Font.subtitle.monospacedDigit())
        .foregroundStyle(LunaTheme.sandMuted)
        .lineLimit(1)
        .truncationMode(.tail)
    }

    /// Time left, end time and next episode: what decides whether to press play, so it sits by the buttons.
    @ViewBuilder
    private var heroStatusLine: some View {
        let parts = Self.detailTrailingMetadataParts(
            for: item,
            episodes: episodes,
            referenceDate: referenceDate,
            timeZone: referenceTimeZone
        )
        if !parts.isEmpty {
            Text(parts.joined(separator: "\u{00A0}· "))
                .font(LunaTheme.Font.subtitle.monospacedDigit())
                .foregroundStyle(LunaTheme.linenPrimary.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 960, alignment: .leading)
        }
    }
}

@MainActor
private final class OverviewFocusResetBox {
    var clearIfFocused: (@MainActor () -> Void)?
}

private struct DetailSynopsisExpandButtonView: View {
    let attributedText: AttributedString
    let isMovie: Bool
    let focusNamespace: Namespace.ID
    let resetBox: OverviewFocusResetBox
    let onAction: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onAction) {
            Text(attributedText)
                .lunaEditorialBodyStyle()
                .lineLimit(isMovie ? 3 : 2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 960, alignment: .leading)
                .padding(.horizontal, isFocused ? 12 : 0)
                .padding(.vertical, isFocused ? 6 : 0)
                .background {
                    if isFocused {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LunaTheme.sidebarSelectedRestingFill.opacity(0.78))
                    }
                }
                .overlay {
                    if isFocused {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                LunaTheme.specularFocusRimGradient,
                                lineWidth: LunaTheme.controlFocusedBorderWidth
                            )
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .lunaChromelessButton(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .focused($isFocused)
        .prefersDefaultFocus(false, in: focusNamespace)
        .focusSection()
        .accessibilityLabel("Les hele handlingen")
        .onAppear {
            resetBox.clearIfFocused = {
                if isFocused {
                    isFocused = false
                }
            }
        }
        .onDisappear {
            resetBox.clearIfFocused = nil
        }
    }
}
