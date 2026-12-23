import SwiftUI
import LunaEngine

private struct LunaDetailStreamPrewarmer: DetailStreamPrewarming {
    func registerStreamSecret(_ secret: String) {
        _ = LunaEngineSecurity.registerSecret(secret)
    }

    func unregisterStreamSecret(_ secret: String) {
        LunaEngineSecurity.unregisterSecret(secret)
    }

    func prewarmIfNeeded(url: URL, httpHeaders: [String: String], byteBudget: Int) async {
        if !LunaPrewarmService.isPrewarmed(url: url) {
            _ = await LunaPrewarmService.prewarm(
                url: url,
                httpHeaders: httpHeaders,
                byteBudget: byteBudget
            )
        }
    }

    func discardPrewarmedSources() {
        LunaPrewarmService.discardPrewarmedSources()
    }
}

extension AppSessionStore: MediaDetailSessionContext {
    var keepDisplayModeInMenuAfterPlayback: Bool {
        comfort.keepDisplayModeInMenuAfterPlayback
    }

    var detailStreamPrewarmer: any DetailStreamPrewarming {
        LunaDetailStreamPrewarmer()
    }

    func handleDetailDisappear(isLaunchingPlayback: Bool, isShowingSourcePicker: Bool) {
        PlayerAudioSessionCoordinator.shared.handleDetailDisappear(
            isLaunchingPlayback: isLaunchingPlayback,
            isShowingSourcePicker: isShowingSourcePicker,
            keepDisplayModeInMenu: keepDisplayModeInMenuAfterPlayback
        )
    }
}
