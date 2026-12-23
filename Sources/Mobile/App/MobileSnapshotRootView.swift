#if DEBUG
import SwiftUI
import LunaEngine

/// Deterministic mock-data root for `-uiSnapshotState`. Never reads or syncs with a real server.
struct MobileSnapshotRootView: View {
    let screen: PreviewScreenTarget
    let session: AppSessionStore
    let playbackEngine: LunaPlaybackEngine
    let downloadManager: OfflineDownloadManager
    let progressQueue: OfflineProgressQueue
    let syncCoordinator: OfflineSyncCoordinator

    var body: some View {
        switch screen {
        case .detailMovie:
            NavigationStack {
                MobileDetailView(
                    mediaType: "movie",
                    itemId: "movie:tmdb:693134",
                    initialTitle: "Dune: Part Two",
                    session: session,
                    downloadManager: downloadManager,
                    onPlayOffline: { _ in }
                )
            }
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
        default:
            MobileNavigationShell(
                session: session,
                playbackEngine: playbackEngine,
                downloadManager: downloadManager,
                progressQueue: progressQueue,
                syncCoordinator: syncCoordinator,
                onRetryConnection: {}
            )
        }
    }
}
#endif
