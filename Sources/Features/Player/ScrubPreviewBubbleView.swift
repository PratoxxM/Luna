import SwiftUI
import UIKit
import CoreGraphics
import AetherBridge

/// Floating 16:9 preview card positioned directly above the scrub playhead dot on the timeline.
///
/// Supports both zero-extra-connection `AetherEngine.scrubThumbnail` (`CGImage`) stills and
/// `AetherScrubPreviewView` compositor previews for Dolby Vision Profile 5 / AV1 Profile 10.0,
/// collapsing cleanly to a compact timecode pill whenever a distant segment is not cached yet.
struct ScrubPreviewBubbleView: View {
    let targetSeconds: Double
    let originSeconds: Double
    let previewImage: CGImage?
    let drawsInCompositorView: Bool
    var supportsCompositorView: Bool? = nil
    let onMountCompositorView: (AetherScrubPreviewView?) -> Void
    var onUnmountCompositorView: ((AetherScrubPreviewView) -> Void)? = nil

    static let frameWidth: CGFloat = 284
    static let compactWidth: CGFloat = 252
    static let bezelPadding: CGFloat = 5
    static let cardCornerRadius: CGFloat = 17
    static let imageCornerRadius: CGFloat = 12
    static let imageWidth: CGFloat = 274
    static let imageHeight: CGFloat = 154
    nonisolated static let thumbnailInnerBorderColor: Color = LunaTheme.specularRimTop.opacity(0.28)
    nonisolated static let thumbnailInnerBorderWidth: CGFloat = 0.75

    private var resolvedSupportsCompositor: Bool {
        supportsCompositorView ?? drawsInCompositorView
    }

    var hasVisualFrame: Bool {
        drawsInCompositorView || previewImage != nil
    }

    var preferredWidth: CGFloat {
        hasVisualFrame ? Self.frameWidth : Self.compactWidth
    }

    var body: some View {
        VStack(spacing: 6) {
            if hasVisualFrame {
                Color.clear
                    .frame(width: Self.imageWidth, height: Self.imageHeight)
                    .overlay {
                        if !drawsInCompositorView, let cg = previewImage {
                            Image(decorative: cg, scale: 1.0)
                                .resizable()
                                .interpolation(.medium)
                                .aspectRatio(16.0 / 9.0, contentMode: .fill)
                                .frame(width: Self.imageWidth, height: Self.imageHeight)
                                .clipped()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Self.imageCornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Self.imageCornerRadius, style: .continuous)
                            .strokeBorder(Self.thumbnailInnerBorderColor, lineWidth: Self.thumbnailInnerBorderWidth)
                            .allowsHitTesting(false)
                    )
            }

            HStack(spacing: 8) {
                Text(TimelineScrubberLeafView.formatSeconds(targetSeconds))
                    .font(LunaTheme.Font.subtitle.monospacedDigit())
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                    .lineLimit(1)

                let delta = targetSeconds - originSeconds
                if abs(delta) >= 1.0 {
                    Text(Self.formatSignedDelta(delta))
                        .font(LunaTheme.Font.badge.monospacedDigit())
                        .foregroundStyle(LunaTheme.primaryRestingIconColor)
                        .lineLimit(1)
                }
            }
            .padding(.bottom, hasVisualFrame ? 3 : 0)
        }
        .padding(hasVisualFrame ? Self.bezelPadding : 0)
        .padding(.horizontal, hasVisualFrame ? 0 : 16)
        .padding(.vertical, hasVisualFrame ? 0 : 10)
        .frame(width: preferredWidth)
        .lunaGlassSurface(
            cornerRadius: Self.cardCornerRadius,
            tintColor: LunaTheme.surfacePanel,
            opaqueBaseOpacity: 0.90,
            specularOpacity: 0.025,
            borderColor: nil,
            borderGradient: LunaTheme.playerOverlayRimGradient,
            borderWidth: 1.0,
            showsShadow: true,
            clipsContent: true
        )
        .overlay(alignment: .top) {
            if resolvedSupportsCompositor {
                CompositorScrubPreviewRepresentable(
                    onMount: onMountCompositorView,
                    onUnmount: onUnmountCompositorView
                )
                .frame(width: Self.imageWidth, height: Self.imageHeight)
                .clipShape(RoundedRectangle(cornerRadius: Self.imageCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Self.imageCornerRadius, style: .continuous)
                        .strokeBorder(Self.thumbnailInnerBorderColor, lineWidth: Self.thumbnailInnerBorderWidth)
                        .allowsHitTesting(false)
                )
                .padding(.top, Self.bezelPadding)
                .opacity(drawsInCompositorView ? 1 : 0)
            }
        }
        .allowsHitTesting(false)
    }

    private static func formatSignedDelta(_ delta: Double) -> String {
        let sign = delta >= 0 ? "+" : "−"
        guard delta.isFinite,
              let absTotal = Int(exactly: abs(delta).rounded()) else {
            return "\(sign)--:--"
        }
        let h = absTotal / 3600
        let m = (absTotal % 3600) / 60
        let s = absTotal % 60
        if h > 0 {
            return "\(sign)\(h):" + String(format: "%02d:%02d", m, s)
        }
        return "\(sign)" + String(format: "%d:%02d", m, s)
    }
}

@MainActor
private struct CompositorScrubPreviewRepresentable: UIViewRepresentable {
    let onMount: (AetherScrubPreviewView?) -> Void
    let onUnmount: ((AetherScrubPreviewView) -> Void)?

    final class Coordinator {
        var onUnmount: ((AetherScrubPreviewView) -> Void)?

        init(onUnmount: ((AetherScrubPreviewView) -> Void)?) {
            self.onUnmount = onUnmount
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onUnmount: onUnmount)
    }

    func makeUIView(context: Context) -> AetherScrubPreviewView {
        let view = AetherScrubPreviewView()
        view.videoGravity = .resizeAspectFill
        onMount(view)
        return view
    }

    func updateUIView(_ uiView: AetherScrubPreviewView, context: Context) {
        context.coordinator.onUnmount = onUnmount
    }

    static func dismantleUIView(_ uiView: AetherScrubPreviewView, coordinator: Coordinator) {
        coordinator.onUnmount?(uiView)
        uiView.clear()
    }
}
