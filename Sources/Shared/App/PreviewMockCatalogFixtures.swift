import Foundation

extension PreviewMockFixtures {
    private static let genreSlugsByItemId: [String: Set<String>] = [
        "movie:tmdb:693134": ["sci-fi", "action", "drama"],
        "movie:tmdb:426063": ["drama", "thriller"],
        "movie:tmdb:335984": ["sci-fi", "thriller", "drama"],
        "movie:tmdb:872585": ["drama", "thriller"],
        "movie:tmdb:539972": ["norsk", "drama", "komedie"],
        "movie:tmdb:157336": ["sci-fi", "drama", "action"],
        "movie:tmdb:27205": ["norsk", "drama", "action"],
        "movie:tmdb:301337": ["norsk", "thriller", "action"],
        "movie:tmdb:414906": ["action", "krim", "thriller"],
        "movie:tmdb:329865": ["sci-fi", "drama", "krim"],
        "movie:tmdb:438631": ["sci-fi", "action", "drama"],
        "movie:tmdb:273481": ["thriller", "krim", "action"],
        "movie:tmdb:15772": ["norsk", "komedie", "action"],
        "series:tmdb:79291": ["norsk", "drama"],
        "series:tmdb:95396": ["sci-fi", "thriller", "drama"],
        "series:tmdb:246810": ["norsk", "drama"],
        "series:tmdb:83867": ["sci-fi", "action", "thriller"],
        "series:tmdb:126308": ["drama", "action"],
        "series:tmdb:136315": ["drama", "komedie"],
        "series:tmdb:214592": ["norsk", "drama", "komedie"],
        "series:tmdb:124834": ["norsk", "drama", "komedie"],
        "series:tmdb:76331": ["drama", "komedie"],
        "series:tmdb:87108": ["drama", "thriller"],
        "series:tmdb:90228": ["sci-fi", "drama"],
        "series:tmdb:64230": ["norsk", "drama"],
    ]

    private static let searchKeywordsByItemId: [String: String] = [
        "movie:tmdb:693134": "denis villeneuve timothee chalamet zendaya arrakis",
        "movie:tmdb:438631": "denis villeneuve timothee chalamet arrakis",
        "movie:tmdb:335984": "denis villeneuve ryan gosling harrison ford",
        "movie:tmdb:329865": "denis villeneuve amy adams",
        "movie:tmdb:273481": "denis villeneuve emily blunt",
        "movie:tmdb:872585": "christopher nolan cillian murphy",
        "movie:tmdb:157336": "christopher nolan matthew mcconaughey",
        "movie:tmdb:539972": "joachim trier renate reinsve",
        "series:tmdb:246810": "hallgeir kvadsheim cecilie lynum lene drange",
        "series:tmdb:90228": "bene gesserit arrakis",
    ]

    static func matchesGenre(_ card: TvMediaCard, genreSlug: String) -> Bool {
        let normalized = genreSlug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return true }
        return genreSlugsByItemId[card.itemId]?.contains(normalized) ?? false
    }

    static func matchesSearch(_ card: TvMediaCard, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if card.title.localizedCaseInsensitiveContains(trimmed) {
            return true
        }
        if let ep = card.episodeTitle, ep.localizedCaseInsensitiveContains(trimmed) {
            return true
        }
        if let kw = searchKeywordsByItemId[card.itemId], kw.localizedCaseInsensitiveContains(trimmed) {
            return true
        }
        let hasNorwegianSpecials = trimmed.contains(where: { "æøåÆØÅ".contains($0) })
        if !hasNorwegianSpecials,
           card.title.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
            return true
        }
        return false
    }

    static let previewFeaturedPerson = TvCastMember(
        personId: 1190668,
        name: "Timothée Chalamet",
        character: "Dune: Part Two · Dune",
        profileUrl: "/preview-art/sand-poster.png"
    )

    private static let previewSearchPeople: [(member: TvCastMember, keywords: String, items: [TvMediaCard])] = {
        let duneOne = catalogMovies.first(where: { $0.itemId == "movie:tmdb:438631" }) ?? dunePartTwoCard
        let interstellar = catalogMovies.first(where: { $0.itemId == "movie:tmdb:157336" }) ?? dunePartTwoCard
        let littleWomenArchive = quickCard(
            "movie:tmdb:331482", mediaType: "movie", tmdb: 331482,
            title: "Little Women", year: 2019, art: "ochre", color: "#2d1d12",
            rating: 7.8, badges: ["4K", "Dolby Vision"], tier: "archive"
        )
        let theKingArchive = quickCard(
            "movie:tmdb:504949", mediaType: "movie", tmdb: 504949,
            title: "The King", year: 2019, art: "crimson", color: "#2a1216",
            rating: 7.3, badges: ["4K", "Atmos"], tier: "archive"
        )
        let callMeByYourName = quickCard(
            "movie:tmdb:398818", mediaType: "movie", tmdb: 398818,
            title: "Call Me by Your Name", year: 2017, art: "teal", color: "#152726",
            rating: 7.8, badges: ["4K", "HDR10"], tier: "nvme"
        )
        let homelandSeries = quickCard(
            "series:tmdb:1407", mediaType: "series", tmdb: 1407,
            title: "Homeland", year: 2011, art: "navy", color: "#141d2e",
            rating: 8.3, badges: ["4K", "Atmos"], tier: "archive"
        )
        let euphoriaSeries = quickCard(
            "series:tmdb:85552", mediaType: "series", tmdb: 85552,
            title: "Euphoria", year: 2019, art: "aubergine", color: "#22182b",
            rating: 8.3, badges: ["4K", "Dolby Vision", "Atmos"], tier: "nvme"
        )
        let siloSeries = quickCard(
            "series:tmdb:125988", mediaType: "series", tmdb: 125988,
            title: "Silo", year: 2023, art: "teal", color: "#152726",
            rating: 8.1, badges: ["4K", "Dolby Vision", "Atmos"], tier: "nvme"
        )

        return [
            (
                member: previewFeaturedPerson,
                keywords: "dune timothee chalamet paul atreides interstellar",
                items: [dunePartTwoCard, duneOne, interstellar, callMeByYourName, littleWomenArchive, theKingArchive, homelandSeries]
            ),
            (
                member: TvCastMember(
                    personId: 505710,
                    name: "Zendaya",
                    character: "Dune: Part Two · Euphoria",
                    profileUrl: "/preview-art/ochre-poster.png"
                ),
                keywords: "dune zendaya chani euphoria",
                items: [dunePartTwoCard, duneOne, euphoriaSeries]
            ),
            (
                member: TvCastMember(
                    personId: 933238,
                    name: "Rebecca Ferguson",
                    character: "Dune: Part Two · Silo",
                    profileUrl: "/preview-art/aubergine-poster.png"
                ),
                keywords: "dune rebecca ferguson jessica silo",
                items: [dunePartTwoCard, duneOne, siloSeries]
            ),
            (
                member: TvCastMember(
                    personId: 900101,
                    name: "Hallgeir Kvadsheim",
                    character: "Luksusfellen",
                    profileUrl: "/preview-art/teal-poster.png"
                ),
                keywords: "luksusfellen hallgeir kvadsheim",
                items: [luksusfellenCard]
            ),
        ]
    }()

    static func matchingPreviewPeople(for query: String) -> [TvCastMember] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        let hasNorwegianSpecials = trimmed.contains(where: { "æøåÆØÅ".contains($0) })
        return previewSearchPeople.compactMap { entry in
            if entry.member.name.localizedCaseInsensitiveContains(trimmed) || entry.keywords.localizedCaseInsensitiveContains(trimmed) {
                return entry.member
            }
            if !hasNorwegianSpecials,
               entry.member.name.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                return entry.member
            }
            return nil
        }
    }

    static func personFilmography(forRowId rowId: String, kind: String = "all") -> (name: String, items: [TvMediaCard]) {
        let cleanKind = kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerRowId = rowId.lowercased()
        let matchedEntry: (member: TvCastMember, keywords: String, items: [TvMediaCard])? = {
            if lowerRowId.hasPrefix("person:name:") {
                let targetName = String(rowId.dropFirst("person:name:".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return previewSearchPeople.first {
                    $0.member.name.caseInsensitiveCompare(targetName) == .orderedSame
                }
            }
            if lowerRowId.hasPrefix("person:"),
               let pid = Int(rowId.dropFirst("person:".count)) {
                return previewSearchPeople.first { $0.member.personId == pid }
            }
            return nil
        }()

        let entry = matchedEntry ?? previewSearchPeople[0]
        let filteredItems: [TvMediaCard]
        switch cleanKind {
        case "movie", "movies":
            filteredItems = entry.items.filter { $0.mediaType == "movie" }
        case "series", "tv":
            filteredItems = entry.items.filter { $0.mediaType == "series" }
        default:
            filteredItems = entry.items
        }
        return (entry.member.name, filteredItems)
    }

    static var genreChips: [TvGenreChip] {
        [
            TvGenreChip(slug: "norsk", label: "Norsk", icon: nil, accentColor: nil, tmdbGenreIds: nil, browsePath: "/api/tv/v2/catalog/movies?genre=norsk", catalogPath: nil),
            TvGenreChip(slug: "drama", label: "Drama", icon: nil, accentColor: nil, tmdbGenreIds: [18], browsePath: "/api/tv/v2/catalog/movies?genre=drama", catalogPath: nil),
            TvGenreChip(slug: "komedie", label: "Komedie", icon: nil, accentColor: nil, tmdbGenreIds: [35], browsePath: "/api/tv/v2/catalog/movies?genre=komedie", catalogPath: nil),
            TvGenreChip(slug: "sci-fi", label: "Sci-Fi og fantasy", icon: nil, accentColor: nil, tmdbGenreIds: [878], browsePath: "/api/tv/v2/catalog/movies?genre=sci-fi", catalogPath: nil),
            TvGenreChip(slug: "thriller", label: "Thriller og spenning", icon: nil, accentColor: nil, tmdbGenreIds: [53], browsePath: "/api/tv/v2/catalog/movies?genre=thriller", catalogPath: nil),
            TvGenreChip(slug: "action", label: "Action og eventyr", icon: nil, accentColor: nil, tmdbGenreIds: [28], browsePath: "/api/tv/v2/catalog/movies?genre=action", catalogPath: nil),
            TvGenreChip(slug: "krim", label: "Krim og mysterier", icon: nil, accentColor: nil, tmdbGenreIds: [80], browsePath: "/api/tv/v2/catalog/movies?genre=krim", catalogPath: nil),
        ]
    }


    static func libraryResponse(section: String = "local", mediaType: String = "all") -> TvLibraryResponse {
        let filterByType: ([TvMediaCard]) -> [TvMediaCard] = { cards in
            switch mediaType.lowercased() {
            case "series", "tv":
                return cards.filter { $0.mediaType == "series" }
            case "movie", "movies":
                return cards.filter { $0.mediaType == "movie" }
            default:
                return cards
            }
        }
        let localItems = section == "local" ? filterByType(libraryLocalCards) : []
        let allMonitored = seriesCards.filter { $0.isMonitoredFlag }
        let monitoredItems = section == "monitored" ? filterByType(allMonitored) : nil
        let allWatched = (catalogMovies + seriesCards).filter { $0.isCardWatched }
        let watchedItems = section == "watched" ? filterByType(allWatched) : nil
        let interstellarWatch = TvMediaCard(
            itemId: "movie:tmdb:157336",
            mediaType: "movie",
            ids: TvMediaIds(tmdb: 157336),
            title: "Interstellar",
            year: 2014,
            posterUrl: "/preview-art/navy-poster.png",
            backdropUrl: "/preview-art/navy-backdrop.png",
            dominantColor: "#141d2e",
            imdbRating: 8.7,
            inWatchlist: true,
            availability: TvAvailabilityInfo(state: "instant", tier: "archive", benefitLabel: "Klar i arkiv")
        )
        let arrivalWatch = TvMediaCard(
            itemId: "movie:tmdb:329865",
            mediaType: "movie",
            ids: TvMediaIds(tmdb: 329865),
            title: "Arrival",
            year: 2016,
            posterUrl: "/preview-art/ochre-poster.png",
            backdropUrl: "/preview-art/ochre-backdrop.png",
            dominantColor: "#2d1d12",
            imdbRating: 7.9,
            inWatchlist: true,
            availability: TvAvailabilityInfo(state: "remote", tier: "usenet", benefitLabel: "Kan hentes"),
            progress: TvWatchProgress(percent: 100, watched: true)
        )
        let shogunWatch = TvMediaCard(
            itemId: "series:tmdb:126308",
            mediaType: "series",
            ids: TvMediaIds(tmdb: 126308),
            title: "Shōgun",
            year: 2024,
            posterUrl: "/preview-art/crimson-poster.png",
            backdropUrl: "/preview-art/crimson-backdrop.png",
            dominantColor: "#2a1216",
            imdbRating: 8.6,
            inWatchlist: true,
            availability: TvAvailabilityInfo(state: "instant", tier: "nvme", benefitLabel: "Klar på NVMe"),
            hasNewEpisode: true
        )
        let watchlist = filterByType([
            dunePartTwoCard,
            luksusfellenCard,
            interstellarWatch,
            lykkelandCard,
            shogunWatch,
            arrivalWatch,
        ])

        let moviesNvmeCount = libraryLocalMovies.filter {
            $0.availability?.isLocalNvme == true || $0.availability?.isLocalSplit == true
        }.count
        let moviesArchiveCount = libraryLocalMovies.filter {
            $0.availability?.isLocalArchive == true || $0.availability?.isLocalSplit == true
        }.count
        let seriesNvmeCount = libraryLocalSeries.filter {
            $0.availability?.isLocalNvme == true || $0.availability?.isLocalSplit == true
        }.count
        let seriesArchiveCount = libraryLocalSeries.filter {
            $0.availability?.isLocalArchive == true || $0.availability?.isLocalSplit == true
        }.count
        let scopedNvme: Int
        let scopedArchive: Int
        switch mediaType.lowercased() {
        case "movie", "movies":
            scopedNvme = moviesNvmeCount
            scopedArchive = moviesArchiveCount
        case "series", "tv":
            scopedNvme = seriesNvmeCount
            scopedArchive = seriesArchiveCount
        default:
            scopedNvme = moviesNvmeCount + seriesNvmeCount
            scopedArchive = moviesArchiveCount + seriesArchiveCount
        }
        let watchedMoviesCount = allWatched.filter { $0.mediaType == "movie" }.count
        let watchedSeriesCount = allWatched.filter { $0.mediaType == "series" }.count
        return TvLibraryResponse(
            ok: true,
            section: section,
            storage: previewStorageSummary,
            counts: TvLibraryCounts(
                watchlist: 6,
                localTotal: libraryLocalCards.count,
                localMovies: libraryLocalMovies.count,
                localSeries: libraryLocalSeries.count,
                nvme: scopedNvme,
                archive: scopedArchive,
                vfs: 0,
                customLists: 0,
                customListsCount: 0,
                localMoviesNvme: moviesNvmeCount,
                localMoviesArchive: moviesArchiveCount,
                localSeriesNvme: seriesNvmeCount,
                localSeriesArchive: seriesArchiveCount,
                monitored: allMonitored.count,
                monitoredMovies: 0,
                monitoredSeries: allMonitored.count,
                watched: allWatched.count,
                watchedMovies: watchedMoviesCount,
                watchedSeries: watchedSeriesCount
            ),
            watchlist: watchlist,
            localItems: localItems,
            localHasMore: false,
            monitoredItems: monitoredItems,
            monitoredHasMore: false,
            watchedItems: watchedItems,
            watchedHasMore: false,
            customLists: []
        )
    }
}
