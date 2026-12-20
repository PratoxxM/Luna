import Foundation

extension MediaDetailViewModel {
    // MARK: - Data Loading & Mutations

    func refreshedClient() -> LunaCoreClient? {
        let latest = sessionContext?.makeClient()
        if latest != nil || client != nil {
            setClient(latest)
        }
        return latest
    }

    var detailCacheKey: String {
        ItemDetailMemoryCache.makeKey(
            baseURL: client?.baseURL,
            mediaType: mediaType,
            itemId: itemId,
            roomName: sessionContext?.roomName ?? "",
            hardwareProfile: sessionContext?.hardwareProfile ?? ""
        )
    }

    func schedulePreResolve(for item: TvItemDetail, immediate: Bool = true) {
        let target = primaryTargetInfo(item)
        preResolve.schedule(
            targetItemId: target.itemId,
            title: target.title,
            seriesTitle: target.seriesTitle,
            startPos: target.startPos,
            immediate: immediate,
            client: refreshedClient()
        )
    }

    func scheduleAvailableSourceCountLoad(for item: TvItemDetail) {
        sourceCountTask?.cancel()
        sourceCountTask = nil
        guard let client = refreshedClient() else { return }
        let target = primaryTargetInfo(item)
        let apiTitle = EpisodeTitleFormatter.apiEpisodeTitle(
            rawTitle: target.title,
            seriesTitle: target.seriesTitle,
            itemId: target.itemId,
            season: target.season,
            episode: target.episode
        )
        let expectedItemId = item.itemId
        sourceCountTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let res = try await client.fetchItemCandidates(
                    itemId: target.itemId,
                    title: apiTitle,
                    seriesTitle: target.seriesTitle
                )
                guard !Task.isCancelled, self.detail?.itemId == expectedItemId else { return }
                self.availableSourceCount = res.alternatives.isEmpty ? nil : res.alternatives.count
            } catch {
                // Lightweight badge count only; ignore network/401 errors silently.
                return
            }
            if self.detail?.itemId == expectedItemId {
                self.sourceCountTask = nil
            }
        }
    }

    func launchSerializedDetailLoad(
        preserveSeason: Bool,
        expectedScope: String? = nil,
        bypassCache: Bool = false
    ) {
        detailLoadGeneration &+= 1
        let generation = detailLoadGeneration
        detailLoadTask?.cancel()
        seasonLoadTask?.cancel()
        seasonLoadTask = nil
        seasonSelectToken &+= 1
        let targetScope = expectedScope ?? currentScopeKey
        detailLoadTask = Task { @MainActor [weak self] in
            await self?.loadDetail(
                preserveSeason: preserveSeason,
                generation: generation,
                expectedScope: targetScope,
                bypassCache: bypassCache
            )
        }
    }

    func runSerializedDetailLoad(
        preserveSeason: Bool,
        expectedScope: String? = nil,
        bypassCache: Bool = false
    ) async {
        launchSerializedDetailLoad(
            preserveSeason: preserveSeason,
            expectedScope: expectedScope,
            bypassCache: bypassCache
        )
        await detailLoadTask?.value
    }

    private func resolveInitialTargetSeason(for loaded: TvItemDetail, preserveSeason: Bool) -> Int {
        if preserveSeason && selectedSeasonNumber >= 0 {
            return selectedSeasonNumber
        }
        if let nextSeason = loaded.nextUp?.season,
           nextSeason >= 0,
           loaded.seasons?.contains(where: { $0.seasonNumber == nextSeason }) ?? true {
            return nextSeason
        }
        return loaded.selectedSeason
            ?? loaded.seasons?.first(where: { $0.seasonNumber > 0 })?.seasonNumber
            ?? loaded.seasons?.first?.seasonNumber
            ?? 1
    }

    private func persistDetailSnapshot(_ loaded: TvItemDetail, season: Int?, seasonEpisodes: [TvEpisodeCard]?) {
        let key = detailCacheKey
        var existingMap = ItemDetailMemoryCache.shared.snapshot(for: key)?.episodesBySeason ?? [:]
        if let season, let seasonEpisodes, !seasonEpisodes.isEmpty {
            existingMap[season] = seasonEpisodes
        }
        ItemDetailMemoryCache.shared.store(
            ItemDetailSnapshot(
                detail: loaded,
                episodesBySeason: existingMap,
                fetchedAt: Date(),
                refreshNonce: sessionContext?.detailRefreshNonce ?? 0
            ),
            for: key
        )
    }

    private func loadDetail(
        preserveSeason: Bool = false,
        generation: UInt64,
        expectedScope: String,
        bypassCache: Bool = false,
        didAttemptFailover: Bool = false
    ) async {
        guard let client = refreshedClient() else {
            isLoading = false
            if detail == nil, errorMessage == nil {
                errorMessage = "Mangler tilkobling til LunaCore."
            }
            return
        }
        let cacheKey = detailCacheKey
        let currentNonce = sessionContext?.detailRefreshNonce ?? 0

        if !bypassCache, !preserveSeason, let cached = ItemDetailMemoryCache.shared.snapshot(for: cacheKey) {
            let targetSeason = resolveInitialTargetSeason(for: cached.detail, preserveSeason: false)
            let isFresh = TabContentFreshnessPolicy.isCacheFresh(
                hasCachedContent: true,
                lastValidatedAt: cached.fetchedAt,
                cachedRefreshNonce: cached.refreshNonce,
                currentRefreshNonce: currentNonce,
                freshnessInterval: TabContentFreshnessPolicy.effectiveFreshnessInterval
            )
            let hasRequiredSeason = cached.detail.mediaType != "series" || cached.episodesBySeason[targetSeason] != nil
            if isFresh && hasRequiredSeason {
                loadedScopeKey = expectedScope
                if detail != cached.detail { detail = cached.detail }
                if cached.detail.mediaType == "series" {
                    if selectedSeasonNumber != targetSeason { selectedSeasonNumber = targetSeason }
                    let nextEps = cached.episodesBySeason[targetSeason] ?? []
                    if episodes != nextEps { episodes = nextEps }
                }
                if errorMessage != nil { errorMessage = nil }
                if isLoading { isLoading = false }
                if isLoadingEpisodes { isLoadingEpisodes = false }
                if sessionContext?.activePlaybackTarget == nil {
                    schedulePreResolve(for: cached.detail, immediate: true)
                    scheduleAvailableSourceCountLoad(for: cached.detail)
                }
                return
            }
        }

        if detail == nil, !isLoading {
            isLoading = true
        }
        if errorMessage != nil {
            errorMessage = nil
        }
        defer {
            if generation == detailLoadGeneration, isLoading {
                isLoading = false
            }
        }

        let requestedSeason: Int? = (preserveSeason && mediaType == "series") ? selectedSeasonNumber : nil

        do {
            let loaded = try await client.fetchItemDetail(
                mediaType: mediaType,
                itemId: itemId,
                seasonNumber: requestedSeason
            )
            guard !Task.isCancelled,
                  generation == detailLoadGeneration,
                  currentScopeKey == expectedScope else {
                return
            }
            loadedScopeKey = expectedScope
            if detail != loaded { detail = loaded }

            if loaded.mediaType == "movie" {
                persistDetailSnapshot(loaded, season: nil, seasonEpisodes: nil)
                if !Task.isCancelled,
                   generation == detailLoadGeneration,
                   sessionContext?.activePlaybackTarget == nil {
                    schedulePreResolve(for: loaded, immediate: true)
                    scheduleAvailableSourceCountLoad(for: loaded)
                }
            }

            if loaded.mediaType == "series" {
                let targetSeason = resolveInitialTargetSeason(for: loaded, preserveSeason: preserveSeason)
                if !preserveSeason, selectedSeasonNumber != targetSeason {
                    selectedSeasonNumber = targetSeason
                }
                if let inlineEpisodes = loaded.episodes,
                   !inlineEpisodes.isEmpty,
                   (loaded.selectedSeason == targetSeason || inlineEpisodes.first?.seasonNumber == targetSeason) {
                    seasonLoadGeneration &+= 1
                    if isLoadingEpisodes { isLoadingEpisodes = false }
                    if episodes != inlineEpisodes { episodes = inlineEpisodes }
                    persistDetailSnapshot(loaded, season: targetSeason, seasonEpisodes: inlineEpisodes)
                } else {
                    _ = await loadSeasonEpisodes(detail: loaded, seasonNumber: targetSeason, previousSeason: nil)
                }
                guard !Task.isCancelled,
                      generation == detailLoadGeneration,
                      currentScopeKey == expectedScope,
                      sessionContext?.activePlaybackTarget == nil else {
                    return
                }
                schedulePreResolve(for: loaded, immediate: true)
                scheduleAvailableSourceCountLoad(for: loaded)
            }
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            guard generation == detailLoadGeneration else { return }
            ItemDetailMemoryCache.shared.clear()
            sessionContext?.unpairDevice()
        } catch where ServerFailoverPolicy.isFailoverEligibleError(error) {
            if !didAttemptFailover,
               let sessionContext,
               await sessionContext.probeAndFailoverServerURLIfNeeded() {
                guard !Task.isCancelled, generation == detailLoadGeneration else { return }
                lastSeenRefreshNonce = sessionContext.detailRefreshNonce
                await loadDetail(
                    preserveSeason: preserveSeason,
                    generation: generation,
                    expectedScope: currentScopeKey,
                    bypassCache: bypassCache,
                    didAttemptFailover: true
                )
                return
            }
            guard generation == detailLoadGeneration else { return }
            errorMessage = LunaCopy.friendlyErrorMessage(error)
        } catch {
            guard generation == detailLoadGeneration else { return }
            errorMessage = LunaCopy.friendlyErrorMessage(error)
        }
    }

    @discardableResult
    func loadSeasonEpisodes(
        detail: TvItemDetail,
        seasonNumber: Int,
        previousSeason: Int? = nil
    ) async -> Bool {
        let cacheKey = detailCacheKey
        if let cached = ItemDetailMemoryCache.shared.snapshot(for: cacheKey),
           cached.refreshNonce == (sessionContext?.detailRefreshNonce ?? -1),
           let cachedSeasonEps = cached.episodesBySeason[seasonNumber],
           !cachedSeasonEps.isEmpty {
            seasonLoadGeneration &+= 1
            if episodes != cachedSeasonEps { episodes = cachedSeasonEps }
            if isLoadingEpisodes { isLoadingEpisodes = false }
            return true
        }

        guard let client = refreshedClient(),
              let tmdbId = detail.ids.tmdb else { return false }
        seasonLoadGeneration &+= 1
        let generation = seasonLoadGeneration
        if !isLoadingEpisodes { isLoadingEpisodes = true }
        defer {
            if generation == seasonLoadGeneration, isLoadingEpisodes {
                isLoadingEpisodes = false
            }
        }
        do {
            let seasonRes = try await client.fetchSeasonEpisodes(tmdbId: tmdbId, seasonNumber: seasonNumber)
            guard !Task.isCancelled,
                  generation == seasonLoadGeneration,
                  selectedSeasonNumber == seasonNumber else {
                return false
            }
            if episodes != seasonRes.episodes { episodes = seasonRes.episodes }
            persistDetailSnapshot(detail, season: seasonNumber, seasonEpisodes: seasonRes.episodes)
            return true
        } catch where LunaCoreError.isCancellation(error) {
            return false
        } catch LunaCoreError.unauthorized {
            if generation == seasonLoadGeneration {
                if let previousSeason, previousSeason != seasonNumber {
                    selectedSeasonNumber = previousSeason
                }
                ItemDetailMemoryCache.shared.clear()
                sessionContext?.unpairDevice()
            }
            return false
        } catch {
            if generation == seasonLoadGeneration {
                if let previousSeason, previousSeason != seasonNumber {
                    selectedSeasonNumber = previousSeason
                }
                let seasonLabel = seasonNumber == 0 ? "Spesialer" : "sesong \(seasonNumber)"
                mutationErrorBanner = "Kunne ikke hente episoder for \(seasonLabel): \(LunaCopy.friendlyErrorMessage(error))"
            }
            return false
        }
    }

    private func showMutationError(_ error: Error) {
        mutationErrorBanner = "Kunne ikke lagre endringen: \(LunaCopy.friendlyErrorMessage(error))"
    }

    private func persistOptimisticDetailMutation() {
        if let sessionContext {
            lastSeenRefreshNonce = sessionContext.detailRefreshNonce &+ 1
            sessionContext.notifyContentMutated()
        }
        if let updated = detail {
            persistDetailSnapshot(
                updated,
                season: updated.mediaType == "series" ? selectedSeasonNumber : nil,
                seasonEpisodes: updated.mediaType == "series" ? episodes : nil
            )
        }
    }

    func markLocalMutationAndReload() async {
        detailLoadTask?.cancel()
        detailLoadTask = nil
        seasonLoadTask?.cancel()
        seasonLoadTask = nil
        detailLoadGeneration &+= 1
        seasonLoadGeneration &+= 1
        ItemDetailMemoryCache.invalidate(itemId: itemId, tmdbId: detail?.ids.tmdb)
        if let sessionContext {
            lastSeenRefreshNonce = sessionContext.detailRefreshNonce &+ 1
            sessionContext.notifyContentMutated()
        }
        await runSerializedDetailLoad(preserveSeason: true, bypassCache: true)
    }

    func toggleWatchlist() async {
        guard let item = detail, let client = refreshedClient() else { return }
        let nextVal = !item.inWatchlist
        detail?.inWatchlist = nextVal
        do {
            try await client.setWatchlist(
                listed: nextVal,
                mediaType: item.mediaType,
                ids: item.ids,
                title: item.title,
                year: item.year
            )
            persistOptimisticDetailMutation()
        } catch LunaCoreError.unauthorized {
            detail?.inWatchlist = item.inWatchlist
            ItemDetailMemoryCache.shared.clear()
            sessionContext?.unpairDevice()
        } catch {
            detail?.inWatchlist = item.inWatchlist
            showMutationError(error)
        }
    }

    func toggleMonitor() async {
        guard let item = detail, let client = refreshedClient() else { return }
        let nextMonitored = !item.isMonitoredFlag
        let nextMode = nextMonitored ? (item.mediaType == "series" ? "unwatched" : "all") : "off"
        detail?.monitored = nextMonitored
        detail?.monitorMode = nextMode
        do {
            let res = try await client.toggleMonitor(
                monitored: nextMonitored,
                monitorMode: nextMode,
                mediaType: item.mediaType,
                ids: item.ids,
                title: item.title,
                year: item.year
            )
            detail?.monitored = res.monitored ?? nextMonitored
            detail?.monitorMode = res.monitorMode ?? nextMode
            persistOptimisticDetailMutation()
        } catch LunaCoreError.unauthorized {
            detail?.monitored = item.monitored
            detail?.monitorMode = item.monitorMode
            ItemDetailMemoryCache.shared.clear()
            sessionContext?.unpairDevice()
        } catch {
            detail?.monitored = item.monitored
            detail?.monitorMode = item.monitorMode
            showMutationError(error)
        }
    }

    func stageOnNvme() async {
        guard let item = detail, let client = refreshedClient() else { return }
        let isSeries = item.mediaType == "series"
        let nextEp = isSeries ? item.nextUp : nil
        if isSeries && nextEp == nil { return }
        let targetKind = isSeries ? "episode" : "movie"
        let targetItemId: String = {
            if let nextEp {
                if let match = episodes.first(where: { $0.seasonNumber == nextEp.season && $0.episodeNumber == nextEp.episode }) {
                    return match.itemId
                }
            }
            return item.itemId
        }()
        do {
            let res = try await client.stageOnNvme(
                itemId: targetItemId,
                mediaType: targetKind,
                tmdbId: item.ids.tmdb,
                tvdbId: item.ids.tvdb,
                imdbId: item.ids.imdb,
                season: nextEp?.season,
                episode: nextEp?.episode,
                title: item.title,
                year: item.year
            )
            if res.alreadyLocal == true || res.status == "already_local" {
                mutationErrorBanner = nil
                statusInfoBanner = "Allerede på NVMe"
            } else if res.alreadyQueued == true || res.status == "already_queued" {
                mutationErrorBanner = nil
                statusInfoBanner = "Allerede i kø for NVMe"
            } else if res.staged == true || res.status == "queued" {
                mutationErrorBanner = nil
                statusInfoBanner = "Klargjøres på NVMe (7 dager)"
            } else if let errText = res.error, !errText.isEmpty {
                statusInfoBanner = nil
                mutationErrorBanner = errText
            } else {
                mutationErrorBanner = nil
                statusInfoBanner = "Klargjøring sendt til NVMe"
            }
        } catch LunaCoreError.unauthorized {
            ItemDetailMemoryCache.shared.clear()
            sessionContext?.unpairDevice()
        } catch {
            statusInfoBanner = nil
            mutationErrorBanner = "Kunne ikke klargjøre på NVMe: \(LunaCopy.friendlyErrorMessage(error))"
        }
    }

    func handleHeroWatchedTap() async {
        guard let item = detail else { return }
        if item.mediaType == "series", !item.watched, let next = item.nextUp {
            if let ep = episodes.first(where: { $0.seasonNumber == next.season && $0.episodeNumber == next.episode }) {
                await toggleEpisodeWatched(ep)
                return
            }
            guard let client = refreshedClient() else { return }
            do {
                try await client.setWatched(
                    watched: true,
                    mediaType: "episode",
                    ids: item.ids,
                    title: item.title,
                    year: item.year,
                    season: next.season,
                    episode: next.episode
                )
                await markLocalMutationAndReload()
            } catch LunaCoreError.unauthorized {
                ItemDetailMemoryCache.shared.clear()
                sessionContext?.unpairDevice()
            } catch {
                showMutationError(error)
            }
            return
        }
        if item.mediaType == "series" {
            pendingSeriesWatchedItem = item
            return
        }
        await toggleWatched(item)
    }

    func confirmSeriesWatched(_ item: TvItemDetail) async {
        pendingSeriesWatchedItem = nil
        await toggleWatched(item)
    }

    private func toggleWatched(_ item: TvItemDetail) async {
        guard let client = refreshedClient() else { return }
        let nextWatched = !item.watched
        detail?.watched = nextWatched
        do {
            try await client.setWatched(
                watched: nextWatched,
                mediaType: item.mediaType,
                ids: item.ids,
                title: item.title,
                year: item.year
            )
            await markLocalMutationAndReload()
        } catch LunaCoreError.unauthorized {
            detail?.watched = item.watched
            ItemDetailMemoryCache.shared.clear()
            sessionContext?.unpairDevice()
        } catch {
            detail?.watched = item.watched
            showMutationError(error)
        }
    }

    func toggleEpisodeWatched(_ episode: TvEpisodeCard) async {
        guard let detail, let client = refreshedClient() else { return }
        let targetWatched = !episode.watched
        if let idx = episodes.firstIndex(where: { $0.id == episode.id }) {
            episodes[idx].watched = targetWatched
            if targetWatched {
                episodes[idx].progress = nil
            }
        }
        do {
            try await client.setWatched(
                watched: targetWatched,
                mediaType: "episode",
                ids: detail.ids,
                title: detail.title,
                year: detail.year,
                season: episode.seasonNumber,
                episode: episode.episodeNumber
            )
            await markLocalMutationAndReload()
        } catch LunaCoreError.unauthorized {
            if let idx = episodes.firstIndex(where: { $0.id == episode.id }) {
                episodes[idx] = episode
            }
            ItemDetailMemoryCache.shared.clear()
            sessionContext?.unpairDevice()
        } catch {
            if let idx = episodes.firstIndex(where: { $0.id == episode.id }) {
                episodes[idx] = episode
            }
            showMutationError(error)
        }
    }

    func toggleSeasonWatched(season: Int) async {
        guard let detail, detail.mediaType == "series", let client = refreshedClient() else { return }
        let targetWatched = !hasSelectedSeasonWatchedEpisodes
        let previousEpisodes = episodes
        let previousDetail = detail
        if selectedSeasonNumber == season {
            episodes = episodes.map { ep in
                var copy = ep
                copy.watched = targetWatched
                if targetWatched {
                    copy.progress = nil
                }
                return copy
            }
        }
        do {
            _ = try await client.setSeasonWatched(
                watched: targetWatched,
                ids: detail.ids,
                title: detail.title,
                year: detail.year,
                season: season
            )
            await markLocalMutationAndReload()
        } catch LunaCoreError.unauthorized {
            episodes = previousEpisodes
            self.detail = previousDetail
            ItemDetailMemoryCache.shared.clear()
            sessionContext?.unpairDevice()
        } catch {
            episodes = previousEpisodes
            self.detail = previousDetail
            showMutationError(error)
        }
    }
}
