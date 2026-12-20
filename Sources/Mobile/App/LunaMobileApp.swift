import AVFoundation
import SwiftUI
import LunaEngine

@main
struct LunaMobileApp: App {
    @State private var session = AppSessionStore()
    @Environment(\.scenePhase) private var scenePhase

    private let playbackEngine: LunaPlaybackEngine = {
        do {
            return try LunaPlaybackEngine()
        } catch {
            fatalError("LunaPlaybackEngine initialization failed: \(error)")
        }
    }()

    init() {
        Self.configureAudioSession()
    }

    var body: some Scene {
        WindowGroup {
            MobileNavigationShell(session: session, playbackEngine: playbackEngine)
                .preferredColorScheme(.dark)
                .environment(\.lunaRoomAtmosphere, .cinema)
                .onChange(of: scenePhase, initial: true) { _, nextPhase in
                    handleScenePhase(nextPhase)
                }
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            session.setAppForegroundActive(true)
            if session.isPaired {
                Task { await session.refreshProfileFromServer() }
            }
        case .inactive:
            break
        case .background:
            session.setAppForegroundActive(false)
        @unknown default:
            break
        }
    }

    private static func configureAudioSession() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
    }
}
