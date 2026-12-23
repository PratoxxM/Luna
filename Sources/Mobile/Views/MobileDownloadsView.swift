import SwiftUI

struct MobileDownloadsView: View {
    let session: AppSessionStore
    @Bindable var downloadManager: OfflineDownloadManager
    let progressQueue: OfflineProgressQueue
    let syncCoordinator: OfflineSyncCoordinator
    let onPlayOffline: (OfflineDownloadManifest) -> Void

    private var completedMovies: [OfflineDownloadManifest] {
        downloadManager.completedManifests.filter { !$0.mediaMetadata.isEpisode }
    }

    private var completedSeriesGroups: [(title: String, episodes: [OfflineDownloadManifest])] {
        let eps = downloadManager.completedManifests.filter { $0.mediaMetadata.isEpisode }
        let grouped = Dictionary(grouping: eps) { $0.mediaMetadata.displayGroupTitle }
        return grouped
            .map { key, values in
                let sorted = values.sorted { lhs, rhs in
                    let ls = lhs.mediaMetadata.season ?? 0
                    let rs = rhs.mediaMetadata.season ?? 0
                    if ls != rs { return ls < rs }
                    return (lhs.mediaMetadata.episode ?? 0) < (rhs.mediaMetadata.episode ?? 0)
                }
                return (title: key, episodes: sorted)
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var hasFinishedWatched: Bool {
        downloadManager.completedManifests.contains {
            progressQueue.localProgress(for: $0.mediaMetadata)?.completed == true
        }
    }

    var body: some View {
        List {
            if let banner = downloadManager.activeErrorBanner, !banner.isEmpty {
                Section {
                    HStack {
                        Text(banner)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.terracottaAlert)
                        Spacer()
                        Button {
                            downloadManager.clearErrorBanner()
                        } label: {
                            Image(systemName: "xmark")
                                .font(LunaTheme.Font.badge)
                                .foregroundStyle(LunaTheme.sandMuted)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Lukk melding")
                    }
                    .listRowBackground(LunaTheme.terracottaAlert.opacity(0.12))
                }
            }

            Section {
                storageHeaderCard
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if !downloadManager.activeOrQueuedManifests.isEmpty {
                Section {
                    ForEach(downloadManager.activeOrQueuedManifests) { manifest in
                        activeDownloadRow(manifest)
                            .listRowBackground(LunaTheme.surfacePanel)
                            .swipeActions(edge: .trailing) {
                                Button("Avbryt", role: .destructive) {
                                    downloadManager.cancelDownload(downloadId: manifest.downloadId)
                                }
                            }
                    }
                } header: {
                    sectionHeader("Pågår og i kø")
                }
            }

            if !completedMovies.isEmpty {
                Section {
                    ForEach(completedMovies) { manifest in
                        completedRow(manifest)
                            .listRowBackground(LunaTheme.surfacePanel)
                            .swipeActions(edge: .trailing) {
                                Button("Slett", role: .destructive) {
                                    downloadManager.deleteDownload(downloadId: manifest.downloadId)
                                }
                            }
                    }
                } header: {
                    sectionHeader("Filmer")
                }
            }

            ForEach(completedSeriesGroups, id: \.title) { group in
                Section {
                    ForEach(group.episodes) { manifest in
                        completedRow(manifest)
                            .listRowBackground(LunaTheme.surfacePanel)
                            .swipeActions(edge: .trailing) {
                                Button("Slett", role: .destructive) {
                                    downloadManager.deleteDownload(downloadId: manifest.downloadId)
                                }
                            }
                    }
                } header: {
                    sectionHeader(group.title)
                }
            }

            if downloadManager.manifests.isEmpty {
                Section {
                    MobileStateView(
                        title: "Ingen nedlastinger ennå",
                        message: "Last ned filmer eller episoder fra detaljsiden for å se offline på fly eller reise.",
                        systemImage: "arrow.down.circle"
                    )
                    .frame(minHeight: 280)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 8, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .mobileReadableWidth(760)
        .background(MobileAmbientBackground())
        .navigationTitle("Nedlastinger")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            downloadManager.reloadFromDisk()
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(LunaTheme.Font.sectionSerif)
            .foregroundStyle(LunaTheme.linenPrimary)
            .textCase(nil)
    }

    private var storageHeaderCard: some View {
        let usedStr = LunaByteFormatter.formatBinarySize(bytes: downloadManager.totalUsedBytes, gbDecimals: 1) ?? "0 MB"
        let freeStr = downloadManager.availableDiskSpaceBytes()
            .flatMap { LunaByteFormatter.formatBinarySize(bytes: $0, gbDecimals: 1) } ?? "—"
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lagring offline")
                        .font(LunaTheme.Font.sectionSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                    Text("Brukt: \(usedStr) · Ledig: \(freeStr)")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                }
                Spacer()
                if hasFinishedWatched {
                    MobileFilterPill(title: "Fjern ferdigsette", isSelected: false) {
                        _ = downloadManager.removeFinishedWatchedDownloads(queue: progressQueue)
                    }
                }
            }

            Toggle("Tillat mobildata for nedlasting", isOn: $downloadManager.allowCellularDownloads)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.linenPrimary)
                .tint(LunaTheme.champagneLight)

            if progressQueue.pendingCount > 0 {
                HStack {
                    Text(progressQueue.pendingCount == 1
                         ? "1 endring venter på synk"
                         : "\(progressQueue.pendingCount) endringer venter på synk")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.champagneLight)
                    Spacer()
                    if syncCoordinator.isSyncing {
                        ProgressView().tint(LunaTheme.champagneLight)
                    } else {
                        MobileFilterPill(title: "Synkroniser nå", isSelected: true) {
                            Task {
                                await syncCoordinator.flushIfPossible(transport: session.makeClient())
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LunaTheme.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(LunaTheme.warmSpecular.opacity(0.08), lineWidth: 0.8)
        )
    }

    private func activeDownloadRow(_ manifest: OfflineDownloadManifest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                localPosterView(manifest)
                VStack(alignment: .leading, spacing: 3) {
                    Text(displayTitle(for: manifest))
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(manifest.qualityProfile.compactLabel) · \(statusLabel(for: manifest))")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(manifest.status == .failed ? LunaTheme.terracottaAlert : LunaTheme.sandMuted)
                    if let err = manifest.errorMessage, !err.isEmpty {
                        Text(err)
                            .font(LunaTheme.Font.badge)
                            .foregroundStyle(LunaTheme.terracottaAlert)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 6)
                activeActionButtons(for: manifest)
            }

            ProgressView(value: manifest.progressFraction)
                .tint(manifest.status == .failed ? LunaTheme.terracottaAlert : LunaTheme.champagneLight)
        }
        .padding(.vertical, 4)
    }

    private func activeActionButtons(for manifest: OfflineDownloadManifest) -> some View {
        HStack(spacing: 2) {
            switch manifest.status {
            case .downloading:
                Button {
                    downloadManager.pauseDownload(downloadId: manifest.downloadId)
                } label: {
                    Image(systemName: "pause.circle.fill")
                        .font(LunaTheme.Font.cardPlaceholderIcon)
                        .foregroundStyle(LunaTheme.champagneLight)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause nedlasting")
            case .paused, .failed, .queued:
                Button {
                    downloadManager.resumeDownload(downloadId: manifest.downloadId)
                } label: {
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .font(LunaTheme.Font.cardPlaceholderIcon)
                        .foregroundStyle(LunaTheme.champagneLight)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Gjenoppta nedlasting")
            case .completed:
                EmptyView()
            }
            Button {
                downloadManager.cancelDownload(downloadId: manifest.downloadId)
            } label: {
                Image(systemName: "xmark.circle")
                    .font(LunaTheme.Font.listRowIcon)
                    .foregroundStyle(LunaTheme.sandMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Avbryt nedlasting")
        }
    }

    private func completedRow(_ manifest: OfflineDownloadManifest) -> some View {
        let localProg = progressQueue.localProgress(for: manifest.mediaMetadata)
        let sizeStr = LunaByteFormatter.formatBinarySize(bytes: manifest.sizeBytes, gbDecimals: 1) ?? "—"
        return Button {
            onPlayOffline(manifest)
        } label: {
            HStack(spacing: 12) {
                localPosterView(manifest)
                VStack(alignment: .leading, spacing: 4) {
                    Text(displayTitle(for: manifest))
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text([
                        manifest.qualityProfile.compactLabel,
                        sizeStr,
                        manifest.subtitles.isEmpty ? nil : "\(manifest.subtitles.count) tekst"
                    ].compactMap { $0 }.joined(separator: " · "))
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                    if let localProg, !localProg.completed, localProg.positionSeconds > 15 {
                        ProgressView(value: localProg.progressFraction)
                            .tint(LunaTheme.champagneLight)
                    } else if localProg?.completed == true {
                        Text("Sett")
                            .font(LunaTheme.Font.badge)
                            .foregroundStyle(LunaTheme.champagneLight)
                    }
                }
                Spacer()
                Image(systemName: "play.circle.fill")
                    .font(LunaTheme.Font.cardPlaceholderIcon)
                    .foregroundStyle(LunaTheme.champagneLight)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private func localPosterView(_ manifest: OfflineDownloadManifest) -> some View {
        MobileLocalPosterView(
            url: downloadManager.storage.posterFileURL(for: manifest),
            placeholderSymbol: manifest.mediaMetadata.isEpisode ? "tv" : "film"
        )
    }

    private func displayTitle(for manifest: OfflineDownloadManifest) -> String {
        let meta = manifest.mediaMetadata
        if meta.isEpisode, let code = meta.episodeCodeLabel {
            return "\(code) · \(meta.title)"
        }
        return meta.title
    }

    private func statusLabel(for manifest: OfflineDownloadManifest) -> String {
        let pct = Int((manifest.progressFraction * 100.0).rounded())
        switch manifest.status {
        case .queued: return "I kø"
        case .downloading: return "Laster ned \(pct) %"
        case .paused: return "Pauset \(pct) %"
        case .failed: return "Feilet"
        case .completed: return "Klar"
        }
    }
}
