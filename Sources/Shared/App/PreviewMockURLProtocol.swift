import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization

/// Offline URLProtocol interceptor for preview mode (`--preview-screen`) and unit tests.
final class PreviewMockURLProtocol: URLProtocol {
    private static let installed = Mutex(false)

    static func installIfNeeded() {
        installed.withLock { flag in
            guard !flag else { return }
            _ = URLProtocol.registerClass(PreviewMockURLProtocol.self)
            flag = true
        }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.lowercased() == PreviewMockFixtures.previewHost
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let path = url.path
        let responseData: Data
        let contentType: String

        if path.hasPrefix("/preview-art/") {
            #if canImport(CoreGraphics) && canImport(ImageIO)
            responseData = PreviewMockArtworkRenderer.artworkPNG(named: path)
            #else
            responseData = Data()
            #endif
            contentType = "image/png"
        } else {
            contentType = "application/json"
            responseData = Self.routeJSON(for: url)
        }

        if let http = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": contentType]
        ) {
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: responseData)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    // MARK: - Route Dispatch

    private static func routeJSON(for url: URL) -> Data {
        let path = url.path
        if path == "/api/tv/v2/pair/request" {
            let reqRes = TvPairingRequestResponse(
                ok: true,
                pairingCode: "preview-pair-1",
                displayCode: "482 917",
                expiresAt: "2026-12-31T23:59:59Z",
                pollIntervalSeconds: 60
            )
            return (try? LunaCoreClient.encodeJSON(reqRes)) ?? Data("{}".utf8)
        }
        if path.hasPrefix("/api/tv/v2/pair/poll/") {
            let pollRes = TvPairingPollResponse(
                ok: true,
                status: "pending",
                deviceToken: nil,
                device: nil,
                error: nil
            )
            return (try? LunaCoreClient.encodeJSON(pollRes)) ?? Data("{}".utf8)
        }
        if path == "/api/tv/v2/bootstrap" {
            let boot = TvBootstrapResponse(
                ok: true,
                device: TvPairedDeviceInfo(
                    deviceId: "luna-preview-appletv",
                    deviceName: "Apple TV 4K",
                    roomName: PreviewMockFixtures.previewRoomName,
                    hardwareProfile: PreviewMockFixtures.previewHardwareProfile,
                    equipmentLabel: LunaCopy.roomEquipmentLabel(hardwareProfile: PreviewMockFixtures.previewHardwareProfile),
                    atmosphere: "living",
                    overrides: nil
                ),
                defaultRooms: HardwareProfilePreset.fallbackRooms,
                storage: PreviewMockFixtures.previewStorageSummary
            )
            return (try? LunaCoreClient.encodeJSON(boot)) ?? Data("{}".utf8)
        }
        if path == "/api/tv/v2/home" {
            return (try? LunaCoreClient.encodeJSON(PreviewMockFixtures.homeResponse)) ?? Data("{}".utf8)
        }
        if path == "/api/tv/v2/library" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let q = { (name: String) in comps?.queryItems?.first(where: { $0.name == name })?.value }
            let section = (q("section") ?? "local").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let mediaType = q("mediaType") ?? "all"
            let tier = (q("tier") ?? "all").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let sort = (q("sort") ?? "recent").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let sortCards: ([TvMediaCard]) -> [TvMediaCard] = { cards in
                var sorted = cards
                if sort == "rating" {
                    sorted.sort { ($0.imdbRating ?? 0) > ($1.imdbRating ?? 0) }
                } else if sort == "title" {
                    sorted.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                }
                return sorted
            }
            var response = PreviewMockFixtures.libraryResponse(section: section, mediaType: mediaType)
            var filteredLocal = response.localItems
            if section == "local" {
                if tier == "nvme" || tier == "ssd" {
                    filteredLocal = filteredLocal.filter { $0.availability?.isLocalNvme == true || $0.availability?.isLocalSplit == true }
                } else if tier == "archive" || tier == "hdd" {
                    filteredLocal = filteredLocal.filter { $0.availability?.isLocalArchive == true || $0.availability?.isLocalSplit == true }
                }
                filteredLocal = sortCards(filteredLocal)
            }
            let sortedMonitored = response.monitoredItems.map(sortCards)
            let sortedWatched = response.watchedItems.map(sortCards)
            response = TvLibraryResponse(
                ok: response.ok, section: section,
                activeFilters: TvLibraryActiveFilters(tier: tier, mediaType: mediaType, sort: sort),
                storage: response.storage,
                counts: response.counts, watchlist: response.watchlist,
                localItems: filteredLocal, localHasMore: false,
                monitoredItems: sortedMonitored, monitoredHasMore: false,
                watchedItems: sortedWatched, watchedHasMore: false,
                customLists: response.customLists
            )
            return (try? LunaCoreClient.encodeJSON(response)) ?? Data("{}".utf8)
        }
        if path.hasPrefix("/api/tv/v2/rows/") {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let q = { (name: String) in comps?.queryItems?.first(where: { $0.name == name })?.value }
            let rowId = CustomRowContextPolicy.extractRowId(from: path)
            if CustomRowContextPolicy.isPersonRow(rowId) {
                let kind = (q("kind") ?? "all").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let offset = max(0, Int(q("offset") ?? "") ?? 0)
                let limit = max(1, Int(q("limit") ?? "") ?? 80)
                let filmography = PreviewMockFixtures.personFilmography(forRowId: rowId, kind: kind)
                let paged = offset < filmography.items.count
                    ? Array(filmography.items[offset..<min(filmography.items.count, offset + limit)])
                    : []
                let rowRes = TvRowPageResponse(
                    ok: true,
                    rowId: rowId,
                    sourceKind: "person",
                    title: filmography.name,
                    offset: offset,
                    limit: limit,
                    totalEstimate: filmography.items.count,
                    hasMore: offset + paged.count < filmography.items.count,
                    nextPath: nil,
                    items: paged
                )
                return (try? LunaCoreClient.encodeJSON(rowRes)) ?? Data("{}".utf8)
            }
            let rowRes = TvRowPageResponse(
                ok: true,
                rowId: "custom:nordic-noir",
                sourceKind: "custom",
                title: "Nordisk spenning",
                offset: 0,
                limit: 36,
                totalEstimate: PreviewMockFixtures.seriesCards.count,
                hasMore: false,
                nextPath: nil,
                items: PreviewMockFixtures.seriesCards
            )
            return (try? LunaCoreClient.encodeJSON(rowRes)) ?? Data("{}".utf8)
        }
        if path == "/api/tv/v2/delete/preflight" {
            let preflightJSON = #"""
            {
              "preflightId": "preview-pf-1",
              "target": {
                "kind": "movie",
                "scope": "title",
                "season": null,
                "episode": null,
                "title": "Dune: Part Two",
                "year": 2024,
                "monitored": true
              },
              "files": {
                "count": 1,
                "logicalBytes": 53687091200,
                "physicalBytes": 53687091200
              },
              "blockers": [],
              "warnings": []
            }
            """#
            return Data(preflightJSON.utf8)
        }
        if path == "/api/tv/v2/search" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let q = (comps?.queryItems?.first(where: { $0.name == "q" })?.value ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let kind = (comps?.queryItems?.first(where: { $0.name == "kind" })?.value ?? "all")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let limit = max(1, Int(comps?.queryItems?.first(where: { $0.name == "limit" })?.value ?? "") ?? 30)
            let pool: [TvMediaCard]
            switch kind {
            case "movie", "movies":
                pool = PreviewMockFixtures.catalogMovies
            case "series", "tv":
                pool = PreviewMockFixtures.seriesCards
            case "person", "people":
                pool = []
            default:
                pool = PreviewMockFixtures.catalogMovies + PreviewMockFixtures.seriesCards
            }
            let filtered = q.isEmpty
                ? []
                : pool.filter { PreviewMockFixtures.matchesSearch($0, query: q) }
            let sliced = Array(filtered.prefix(limit))
            let matchedPeople = (q.isEmpty || (kind != "all" && kind != "person" && kind != "people"))
                ? []
                : PreviewMockFixtures.matchingPreviewPeople(for: q)
            let localCount = sliced.filter { $0.availability?.isPhysicalLocal == true }.count
            let searchRes = TvSearchResponse(
                ok: true,
                query: q,
                kind: kind,
                localCount: localCount,
                items: sliced,
                people: matchedPeople
            )
            return (try? LunaCoreClient.encodeJSON(searchRes)) ?? Data("{}".utf8)
        }
        if path.hasPrefix("/api/tv/v2/catalog/") {
            let isSeries = path.hasSuffix("/series")
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let genreSlug = comps?.queryItems?.first(where: { $0.name == "genre" })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let sort = (comps?.queryItems?.first(where: { $0.name == "sort" })?.value ?? "popular")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let localOnlyRaw = (comps?.queryItems?.first(where: { $0.name == "localOnly" })?.value ?? "").lowercased()
            let unwatchedOnlyRaw = (comps?.queryItems?.first(where: { $0.name == "unwatchedOnly" })?.value ?? "").lowercased()
            let localOnly = localOnlyRaw == "1" || localOnlyRaw == "true"
            let unwatchedOnly = unwatchedOnlyRaw == "1" || unwatchedOnlyRaw == "true"
            let page = max(1, Int(comps?.queryItems?.first(where: { $0.name == "page" })?.value ?? "") ?? 1)
            let limit = max(1, Int(comps?.queryItems?.first(where: { $0.name == "limit" })?.value ?? "") ?? 24)

            var items = isSeries ? PreviewMockFixtures.seriesCards : PreviewMockFixtures.catalogMovies
            if localOnly {
                items = items.filter { $0.availability?.isPhysicalLocal == true }
            }
            if unwatchedOnly {
                items = items.filter { ($0.progress?.watched ?? false) == false }
            }
            if let genreSlug, !genreSlug.isEmpty {
                items = items.filter { PreviewMockFixtures.matchesGenre($0, genreSlug: genreSlug) }
            }
            switch sort {
            case "top_rated", "rating":
                items.sort { ($0.imdbRating ?? 0) > ($1.imdbRating ?? 0) }
            case "newest", "year":
                items.sort { ($0.year ?? 0) > ($1.year ?? 0) }
            case "local_recent", "recent":
                items.sort { lhs, rhs in
                    let lLocal = lhs.availability?.isPhysicalLocal == true
                    let rLocal = rhs.availability?.isPhysicalLocal == true
                    if lLocal != rLocal { return lLocal && !rLocal }
                    return (lhs.year ?? 0) > (rhs.year ?? 0)
                }
            default:
                break
            }
            let start = (page - 1) * limit
            let pagedItems = start < items.count ? Array(items[start..<min(items.count, start + limit)]) : []
            let hasMore = start + pagedItems.count < items.count
            let activeGenreInfo: TvCatalogGenreInfo? = genreSlug.flatMap { slug in
                let normalized = slug.lowercased()
                return PreviewMockFixtures.genreChips.first(where: { $0.slug.lowercased() == normalized }).map {
                    TvCatalogGenreInfo(slug: $0.slug, label: $0.label, icon: $0.icon, tmdbGenreIds: $0.tmdbGenreIds)
                }
            }
            let cat = TvCatalogResponse(
                ok: true,
                mediaType: isSeries ? "series" : "movie",
                title: isSeries ? "Serier" : "Filmer",
                genre: activeGenreInfo,
                sort: sort,
                localOnly: localOnly,
                unwatchedOnly: unwatchedOnly,
                page: page,
                limit: limit,
                hasMore: hasMore,
                availableGenres: PreviewMockFixtures.genreChips,
                items: pagedItems
            )
            return (try? LunaCoreClient.encodeJSON(cat)) ?? Data("{}".utf8)
        }
        if path.contains("/seasons/") {
            let isSpecials = path.hasSuffix("/seasons/0")
            let seasonNum = isSpecials ? 0 : 28
            let episodes = isSpecials
                ? [
                    TvEpisodeCard(
                        itemId: "episode:tmdb:246810:s0:e1",
                        seasonNumber: 0,
                        episodeNumber: 1,
                        title: "Tilbakeblikk",
                        overview: "Høydepunkter og oppfølging fra tidligere sesonger.",
                        stillUrl: "/preview-art/teal-backdrop.png",
                        airDate: "2025-12-20",
                        isUpcoming: false,
                        airDateBadge: nil,
                        voteAverage: 7.5,
                        runtimeSeconds: 2520,
                        watched: false,
                        availability: TvAvailabilityInfo(state: "instant", tier: "nvme"),
                        progress: nil
                    )
                ]
                : PreviewMockFixtures.luksusfellenSeason28Episodes
            let seasonRes = TvSeasonDetailResponse(
                ok: true,
                tmdbId: 246810,
                seasonNumber: seasonNum,
                title: LunaCopy.localizedSeasonTitle(nil, seasonNumber: seasonNum),
                episodes: episodes
            )
            return (try? LunaCoreClient.encodeJSON(seasonRes)) ?? Data("{}".utf8)
        }
        if path.hasPrefix("/api/tv/v2/items/") {
            let isMovie = path.contains("/movie/") || path.contains("693134")
            let detail = isMovie ? PreviewMockFixtures.duneMovieDetail : PreviewMockFixtures.luksusfellenDetail
            let res = TvItemDetailResponse(ok: true, item: detail)
            return (try? LunaCoreClient.encodeJSON(res)) ?? Data("{}".utf8)
        }
        if path == "/api/tv/v2/playback/prepare" {
            let prep = TvPrepareResponse(
                ok: true,
                prepareToken: "preview-prep-token",
                playbackSession: PreviewMockFixtures.playerSession
            )
            return (try? LunaCoreClient.encodeJSON(prep)) ?? Data("{}".utf8)
        }
        if path == "/api/tv/v2/playback/resolve" {
            let start = TvResolveStartResponse(
                ok: true,
                resolveId: "preview-resolve-1",
                wsPath: nil,
                playbackSession: PreviewMockFixtures.playerSession,
                error: nil
            )
            return (try? LunaCoreClient.encodeJSON(start)) ?? Data("{}".utf8)
        }
        if path.hasSuffix("/alternatives") || path == "/api/tv/v2/playback/candidates" {
            let alt = TvAlternativesResponse(
                ok: true,
                sessionId: PreviewMockFixtures.playerSession.sessionId,
                roomName: PreviewMockFixtures.previewRoomName,
                hardwareProfile: PreviewMockFixtures.previewHardwareProfile,
                activeCandidateId: PreviewMockFixtures.playerSession.selectedCandidate.candidateId,
                alternatives: PreviewMockFixtures.previewCandidates
            )
            return (try? LunaCoreClient.encodeJSON(alt)) ?? Data("{}".utf8)
        }
        if path == "/api/tv/v2/playback/targets" {
            return Data(#"""
            {"ok":true,"targets":[
            {"deviceId":"preview-tv-1","roomName":"Stua","online":true,"playing":false},
            {"deviceId":"preview-tv-2","roomName":"Kjellerstua","online":false,"playing":false}]}
            """#.utf8)
        }
        if path == "/api/tv/v2/playback/heartbeat" {
            let hb = TvHeartbeatResponse(
                ok: true,
                sessionId: PreviewMockFixtures.playerSession.sessionId,
                state: "paused",
                pendingCommand: nil,
                vfsTelemetry: TvVfsTelemetry(streamSource: "På NVMe")
            )
            return (try? LunaCoreClient.encodeJSON(hb)) ?? Data("{}".utf8)
        }
        return Data(#"{"ok":true}"#.utf8)
    }
}
