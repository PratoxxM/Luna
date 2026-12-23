import SwiftUI

/// Downloaded files win over streaming on the detail page, with or without a server.
extension MobileDetailView {
    var completedDownloadsForPage: [OfflineDownloadManifest] {
        OfflineLibraryLookup.completed(forPageItemId: itemId, in: downloadManager.completedManifests)
    }

    func download(for episode: TvEpisodeCard, in detail: TvItemDetail) -> OfflineDownloadManifest? {
        OfflineLibraryLookup.completed(
            itemId: episode.itemId,
            tmdbId: detail.ids.tmdb,
            season: episode.seasonNumber,
            episode: episode.episodeNumber,
            in: downloadManager.completedManifests
        )
    }

    /// The file behind the primary button: the movie itself, or the episode that is next up.
    func primaryDownload(for detail: TvItemDetail) -> OfflineDownloadManifest? {
        if detail.mediaType == "movie" {
            return OfflineLibraryLookup.completed(itemId: detail.itemId, in: downloadManager.completedManifests)
        }
        guard let next = detail.nextUp else { return nil }
        return OfflineLibraryLookup.completed(
            itemId: "",
            tmdbId: detail.ids.tmdb,
            season: next.season,
            episode: next.episode,
            in: downloadManager.completedManifests
        )
    }

    @ViewBuilder
    var offlinePlaybackButtons: some View {
        ForEach(completedDownloadsForPage) { manifest in
            MobilePrimaryButton(title: offlineTitle(manifest), systemImage: "play.fill") {
                onPlayOffline(manifest)
            }
            .padding(.horizontal, 24)
        }
    }

    private func offlineTitle(_ manifest: OfflineDownloadManifest) -> String {
        guard let code = manifest.mediaMetadata.episodeCodeLabel else { return "Spill av offline" }
        return "Spill \(code) offline"
    }

    func adoptServerProgressForDownloads() {
        guard let progressQueue, let detail = viewModel.detail else { return }
        if detail.mediaType == "movie" {
            if let manifest = primaryDownload(for: detail), let progress = detail.progress {
                progressQueue.adoptServerProgress(
                    metadata: manifest.mediaMetadata,
                    positionSeconds: progress.positionSeconds,
                    durationSeconds: progress.durationSeconds,
                    watched: progress.watched == true
                )
            }
            return
        }
        for episode in viewModel.episodes {
            guard let manifest = download(for: episode, in: detail) else { continue }
            progressQueue.adoptServerProgress(
                metadata: manifest.mediaMetadata,
                positionSeconds: episode.progress?.positionSeconds ?? 0,
                durationSeconds: episode.progress?.durationSeconds ?? 0,
                watched: episode.watched
            )
        }
    }

    /// «Spill på TV» sends what the primary button would play, from the same position.
    func prepareHandoffButton() async {
        let controller = handoff ?? TVHandoffController(
            transport: { [weak session] in session?.makeClient() },
            prepare: { [viewModel] in
                guard let detail = viewModel.detail else { return nil }
                let target = viewModel.primaryTargetInfo(detail)
                return TVHandoffSubject(
                    itemId: target.itemId,
                    mediaType: detail.mediaType == "series" ? "episode" : "movie",
                    tmdbId: detail.ids.tmdb,
                    imdbId: detail.ids.imdb,
                    tvdbId: detail.ids.tvdb,
                    season: target.season,
                    episode: target.episode,
                    title: target.title,
                    seriesTitle: target.seriesTitle,
                    positionSeconds: target.startPos ?? 0
                )
            }
        )
        handoff = controller
        await controller.refreshTargets()
    }
}
