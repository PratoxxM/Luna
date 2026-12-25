import SwiftUI

/// Season picker and episode list on the detail page.
struct MobileEpisodeListSection: View {
    let detail: TvItemDetail
    let seasons: [TvSeasonSummary]
    let viewModel: MediaDetailViewModel
    let client: LunaCoreClient?
    let hideSpoilers: Bool
    let downloadManager: OfflineDownloadManager
    let localFile: (TvEpisodeCard) -> OfflineDownloadManifest?
    let onPlayOffline: (OfflineDownloadManifest) -> Void
    let onRequestDownload: (TvEpisodeCard) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            seasonPicker

            if viewModel.isLoadingEpisodes {
                ProgressView()
                    .tint(LunaTheme.champagneLight)
                    .padding(.vertical, 12)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.episodes) { episode in
                        row(episode)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var seasonPicker: some View {
        let title = Text(Self.seasonTitle(viewModel.selectedSeasonNumber))
            .font(LunaTheme.Font.sectionSerif)
            .foregroundStyle(LunaTheme.linenPrimary)
        if seasons.count > 1 {
            Menu {
                Picker("Sesong", selection: Binding(
                    get: { viewModel.selectedSeasonNumber },
                    set: { viewModel.scheduleSelectSeason($0) }
                )) {
                    ForEach(seasons, id: \.seasonNumber) { season in
                        Text(Self.seasonTitle(season.seasonNumber)).tag(season.seasonNumber)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    title
                    Image(systemName: "chevron.down")
                        .font(LunaTheme.Font.microChevron)
                        .foregroundStyle(LunaTheme.champagneLight)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Velger sesong")
        } else {
            title
        }
    }

    private static func seasonTitle(_ number: Int) -> String {
        number == 0 ? "Spesialer" : "Sesong \(number)"
    }

    private func row(_ episode: TvEpisodeCard) -> some View {
        let manifest = downloadManager.manifest(forItemId: episode.itemId)
        return HStack(spacing: 8) {
            Button {
                if let local = localFile(episode) {
                    onPlayOffline(local)
                } else {
                    viewModel.playEpisode(episode)
                }
            } label: {
                MobileEpisodeRowLabel(
                    episode: episode,
                    title: EpisodeTitleFormatter.numberedEpisodeCardTitle(episode: episode, seriesTitle: detail.title),
                    presentation: EpisodeCardPresentation(episode: episode, hideSpoilers: hideSpoilers),
                    client: client
                )
            }
            .buttonStyle(.plain)
            .disabled(episode.isUpcoming == true)

            MobileEpisodeDownloadBadgeButton(
                manifest: manifest,
                isPreparing: downloadManager.preparingItemIds.contains(episode.itemId),
                isDisabled: episode.isUpcoming == true
            ) {
                guard let manifest else {
                    onRequestDownload(episode)
                    return
                }
                switch manifest.status {
                case .completed:
                    onPlayOffline(manifest)
                case .downloading:
                    downloadManager.pauseDownload(downloadId: manifest.downloadId)
                case .paused, .queued, .failed:
                    downloadManager.resumeDownload(downloadId: manifest.downloadId)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LunaTheme.surfacePanel)
        )
    }
}

private struct MobileEpisodeRowLabel: View {
    static let artworkSize = CGSize(width: 112, height: 63)

    let episode: TvEpisodeCard
    let title: String
    let presentation: EpisodeCardPresentation
    let client: LunaCoreClient?

    private var metaLine: String? {
        presentation.isUpcoming ? (EpisodeTitleFormatter.airDate(fromBadge: episode.airDateBadge) ?? "Kommer") : episode.cardMetaDurationLabel
    }

    var body: some View {
        let synopsis = presentation.synopsis(for: episode)
        HStack(spacing: 12) {
            artwork

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(presentation.isUpcoming ? LunaTheme.sandMuted : LunaTheme.linenPrimary)
                    .lineLimit(2)
                if metaLine != nil || episode.watched {
                    HStack(spacing: 6) {
                        if let metaLine {
                            Text(metaLine)
                                .foregroundStyle(
                                    presentation.showsProgressBar || presentation.isUpcoming
                                        ? LunaTheme.champagneLight
                                        : LunaTheme.sandMuted
                                )
                                .lineLimit(1)
                        }
                        if episode.watched {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(LunaTheme.champagneLight)
                        }
                    }
                    .font(LunaTheme.Font.caption)
                }
                if let synopsis {
                    Text(synopsis)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            EpisodeTitleFormatter.spoken(
                [title, metaLine, episode.watched ? "Sett" : nil, synopsis].compactMap { $0 }.joined(separator: ", ")
            )
        )
    }

    private var artwork: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let isMasked = presentation.hidesSpoilers
        return CachedArtworkView(
            url: client?.resolveArtworkURL(episode.stillUrl, target: .landscape2x),
            client: client,
            maxPixelSize: isMasked ? 120 : 320,
            placeholderSymbol: presentation.isUpcoming ? "calendar" : "tv"
        )
        .frame(width: Self.artworkSize.width, height: Self.artworkSize.height)
        .scaleEffect(isMasked ? 1.15 : 1)
        .blur(radius: isMasked ? 11 : 0)
        .opacity(presentation.isUpcoming ? 0.65 : 1)
        .overlay {
            if isMasked { LunaTheme.espressoBase.opacity(0.30) }
        }
        .overlay(alignment: .bottom) {
            if presentation.showsProgressBar {
                Capsule()
                    .fill(LunaTokens.Surface.canvas.opacity(0.72))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(LunaTheme.champagneLight)
                            .frame(width: (Self.artworkSize.width - 12) * presentation.percent / 100)
                    }
                    .frame(width: Self.artworkSize.width - 12, height: 3.5)
                    .padding(.bottom, 6)
            }
        }
        .clipShape(shape)
    }
}
