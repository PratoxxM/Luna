import Foundation

extension HomeViewModel {
    public func toggleWatchlist(for card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeHomeClient() else { return }
        let nextListed = !(card.inWatchlist ?? false)
        do {
            try await client.setWatchlist(
                listed: nextListed,
                mediaType: card.mediaType,
                ids: card.ids,
                title: card.title,
                year: card.year
            )
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            await markLocalMutationAndRevalidate(session: session)
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            showMutationError(error)
        }
    }

    public func removeFromOngoing(for card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeHomeClient() else { return }
        do {
            try await client.removeFromOngoing(
                mediaType: card.mediaType,
                itemId: card.itemId,
                ids: card.ids,
                title: card.title
            )
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            await markLocalMutationAndRevalidate(session: session)
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            showMutationError(error)
        }
    }

    public func removeFromList(_ card: TvMediaCard, row: TvShelfRow, session: any TabSessionContext) async {
        guard let client = session.makeHomeClient() else { return }
        do {
            let removed = try await client.removeFromList(
                rowId: row.rowId,
                mediaType: card.mediaType,
                itemId: card.itemId,
                ids: card.ids,
                title: card.title
            )
            if removed {
                ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
                await markLocalMutationAndRevalidate(session: session)
            }
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            showMutationError(error)
        }
    }

    public func markWatched(for card: TvMediaCard, session: any TabSessionContext) async {
        guard let client = session.makeHomeClient() else { return }
        let nextWatched = !(card.progress?.watched ?? false)
        do {
            try await client.setWatchedResolvingSeriesTarget(for: card, watched: nextWatched)
            ItemDetailMemoryCache.invalidate(itemId: card.itemId, tmdbId: card.ids.tmdb)
            await markLocalMutationAndRevalidate(session: session)
        } catch LunaCoreError.unauthorized {
            session.unpairDevice()
        } catch {
            showMutationError(error)
        }
    }

    private func showMutationError(_ error: Error) {
        mutationErrorMessage = "Kunne ikke lagre endringen: \(LunaCopy.friendlyErrorMessage(error))"
    }

    private func markLocalMutationAndRevalidate(session: any TabSessionContext) async {
        reloadTask?.cancel()
        reloadTask = nil
        reloadGeneration &+= 1
        let gen = reloadGeneration
        let expectedNonce = session.homeRefreshNonce &+ 1
        inFlightRefreshNonce = expectedNonce
        session.notifyContentMutated()
        await revalidateHome(forceUnconditional: true, session: session, generation: gen, targetRefreshNonce: expectedNonce)
    }
}
