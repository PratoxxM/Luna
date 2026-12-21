#if os(iOS)
internal import AetherEngine
import AVFoundation
@preconcurrency import AVKit
import Combine
import Foundation

public enum LunaPiPRouteKind: String, Equatable, Sendable {
    case none
    case native
    case software
}

@MainActor
public final class LunaPiPBridge: NSObject, ObservableObject {
    @Published public private(set) var isPictureInPictureSupported: Bool
    @Published public private(set) var isPictureInPicturePossible: Bool = false
    @Published public private(set) var isPictureInPictureActive: Bool = false
    @Published public private(set) var isStartingPictureInPicture: Bool = false
    @Published public private(set) var activeRouteKind: LunaPiPRouteKind = .none

    public var onWillStartPictureInPicture: (@MainActor () -> Void)?
    public var onDidStartPictureInPicture: (@MainActor () -> Void)?
    public var onFailedToStartPictureInPicture: (@MainActor (Error) -> Void)?
    public var onWillStopPictureInPicture: (@MainActor () -> Void)?
    public var onDidStopPictureInPicture: (@MainActor () -> Void)?
    public var onRestoreUserInterface: (@MainActor (@escaping @MainActor (Bool) -> Void) -> Void)?

    private weak var engine: LunaPlaybackEngine?
    private var pipController: AVPictureInPictureController?
    private weak var boundNativeLayer: AVPlayerLayer?
    private weak var boundSoftwareSource: SoftwarePiPSource?
    private var routeCancellables = Set<AnyCancellable>()
    private var controllerObservations: [NSKeyValueObservation] = []

    public init(engine: LunaPlaybackEngine) {
        self.engine = engine
        self.isPictureInPictureSupported = AVPictureInPictureController.isPictureInPictureSupported()
        super.init()
        engine.aetherEngine.backgroundPlaybackEnabled = true
        engine.aetherEngine.backgroundTeardownGraceSeconds = 20
        observeEngineRoutes()
        refreshBinding()
    }

    private func observeEngineRoutes() {
        guard let aether = engine?.aetherEngine else { return }
        let scheduleRefresh: () -> Void = { [weak self] in
            self?.refreshBinding()
        }
        aether.$softwarePiPSource
            .sink { _ in scheduleRefresh() }
            .store(in: &routeCancellables)
        aether.$currentAVPlayer
            .sink { _ in scheduleRefresh() }
            .store(in: &routeCancellables)
        aether.$videoRoute
            .sink { _ in scheduleRefresh() }
            .store(in: &routeCancellables)
        aether.$playbackBackend
            .sink { _ in scheduleRefresh() }
            .store(in: &routeCancellables)
        aether.$hasFirstFrameReadyForDisplay
            .sink { _ in scheduleRefresh() }
            .store(in: &routeCancellables)
    }

    public func refreshBinding() {
        guard isPictureInPictureSupported, let aether = engine?.aetherEngine else {
            if !isPictureInPictureActive && !isStartingPictureInPicture {
                releaseController()
            }
            return
        }

        if let swSource = aether.softwarePiPSource {
            if boundSoftwareSource === swSource && pipController != nil {
                return
            }
            guard !isPictureInPictureActive && !isStartingPictureInPicture else {
                return
            }
            releaseController()
            guard let made = swSource.makePictureInPictureController() else {
                return
            }
            installController(made, routeKind: .software, nativeLayer: nil, softwareSource: swSource)
            return
        }

        if let layer = aether.nativePlayerLayer {
            if boundNativeLayer === layer && boundSoftwareSource == nil && pipController != nil {
                return
            }
            guard !isPictureInPictureActive && !isStartingPictureInPicture else {
                return
            }
            releaseController()
            guard let made = AVPictureInPictureController(playerLayer: layer) else {
                return
            }
            installController(made, routeKind: .native, nativeLayer: layer, softwareSource: nil)
            return
        }

        if !isPictureInPictureActive && !isStartingPictureInPicture {
            releaseController()
        }
    }

    private func installController(
        _ controller: AVPictureInPictureController,
        routeKind: LunaPiPRouteKind,
        nativeLayer: AVPlayerLayer?,
        softwareSource: SoftwarePiPSource?
    ) {
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        pipController = controller
        boundNativeLayer = nativeLayer
        boundSoftwareSource = softwareSource
        activeRouteKind = routeKind

        let possibleObs = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] ctrl, _ in
            let possible = ctrl.isPictureInPicturePossible
            Task { @MainActor [weak self] in
                guard let self, self.pipController === ctrl else { return }
                if self.isPictureInPicturePossible != possible {
                    self.isPictureInPicturePossible = possible
                }
            }
        }
        let activeObs = controller.observe(\.isPictureInPictureActive, options: [.initial, .new]) { [weak self] ctrl, _ in
            let active = ctrl.isPictureInPictureActive
            Task { @MainActor [weak self] in
                guard let self, self.pipController === ctrl else { return }
                if active {
                    self.isPictureInPictureActive = true
                } else if !self.isStartingPictureInPicture && self.isPictureInPictureActive {
                    self.isPictureInPictureActive = false
                }
            }
        }
        controllerObservations = [possibleObs, activeObs]
    }

    private func releaseController() {
        controllerObservations.forEach { $0.invalidate() }
        controllerObservations.removeAll()
        pipController?.delegate = nil
        pipController = nil
        boundNativeLayer = nil
        boundSoftwareSource = nil
        isPictureInPicturePossible = false
        activeRouteKind = .none
    }

    public func startPictureInPicture() {
        refreshBinding()
        guard isPictureInPictureSupported,
              let controller = pipController,
              isPictureInPicturePossible,
              !isPictureInPictureActive,
              !isStartingPictureInPicture else {
            return
        }
        isStartingPictureInPicture = true
        controller.startPictureInPicture()
    }

    public func stopPictureInPicture() {
        pipController?.stopPictureInPicture()
    }

    public func handleWillStartPictureInPicture() {
        isStartingPictureInPicture = true
        engine?.pictureInPictureActive = true
        engine?.setNativeSubtitleRendering(true)
        onWillStartPictureInPicture?()
    }

    public func handleDidStartPictureInPicture() {
        isStartingPictureInPicture = false
        isPictureInPictureActive = true
        onDidStartPictureInPicture?()
    }

    public func handleFailedToStartPictureInPicture(_ error: Error) {
        isStartingPictureInPicture = false
        isPictureInPictureActive = false
        engine?.pictureInPictureActive = false
        engine?.setNativeSubtitleRendering(false)
        onFailedToStartPictureInPicture?(error)
    }

    public func handleWillStopPictureInPicture() {
        onWillStopPictureInPicture?()
    }

    public func handleDidStopPictureInPicture() {
        isStartingPictureInPicture = false
        isPictureInPictureActive = false
        engine?.pictureInPictureActive = false
        engine?.setNativeSubtitleRendering(false)
        onDidStopPictureInPicture?()
        refreshBinding()
    }

    public func handleRestoreUserInterface(
        completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        if let onRestoreUserInterface {
            onRestoreUserInterface(completionHandler)
        } else {
            completionHandler(true)
        }
    }

    public func teardown() {
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
        isStartingPictureInPicture = false
        isPictureInPictureActive = false
        engine?.pictureInPictureActive = false
        engine?.setNativeSubtitleRendering(false)
        releaseController()
    }
}

extension LunaPiPBridge: @preconcurrency AVPictureInPictureControllerDelegate {
    public func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        handleWillStartPictureInPicture()
    }

    public func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        handleDidStartPictureInPicture()
    }

    public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        handleFailedToStartPictureInPicture(error)
    }

    public func pictureInPictureControllerWillStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        handleWillStopPictureInPicture()
    }

    public func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        handleDidStopPictureInPicture()
    }

    public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        nonisolated(unsafe) let box = completionHandler
        handleRestoreUserInterface { restored in
            box(restored)
        }
    }
}
#endif
