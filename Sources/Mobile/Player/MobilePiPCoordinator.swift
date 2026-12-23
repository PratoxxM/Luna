import Combine
import Foundation
import Observation
import LunaEngine

@MainActor
@Observable
final class MobilePiPCoordinator {
    let bridge: LunaPiPBridge

    private(set) var isPictureInPictureSupported: Bool
    private(set) var isPictureInPicturePossible: Bool = false
    private(set) var isPictureInPictureActive: Bool = false
    private(set) var isStartingPictureInPicture: Bool = false
    private(set) var activeRouteKind: LunaPiPRouteKind = .none

    private(set) var retainedTarget: MobilePlayerLaunchTarget?
    private(set) var retainedPlayback: MobilePlayerSession?

    private(set) var didDismissFullscreenForPiP: Bool = false
    private(set) var isRestoringFromPiP: Bool = false
    var isAppInBackground: Bool = false

    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var pendingRestoreCompletion: (@MainActor (Bool) -> Void)?
    @ObservationIgnored private var restoreFallbackTask: Task<Void, Never>?
    @ObservationIgnored private var onDismissFullscreen: (@MainActor () -> Void)?
    @ObservationIgnored private var onRestoreFullscreen: (@MainActor (MobilePlayerLaunchTarget) -> Void)?
    @ObservationIgnored private var onBackgroundCloseFlush: (@MainActor () -> Void)?
    @ObservationIgnored private var onFinalTeardown: (@MainActor () -> Void)?

    var shouldHideInlineSubtitles: Bool {
        isStartingPictureInPicture || isPictureInPictureActive
    }

    var isPiPProtectingEngine: Bool {
        isStartingPictureInPicture || isPictureInPictureActive || isRestoringFromPiP
    }

    init(engine: LunaPlaybackEngine) {
        let pipBridge = LunaPiPBridge(engine: engine)
        self.bridge = pipBridge
        self.isPictureInPictureSupported = pipBridge.isPictureInPictureSupported
        bindBridge()
    }

    private func bindBridge() {
        bridge.$isPictureInPicturePossible
            .sink { [weak self] val in
                guard let self, self.isPictureInPicturePossible != val else { return }
                self.isPictureInPicturePossible = val
            }
            .store(in: &cancellables)
        bridge.$isPictureInPictureActive
            .sink { [weak self] val in
                guard let self, self.isPictureInPictureActive != val else { return }
                self.isPictureInPictureActive = val
            }
            .store(in: &cancellables)
        bridge.$isStartingPictureInPicture
            .sink { [weak self] val in
                guard let self, self.isStartingPictureInPicture != val else { return }
                self.isStartingPictureInPicture = val
            }
            .store(in: &cancellables)
        bridge.$activeRouteKind
            .sink { [weak self] val in
                guard let self, self.activeRouteKind != val else { return }
                self.activeRouteKind = val
            }
            .store(in: &cancellables)

        bridge.onWillStartPictureInPicture = { [weak self] in
            guard let self else { return }
            self.isStartingPictureInPicture = true
        }

        bridge.onDidStartPictureInPicture = { [weak self] in
            guard let self else { return }
            self.isStartingPictureInPicture = false
            self.isPictureInPictureActive = true
            if !self.isAppInBackground {
                self.didDismissFullscreenForPiP = true
                self.onDismissFullscreen?()
            }
        }

        bridge.onFailedToStartPictureInPicture = { [weak self] _ in
            guard let self else { return }
            self.isStartingPictureInPicture = false
            self.isPictureInPictureActive = false
            self.didDismissFullscreenForPiP = false
        }

        bridge.onWillStopPictureInPicture = { [weak self] in
            guard let self else { return }
            if self.isRestoringFromPiP {
                return
            }
            if self.didDismissFullscreenForPiP || self.isAppInBackground {
                self.onBackgroundCloseFlush?()
            }
        }

        bridge.onRestoreUserInterface = { [weak self] completion in
            guard let self else {
                completion(true)
                return
            }
            self.handleRestoreUserInterface(completion: completion)
        }

        bridge.onDidStopPictureInPicture = { [weak self] in
            guard let self else { return }
            self.handleDidStopPictureInPicture()
        }
    }

    func attachActivePlayback(
        target: MobilePlayerLaunchTarget,
        playback: MobilePlayerSession,
        onDismissFullscreen: @escaping @MainActor () -> Void,
        onRestoreFullscreen: @escaping @MainActor (MobilePlayerLaunchTarget) -> Void,
        onBackgroundCloseFlush: @escaping @MainActor () -> Void,
        onFinalTeardown: @escaping @MainActor () -> Void
    ) {
        self.retainedTarget = target
        self.retainedPlayback = playback
        self.onDismissFullscreen = onDismissFullscreen
        self.onRestoreFullscreen = onRestoreFullscreen
        self.onBackgroundCloseFlush = onBackgroundCloseFlush
        self.onFinalTeardown = onFinalTeardown
        bridge.refreshBinding()
    }

    func retainedSession(forTargetID targetID: String) -> MobilePlayerSession? {
        retainedTarget?.id == targetID ? retainedPlayback : nil
    }

    func shouldDeferTeardown(forTargetID targetID: String) -> Bool {
        guard retainedTarget?.id == targetID else { return false }
        return isStartingPictureInPicture
            || isPictureInPictureActive
            || isRestoringFromPiP
            || didDismissFullscreenForPiP
    }

    func startPictureInPicture() {
        bridge.startPictureInPicture()
    }

    func notifyFullscreenPresented(forTargetID targetID: String) {
        guard retainedTarget?.id == targetID else { return }
        completePendingRestore(restored: true)
    }

    func prepareForExplicitClose(targetID: String) {
        guard retainedTarget?.id == targetID else { return }
        guard !isStartingPictureInPicture && !isPictureInPictureActive else { return }
        clearRetainedState()
    }

    func clearRetainedAfterDirectTeardown(targetID: String) {
        guard retainedTarget?.id == targetID else { return }
        guard !shouldDeferTeardown(forTargetID: targetID) else { return }
        clearRetainedState()
    }

    func stopAndFinalizeActivePiPIfNeeded(ifDifferentFrom incomingTargetID: String?) {
        guard let activeTarget = retainedTarget else { return }
        if let incomingTargetID, activeTarget.id == incomingTargetID {
            return
        }
        guard isPiPProtectingEngine || didDismissFullscreenForPiP else {
            clearRetainedState()
            return
        }
        let teardown = onFinalTeardown
        let dismiss = onDismissFullscreen
        let wasFullscreenDismissed = didDismissFullscreenForPiP
        isRestoringFromPiP = false
        didDismissFullscreenForPiP = false
        completePendingRestore(restored: false)
        bridge.teardown()
        if !wasFullscreenDismissed {
            dismiss?()
        }
        clearRetainedState()
        teardown?()
    }

    func forceStopPiPForRemoteHandoff() {
        if isPictureInPictureActive || isStartingPictureInPicture {
            isRestoringFromPiP = false
            didDismissFullscreenForPiP = true
            bridge.stopPictureInPicture()
        }
    }

    private func handleRestoreUserInterface(
        completion: @escaping @MainActor (Bool) -> Void
    ) {
        isRestoringFromPiP = true
        if didDismissFullscreenForPiP, let target = retainedTarget {
            completePendingRestore(restored: false)
            pendingRestoreCompletion = completion
            onRestoreFullscreen?(target)
            restoreFallbackTask?.cancel()
            restoreFallbackTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard !Task.isCancelled, let self else { return }
                self.completePendingRestore(restored: true)
            }
        } else {
            completion(true)
        }
    }

    private func handleDidStopPictureInPicture() {
        isStartingPictureInPicture = false
        isPictureInPictureActive = false

        if isRestoringFromPiP {
            isRestoringFromPiP = false
            didDismissFullscreenForPiP = false
            completePendingRestore(restored: true)
            return
        }

        if didDismissFullscreenForPiP || isAppInBackground {
            let dismiss = onDismissFullscreen
            let teardown = onFinalTeardown
            let wasDismissed = didDismissFullscreenForPiP
            didDismissFullscreenForPiP = false
            completePendingRestore(restored: false)
            clearRetainedState()
            if !wasDismissed {
                dismiss?()
            }
            teardown?()
            return
        }

    }

    private func completePendingRestore(restored: Bool) {
        restoreFallbackTask?.cancel()
        restoreFallbackTask = nil
        if let completion = pendingRestoreCompletion {
            pendingRestoreCompletion = nil
            completion(restored)
        }
    }

    private func clearRetainedState() {
        completePendingRestore(restored: false)
        retainedTarget = nil
        retainedPlayback = nil
        onDismissFullscreen = nil
        onRestoreFullscreen = nil
        onBackgroundCloseFlush = nil
        onFinalTeardown = nil
        didDismissFullscreenForPiP = false
        isRestoringFromPiP = false
    }
}
