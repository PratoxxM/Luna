import AVFoundation
import SwiftUI
import UIKit
import LunaEngine

final class LunaMobileAppDelegate: NSObject, UIApplicationDelegate {
    @MainActor static var orientationMaskOverride: UIInterfaceOrientationMask? = nil

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        OfflineDownloadManager.shared.handleBackgroundSessionEvents(
            identifier: identifier,
            completionHandler: completionHandler
        )
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationMaskOverride ?? (UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown)
    }
}

@main
struct LunaMobileApp: App {
    @UIApplicationDelegateAdaptor(LunaMobileAppDelegate.self) private var appDelegate
    @State private var session = AppSessionStore()
    @State private var progressQueue: OfflineProgressQueue
    @State private var syncCoordinator: OfflineSyncCoordinator
    @State private var downloadManager = OfflineDownloadManager.shared
    @State private var networkMonitor = MobileNetworkMonitor()
    @Environment(\.scenePhase) private var scenePhase

    private let playbackEngine: LunaPlaybackEngine = {
        do {
            return try LunaPlaybackEngine()
        } catch {
            fatalError("LunaPlaybackEngine initialization failed: \(error)")
        }
    }()

    init() {
        let queue = OfflineProgressQueue(storageURL: OfflineStorageStore.defaultProgressQueueURL)
        _progressQueue = State(initialValue: queue)
        _syncCoordinator = State(initialValue: OfflineSyncCoordinator(queue: queue))
        Self.configureAudioSession()
    }

    var body: some Scene {
        WindowGroup {
            MobileNavigationShell(
                session: session,
                playbackEngine: playbackEngine,
                downloadManager: downloadManager,
                progressQueue: progressQueue,
                syncCoordinator: syncCoordinator,
                onRetryConnection: {
                    Task { await refreshReachabilityAndSync() }
                }
            )
            .preferredColorScheme(.dark)
            .environment(\.lunaRoomAtmosphere, .cinema)
            .onAppear {
                configureOfflineHooks()
                networkMonitor.start()
            }
            .onChange(of: scenePhase, initial: true) { _, nextPhase in
                handleScenePhase(nextPhase)
            }
        }
    }

    private func configureOfflineHooks() {
        let sessionStore = session
        downloadManager.bindClientProvider { [weak sessionStore] in
            sessionStore?.makeClient()
        }
        syncCoordinator.onDidSyncApplied = { [weak sessionStore] in
            sessionStore?.notifyContentMutated()
        }
        syncCoordinator.onUnauthorized = { [weak sessionStore] in
            sessionStore?.unpairDevice()
        }
        networkMonitor.onBecameSatisfied = {
            Task { await refreshReachabilityAndSync() }
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            session.setAppForegroundActive(true)
            if session.isPaired {
                Task { await refreshReachabilityAndSync() }
            }
        case .inactive:
            break
        case .background:
            session.setAppForegroundActive(false)
        @unknown default:
            break
        }
    }

    private func refreshReachabilityAndSync() async {
        guard session.isPaired else { return }
        if let client = session.makeClient() {
            do {
                let boot = try await client.probeReachability(timeoutSeconds: 3.0)
                session.core.syncFromBootstrap(
                    boot.device,
                    defaultRooms: boot.defaultRooms,
                    server: boot.server,
                    storage: boot.storage
                )
                session.core.syncDeviceEventSocketState()
                syncCoordinator.markReachability(true)
                await syncCoordinator.flushIfPossible(transport: client)
                return
            } catch LunaCoreError.unauthorized {
                session.unpairDevice()
                return
            } catch {
                if await session.probeAndFailoverServerURLIfNeeded(timeoutSeconds: 3.0) {
                    syncCoordinator.markReachability(true)
                    await syncCoordinator.flushIfPossible(transport: session.makeClient())
                    return
                }
                syncCoordinator.markReachability(false)
            }
        } else {
            syncCoordinator.markReachability(false)
        }
    }

    private static func configureAudioSession() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
    }
}
