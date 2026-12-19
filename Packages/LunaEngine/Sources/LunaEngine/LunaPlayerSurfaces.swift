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
