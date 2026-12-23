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
            VStack(alignment: .leading, spacing: 24) {
                headerRow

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
                    if let spotlight = viewModel.homePayload?.tonight?.item ?? rows.first?.items.first {
                        spotlightBanner(spotlight)
                    }
                    ForEach(rows) { row in
                        MobileShelfSection(row: row, client: session.makeClient())
                    }
                }
            }
            .padding(.bottom, 28)
        }
        .background(MobileAmbientBackground())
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
        return VStack(alignment: .leading, spacing: 18) {
            if !continueEntries.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Fortsett å se")
                        .font(LunaTheme.Font.sectionTitle)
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
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Lagret på denne enheten")
                            .font(LunaTheme.Font.sectionTitle)
                            .foregroundStyle(LunaTheme.linenPrimary)
                        Spacer()
                        MobileFilterPill(title: "Se alle", isSelected: true, action: onOpenDownloads)
                    }
                    .padding(.horizontal, 16)

                    ForEach(downloadManager.completedManifests.prefix(8)) { manifest in
                        offlineDirectPlayCard(manifest, progress: nil)
                    }
                }
            }
        }
    }

    private func offlineDirectPlayCard(
        _ manifest: OfflineDownloadManifest,
        progress: OfflineProgressEvent?
    ) -> some View {
        Button {
            onPlayOffline(manifest)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: "play.circle.fill")
                        .font(LunaTheme.Font.cardPlaceholderIcon)
                        .foregroundStyle(LunaTheme.champagneLight)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(manifest.mediaMetadata.displayGroupTitle)
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.linenPrimary)
                            .lineLimit(1)
                        Text(manifest.mediaMetadata.episodeCodeLabel ?? manifest.qualitySummary)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.sandMuted)
                            .lineLimit(1)
                    }
                    Spacer()
                    MobileChipBadge(
                        text: manifest.qualityProfile.compactLabel,
                        highlighted: manifest.qualityProfile == .oledHdr
                    )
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

    private var headerRow: some View {
        HStack {
            HStack(spacing: 8) {
                LunaCrescentShape()
                    .fill(LunaTheme.champagneLight)
                    .frame(width: 22, height: 22)
                Text("Luna")
                    .font(LunaTheme.Font.titleSerif)
                    .foregroundStyle(LunaTheme.linenPrimary)
            }
            Spacer()
            MobileAudioRouteBadge(classification: routeClassification)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func spotlightBanner(_ card: TvMediaCard) -> some View {
        NavigationLink(value: MobileRouteItem(card: card)) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(height: 220)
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
                    HStack(spacing: 8) {
                        if let year = card.year {
                            Text(String(year))
                                .font(LunaTheme.Font.caption)
                                .foregroundStyle(LunaTheme.sandMuted)
                        }
                        if card.availability?.isPhysicalLocal == true {
                            MobileChipBadge(text: "Klar nå", highlighted: false)
                        }
                    }
                }
                .padding(16)
            }
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }
}
