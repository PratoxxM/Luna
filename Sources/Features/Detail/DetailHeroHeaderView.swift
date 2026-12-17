import SwiftUI

struct DetailHeroHeaderView: View {
    let item: TvItemDetail
    let client: LunaCoreClient?
    let primaryPlayTitle: String
    var horizontalGutter: CGFloat = LunaTheme.horizontalGutter
    let focusNamespace: Namespace.ID
    var prefersDefaultPlayFocus: Bool = true
    var onHeroInteracted: (() -> Void)? = nil

    let onPlay: () -> Void
    let onToggleWatchlist: () -> Void
    var onToggleMonitor: () -> Void = {}
    var onToggleWatched: () -> Void = {}
    var onPickSource: () -> Void = {}
    var onOpenMore: () -> Void = {}

    @FocusState private var isAnyHeroButtonFocused: Bool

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

    var body: some View {
        let landscapeURL = client?.resolveArtworkURL(item.backdropUrl ?? item.cardBackdropUrl, target: .backdrop)
        let fallbackPosterURL = landscapeURL == nil ? client?.resolveArtworkURL(item.posterUrl, target: .poster2x) : nil
        let isMovie = (item.mediaType == "movie")
        let formatBadges = Array(displayedBadges.prefix(4))
        let storageText = Self.storageLabel(for: item.availability)
        let originalTitleLine = Self.distinctOriginalTitle(for: item)
        let creditsLine = item.compactCreditsLine
        let isNvmeHighlight = item.availability?.isLocalNvme == true || item.availability?.isLocalSplit == true

        VStack(alignment: .leading, spacing: isMovie ? 16 : 10) {
            DetailHeroTitleLogoView(
                logoURL: client?.resolveArtworkURL(item.logoUrl),
                fallbackTitle: item.title,
                fallbackOriginalTitle: originalTitleLine,
                client: client,
                maxWidth: isMovie ? 640 : 540,
                maxHeight: isMovie ? 150 : 112
            )

            // Single calm metadata line with amber star (watched status shown on ✓ Sett action pill)
            heroMetadataView
                .frame(maxWidth: 960, alignment: .leading)

            // Frameless warm smoked glass technical & storage pills
            if storageText != nil || !formatBadges.isEmpty {
                HStack(spacing: 10) {
                    if let storageText {
                        if isNvmeHighlight {
                            LunaSmokedBadge(
                                text: storageText,
                                dotColor: LunaTheme.champagneLight,
                                textColor: LunaTheme.champagneLight,
                                isCapsule: true,
                                horizontalPadding: 14,
                                verticalPadding: 6,
                                tracking: LunaTheme.techBadgeTracking
                            )
                        } else {
                            LunaSmokedBadge(
                                text: storageText,
                                textColor: LunaTheme.sandMuted,
                                isCapsule: true,
                                horizontalPadding: 14,
                                verticalPadding: 6,
                                tracking: LunaTheme.techBadgeTracking
                            )
                        }
                    }

                    ForEach(formatBadges, id: \.self) { badge in
                        LunaSmokedBadge(
                            text: Self.formattedBadgeLabel(badge),
                            textColor: LunaTheme.sandMuted,
                            isCapsule: true,
                            horizontalPadding: 14,
                            verticalPadding: 6,
                            tracking: LunaTheme.techBadgeTracking
                        )
                    }
                }
                .frame(maxWidth: 960, alignment: .leading)
            }

            // Word-boundary overview preview in regular editorial body styling
            if let overview = item.preferredOverview {
                Text(TvItemDetail.cleanSynopsisPreview(overview, maxCharacters: isMovie ? 205 : 145))
                    .lunaEditorialBodyStyle()
                    .lineLimit(isMovie ? 3 : 2)
                    .truncationMode(.tail)
                    .frame(maxWidth: 960, alignment: .leading)
            }

            if let creditsLine {
                Text(creditsLine)
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 960, alignment: .leading)
            }

            // Action row: Brushed champagne Primary Play + Utgave (+ Auto-hent on series) + circular icon actions
            HStack(spacing: 12) {
                LunaPillButton(
                    primaryPlayTitle,
                    systemImage: "play.fill",
                    prominence: .primary,
                    size: .regular
                ) {
                    onHeroInteracted?()
                    onPlay()
                }
                .focusEffectDisabled(true)
                .prefersDefaultFocus(prefersDefaultPlayFocus, in: focusNamespace)

                LunaPillButton(
                    "Utgave",
                    systemImage: "film.stack",
                    prominence: .glassPill
                ) {
                    onHeroInteracted?()
                    onPickSource()
                }
                .focusEffectDisabled(true)

                if !isMovie {
                    LunaPillButton(
                        "Auto-hent",
                        systemImage: item.isMonitoredFlag ? "arrow.down.circle.fill" : "arrow.down.circle",
                        isSelected: item.isMonitoredFlag,
                        prominence: .glassPill
                    ) {
                        onHeroInteracted?()
                        onToggleMonitor()
                    }
                    .focusEffectDisabled(true)
                }

                LunaIconButton(
                    systemImage: item.inWatchlist ? "bookmark.fill" : "bookmark",
                    isSelected: item.inWatchlist,
                    accessibilityLabel: item.inWatchlist ? "Fjern fra huskeliste" : "Huskeliste"
                ) {
                    onHeroInteracted?()
                    onToggleWatchlist()
                }
                .focusEffectDisabled(true)

                LunaIconButton(
                    systemImage: "checkmark",
                    isSelected: item.watched,
                    accessibilityLabel: watchedButtonAccessibilityLabel
                ) {
                    onHeroInteracted?()
                    onToggleWatched()
                }
                .focusEffectDisabled(true)

                LunaIconButton(
                    systemImage: "ellipsis",
                    isSelected: false,
                    accessibilityLabel: "Flere valg"
                ) {
                    onHeroInteracted?()
                    onOpenMore()
                }
                .focusEffectDisabled(true)
            }
            .focused($isAnyHeroButtonFocused)
            .onChange(of: isAnyHeroButtonFocused) { _, focused in
                if focused {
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
        .padding(.top, isMovie ? 120 : 144)
        .padding(.bottom, isMovie ? 64 : 12)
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
        let trailingParts = Self.detailTrailingMetadataParts(for: item)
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

    nonisolated static func detailTrailingMetadataParts(for item: TvItemDetail) -> [String] {
        if let upcomingBadge = item.nextAirDateBadge, !upcomingBadge.isEmpty {
            let formatted = LunaCopy.formatShortNorwegianDate(upcomingBadge)
            let normalizedLeading: String = {
                guard let first = formatted.first, first.isLetter else { return formatted }
                return first.lowercased() + formatted.dropFirst()
            }()
            return ["Ny episode \(normalizedLeading)"]
        }
        return []
    }

    nonisolated static func storageLabel(for availability: TvAvailabilityInfo?) -> String? {
        guard let availability else { return nil }
        if availability.state == "upcoming" { return "Kommer" }
        if availability.isLocalSplit { return LunaCopy.storageCompactSplitLabel }
        if availability.isLocalNvme { return "På NVMe" }
        if availability.isLocalArchive { return "I Arkiv" }
        return nil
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
