#if DEBUG
import SwiftUI
import UIKit
import LunaEngine

/// Deterministic mock-data root for `-uiSnapshotState`. Never reads or syncs with a real server.
/// Add `-uiSnapshotLandscape YES` to capture any state sideways.
struct MobileSnapshotRootView: View {
    let screen: PreviewScreenTarget
    let state: String?
    let session: AppSessionStore
    let playbackEngine: LunaPlaybackEngine
    let downloadManager: OfflineDownloadManager
    let progressQueue: OfflineProgressQueue
    let syncCoordinator: OfflineSyncCoordinator

    @State private var downloadFixtures: OfflineDownloadManager? = nil

    private var needsDownloadFixtures: Bool { state == "downloads" || state == "offline" }

    var body: some View {
        content
            .onAppear {
                // Off by default in the app; the series page is where the masking has to be seen.
                if screen == .detailSeasons { session.comfort.hideEpisodeSpoilers = true }
                if needsDownloadFixtures { downloadFixtures = Self.makeDownloadFixtures() }
                if state == "offline" { syncCoordinator.markReachability(false) }
                if UserDefaults.standard.bool(forKey: "uiSnapshotLandscape") { Self.rotateToLandscape() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch screen {
        case .detailMovie:
            detail(mediaType: "movie", itemId: "movie:tmdb:693134", title: "Dune: Part Two")
        case .detailSeasons:
            detail(mediaType: "series", itemId: "series:tmdb:246810", title: "Luksusfellen")
        case .playback503:
            ZStack {
                LunaTheme.oledBlack.ignoresSafeArea()
                MobilePlaybackFailureView(
                    message: "Kildene svarer ikke akkurat nå. Prøv igjen om litt.",
                    kind: .temporarilyUnavailable,
                    onRetry: {},
                    onClose: {}
                )
            }
        case .playerOsd:
            MobilePlayerOSDSnapshotView(session: session, engine: playbackEngine)
        default:
            if needsDownloadFixtures {
                if let downloadFixtures {
                    shell(downloadManager: downloadFixtures)
                } else {
                    // `onAppear` never runs on an empty view, so there must be something to show first.
                    LunaTheme.oledBlack.ignoresSafeArea()
                }
            } else {
                shell(downloadManager: downloadManager)
            }
        }
    }

    private var initialTab: MobileTab {
        switch state {
        case "browse": return .browse
        case "library": return .library
        case "search": return .search
        case "downloads": return .downloads
        case "settings": return .settings
        default: return .home
        }
    }

    private func shell(downloadManager: OfflineDownloadManager) -> some View {
        MobileNavigationShell(
            session: session,
            playbackEngine: playbackEngine,
            downloadManager: downloadManager,
            progressQueue: progressQueue,
            syncCoordinator: syncCoordinator,
            onRetryConnection: {},
            initialTab: initialTab
        )
    }

    private func detail(mediaType: String, itemId: String, title: String) -> some View {
        NavigationStack {
            MobileDetailView(
                mediaType: mediaType,
                itemId: itemId,
                initialTitle: title,
                session: session,
                downloadManager: downloadManager,
                onPlayOffline: { _ in }
            )
        }
    }

    private static func rotateToLandscape() {
        LunaMobileAppDelegate.orientationMaskOverride = .landscapeRight
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        }
    }

    /// A small library in a temporary folder: three finished titles and one paused transfer.
    /// «Kon-Tiki» has no progress on the mock server, so offline mode fills both of its sections.
    private static func makeDownloadFixtures() -> OfflineDownloadManager {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("luna-snapshot-downloads")
        try? FileManager.default.removeItem(at: root)
        let storage = OfflineStorageStore(rootDirectory: root)
        let fixtures = [
            fixture("movie", OfflineMediaMetadata(
                itemId: "movie:tmdb:693134", mediaType: "movie", tmdbId: 693134, title: "Dune: Part Two"
            ), status: .completed, bytes: 5_400_000_000, poster: "sand"),
            fixture("saved", OfflineMediaMetadata(
                itemId: "movie:tmdb:27205", mediaType: "movie", tmdbId: 27205, title: "Kon-Tiki"
            ), status: .completed, bytes: 3_100_000_000, poster: "ochre"),
            fixture("episode", OfflineMediaMetadata(
                itemId: "episode:tmdb:246810:s28:e1", mediaType: "episode", tmdbId: 246810,
                title: "Ny start i Drammen", seriesTitle: "Luksusfellen", season: 28, episode: 1
            ), status: .completed, bytes: 1_200_000_000, poster: "teal"),
            fixture("paused", OfflineMediaMetadata(
                itemId: "episode:tmdb:246810:s28:e2", mediaType: "episode", tmdbId: 246810,
                title: "Drømmebilen som sprakk", seriesTitle: "Luksusfellen", season: 28, episode: 2
            ), status: .paused, bytes: 1_300_000_000, poster: "teal")
        ]
        for (manifest, poster) in fixtures {
            _ = try? storage.ensureDownloadDirectories(for: manifest.downloadId)
            try? storage.writeFileExcludedFromBackup(
                PreviewMockArtworkRenderer.artworkPNG(named: "/preview-art/\(poster)-poster.png"),
                to: storage.downloadDirectory(for: manifest.downloadId).appendingPathComponent("poster.png")
            )
            try? storage.writeManifest(manifest)
        }
        return OfflineDownloadManager(storage: storage, enableBackgroundURLSession: false)
    }

    private static func fixture(
        _ id: String,
        _ metadata: OfflineMediaMetadata,
        status: OfflineDownloadStatus,
        bytes: Int64,
        poster: String
    ) -> (OfflineDownloadManifest, String) {
        let manifest = OfflineDownloadManifest(
            downloadId: "snapshot-\(id)",
            status: status,
            downloadUrl: "/snapshot",
            tokenExpiresAt: "2099-01-01T00:00:00Z",
            sourceId: id,
            etag: id,
            filename: "\(id).mkv",
            localPosterFilename: "poster.png",
            sizeBytes: bytes,
            bytesDownloaded: status == .completed ? bytes : bytes / 3,
            qualityProfile: .travel,
            qualitySummary: "1080p · HEVC",
            sourceTier: "nvme",
            mediaMetadata: metadata
        )
        return (manifest, poster)
    }
}

/// The player controls over black, with a mock session and no stream.
private struct MobilePlayerOSDSnapshotView: View {
    let session: AppSessionStore
    let engine: LunaPlaybackEngine

    @State private var viewModel: PlayerViewModel

    init(session: AppSessionStore, engine: LunaPlaybackEngine) {
        self.session = session
        self.engine = engine
        _viewModel = State(initialValue: PlayerViewModel(engine: engine, comfort: session.comfort, bindOnInit: false))
    }

    var body: some View {
        ZStack {
            LunaTheme.oledBlack.ignoresSafeArea()
            MobilePlayerControlsOverlay(
                engine: engine,
                viewModel: viewModel,
                title: "Luksusfellen",
                subtitle: "S28 E2 · Drømmebilen som sprakk",
                skipStep: session.comfort.skipStep,
                sleepTimerBadgeText: nil,
                isPictureInPicturePossible: true,
                onClose: {},
                onTogglePlayPause: {},
                onSkipBackward: {},
                onSkipForward: {},
                onStartPiP: {},
                onOpenHandoff: {},
                onScrubbingChanged: { _ in },
                onOpenTracks: {}
            )
        }
        .onAppear {
            viewModel.configurePreviewPlayback(
                request: PlaybackLaunchRequest(itemId: "episode:tmdb:246810:s28:e2", title: "Drømmebilen som sprakk"),
                session: PreviewMockFixtures.playerSession(for: .playerOsd),
                client: session.makeClient()
            )
        }
    }
}
#endif
