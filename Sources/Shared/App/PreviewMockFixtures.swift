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
    /// Fixed UTC reference clock (`2026-11-20T21:58:00Z`) so detail end times stay deterministic in CI screenshots.
    static let deterministicReferenceClockDate = Date(timeIntervalSince1970: 1_795_211_880)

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
            appVersion: "4.7.0",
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

    static let lykkelandCard = TvMediaCard(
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

    static let severanceCard = TvMediaCard(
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

    static let luksusfellenCard = TvMediaCard(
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

    static func quickCard(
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
        hasNewEpisode: Bool? = nil,
        episodeCode: String? = nil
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
            episodeCode: episodeCode,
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
        quickCard("series:tmdb:136315", mediaType: "series", tmdb: 136315, title: "The Bear", year: 2022, art: "ochre", color: "#2d1d12", rating: 8.5, badges: ["4K", "HDR10+"], tier: "archive", watched: true, fileSizeBytes: 56_000_000_000, formatLabel: "4K HDR10+", episodeCode: "S03E01"),
        quickCard("series:tmdb:214592", mediaType: "series", tmdb: 214592, title: "Makta", year: 2023, art: "sand", color: "#2d1d12", rating: 8.3, badges: ["4K", "Norsk"], tier: "nvme", fileSizeBytes: 44_000_000_000, formatLabel: "4K HDR", episodeCode: "S01E08"),
        quickCard("series:tmdb:124834", mediaType: "series", tmdb: 124834, title: "Pørni", year: 2021, art: "crimson", color: "#2a1216", rating: 8.1, badges: ["4K", "Norsk"], tier: "nvme", episodeCode: "S04E03"),
        quickCard("series:tmdb:76331", mediaType: "series", tmdb: 76331, title: "Succession", year: 2018, art: "navy", color: "#141d2e", rating: 8.8, badges: ["4K", "Dolby Vision", "Atmos"], tier: "nvme", monitored: true, episodeCode: "S04E09"),
        quickCard("series:tmdb:87108", mediaType: "series", tmdb: 87108, title: "Chernobyl", year: 2019, art: "aubergine", color: "#22182b", rating: 9.3, badges: ["4K", "HDR10", "Atmos"], tier: "archive", watched: true, episodeCode: "S01E05"),
        quickCard("series:tmdb:90228", mediaType: "series", tmdb: 90228, title: "Dune: Prophecy", year: 2024, art: "aubergine", color: "#22182b", rating: 7.4, badges: ["4K", "Dolby Vision"], tier: "usenet", monitored: true, hasNewEpisode: true, episodeCode: "S01E04"),
        quickCard("series:tmdb:64230", mediaType: "series", tmdb: 64230, title: "Skam", year: 2015, art: "crimson", color: "#2a1216", rating: 8.6, badges: ["4K", "Norsk"], tier: "archive", episodeCode: "S04E10"),
    ]

    static let libraryLocalMovies: [TvMediaCard] = Array(catalogMovies.prefix(8))
    static let libraryLocalSeries: [TvMediaCard] = Array(seriesCards.filter { $0.availability?.isPhysicalLocal == true }.prefix(6))
    static let libraryLocalCards: [TvMediaCard] = libraryLocalMovies + libraryLocalSeries


    static var homeResponse: TvHomeResponse {
        let upcomingCards: [TvMediaCard] = [
            TvMediaCard(
                itemId: "series:tmdb:95396",
                mediaType: "series",
                ids: TvMediaIds(tmdb: 95396, imdb: "tt11280740"),
                title: "Severance",
                year: 2022,
                posterUrl: "/preview-art/navy-poster.png",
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
                posterUrl: "/preview-art/teal-poster.png",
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
                posterUrl: "/preview-art/crimson-poster.png",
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
                reason: "next_episode",
                reasonLabel: "Fortsett der dere slapp",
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
}
