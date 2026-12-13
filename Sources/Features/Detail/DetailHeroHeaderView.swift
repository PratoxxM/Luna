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
        mediaType == "movie" ? 680 : 440
    }

    var body: some View {
        let landscapeURL = client?.resolveArtworkURL(item.backdropUrl ?? item.cardBackdropUrl, target: .backdrop)
        let fallbackPosterURL = landscapeURL == nil ? client?.resolveArtworkURL(item.posterUrl, target: .poster2x) : nil
        let isMovie = (item.mediaType == "movie")
        let formatBadges = Array(displayedBadges.prefix(4))
        let storageText = Self.storageLabel(for: item.availability)
        let formatParts = ([storageText].compactMap { $0 } + formatBadges)
        let originalTitleLine = Self.distinctOriginalTitle(for: item)
        let taglineText = item.tagline?.trimmingCharacters(in: .whitespacesAndNewlines)

        VStack(alignment: .leading, spacing: isMovie ? 16 : 12) {
            // Editorial New York serif hero title
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(LunaTheme.Font.heroSerif)
                    .foregroundStyle(LunaTheme.linen)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: 920, alignment: .leading)

                if let originalTitleLine {
                    Text(originalTitleLine)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 920, alignment: .leading)
                }
            }

            // Single calm metadata line with amber star + discrete inline watched status
            HStack(spacing: 0) {
                heroMetadataView

                if item.watched {
                    if !detailMetadataLine.isEmpty {
                        Text("\u{00A0}· ")
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.muted)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark")
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.linen)
                        Text("Sett")
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.moonlight)
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(maxWidth: 920, alignment: .leading)

            // Explicit storage tier + format summary line
            if !formatParts.isEmpty {
                HStack(spacing: 10) {
                    if let avail = item.availability, avail.isPhysicalLocal {
                        LunaTierDotView(availability: avail)
                    }
                    Text(formatParts.joined(separator: "\u{00A0}· "))
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: 920, alignment: .leading)
            }

            if let taglineText, !taglineText.isEmpty {
                Text(taglineText)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linen.opacity(0.88))
                    .italic()
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 920, alignment: .leading)
            }

            // Word-boundary overview preview (full overview is available under ⋯)
            if let overview = item.preferredOverview {
                Text(TvItemDetail.cleanSynopsisPreview(overview, maxCharacters: isMovie ? 195 : 130))
                    .font(LunaTheme.Font.body)
                    .foregroundStyle(LunaTheme.moonlight)
                    .lineSpacing(4)
                    .lineLimit(isMovie ? 3 : 2)
                    .truncationMode(.tail)
                    .frame(maxWidth: 920, alignment: .leading)
            }

            // Action row: Play (primary) + Utgave + compact icon controls (Følg, Huskeliste, Sett, ⋯)
            HStack(spacing: 14) {
                LunaPillButton(
                    primaryPlayTitle,
                    systemImage: "play.fill",
                    prominence: .primary,
                    size: .regular
                ) {
                    onHeroInteracted?()
                    onPlay()
                }
                .prefersDefaultFocus(prefersDefaultPlayFocus, in: focusNamespace)

                LunaPillButton(
                    "Utgave",
                    systemImage: "film.stack",
                    prominence: .glassPill
                ) {
                    onHeroInteracted?()
                    onPickSource()
                }

                if !isMovie {
                    LunaIconButton(
                        systemImage: item.isMonitoredFlag ? "bell.fill" : "bell",
                        isSelected: item.isMonitoredFlag,
                        accessibilityLabel: item.isMonitoredFlag ? "Følger serien" : "Følg serien"
                    ) {
                        onHeroInteracted?()
                        onToggleMonitor()
                    }
                }

                LunaIconButton(
                    systemImage: item.inWatchlist ? "bookmark.fill" : "bookmark",
                    isSelected: item.inWatchlist,
                    accessibilityLabel: item.inWatchlist ? "Fjern fra huskeliste" : "Legg til i huskeliste"
                ) {
                    onHeroInteracted?()
                    onToggleWatchlist()
                }

                LunaIconButton(
                    systemImage: "checkmark",
                    isSelected: item.watched,
                    accessibilityLabel: watchedButtonAccessibilityLabel
                ) {
                    onHeroInteracted?()
                    onToggleWatched()
                }

                LunaIconButton(
                    systemImage: "ellipsis",
                    accessibilityLabel: "Flere valg"
                ) {
                    onHeroInteracted?()
                    onOpenMore()
                }
            }
            .focused($isAnyHeroButtonFocused)
            .onChange(of: isAnyHeroButtonFocused) { _, focused in
                if focused {
                    onHeroInteracted?()
                }
            }
            .padding(.top, isMovie ? 10 : 6)
            .focusSection()
            .onPlayPauseCommand {
                onHeroInteracted?()
                onPlay()
            }
        }
        .padding(.top, isMovie ? 104 : 56)
        .padding(.bottom, isMovie ? 24 : 16)
        .padding(.horizontal, horizontalGutter)
        .frame(maxWidth: .infinity, minHeight: heroMinHeight, alignment: .bottomLeading)
        .background {
            GeometryReader { geo in
                ZStack(alignment: .topTrailing) {
                    LunaTheme.canvas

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
                        .frame(width: geo.size.width * 0.76, height: geo.size.height, alignment: .center)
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
                        .frame(width: geo.size.width * 0.76, height: geo.size.height)
                        .opacity(0.22)
                        .clipped()
                    }

                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.canvas, location: 0.0),
                            .init(color: LunaTheme.canvas.opacity(0.97), location: 0.34),
                            .init(color: LunaTheme.canvas.opacity(0.74), location: 0.56),
                            .init(color: LunaTheme.canvas.opacity(0.22), location: 0.80),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )

                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.canvas.opacity(0.36), location: 0.0),
                            .init(color: .clear, location: 0.22),
                            .init(color: .clear, location: 0.52),
                            .init(color: LunaTheme.canvas.opacity(0.88), location: 0.88),
                            .init(color: LunaTheme.canvas, location: 0.98),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
        }
    }

    private var watchedButtonAccessibilityLabel: String {
        if item.watched {
            return "Marker som usett"
        }
        if item.mediaType == "series", let next = item.nextUp {
            return "Marker S\(next.season)E\(next.episode) som sett"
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
                    .foregroundStyle(LunaTheme.moonlight)
            }
            if let disp = item.displayRating {
                if hasBase {
                    Text("\u{00A0}· ")
                        .foregroundStyle(LunaTheme.moonlight)
                }
                Text("★")
                    .foregroundStyle(LunaTheme.amber)
                Text(" \(LunaCopy.formatDecimal(disp.value, decimals: 1))")
                    .foregroundStyle(LunaTheme.moonlight)
            }
            if hasTrailing {
                if hasBase || hasRating {
                    Text("\u{00A0}· ")
                        .foregroundStyle(LunaTheme.moonlight)
                }
                Text(trailingParts.joined(separator: "\u{00A0}· "))
                    .foregroundStyle(LunaTheme.moonlight)
            }
        }
        .font(LunaTheme.Font.subtitle.monospacedDigit())
        .lineLimit(1)
        .truncationMode(.tail)
    }

    private var detailMetadataLine: String {
        Self.detailMetadataLine(for: item)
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
            return ["Ny episode \(LunaCopy.formatShortNorwegianDate(upcomingBadge))"]
        }
        return []
    }

    nonisolated static func detailMetadataLine(for item: TvItemDetail) -> String {
        var parts = detailLeadingMetadataParts(for: item)
        if let disp = item.displayRating {
            parts.append(LunaCopy.formatRating(disp.value, prefix: "★"))
        }
        parts.append(contentsOf: detailTrailingMetadataParts(for: item))
        return parts.joined(separator: "\u{00A0}· ")
    }

    nonisolated static func storageLabel(for availability: TvAvailabilityInfo?) -> String? {
        guard let availability else { return nil }
        if availability.state == "upcoming" { return "Kommer" }
        if availability.isLocalSplit { return LunaCopy.storageCompactSplitLabel }
        if availability.isLocalNvme { return "På NVMe" }
        if availability.isLocalArchive { return "I Arkiv" }
        return "Strømmes"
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
        var seen: Set<String> = [
            "klar i vfs",
            "på nvme",
            "i arkiv",
            "strømmes ved start",
            "starter umiddelbart",
            "kommer",
        ]
        if let upcomingBadge = item.nextAirDateBadge, !upcomingBadge.isEmpty {
            seen.insert("kommer: \(upcomingBadge.lowercased())")
        }
        var result: [String] = []
        for raw in item.badges ?? [] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
            if result.count >= 4 { break }
        }
        return result
    }
}
