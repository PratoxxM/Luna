import Foundation

extension LibraryViewModel {
    public func handleActivation(session: any TabSessionContext, isActiveTab: Bool) async {
        guard isActiveTab else { return }
        reloadTask?.cancel()
        reloadTask = nil
        reloadGeneration &+= 1
        let gen = reloadGeneration
        lastSeenRefreshNonce = session.libraryRefreshNonce
        await loadLibrary(forceNetwork: false, session: session, generation: gen)
    }

    public func handleHomeRefreshNonceChange(
        _ newNonce: Int,
        isActiveTab: Bool,
        session: any TabSessionContext
    ) {
        guard isActiveTab, newNonce != lastSeenRefreshNonce else { return }
        lastSeenRefreshNonce = newNonce
        scheduleReloadLibrary(forceNetwork: false, session: session)
    }

    public func scheduleReloadLibrary(forceNetwork: Bool, session: any TabSessionContext) {
        reloadTask?.cancel()
        reloadGeneration &+= 1
        let gen = reloadGeneration
        reloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadLibrary(forceNetwork: forceNetwork, session: session, generation: gen)
            if self.reloadGeneration == gen {
                self.reloadTask = nil
            }
        }
    }

    public func markLocalMutationAndReload(session: any TabSessionContext) async {
        reloadTask?.cancel()
        reloadTask = nil
        reloadGeneration &+= 1
        let gen = reloadGeneration
        LibraryBrowseMemoryCache.shared.clear()
        cachedEtag = nil
        lastSeenRefreshNonce = session.libraryRefreshNonce &+ 1
        session.notifyContentMutated()
        await loadLibrary(forceNetwork: true, session: session, generation: gen)
    }

    public func toggleWatchlist(_ card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeLibraryClient() else { return }
        cancelPendingLoadsForOptimisticMutation()
        let nextListed = !(card.inWatchlist ?? false)
        let originalPayload = libraryPayload
        let triggerKey = loadedQueryKey ?? queryKey(for: session)

        if var payload = libraryPayload {
            if let idx = payload.localItems.firstIndex(where: { $0.id == card.id }) {
                payload.localItems[idx].inWatchlist = nextListed
            }
            if let idx = payload.monitoredItems?.firstIndex(where: { $0.id == card.id }) {
                payload.monitoredItems?[idx].inWatchlist = nextListed
            }
            if let idx = payload.watchedItems?.firstIndex(where: { $0.id == card.id }) {
                payload.watchedItems?[idx].inWatchlist = nextListed
            }
            if nextListed {
                var added = card
                added.inWatchlist = true
                if let idx = payload.watchlist.firstIndex(where: { $0.id == card.id }) {
                    payload.watchlist[idx] = added
                } else {
                    payload.watchlist.insert(added, at: 0)
                    payload.counts.watchlist = payload.watchlist.count
                }
            } else {
                let prevCount = payload.watchlist.count
                payload.watchlist.removeAll { $0.id == card.id }
                if payload.watchlist.count != prevCount {
                    payload.counts.watchlist = payload.watchlist.count
                }
            }
            libraryPayload = payload
            persistLibrarySnapshot(for: triggerKey, payload: payload, refreshNonce: session.libraryRefreshNonce)
        }

        do {
            try await client.setWatchlist(
                listed: nextListed,
                mediaType: card.mediaType,
                ids: card.ids,
                title: card.title,
                year: card.year
            )
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            lastSeenRefreshNonce = session.libraryRefreshNonce &+ 1
            session.notifyContentMutated()
            if let payload = libraryPayload {
                persistLibrarySnapshot(for: triggerKey, payload: payload, refreshNonce: session.libraryRefreshNonce)
            }
        } catch LunaCoreError.unauthorized {
            libraryPayload = originalPayload
            session.unpairDevice()
        } catch {
            libraryPayload = originalPayload
            if let payload = originalPayload {
                persistLibrarySnapshot(for: triggerKey, payload: payload, refreshNonce: session.libraryRefreshNonce)
            }
            showMutationError(error)
        }
    }

    public func toggleWatched(_ card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeLibraryClient() else { return }
        cancelPendingLoadsForOptimisticMutation()
        let nextWatched = !card.isCardWatched
        let targetedEpisode = card.targetsSeriesEpisodeForWatchedMutation(watched: nextWatched)
        let originalPayload = libraryPayload
        let triggerKey = loadedQueryKey ?? queryKey(for: session)

        if !targetedEpisode {
            let optimistic = card.applyingWatchedMutation(
                TvWatchedMutationResponse(ok: true, watched: nextWatched, seriesWatched: card.mediaType == "series" ? nextWatched : nil),
                requestedWatched: nextWatched,
                targetedEpisode: false
            )
            applyWatchedCardUpdate(optimistic, nextWatched: nextWatched)
            if let payload = libraryPayload {
                persistLibrarySnapshot(for: triggerKey, payload: payload, refreshNonce: session.libraryRefreshNonce)
            }
        }

        do {
            let response = try await client.setWatchedResolvingSeriesTarget(for: card, watched: nextWatched)
            let updatedCard = card.applyingWatchedMutation(
                response,
                requestedWatched: nextWatched,
                targetedEpisode: targetedEpisode
            )
            applyWatchedCardUpdate(updatedCard, nextWatched: updatedCard.isCardWatched)
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            lastSeenRefreshNonce = session.libraryRefreshNonce &+ 1
            session.notifyContentMutated()
            if let payload = libraryPayload {
                persistLibrarySnapshot(for: triggerKey, payload: payload, refreshNonce: session.libraryRefreshNonce)
            }
        } catch LunaCoreError.unauthorized {
            libraryPayload = originalPayload
            session.unpairDevice()
        } catch {
            libraryPayload = originalPayload
            if let payload = originalPayload {
                persistLibrarySnapshot(for: triggerKey, payload: payload, refreshNonce: session.libraryRefreshNonce)
            }
            showMutationError(error)
        }
    }

    public func unloadForMemoryWarning() {
        cancelAllTasks()
        if libraryPayload != nil { libraryPayload = nil }
        if lastKnownCounts != nil { lastKnownCounts = nil }
        if lastKnownStorage != nil { lastKnownStorage = nil }
        cachedEtag = nil
        loadedQueryKey = nil
        if isLoading { isLoading = false }
        isUnloadedForMemoryWarning = true
    }

    internal func applyWatchedCardUpdate(_ updatedCard: TvMediaCard, nextWatched: Bool) {
        guard var payload = libraryPayload else { return }
        if let idx = payload.localItems.firstIndex(where: { $0.id == updatedCard.id }) {
            payload.localItems[idx] = updatedCard
        }
        if let idx = payload.watchlist.firstIndex(where: { $0.id == updatedCard.id }) {
            payload.watchlist[idx] = updatedCard
        }
        libraryPayload = payload
    }
}
