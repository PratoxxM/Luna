import SwiftUI
import UIKit
import LunaEngine

@main
struct LunaApp: App {
    private let previewConfiguration: PreviewLaunchConfiguration?
    @State private var sessionStore: AppSessionStore

    /// Long-lived LunaPlaybackEngine instance shared across all playback sessions
    /// so HDMI display criteria and audio session controllers are never torn
    /// down unnecessarily between titles.
    @MainActor
    static func makeSharedPlaybackEngine() throws -> LunaPlaybackEngine {
        try LunaPlaybackEngine()
    }

    private let playbackEngine: LunaPlaybackEngine = {
        do {
            return try makeSharedPlaybackEngine()
        } catch {
            fatalError("LunaPlaybackEngine initialization failed: \(error)")
        }
    }()

    init() {
        let parsedPreview = PreviewLaunchConfiguration.current
        self.previewConfiguration = parsedPreview
        #if DEBUG
        if PreviewLaunchConfiguration.isSnapshotRun {
            UIView.setAnimationsEnabled(false)
        }
        #endif
        if let parsedPreview {
            _sessionStore = State(initialValue: AppSessionStore(previewConfiguration: parsedPreview))
        } else {
            _sessionStore = State(initialValue: AppSessionStore())
            Task.detached(priority: .utility) {
                EmbeddedFontRegistry.sweepOrphanedCacheDirectories()
                _ = await LunaPrewarmService.prewarmDualLayerDolbyVision()
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                await ArtworkPipeline.shared.trimDiskCacheIfNeeded()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if sessionStore.isPaired && previewConfiguration?.screen != .onboarding {
                    MainNavigationShell(
                        playbackEngine: playbackEngine,
                        previewConfiguration: previewConfiguration
                    )
                } else {
                    PairingOnboardingView(
                        isPreviewMode: previewConfiguration?.screen == .onboarding
                    )
                }
            }
            .environment(sessionStore)
            .environment(sessionStore.comfort)
            .preferredColorScheme(.dark)
            // SwiftUI may run this on its render thread, so it must not inherit main-actor isolation.
            .transaction { @Sendable in if PreviewLaunchConfiguration.isSnapshotRun { $0.disablesAnimations = true } }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("UIApplicationDidReceiveMemoryWarningNotification"))) { _ in
                CatalogBrowseMemoryCache.shared.clear()
                LibraryBrowseMemoryCache.shared.clear()
                ItemDetailMemoryCache.shared.clear()
                BlurHashDecoder.clearCache()
                DiskSWRStore.clearMemory()
                LunaPrewarmService.discardPrewarmedSources()
                LunaPrewarmService.discardRetainedSessionCache()
            }
        }
    }
}
