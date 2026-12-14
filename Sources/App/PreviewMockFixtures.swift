import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Deterministic offline Lampelys catalog, library, 28-season detail, and playback fixtures
/// used exclusively when `--preview-screen` is passed at launch.
enum PreviewMockFixtures {
    static let previewHost = "preview.luna.invalid"
    static let previewBaseURL = URL(string: "https://\(previewHost)")!
    static let previewRoomName = "Stua"
    static let previewHardwareProfile = HardwareProfilePreset.hdr10512.rawValue

    static func makeClient() -> LunaCoreClient {
        PreviewMockURLProtocol.installIfNeeded()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PreviewMockURLProtocol.self]
        let session = URLSession(configuration: config)
        return LunaCoreClient(
            baseURL: previewBaseURL,
            deviceID: "luna-preview-appletv",
            deviceToken: "preview-device-token",
            allowSelfSignedLanTLS: true,
            appVersion: "4.4.1",
            osVersion: "tvOS 26.0",
            session: session,
            imageSession: session,
            externalImageSession: session
        )
    }

    static func prewarmHomeCache() {
        guard let raw = try? LunaCoreClient.encodeJSON(homeResponse) else { return }
        DiskSWRStore.saveHomeInBackground(
            rawPayloadData: raw,
            etag: "\"preview-home-v2\"",
            serverHost: previewHost,
            roomName: previewRoomName,
            hardwareProfile: previewHardwareProfile,
            decodedPayload: homeResponse
        )
    }

    // MARK: - Media Cards

    private static let lykkelandCard = TvMediaCard(
        itemId: "series:tmdb:79291",
        mediaType: "series",
        ids: TvMediaIds(tmdb: 79291, imdb: "tt8177564"),
        title: "Lykkeland",
        year: 2018,
        posterUrl: "/preview-art/ochre-poster.png",
        backdropUrl: "/preview-art/ochre-backdrop.png",
        cardBackdropUrl: "/preview-art/ochre-backdrop.png",
        dominantColor: "#2d1d12",
        imdbRating: 8.1,
        badges: ["4K", "Dolby Vision", "Atmos"],
        inWatchlist: true,
        episodeCode: "S04E06",
        episodeTitle: "Søndagsbarn",
        origin: "phone",
        originLabel: "Fra iPhone",
        directPlayTarget: TvDirectPlayTarget(
            itemId: "episode:tmdb:79291:s4:e6",
            mediaType: "episode",
            tmdbId: 79291,
            season: 4,
            episode: 6,
            startPositionSeconds: 1390,
            mode: "resume"
        ),
        nextUp: TvNextUpPointer(season: 4, episode: 6),
        availability: TvAvailabilityInfo(state: "instant", tier: "nvme", benefitLabel: "Starter umiddelbart"),
        progress: TvWatchProgress(positionSeconds: 1390, durationSeconds: 3120, percent: 44.5, season: 4, episode: 6, watched: false),
        fileSizeBytes: 42_000_000_000,
        formatLabel: "4K DV"
    )

    static let dunePartTwoCard = TvMediaCard(
        itemId: "movie:tmdb:693134",
        mediaType: "movie",
        ids: TvMediaIds(tmdb: 693134, imdb: "tt15239678"),
        title: "Dune: Part Two",
        year: 2024,
        posterUrl: "/preview-art/sand-poster.png",
        backdropUrl: "/preview-art/sand-backdrop.png",
        cardBackdropUrl: "/preview-art/sand-backdrop.png",
        dominantColor: "#2a1c10",
        imdbRating: 8.5,
        badges: ["4K", "HDR10+", "TrueHD Atmos"],
        inWatchlist: true,
        contextSubtitle: "1 t 12 min igjen",
        directPlayTarget: TvDirectPlayTarget(
            itemId: "movie:tmdb:693134",
            mediaType: "movie",
            tmdbId: 693134,
            startPositionSeconds: 5640,
            mode: "resume"
        ),
        availability: TvAvailabilityInfo(state: "instant", tier: "nvme", benefitLabel: "Starter umiddelbart"),
        progress: TvWatchProgress(positionSeconds: 5640, durationSeconds: 9960, percent: 56.6, watched: false),
        fileSizeBytes: 54_000_000_000,
        formatLabel: "4K HDR"
    )

    private static let severanceCard = TvMediaCard(
        itemId: "series:tmdb:95396",
        mediaType: "series",
        ids: TvMediaIds(tmdb: 95396, imdb: "tt11280740"),
        title: "Severance",
        year: 2022,
        posterUrl: "/preview-art/navy-poster.png",
        backdropUrl: "/preview-art/navy-backdrop.png",
        cardBackdropUrl: "/preview-art/navy-backdrop.png",
        dominantColor: "#141d2e",
        imdbRating: 8.7,
        badges: ["4K", "Dolby Vision", "Atmos"],
        inWatchlist: true,
        episodeCode: "S02E04",
        episodeTitle: "Woe's Hollow",
        origin: "tonight",
        originLabel: "I kveld",
        directPlayTarget: TvDirectPlayTarget(
            itemId: "episode:tmdb:95396:s2:e4",
            mediaType: "episode",
            tmdbId: 95396,
            season: 2,
            episode: 4,
            startPositionSeconds: 1122,
            mode: "resume"
        ),
        nextUp: TvNextUpPointer(season: 2, episode: 4),
        availability: TvAvailabilityInfo(state: "instant", tier: "nvme", benefitLabel: "Starter umiddelbart"),
        progress: TvWatchProgress(positionSeconds: 1122, durationSeconds: 3180, percent: 35.3, season: 2, episode: 4, watched: false),
        fileSizeBytes: 48_000_000_000,
        formatLabel: "4K DV"
    )

    private static let luksusfellenCard = TvMediaCard(
        itemId: "series:tmdb:246810",
        mediaType: "series",
        ids: TvMediaIds(tmdb: 246810, imdb: "tt1298765"),
        title: "Luksusfellen",
        year: 2008,
        posterUrl: "/preview-art/teal-poster.png",
        backdropUrl: "/preview-art/teal-backdrop.png",
        cardBackdropUrl: "/preview-art/teal-backdrop.png",
        dominantColor: "#152726",
        imdbRating: 7.8,
        badges: ["4K", "Dolby Vision", "HDR10+", "Atmos"],
        inWatchlist: false,
        episodeCode: "S28E01",
        nextUp: TvNextUpPointer(season: 28, episode: 1),
        availability: TvAvailabilityInfo(state: "instant", tier: "ssd_archive", benefitLabel: "Starter umiddelbart"),
        fileSizeBytes: 36_000_000_000,
        formatLabel: "4K HDR"
    )

    private static func quickCard(
        _ itemId: String,
        mediaType: String,
        tmdb: Int,
        imdb: String? = nil,
        title: String,
        year: Int,
        art: String,
        color: String,
        rating: Double,
        badges: [String],
        tier: String,
        watched: Bool? = nil,
        monitored: Bool? = nil,
        fileSizeBytes: Int64? = nil,
        formatLabel: String? = nil,
        hasNewEpisode: Bool? = nil
    ) -> TvMediaCard {
        TvMediaCard(
            itemId: itemId,
            mediaType: mediaType,
            ids: TvMediaIds(tmdb: tmdb, imdb: imdb),
            title: title,
            year: year,
            posterUrl: "/preview-art/\(art)-poster.png",
            backdropUrl: "/preview-art/\(art)-backdrop.png",
            dominantColor: color,
            imdbRating: rating,
            badges: badges,
            availability: TvAvailabilityInfo(state: "instant", tier: tier),
            progress: watched == true ? TvWatchProgress(percent: 100, watched: true) : nil,
            isMonitored: monitored,
            fileSizeBytes: fileSizeBytes,
            formatLabel: formatLabel,
            hasNewEpisode: hasNewEpisode
        )
    }

    static let catalogMovies: [TvMediaCard] = [
        dunePartTwoCard,
        quickCard("movie:tmdb:426063", mediaType: "movie", tmdb: 426063, imdb: "tt5040012", title: "Nosferatu", year: 2024, art: "aubergine", color: "#22182b", rating: 7.7, badges: ["4K", "HDR10+"], tier: "nvme", fileSizeBytes: 44_000_000_000, formatLabel: "4K DV"),
        quickCard("movie:tmdb:335984", mediaType: "movie", tmdb: 335984, imdb: "tt1856101", title: "Blade Runner 2049", year: 2017, art: "teal", color: "#152726", rating: 8.0, badges: ["4K", "Atmos"], tier: "archive", watched: true, fileSizeBytes: 61_000_000_000, formatLabel: "4K DV"),
        quickCard("movie:tmdb:872585", mediaType: "movie", tmdb: 872585, imdb: "tt15398776", title: "Oppenheimer", year: 2023, art: "ochre", color: "#2a1c10", rating: 8.3, badges: ["4K", "HDR10"], tier: "nvme", watched: true, fileSizeBytes: 52_000_000_000, formatLabel: "4K HDR"),
        quickCard("movie:tmdb:539972", mediaType: "movie", tmdb: 539972, imdb: "tt1160419", title: "Verdens verste menneske", year: 2021, art: "crimson", color: "#2a1216", rating: 7.8, badges: ["4K", "Norsk"], tier: "archive", fileSizeBytes: 38_000_000_000, formatLabel: "4K HDR"),
        quickCard("movie:tmdb:157336", mediaType: "movie", tmdb: 157336, imdb: "tt0816692", title: "Interstellar", year: 2014, art: "navy", color: "#141d2e", rating: 8.7, badges: ["4K", "HDR10"], tier: "nvme", fileSizeBytes: 50_000_000_000, formatLabel: "4K DV"),
        quickCard("movie:tmdb:27205", mediaType: "movie", tmdb: 27205, title: "Kon-Tiki", year: 2012, art: "sand", color: "#2d1d12", rating: 7.2, badges: ["4K", "Norsk"], tier: "archive", fileSizeBytes: 34_000_000_000, formatLabel: "4K HDR"),
        quickCard("movie:tmdb:301337", mediaType: "movie", tmdb: 301337, title: "Bølgen", year: 2015, art: "teal", color: "#152726", rating: 6.7, badges: ["4K", "Atmos"], tier: "nvme", fileSizeBytes: 41_000_000_000, formatLabel: "4K DV"),
        quickCard("movie:tmdb:414906", mediaType: "movie", tmdb: 414906, title: "The Batman", year: 2022, art: "aubergine", color: "#22182b", rating: 7.8, badges: ["4K", "Dolby Vision"], tier: "archive"),
        quickCard("movie:tmdb:329865", mediaType: "movie", tmdb: 329865, title: "Arrival", year: 2016, art: "navy", color: "#141d2e", rating: 7.9, badges: ["4K", "Atmos"], tier: "nvme"),
        quickCard("movie:tmdb:438631", mediaType: "movie", tmdb: 438631, title: "Dune", year: 2021, art: "navy", color: "#141d2e", rating: 8.0, badges: ["4K", "HDR10+", "Atmos"], tier: "nvme"),
        quickCard("movie:tmdb:273481", mediaType: "movie", tmdb: 273481, title: "Sicario", year: 2015, art: "ochre", color: "#2d1d12", rating: 7.7, badges: ["4K", "Atmos"], tier: "nvme"),
        quickCard("movie:tmdb:15772", mediaType: "movie", tmdb: 15772, title: "Flåklypa Grand Prix", year: 1975, art: "sand", color: "#2a1c10", rating: 8.4, badges: ["4K", "Norsk"], tier: "archive"),
    ]

    static let seriesCards: [TvMediaCard] = [
        lykkelandCard,
        severanceCard,
        luksusfellenCard,
        quickCard("series:tmdb:83867", mediaType: "series", tmdb: 83867, imdb: "tt9253284", title: "Andor", year: 2022, art: "teal", color: "#152726", rating: 8.4, badges: ["4K", "Dolby Vision"], tier: "nvme", monitored: true, fileSizeBytes: 88_000_000_000, formatLabel: "4K DV"),
        quickCard("series:tmdb:126308", mediaType: "series", tmdb: 126308, title: "Shōgun", year: 2024, art: "crimson", color: "#2a1216", rating: 8.6, badges: ["4K", "Atmos"], tier: "usenet", monitored: true, hasNewEpisode: true),
        quickCard("series:tmdb:136315", mediaType: "series", tmdb: 136315, title: "The Bear", year: 2022, art: "ochre", color: "#2d1d12", rating: 8.5, badges: ["4K", "HDR10+"], tier: "archive", watched: true, fileSizeBytes: 56_000_000_000, formatLabel: "4K HDR10+"),
        quickCard("series:tmdb:214592", mediaType: "series", tmdb: 214592, title: "Makta", year: 2023, art: "sand", color: "#2d1d12", rating: 8.3, badges: ["4K", "Norsk"], tier: "nvme", fileSizeBytes: 44_000_000_000, formatLabel: "4K HDR"),
        quickCard("series:tmdb:124834", mediaType: "series", tmdb: 124834, title: "Pørni", year: 2021, art: "crimson", color: "#2a1216", rating: 8.1, badges: ["4K", "Norsk"], tier: "nvme"),
        quickCard("series:tmdb:76331", mediaType: "series", tmdb: 76331, title: "Succession", year: 2018, art: "navy", color: "#141d2e", rating: 8.8, badges: ["4K", "Dolby Vision", "Atmos"], tier: "nvme", monitored: true),
        quickCard("series:tmdb:87108", mediaType: "series", tmdb: 87108, title: "Chernobyl", year: 2019, art: "aubergine", color: "#22182b", rating: 9.3, badges: ["4K", "HDR10", "Atmos"], tier: "archive", watched: true),
        quickCard("series:tmdb:90228", mediaType: "series", tmdb: 90228, title: "Dune: Prophecy", year: 2024, art: "aubergine", color: "#22182b", rating: 7.4, badges: ["4K", "Dolby Vision"], tier: "usenet", monitored: true, hasNewEpisode: true),
        quickCard("series:tmdb:64230", mediaType: "series", tmdb: 64230, title: "Skam", year: 2015, art: "crimson", color: "#2a1216", rating: 8.6, badges: ["4K", "Norsk"], tier: "archive"),
    ]

    private static let libraryLocalMovies: [TvMediaCard] = Array(catalogMovies.prefix(8))
    private static let libraryLocalSeries: [TvMediaCard] = Array(seriesCards.filter { $0.availability?.isPhysicalLocal == true }.prefix(6))
    private static let libraryLocalCards: [TvMediaCard] = libraryLocalMovies + libraryLocalSeries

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

    static var homeResponse: TvHomeResponse {
        let upcomingCards: [TvMediaCard] = [
            TvMediaCard(
                itemId: "series:tmdb:95396",
                mediaType: "series",
                ids: TvMediaIds(tmdb: 95396, imdb: "tt11280740"),
                title: "Severance",
                year: 2022,
                backdropUrl: "/preview-art/navy-backdrop.png",
                dominantColor: "#16243a",
                daysUntil: 1,
                episodeCode: "S02E05",
                episodeTitle: "Trojan's Horse",
                airDateBadge: "I morgen · S02E05",
                nextUp: TvNextUpPointer(season: 2, episode: 5),
                availability: TvAvailabilityInfo(state: "upcoming", tier: "usenet", benefitLabel: "Kommer")
            ),
            TvMediaCard(
                itemId: "series:tmdb:83867",
                mediaType: "series",
                ids: TvMediaIds(tmdb: 83867, imdb: "tt9253284"),
                title: "Andor",
                year: 2022,
                backdropUrl: "/preview-art/teal-backdrop.png",
                dominantColor: "#152726",
                daysUntil: 3,
                episodeCode: "S02E04",
                episodeTitle: "Ever Been to Ghorman?",
                airDateBadge: "På torsdag · S02E04",
                nextUp: TvNextUpPointer(season: 2, episode: 4),
                availability: TvAvailabilityInfo(state: "upcoming", tier: "usenet", benefitLabel: "Kommer")
            ),
            TvMediaCard(
                itemId: "series:tmdb:126308",
                mediaType: "series",
                ids: TvMediaIds(tmdb: 126308),
                title: "Shōgun",
                year: 2024,
                backdropUrl: "/preview-art/crimson-backdrop.png",
                dominantColor: "#2a1216",
                daysUntil: 6,
                episodeCode: "S02E01",
                episodeTitle: "Episode 1",
                airDateBadge: "På søndag · S02E01",
                nextUp: TvNextUpPointer(season: 2, episode: 1),
                availability: TvAvailabilityInfo(state: "upcoming", tier: "usenet", benefitLabel: "Kommer")
            ),
        ]
        return TvHomeResponse(
            ok: true,
            generatedAt: "2026-11-20T00:00:00Z",
            layout: "lampelys-v2",
            roomName: previewRoomName,
            hardwareProfile: previewHardwareProfile,
            equipmentLabel: LunaCopy.roomEquipmentLabel(hardwareProfile: previewHardwareProfile),
            atmosphere: "living",
            tonight: TvTonightPayload(
                ok: true,
                roomName: previewRoomName,
                hardwareProfile: previewHardwareProfile,
                equipmentLabel: LunaCopy.roomEquipmentLabel(hardwareProfile: previewHardwareProfile),
                atmosphere: "living",
                reason: "phone_handoff",
                reasonLabel: "Fra iPhone",
                preparedFromPhone: lykkelandCard,
                item: dunePartTwoCard
            ),
            rows: [
                TvShelfRow(
                    rowId: "medialogg-continue",
                    title: "Fortsett å se",
                    rowStyle: "continue_backdrop",
                    sourceKind: "system_continue",
                    listMode: "smart",
                    hasMore: false,
                    nextPath: nil,
                    items: [severanceCard, dunePartTwoCard, luksusfellenCard, lykkelandCard]
                ),
                TvShelfRow(
                    rowId: "upcoming-episodes",
                    title: "Kommende episoder",
                    rowStyle: "upcoming_backdrop",
                    sourceKind: "system_upcoming",
                    listMode: "smart",
                    hasMore: false,
                    nextPath: nil,
                    items: upcomingCards
                ),
                TvShelfRow(
                    rowId: "new-episodes",
                    title: "Nye episoder",
                    rowStyle: "poster",
                    sourceKind: "active_series",
                    listMode: "curated",
                    hasMore: true,
                    nextPath: "/api/tv/v2/catalog/series",
                    items: seriesCards
                ),
                TvShelfRow(
                    rowId: "atmospheric-films",
                    title: "Populært nå",
                    rowStyle: "poster",
                    sourceKind: "catalog",
                    listMode: "curated",
                    hasMore: true,
                    nextPath: "/api/tv/v2/catalog/movies",
                    items: catalogMovies
                ),
            ]
        )
    }

    static let previewStorageSummary = TvLibraryStorageSummary(
        nvme: TvStorageTierUsage(usedBytes: 1_400_000_000_000, totalBytes: 2_000_000_000_000, freeBytes: 600_000_000_000, usedPct: 70.0),
        archive: TvStorageTierUsage(usedBytes: 12_800_000_000_000, totalBytes: 20_000_000_000_000, freeBytes: 7_200_000_000_000, usedPct: 64.0, source: "nvme-cache")
    )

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
