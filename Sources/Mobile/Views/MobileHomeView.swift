import SwiftUI

struct MobileHomeView: View {
    let session: AppSessionStore
    @Bindable var viewModel: HomeViewModel
    let routeClassification: AudioRouteClassification
    let downloadManager: OfflineDownloadManager
    let progressQueue: OfflineProgressQueue
    let syncCoordinator: OfflineSyncCoordinator
    let onOpenDownloads: () -> Void
    let onPlayOffline: (OfflineDownloadManifest) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var displayedRows: [TvShelfRow] {
        OfflineProgressQueue.mergeIntoContinueWatching(
            serverRows: viewModel.visibleRows,
            localProgress: progressQueue.progressOverridingServerRows(
                serverIsReachable: syncCoordinator.isServerReachable
            ),
            downloadedManifests: downloadManager.completedManifests
        )
    }

    private var offlineOnlyMode: Bool {
        // Cached server rows would only lead to network errors while downloads can be played.
        !syncCoordinator.isServerReachable
            && (viewModel.visibleRows.isEmpty || !downloadManager.completedManifests.isEmpty)
    }

    var body: some View {
        // Merged once per update, not once per place it is used.
        let rows = displayedRows
        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if offlineOnlyMode {
                    offlineLandingSection(rows: rows)
                } else if viewModel.isInitialColdFetch && rows.isEmpty {
                    MobileLoadingView(message: "Henter kveldens filmer og serier…")
                        .frame(minHeight: 320)
                } else if let error = viewModel.errorMessage, rows.isEmpty {
                    VStack(spacing: 16) {
                        MobileStateView(
                            title: "Kunne ikke laste Hjem",
                            message: error,
                            systemImage: "wifi.exclamationmark",
                            retryTitle: "Prøv igjen"
                        ) {
                            Task { await viewModel.revalidateHome(forceUnconditional: true, session: session) }
                        }
                        if !downloadManager.completedManifests.isEmpty {
                            MobileSecondaryButton(
                                title: "Åpne nedlastinger",
                                systemImage: "arrow.down.circle.fill",
                                action: onOpenDownloads
                            )
                        }
                    }
                    .frame(minHeight: 320)
                } else {
                    let lifted = rows.liftingSpotlight(preferred: viewModel.homePayload?.tonight?.item)
                    if let spotlight = lifted.spotlight {
                        spotlightBanner(spotlight)
                    }
                    ForEach(lifted.rows) { row in
                        MobileShelfSection(row: row, client: session.makeClient())
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(MobileAmbientBackground())
        .navigationTitle(sizeClass == .regular ? MobileTab.home.title : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The iPad sidebar already carries the brand and the audio route.
            if sizeClass != .regular {
                ToolbarItem(placement: .topBarLeading) { MobileBrandMark() }
                    .sharedBackgroundVisibility(.hidden)
                if routeClassification.isWorthAnnouncing {
                    ToolbarItem(placement: .topBarTrailing) {
                        MobileAudioRouteBadge(classification: routeClassification)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
        }
        .refreshable {
            await viewModel.revalidateHome(forceUnconditional: true, session: session)
        }
        .onChange(of: viewModel.visibleRows, initial: true) { _, rows in
            guard syncCoordinator.isServerReachable else { return }
            progressQueue.adoptServerProgress(rows: rows, downloadedManifests: downloadManager.completedManifests)
        }
        .task {
            await viewModel.handleActivation(session: session, isActiveTab: true)
        }
        .onChange(of: session.homeRefreshNonce) { _, next in
            viewModel.handleHomeRefreshNonceChange(next, isActiveTab: true, session: session)
        }
    }

    private func offlineContinueManifests(
        rows: [TvShelfRow]
    ) -> [(manifest: OfflineDownloadManifest, progress: OfflineProgressEvent?)] {
        var seen = Set<String>()
        var results: [(manifest: OfflineDownloadManifest, progress: OfflineProgressEvent?)] = []
        for row in rows where row.rowId == "medialogg-continue" {
            for card in row.items {
                guard let manifest = OfflineLibraryLookup.completed(
                    itemId: card.itemId,
                    tmdbId: card.ids.tmdb,
                    season: card.progress?.season,
                    episode: card.progress?.episode,
                    in: downloadManager.completedManifests
                ), seen.insert(manifest.downloadId).inserted else { continue }
                results.append((manifest: manifest, progress: progressQueue.localProgress(for: manifest.mediaMetadata)))
            }
        }
        return results
    }

    private func offlineLandingSection(rows: [TvShelfRow]) -> some View {
        let continueEntries = offlineContinueManifests(rows: rows)
        let continueIds = Set(continueEntries.map(\.manifest.downloadId))
        let otherManifests = downloadManager.completedManifests.filter { !continueIds.contains($0.downloadId) }
        return VStack(alignment: .leading, spacing: 18) {
            if !continueEntries.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Fortsett å se")
                        .font(LunaTheme.Font.sectionSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .padding(.horizontal, 16)

                    ForEach(continueEntries, id: \.manifest.downloadId) { entry in
                        offlineDirectPlayCard(entry.manifest, progress: entry.progress)
                    }
                }
            }

            if downloadManager.completedManifests.isEmpty {
                MobileStateView(
                    title: "Ingen nedlastede titler ennå",
                    message: "Du er frakoblet fra LunaCore. Koble til hjemmenettet for å strømme eller laste ned innhold.",
                    systemImage: "airplane"
                )
                .frame(minHeight: 260)
            } else if !otherManifests.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Lagret på denne enheten")
                            .font(LunaTheme.Font.sectionSerif)
                            .foregroundStyle(LunaTheme.linenPrimary)
                        Spacer()
                        MobileFilterPill(title: "Se alle", isSelected: true, action: onOpenDownloads)
                    }
                    .padding(.horizontal, 16)

                    ForEach(otherManifests.prefix(8)) { manifest in
                        offlineDirectPlayCard(manifest, progress: nil)
                    }
                }
            }
        }
        .mobileReadableWidth()
    }

    private func offlineDirectPlayCard(
        _ manifest: OfflineDownloadManifest,
        progress: OfflineProgressEvent?
    ) -> some View {
        let offlineLine = [manifest.mediaMetadata.episodeDisplayCode, manifest.qualityProfile.compactLabel]
            .compactMap { $0 }
            .joined(separator: " · ")
        return Button {
            onPlayOffline(manifest)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    MobileLocalPosterView(
                        url: downloadManager.storage.posterFileURL(for: manifest),
                        placeholderSymbol: manifest.mediaMetadata.isEpisode ? "tv" : "film"
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(manifest.mediaMetadata.displayGroupTitle)
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.linenPrimary)
                            .lineLimit(1)
                        Text(offlineLine)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.sandMuted)
                            .lineLimit(1)
                            .accessibilityLabel(EpisodeTitleFormatter.spoken(offlineLine))
                    }
                    Spacer()
                    Image(systemName: "play.circle.fill")
                        .font(LunaTheme.Font.cardPlaceholderIcon)
                        .foregroundStyle(LunaTheme.champagneLight)
                }
                if let progress, !progress.completed, progress.positionSeconds > 15 {
                    ProgressView(value: progress.progressFraction)
                        .tint(LunaTheme.champagneLight)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LunaTheme.surfacePanel)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private func spotlightLine(_ card: TvMediaCard) -> String? {
        let parts = [card.year.map(String.init), card.displayEpisodeCode, card.handheldContinueSubtitle].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func spotlightBanner(_ card: TvMediaCard) -> some View {
        NavigationLink(value: MobileRouteItem(card: card)) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(height: sizeClass == .regular ? 340 : 230)
                    .overlay {
                        CachedArtworkView(
                            url: session.makeClient()?.resolveArtworkURL(card.preferredLandscapePath ?? card.posterUrl, target: .landscape2x),
                            client: session.makeClient(),
                            maxPixelSize: 1080,
                            blurHash: card.blurHash,
                            dominantColor: card.dominantColor,
                            placeholderSymbol: "film"
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        LinearGradient(
                            colors: [.clear, LunaTokens.Surface.canvas.opacity(0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(LunaTheme.warmSpecular.opacity(0.12), lineWidth: 0.8)
                    )

                VStack(alignment: .leading, spacing: 6) {
                    if let reason = viewModel.tonightReasonLabel {
                        MobileChipBadge(text: reason, highlighted: true)
                    }
                    Text(card.title)
                        .font(LunaTheme.Font.titleSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .lineLimit(2)
                    if let line = spotlightLine(card) {
                        Text(line)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.linenPrimary.opacity(0.82))
                            .lineLimit(1)
                            .accessibilityLabel(EpisodeTitleFormatter.spoken(line))
                    }
                    if let percent = card.progress?.percent, percent > 1, percent < 99 {
                        ProgressView(value: percent / 100)
                            .tint(LunaTheme.champagneLight)
                            .frame(maxWidth: 260)
                            .padding(.top, 2)
                    }
                }
                .padding(16)
            }
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }
}
