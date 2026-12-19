import Foundation

#if os(tvOS)
import UIKit
import QuartzCore

/// Renders a non-interactive, crash-safe right-aligned dictation hint inside the focused
/// empty tvOS search field using a single `CALayer` sublayer on `textField.layer`
/// (zero mutations to `textField.frame`, `textField.subviews`, `leftView`, or `rightView`).
@MainActor
enum NativeTVSearchDictationHintLayer {
    nonisolated static let layerName = "luna.searchField.dictationHint"
    nonisolated static let minimumFieldWidth: CGFloat = 680.0
    nonisolated static let trailingInset: CGFloat = 24.0
    nonisolated static let iconPointSize: CGFloat = 22.0
    nonisolated static let iconTextSpacing: CGFloat = 8.0

    private static var cachedHintImage: (image: CGImage, size: CGSize, scale: CGFloat)?

    nonisolated static func shouldShowDictationHint(
        isFieldFocused: Bool,
        queryText: String?,
        fieldWidth: CGFloat
    ) -> Bool {
        guard isFieldFocused, fieldWidth >= minimumFieldWidth else {
            return false
        }
        return (queryText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func update(on textField: UITextField, isFieldFocused: Bool) {
        let bounds = textField.bounds
        let shouldShow = shouldShowDictationHint(
            isFieldFocused: isFieldFocused,
            queryText: textField.text,
            fieldWidth: bounds.width
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let existingLayer = textField.layer.sublayers?.first(where: { $0.name == layerName })
        guard shouldShow, bounds.height > 10 else {
            if let existingLayer, !existingLayer.isHidden {
                existingLayer.isHidden = true
            }
            return
        }

        let displayScale = max(2.0, textField.traitCollection.displayScale)
        let rendered = renderedHintImage(scale: displayScale)

        let hintLayer: CALayer
        if let existingLayer {
            hintLayer = existingLayer
        } else {
            let layer = CALayer()
            layer.name = layerName
            layer.zPosition = 51
            layer.contentsGravity = .resizeAspect
            textField.layer.addSublayer(layer)
            hintLayer = layer
        }

        hintLayer.contentsScale = rendered.scale
        hintLayer.contents = rendered.image
        let targetFrame = CGRect(
            x: max(0, bounds.width - trailingInset - rendered.size.width),
            y: ((bounds.height - rendered.size.height) * 0.5).rounded(.toNearestOrAwayFromZero),
            width: rendered.size.width,
            height: rendered.size.height
        )
        if hintLayer.frame != targetFrame {
            hintLayer.frame = targetFrame
        }
        if hintLayer.isHidden {
            hintLayer.isHidden = false
        }
    }

    private static func renderedHintImage(scale: CGFloat) -> (image: CGImage, size: CGSize, scale: CGFloat) {
        if let cached = cachedHintImage, abs(cached.scale - scale) < 0.01 {
            return cached
        }

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: iconPointSize, weight: .medium, scale: .medium)
        let iconTint = UIColor(red: 194.0 / 255.0, green: 173.0 / 255.0, blue: 144.0 / 255.0, alpha: 0.72)
        let textTint = UIColor(red: 184.0 / 255.0, green: 169.0 / 255.0, blue: 151.0 / 255.0, alpha: 0.68)
        let micImage = UIImage(systemName: "mic.fill", withConfiguration: symbolConfig)?
            .withTintColor(iconTint, renderingMode: .alwaysOriginal)

        let hintFont = LunaTheme.Font.searchHintUIFont()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: hintFont,
            .foregroundColor: textTint,
        ]
        let hintText = LunaCopy.searchDictationHint as NSString
        let textSize = hintText.size(withAttributes: attrs)
        let micSize = micImage?.size ?? .zero
        let totalWidth = ceil((micSize.width > 0 ? micSize.width + iconTextSpacing : 0) + textSize.width)
        let totalHeight = ceil(max(micSize.height, textSize.height))
        let canvasSize = CGSize(width: max(1, totalWidth), height: max(1, totalHeight))

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        let uiImage = renderer.image { _ in
            var cursorX: CGFloat = 0
            if let micImage, micSize.width > 0 {
                let micY = ((canvasSize.height - micSize.height) * 0.5).rounded(.toNearestOrAwayFromZero)
                micImage.draw(in: CGRect(x: cursorX, y: micY, width: micSize.width, height: micSize.height))
                cursorX += micSize.width + iconTextSpacing
            }
            let textY = ((canvasSize.height - textSize.height) * 0.5).rounded(.toNearestOrAwayFromZero)
            hintText.draw(at: CGPoint(x: cursorX, y: textY), withAttributes: attrs)
        }

        guard let cg = uiImage.cgImage else {
            let fallbackCtx = CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            return (fallbackCtx.makeImage()!, CGSize(width: 1, height: 1), scale)
        }

        let entry = (image: cg, size: canvasSize, scale: scale)
        cachedHintImage = entry
        return entry
    }
}
#endif
