import SwiftUI

struct MobileDetailView: View {
    let mediaType: String
    let itemId: String
    let initialTitle: String
    let session: AppSessionStore
    let downloadManager: OfflineDownloadManager
    let progressQueue: OfflineProgressQueue?
    let onPlayOffline: (OfflineDownloadManifest) -> Void

    @State var viewModel: MediaDetailViewModel
    @State private var qualityRequest: OfflineQualityRequest?
    @State private var showBatchChoice = false
    @State var handoff: TVHandoffController?
    @State private var showHandoffSheet = false

    init(
        mediaType: String,
        itemId: String,
        initialTitle: String,
        session: AppSessionStore,
        downloadManager: OfflineDownloadManager = .shared,
        progressQueue: OfflineProgressQueue? = nil,
        onPlayOffline: @escaping (OfflineDownloadManifest) -> Void = { _ in }
    ) {
        self.mediaType = mediaType
        self.itemId = itemId
        self.initialTitle = initialTitle
        self.session = session
        self.downloadManager = downloadManager
        self.progressQueue = progressQueue
        self.onPlayOffline = onPlayOffline
        _viewModel = State(initialValue: MediaDetailViewModel(
            mediaType: mediaType,
            itemId: itemId,
            initialTitle: initialTitle
        ))
    }

    nonisolated static func makeScopeKey(
        mediaType: String,
        itemId: String,
        roomName: String,
        hardwareProfile: String
    ) -> String {
        "\(mediaType)#\(itemId)#\(roomName)#\(hardwareProfile)"
    }

    private var scopeKey: String {
        Self.makeScopeKey(
            mediaType: mediaType,
            itemId: itemId,
            roomName: session.roomName,
            hardwareProfile: session.hardwareProfile
        )
    }

    var body: some View {
        ScrollView {
            if let detail = viewModel.detail {
                detailContent(detail)
            } else if viewModel.isLoading {
                MobileLoadingView(message: "Henter detaljer for \(initialTitle)…")
                    .frame(minHeight: 360)
            } else {
                VStack(spacing: 16) {
                    MobileStateView(
                        title: initialTitle,
                        message: viewModel.errorMessage ?? "Kunne ikke vise detaljer for tittelen.",
                        systemImage: "exclamationmark.triangle",
                        retryTitle: "Prøv igjen"
                    ) {
                        Task { await viewModel.reloadFromError() }
                    }
                    offlinePlaybackButtons
                }
                .frame(minHeight: 360)
            }
        }
        .background(MobileAmbientBackground())
        .navigationTitle(viewModel.detail?.title ?? initialTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $viewModel.sourcePickerContext) { ctx in
            MobileSourcePickerSheet(
                context: ctx,
                client: session.makeClient(),
                onUnauthorized: { session.unpairDevice() },
                onPick: { picked, reusedToken in
                    viewModel.launchSelectedSource(
                        picked,
                        reusedToken: reusedToken,
                        context: ctx
                    )
                    viewModel.sourcePickerContext = nil
                }
            )
            .presentationDetents([.medium, .large])
            .presentationBackground(LunaTheme.surfacePanel)
        }
        .sheet(item: $qualityRequest) { req in
            OfflineQualitySheet(
                request: req,
                availableBytes: downloadManager.availableDiskSpaceBytes(),
                allowCellular: downloadManager.allowCellularDownloads
            )
            .presentationDetents([.medium])
            .presentationBackground(LunaTheme.surfacePanel)
        }
        .sheet(isPresented: $showHandoffSheet) {
            if let handoff {
                MobileTVHandoffSheet(controller: handoff)
                    .presentationDetents([.medium])
                    .presentationBackground(LunaTheme.surfacePanel)
            }
        }
        .onAppear {
            viewModel.bind(sessionContext: session)
        }
        .task {
            await prepareHandoffButton()
            if PreviewLaunchConfiguration.current?.snapshotState == "handoff" { showHandoffSheet = true }
        }
        .task(id: scopeKey) {
            await viewModel.handleTaskAppearance(scopeKey: scopeKey, sessionContext: session)
        }
        .onChange(of: viewModel.episodes, initial: true) { _, _ in
            adoptServerProgressForDownloads()
        }
        .onChange(of: viewModel.detail) { _, _ in
            adoptServerProgressForDownloads()
        }
        .onChange(of: session.detailRefreshNonce) { _, next in
            viewModel.handleDetailRefreshNonceChange(next)
        }
        .onChange(of: session.activePlaybackTarget) { old, next in
            viewModel.handlePlaybackTargetChange(oldTarget: old, newTarget: next)
        }
        .onDisappear {
            viewModel.handleDisappear(sessionContext: session)
        }
    }

    private func detailContent(_ detail: TvItemDetail) -> some View {
        let client = session.makeClient()
        return VStack(alignment: .leading, spacing: 20) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(height: 240)
                    .overlay {
                        CachedArtworkView(
                            url: client?.resolveArtworkURL(
                                detail.backdropUrl ?? detail.cardBackdropUrl ?? detail.posterUrl,
                                target: .landscape2x
                            ),
                            client: client,
                            maxPixelSize: 1280,
                            blurHash: detail.blurHash,
                            dominantColor: detail.dominantColor,
                            placeholderSymbol: "film"
                        )
                    }
                    .clipped()
                    .overlay(
                        LinearGradient(
                            colors: [.clear, LunaTokens.Surface.canvas.opacity(0.95)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                VStack(alignment: .leading, spacing: 6) {
                    Text(detail.title)
                        .font(LunaTheme.Font.titleSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                    metadataStrip(detail)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }

            VStack(alignment: .leading, spacing: 14) {
                if let errorBanner = viewModel.mutationErrorBanner, !errorBanner.isEmpty {
                    inlineBanner(errorBanner, color: LunaTheme.terracottaAlert)
                } else if let infoBanner = viewModel.statusInfoBanner, !infoBanner.isEmpty {
                    inlineBanner(infoBanner, color: LunaTheme.champagneLight)
                }

                if let downloadError = downloadManager.activeErrorBanner, !downloadError.isEmpty {
                    Button {
                        downloadManager.clearErrorBanner()
                    } label: {
                        inlineBanner(downloadError, color: LunaTheme.terracottaAlert)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Lukker meldingen")
                }

                let local = primaryDownload(for: detail)
                MobilePrimaryButton(
                    title: viewModel.primaryPlayLabel(detail) + (local == nil ? "" : " · nedlastet"),
                    systemImage: "play.fill"
                ) {
                    if let local {
                        onPlayOffline(local)
                    } else {
                        viewModel.launchPrimaryPlayback()
                    }
                }

                MobileFlowLayout(spacing: 10) {
                    if handoff?.isAvailable == true {
                        MobileSecondaryButton(title: "Spill på TV", systemImage: "appletv") {
                            showHandoffSheet = true
                        }
                    }

                    MobileSecondaryButton(
                        title: detail.inWatchlist ? "I huskelisten" : "Huskeliste",
                        systemImage: detail.inWatchlist ? "bookmark.fill" : "bookmark"
                    ) {
                        Task { await viewModel.toggleWatchlist() }
                    }
                    MobileSecondaryButton(
                        title: "Kilde",
                        systemImage: "slider.horizontal.3"
                    ) {
                        viewModel.openPrimarySourcePicker()
                    }

                    if detail.mediaType == "movie" {
                        MobileMovieDownloadButton(
                            manifest: downloadManager.manifest(forItemId: detail.itemId),
                            isPreparing: downloadManager.preparingItemIds.contains(detail.itemId),
                            onStartDownload: {
                                qualityRequest = OfflineQualityRequest(
                                    title: detail.title,
                                    isEpisode: false,
                                    isBatch: false,
                                    batchCount: 1
                                ) { profile in
                                    guard let client = session.makeClient() else { return }
                                    Task {
                                        await downloadManager.enqueueDownload(
                                            itemId: detail.itemId,
                                            mediaType: "movie",
                                            tmdbId: detail.ids.tmdb,
                                            imdbId: detail.ids.imdb,
                                            tvdbId: detail.ids.tvdb,
                                            title: detail.title,
                                            qualityProfile: profile,
                                            client: client
                                        )
                                    }
                                }
                            },
                            onPlayOffline: onPlayOffline,
                            onPauseResume: { m in
                                if m.status == .downloading {
                                    downloadManager.pauseDownload(downloadId: m.downloadId)
                                } else {
                                    downloadManager.resumeDownload(downloadId: m.downloadId)
                                }
                            }
                        )
                    } else {
                        batchDownloadButton(detail)
                    }
                }

                if let overview = detail.overviewNo ?? detail.overview ?? detail.overviewEn,
                   !overview.isEmpty {
                    Text(overview)
                        .lunaEditorialBodyStyle()
                }

                if let seasons = detail.seasons, !seasons.isEmpty {
                    seasonsSection(detail, seasons: seasons)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
    }

    private func batchDownloadButton(_ detail: TvItemDetail) -> some View {
        let pending = OfflineDownloadPolicy.nextEpisodesToDownload(viewModel.episodes, count: nil) {
            downloadManager.manifest(forItemId: $0.itemId) != nil
        }.count
        return MobileSecondaryButton(title: "Last ned episoder…", systemImage: "arrow.down.circle") {
            showBatchChoice = true
        }
        .disabled(pending == 0)
        .confirmationDialog("Last ned usette episoder", isPresented: $showBatchChoice, titleVisibility: .visible) {
            ForEach([3, 5, 10].filter { $0 < pending }, id: \.self) { count in
                Button("Neste \(count)") { requestBatch(detail, count: count) }
            }
            if pending > 0 {
                Button("Resten av sesongen (\(pending))") { requestBatch(detail, count: pending) }
            }
        }
    }

    private func requestBatch(_ detail: TvItemDetail, count: Int) {
        qualityRequest = OfflineQualityRequest(
            title: detail.title,
            isEpisode: true,
            isBatch: true,
            batchCount: count
        ) { profile in
            guard let client = session.makeClient() else { return }
            Task {
                await downloadManager.enqueueNextUnwatchedEpisodes(
                    detail: detail,
                    episodes: viewModel.episodes,
                    count: count,
                    qualityProfile: profile,
                    client: client
                )
            }
        }
    }

    private func inlineBanner(_ message: String, color: Color) -> some View {
        Text(message)
            .font(LunaTheme.Font.caption)
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(color.opacity(0.32), lineWidth: 0.8)
            )
    }

    private func metadataStrip(_ detail: TvItemDetail) -> some View {
        HStack(spacing: 8) {
            if let year = detail.year {
                Text(String(year))
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
            }
            if let runtime = detail.runtimeSeconds, runtime > 0 {
                Text("\(Int((runtime / 60.0).rounded())) min")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
            }
            if let rating = detail.imdbRating ?? detail.voteAverage, rating > 0 {
                Text(LunaCopy.formatRating(rating))
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.champagneLight)
            }
            if detail.availability?.isPhysicalLocal == true {
                MobileChipBadge(text: "Klar nå", highlighted: true)
            }
        }
    }

    private func seasonsSection(_ detail: TvItemDetail, seasons: [TvSeasonSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(seasons, id: \.seasonNumber) { season in
                        MobileFilterPill(
                            title: season.seasonNumber == 0 ? "Spesialer" : "Sesong \(season.seasonNumber)",
                            isSelected: viewModel.selectedSeasonNumber == season.seasonNumber
                        ) {
                            viewModel.scheduleSelectSeason(season.seasonNumber)
                        }
                    }
                }
            }

            if viewModel.isLoadingEpisodes {
                ProgressView()
                    .tint(LunaTheme.champagneLight)
                    .padding(.vertical, 12)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.episodes) { ep in
                        episodeRow(detail: detail, ep: ep)
                    }
                }
            }
        }
    }

    private func episodeRow(detail: TvItemDetail, ep: TvEpisodeCard) -> some View {
        let epManifest = downloadManager.manifest(forItemId: ep.itemId)
        return HStack(spacing: 8) {
            Button {
                if let local = download(for: ep, in: detail) {
                    onPlayOffline(local)
                } else {
                    viewModel.playEpisode(ep)
                }
            } label: {
                HStack(spacing: 12) {
                    CachedArtworkView(
                        url: session.makeClient()?.resolveArtworkURL(ep.stillUrl, target: .landscape2x),
                        client: session.makeClient(),
                        maxPixelSize: 320,
                        placeholderSymbol: "tv"
                    )
                    .frame(width: 112, height: 63)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(ep.codeLabel) · \(ep.nonGenericTitle ?? ep.title)")
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(ep.isUpcoming == true ? LunaTheme.sandMuted : LunaTheme.linenPrimary)
                            .lineLimit(2)
                        if let overview = ep.overview, !overview.isEmpty {
                            Text(overview)
                                .font(LunaTheme.Font.caption)
                                .foregroundStyle(LunaTheme.sandMuted)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 4)
                    if ep.watched {
                        Image(systemName: "checkmark.circle.fill")
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.champagneLight)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(ep.isUpcoming == true)

            MobileEpisodeDownloadBadgeButton(
                manifest: epManifest,
                isPreparing: downloadManager.preparingItemIds.contains(ep.itemId),
                isDisabled: ep.isUpcoming == true
            ) {
                if let epManifest {
                    switch epManifest.status {
                    case .completed:
                        onPlayOffline(epManifest)
                    case .downloading:
                        downloadManager.pauseDownload(downloadId: epManifest.downloadId)
                    case .paused, .queued, .failed:
                        downloadManager.resumeDownload(downloadId: epManifest.downloadId)
                    }
                } else {
                    qualityRequest = OfflineQualityRequest(
                        title: "\(detail.title) · \(ep.seasonEpisodeCode)",
                        isEpisode: true,
                        isBatch: false,
                        batchCount: 1
                    ) { profile in
                        guard let client = session.makeClient() else { return }
                        Task {
                            await downloadManager.enqueueDownload(
                                itemId: ep.itemId,
                                mediaType: "episode",
                                tmdbId: detail.ids.tmdb,
                                imdbId: detail.ids.imdb,
                                tvdbId: detail.ids.tvdb,
                                season: ep.seasonNumber,
                                episode: ep.episodeNumber,
                                title: ep.title,
                                seriesTitle: detail.title,
                                qualityProfile: profile,
                                client: client
                            )
                        }
                    }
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
