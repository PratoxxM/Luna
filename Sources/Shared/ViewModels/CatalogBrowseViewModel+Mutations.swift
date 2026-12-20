import Foundation

extension CatalogBrowseViewModel {
    public func toggleWatchlist(_ card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeCatalogClient() else { return }
        cancelPendingLoadsAndBumpGeneration()
        let nextListed = !(card.inWatchlist ?? false)
        let triggerKey = reloadTriggerKey(for: session)
        if let idx = items.firstIndex(where: { $0.id == card.id }) {
            items[idx].inWatchlist = nextListed
            persistSnapshot(for: triggerKey)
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
            let bumped = session.catalogRefreshNonce &+ 1
            lastSeenRefreshNonce = bumped
            session.notifyContentMutated()
            persistSnapshot(for: triggerKey, refreshNonce: session.catalogRefreshNonce)
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            if let idx = items.firstIndex(where: { $0.id == card.id }) {
                items[idx].inWatchlist = card.inWatchlist
                persistSnapshot(for: triggerKey)
            }
            showMutationError(error)
        }
    }

    public func toggleWatched(_ card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeCatalogClient() else { return }
        cancelPendingLoadsAndBumpGeneration()
        let nextWatched = !card.isCardWatched
        let targetedEpisode = card.targetsSeriesEpisodeForWatchedMutation(watched: nextWatched)
        let originalCard = card
        let triggerKey = reloadTriggerKey(for: session)
        if !targetedEpisode, let idx = items.firstIndex(where: { $0.id == card.id }) {
            items[idx] = card.applyingWatchedMutation(
                TvWatchedMutationResponse(ok: true, watched: nextWatched, seriesWatched: card.mediaType == "series" ? nextWatched : nil),
                requestedWatched: nextWatched,
                targetedEpisode: false
            )
            persistSnapshot(for: triggerKey)
        }
        do {
            let response = try await client.setWatchedResolvingSeriesTarget(for: card, watched: nextWatched)
            let updatedCard = originalCard.applyingWatchedMutation(
                response,
                requestedWatched: nextWatched,
                targetedEpisode: targetedEpisode
            )
            if let idx = items.firstIndex(where: { $0.id == card.id }) {
                items[idx] = updatedCard
            }
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            if unwatchedOnly && updatedCard.isCardWatched {
                items.removeAll { $0.id == card.id }
            }
            let bumped = session.catalogRefreshNonce &+ 1
            lastSeenRefreshNonce = bumped
            session.notifyContentMutated()
            persistSnapshot(for: triggerKey, refreshNonce: session.catalogRefreshNonce)
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            if let idx = items.firstIndex(where: { $0.id == card.id }) {
                items[idx] = originalCard
                persistSnapshot(for: triggerKey)
            }
            showMutationError(error)
        }
    }
}
