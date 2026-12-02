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
    var onPickSource: () -> Void = {}
    var onOpenMore: (() -> Void)? = nil

    @FocusState private var isAnyHeroButtonFocused: Bool

    private var heroMinHeight: CGFloat {
        Self.heroMinHeight(for: item.mediaType)
    }

    nonisolated static func heroMinHeight(for mediaType: String) -> CGFloat {
        mediaType == "movie" ? 760 : 500
    }

    var body: some View {
        let landscapeURL = client?.resolveArtworkURL(item.backdropUrl ?? item.cardBackdropUrl, target: .hero4K)
        let fallbackPosterURL = landscapeURL == nil ? client?.resolveArtworkURL(item.posterUrl, target: .poster2x) : nil
        let isMovie = (item.mediaType == "movie")
        let formatBadges = Array(displayedBadges.prefix(4))
        let originalTitleLine = Self.distinctOriginalTitle(for: item)
        let ratingsLine = Self.detailRatingsLine(for: item)
        let taglineText = item.tagline?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextEpCue = Self.nextEpisodeCue(for: item)

        VStack(alignment: .leading, spacing: isMovie ? 18 : 12) {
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

            // Single calm metadata line + discrete inline watched status
            HStack(spacing: 8) {
                if !detailMetadataLine.isEmpty {
                    Text(detailMetadataLine)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.moonlight)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if item.watched {
                    if !detailMetadataLine.isEmpty {
                        Text("·")
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.muted)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark")
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.emerald)
                        Text("Sett")
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.moonlight)
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(maxWidth: 920, alignment: .leading)

            if let ratingsLine {
                Text(ratingsLine)
                    .font(LunaTheme.Font.caption.monospacedDigit())
                    .foregroundStyle(LunaTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 920, alignment: .leading)
            }

            // Single calm format summary line with subtle storage tier dot (only NVMe / archive)
            if !formatBadges.isEmpty {
                HStack(spacing: 10) {
                    if let avail = item.availability {
                        LunaTierDotView(availability: avail)
                    }
                    Text(formatBadges.joined(separator: " · "))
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

            // Overview preview (full overview is available under ⋯)
            if let overview = item.preferredOverview {
                Text(overview)
                    .font(LunaTheme.Font.body)
                    .foregroundStyle(LunaTheme.moonlight)
                    .lineSpacing(4)
                    .lineLimit(isMovie ? 3 : 2)
                    .truncationMode(.tail)
                    .frame(maxWidth: 920, alignment: .leading)
            }

            if let nextEpCue {
                Text(nextEpCue)
                    .font(LunaTheme.Font.caption.monospacedDigit())
                    .foregroundStyle(LunaTheme.moonlight)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 920, alignment: .leading)
            }

            // Action row: Play (primary) + Utgave + Huskeliste + ⋯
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

                LunaPillButton(
                    "Huskeliste",
                    systemImage: item.inWatchlist ? "bookmark.fill" : "bookmark",
                    isSelected: item.inWatchlist,
                    prominence: .glassPill
                ) {
                    onHeroInteracted?()
                    onToggleWatchlist()
                }

                LunaIconButton(
                    systemImage: "ellipsis",
                    accessibilityLabel: "Mer"
                ) {
                    onHeroInteracted?()
                    if let onOpenMore {
                        onOpenMore()
                    } else {
                        onPickSource()
                    }
                }
            }
            .focused($isAnyHeroButtonFocused)
            .onChange(of: isAnyHeroButtonFocused) { _, focused in
                if focused {
                    onHeroInteracted?()
                }
            }
            .padding(.top, isMovie ? 12 : 6)
            .focusSection()
            .onPlayPauseCommand {
                onHeroInteracted?()
                onPlay()
            }
        }
        .padding(.top, isMovie ? 136 : 64)
        .padding(.bottom, isMovie ? 30 : 18)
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

    private var detailMetadataLine: String {
        Self.detailMetadataLine(for: item)
    }

    private var displayedBadges: [String] {
        Self.displayedBadges(for: item)
    }

    nonisolated static func detailMetadataLine(for item: TvItemDetail) -> String {
        var parts: [String] = []
        if let year = item.year {
            parts.append(String(year))
        }
        if let genres = item.genres, !genres.isEmpty {
            parts.append(genres.prefix(2).joined(separator: ", "))
        }
        if let seasons = item.seasons, !seasons.isEmpty {
            let regularCount = seasons.filter { $0.seasonNumber > 0 }.count
            parts.append(LunaCopy.seasonsCount(regularCount > 0 ? regularCount : seasons.count))
        } else if let runtime = item.formattedRuntime, !runtime.isEmpty {
            parts.append(runtime)
        }
        if let disp = item.displayRating {
            parts.append(LunaCopy.formatRating(disp.value, prefix: "★"))
        }
        if let upcomingBadge = item.nextAirDateBadge, !upcomingBadge.isEmpty {
            parts.append("Ny episode \(upcomingBadge)")
        }
        return parts.joined(separator: " · ")
    }

    nonisolated static func distinctOriginalTitle(for item: TvItemDetail) -> String? {
        guard let raw = item.originalTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.caseInsensitiveCompare(item.title.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame else {
            return nil
        }
        return raw
    }

    nonisolated static func detailRatingsLine(for item: TvItemDetail) -> String? {
        var parts: [String] = []
        if let rt = item.rottenTomatoesScore, rt > 0 {
            parts.append("RT \(rt) %")
        }
        if let mc = item.metacriticScore, mc > 0 {
            parts.append("MC \(mc)")
        }
        if let votes = item.imdbVotes, votes > 0 {
            if votes >= 1_000_000 {
                parts.append("IMDb \(LunaCopy.formatDecimal(Double(votes) / 1_000_000.0, decimals: 1))M stemmer")
            } else if votes >= 1_000 {
                parts.append("IMDb \(votes / 1_000)k stemmer")
            } else {
                parts.append("IMDb \(votes) stemmer")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    nonisolated static func nextEpisodeCue(for item: TvItemDetail) -> String? {
        guard item.mediaType == "series", let nextEp = item.nextEpisode else { return nil }
        let code = "S\(nextEp.season) · E\(nextEp.episode)"
        let nonGeneric = EpisodeTitleFormatter.nonGenericEpisodeTitle(
            nextEp.title,
            seriesTitle: item.title,
            season: nextEp.season,
            episode: nextEp.episode
        )
        var parts: [String] = ["Neste episode: \(code)"]
        if let nonGeneric, !nonGeneric.isEmpty {
            parts.append(nonGeneric)
        }
        if let secs = nextEp.runtimeSeconds, secs.isFinite, secs >= 60,
           let mins = Int(exactly: (secs / 60.0).rounded()) {
            parts.append("\(mins) min")
        }
        return parts.joined(separator: " · ")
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
