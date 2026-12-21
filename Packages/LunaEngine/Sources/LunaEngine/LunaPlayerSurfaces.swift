internal import AetherEngine
import AVFoundation
import SwiftUI
import UIKit

public struct LunaPlayerSurface: View {
    private let engine: LunaPlaybackEngine

    public init(engine: LunaPlaybackEngine) {
        self.engine = engine
    }

    public var body: some View {
        AetherPlayerSurface(engine: engine.aetherEngine)
    }
}

#if os(iOS)
/// Keeps a hidden `AetherPlayerView` at the bottom of `AetherEngine.boundSurfaces` so dismissing
/// the fullscreen player modal for in-app Picture-in-Picture automatically hands the live layer
/// back to this window-anchored surface in the same run-loop turn.
public struct LunaPiPAnchorSurface: View {
    private let engine: LunaPlaybackEngine

    public init(engine: LunaPlaybackEngine) {
        self.engine = engine
    }

    public var body: some View {
        LunaPiPAnchorRepresentable(engine: engine)
    }
}

private struct LunaPiPAnchorRepresentable: UIViewRepresentable {
    let engine: LunaPlaybackEngine

    final class Coordinator {
        weak var aetherEngine: AetherEngine?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> AetherPlayerView {
        let view = AetherPlayerView()
        context.coordinator.aetherEngine = engine.aetherEngine
        engine.aetherEngine.bind(view: view)
        return view
    }

    func updateUIView(_ uiView: AetherPlayerView, context: Context) {
        // Deliberately no-op so parent SwiftUI re-renders never steal the layer from fullscreen playback.
    }

    static func dismantleUIView(_ uiView: AetherPlayerView, coordinator: Coordinator) {
        MainActor.assumeIsolated {
            coordinator.aetherEngine?.unbind(view: uiView)
            coordinator.aetherEngine = nil
        }
    }
}
#endif

@MainActor
public final class LunaStillView: UIView {
    internal let underlyingStillView: AetherStillView

    public var videoGravity: AVLayerVideoGravity {
        get { underlyingStillView.videoGravity }
        set { underlyingStillView.videoGravity = newValue }
    }

    public override init(frame: CGRect) {
        self.underlyingStillView = AetherStillView(frame: frame)
        super.init(frame: frame)
        installChild()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func installChild() {
        underlyingStillView.frame = bounds
        underlyingStillView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(underlyingStillView)
    }
}

@MainActor
public final class LunaScrubPreviewView: UIView {
    internal let underlyingPreviewView: AetherScrubPreviewView

    public var videoGravity: AVLayerVideoGravity {
        get { underlyingPreviewView.videoGravity }
        set { underlyingPreviewView.videoGravity = newValue }
    }

    public override init(frame: CGRect) {
        self.underlyingPreviewView = AetherScrubPreviewView(frame: frame)
        super.init(frame: frame)
        installChild()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func clear() {
        underlyingPreviewView.clear()
    }

    private func installChild() {
        underlyingPreviewView.frame = bounds
        underlyingPreviewView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(underlyingPreviewView)
    }
}
