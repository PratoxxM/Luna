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
    nonisolated static func resolvedHeroActionOrder(canRestart: Bool) -> [HeroActionFocus] {
        canRestart
            ? [.play, .edition, .restart, .watchlist, .watched, .more]
            : heroActionOrder
    }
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
    var onHeroInteracted: (() -> Void)? = nil

    let onPlay: () -> Void
    var onRestartFromBeginning: (() -> Void)? = nil
    let onToggleWatchlist: () -> Void
    var onToggleWatched: () -> Void = {}
    var onPickSource: () -> Void = {}
    var onOpenMore: () -> Void = {}
    var onOpenOverview: (() -> Void)? = nil

    @FocusState private var focusedHeroAction: HeroActionFocus?
    @FocusState private var isOverviewFocused: Bool
    @State private var didApplyInitialPlayFocus: Bool = false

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
        let landscapeURL = client?.resolveArtworkURL(item.backdropUrl ?? item.cardBackdropUrl, target: .backdrop)
        let fallbackPosterURL = landscapeURL == nil ? client?.resolveArtworkURL(item.posterUrl, target: .poster2x) : nil
        let isMovie = (item.mediaType == "movie")
        let formatBadges = Array(displayedBadges.prefix(4))
        let originalTitleLine = Self.distinctOriginalTitle(for: item)
        let creditsLine = item.compactCreditsLine
        let helperText = Self.iconHelperText(for: focusedHeroAction, item: item)

        VStack(alignment: .leading, spacing: isMovie ? 16 : 10) {
            DetailHeroTitleLogoView(
                logoURL: client?.resolveArtworkURL(item.logoUrl),
                fallbackTitle: item.title,
                fallbackOriginalTitle: originalTitleLine,
                client: client,
                maxWidth: isMovie ? 640 : 540,
                maxHeight: isMovie ? 150 : 112
            )

            // Single calm metadata line with champagne star
            heroMetadataView
                .frame(maxWidth: 1120, alignment: .leading)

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
                    Button {
                        onHeroInteracted?()
                        onOpenOverview()
                    } label: {
                        synopsisText
                            .padding(.horizontal, isOverviewFocused ? 12 : 0)
                            .padding(.vertical, isOverviewFocused ? 6 : 0)
                            .background {
                                if isOverviewFocused {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(LunaTheme.sidebarSelectedRestingFill.opacity(0.78))
                                }
                            }
                            .overlay {
                                if isOverviewFocused {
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
                    .focused($isOverviewFocused)
                    .prefersDefaultFocus(false, in: focusNamespace)
                    .focusSection()
                    .accessibilityLabel("Les hele handlingen")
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

            // Unified action row: Calm Primary Play + Utgave (+ Restart when in progress) + circular icon actions with reserved helper line
            let canRestart = primaryPlayProgressFraction != nil && onRestartFromBeginning != nil
            HStack(alignment: .top, spacing: 12) {
                LunaPillButton(
                    primaryPlayTitle,
                    systemImage: "play.fill",
                    prominence: .primary,
                    size: .regular,
                    progressFraction: primaryPlayProgressFraction
                ) {
                    onHeroInteracted?()
                    onPlay()
                }
                .focusEffectDisabled(true)
                .focused($focusedHeroAction, equals: .play)
                .prefersDefaultFocus(prefersDefaultPlayFocus, in: focusNamespace)

                LunaPillButton(
                    Self.editionButtonTitle(sourceCount: availableSourceCount),
                    systemImage: "film.stack",
                    prominence: .glassPill
                ) {
                    onHeroInteracted?()
                    onPickSource()
                }
                .focusEffectDisabled(true)
                .focused($focusedHeroAction, equals: .edition)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        if canRestart, let onRestartFromBeginning {
                            LunaIconButton(
                                systemImage: "arrow.counterclockwise",
                                isSelected: false,
                                externalIsFocused: focusedHeroAction == .restart,
                                diameter: Self.heroActionHeight,
                                accessibilityLabel: "Start fra begynnelsen"
                            ) {
                                onHeroInteracted?()
                                onRestartFromBeginning()
                            }
                            .focusEffectDisabled(true)
                            .focused($focusedHeroAction, equals: .restart)
                        }

                        LunaIconButton(
                            systemImage: Self.watchlistIconName(inWatchlist: item.inWatchlist),
                            isSelected: item.inWatchlist,
                            selectedIconColor: Self.watchlistSavedIconColor,
                            externalIsFocused: focusedHeroAction == .watchlist,
                            diameter: Self.heroActionHeight,
                            accessibilityLabel: item.inWatchlist ? "I huskeliste" : "Legg i huskeliste"
                        ) {
                            onHeroInteracted?()
                            onToggleWatchlist()
                        }
                        .focusEffectDisabled(true)
                        .focused($focusedHeroAction, equals: .watchlist)

                        LunaIconButton(
                            systemImage: Self.watchedIconName(watched: item.watched),
                            isSelected: item.watched,
                            externalIsFocused: focusedHeroAction == .watched,
                            diameter: Self.heroActionHeight,
                            accessibilityLabel: watchedButtonAccessibilityLabel
                        ) {
                            onHeroInteracted?()
                            onToggleWatched()
                        }
                        .focusEffectDisabled(true)
                        .focused($focusedHeroAction, equals: .watched)

                        LunaIconButton(
                            systemImage: "ellipsis",
                            isSelected: false,
                            externalIsFocused: focusedHeroAction == .more,
                            diameter: Self.heroActionHeight,
                            accessibilityLabel: "Flere valg"
                        ) {
                            onHeroInteracted?()
                            onOpenMore()
                        }
                        .focusEffectDisabled(true)
                        .focused($focusedHeroAction, equals: .more)
                    }

                    Color.clear
                        .frame(minWidth: 240, maxWidth: 260, minHeight: 28, maxHeight: 28)
                        .overlay(alignment: .leading) {
                            Text(helperText ?? " ")
                                .font(LunaTheme.Font.iconHelperLabel)
                                .foregroundStyle(LunaTheme.sandMuted)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .opacity(helperText == nil ? 0.0 : 1.0)
                                .animation(
                                    LunaFocusStyle.calmEaseOut(duration: 0.16, reduceMotion: reduceMotion),
                                    value: helperText
                                )
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: focusedHeroAction) { _, focused in
                if focused != nil {
                    onHeroInteracted?()
                }
            }
            .padding(.top, isMovie ? 12 : 8)
            .focusSection()
            .onPlayPauseCommand {
                onHeroInteracted?()
                onPlay()
            }
        }
        .padding(.top, isMovie ? 120 : 132)
        .padding(.bottom, isMovie ? 44 : 0)
        .padding(.horizontal, horizontalGutter)
        .frame(maxWidth: .infinity, minHeight: heroMinHeight, alignment: .bottomLeading)
        .defaultFocus($focusedHeroAction, prefersDefaultPlayFocus ? .play : nil, priority: .userInitiated)
        .task(id: item.itemId) {
            guard prefersDefaultPlayFocus, !didApplyInitialPlayFocus else { return }
            isOverviewFocused = false
            focusedHeroAction = .play
            for delayNs: UInt64 in [16_000_000, 48_000_000, 140_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, prefersDefaultPlayFocus, !didApplyInitialPlayFocus else { return }
                if focusedHeroAction != nil {
                    didApplyInitialPlayFocus = true
                    return
                }
                isOverviewFocused = false
                focusedHeroAction = .play
            }
            didApplyInitialPlayFocus = true
        }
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

    private var watchedButtonAccessibilityLabel: String {
        if item.watched {
            return "Marker som usett"
        }
        if item.mediaType == "series", let next = item.nextUp {
            let code = LunaCopy.formatCompactEpisodeCode(
                season: next.season,
                episode: next.episode
            ) ?? "S\(next.season)E\(next.episode)"
            return "Marker \(code) som sett"
        }
        return "Marker som sett"
    }

    @ViewBuilder
    private var heroMetadataView: some View {
        let baseParts = Self.detailLeadingMetadataParts(for: item)
        let trailingParts = Self.detailTrailingMetadataParts(
            for: item,
            episodes: episodes,
            referenceDate: referenceDate,
            timeZone: referenceTimeZone
        )
        let hasBase = !baseParts.isEmpty
        let hasRating = item.displayRating != nil
        let hasTrailing = !trailingParts.isEmpty

        HStack(spacing: 0) {
            if hasBase {
                Text(baseParts.joined(separator: "\u{00A0}· "))
                    .foregroundStyle(LunaTheme.sandMuted)
            }
            if let disp = item.displayRating {
                if hasBase {
                    Text("\u{00A0}· ")
                        .foregroundStyle(LunaTheme.sandMuted)
                }
                Text("★")
                    .foregroundStyle(LunaTheme.champagneLight)
                Text(" \(LunaCopy.formatDecimal(disp.value, decimals: 1))")
                    .foregroundStyle(LunaTheme.sandMuted)
            }
            if hasTrailing {
                if hasBase || hasRating {
                    Text("\u{00A0}· ")
                        .foregroundStyle(LunaTheme.sandMuted)
                }
                Text(trailingParts.joined(separator: "\u{00A0}· "))
                    .foregroundStyle(LunaTheme.sandMuted)
            }
        }
        .font(LunaTheme.Font.subtitle.monospacedDigit())
        .lineLimit(1)
        .truncationMode(.tail)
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
}
