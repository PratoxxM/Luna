import SwiftUI
import UIKit

@MainActor
final class OutlinedSubtitleLabel: UILabel {
    var outlineAttributedText: NSAttributedString?

    override func drawText(in rect: CGRect) {
        guard let fillText = attributedText else {
            super.drawText(in: rect)
            return
        }
        let horizontalInset: CGFloat = rect.width > 8 ? 4 : 0
        let contentRect = rect.insetBy(dx: horizontalInset, dy: 0)
        let measured = textRect(forBounds: contentRect, limitedToNumberOfLines: numberOfLines)
        let drawHeight = min(rect.height, ceil(measured.height) + 2)
        let drawRect = CGRect(
            x: contentRect.minX,
            y: rect.minY + max(0, (rect.height - drawHeight) * 0.5),
            width: contentRect.width,
            height: drawHeight
        )
        if let outlineText = outlineAttributedText, let ctx = UIGraphicsGetCurrentContext() {
            ctx.saveGState()
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            outlineText.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            ctx.restoreGState()
        }
        fillText.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }
}

@MainActor
struct SubtitleCueLabelView: UIViewRepresentable {
    let fillAttributedText: NSAttributedString
    let outlineAttributedText: NSAttributedString?

    func makeUIView(context: Context) -> OutlinedSubtitleLabel {
        let label = OutlinedSubtitleLabel()
        label.numberOfLines = 0
        label.backgroundColor = .clear
        label.clipsToBounds = false
        label.layer.masksToBounds = false
        label.lineBreakMode = .byWordWrapping
        label.textAlignment = .center
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .vertical)
        label.attributedText = fillAttributedText
        label.outlineAttributedText = outlineAttributedText
        return label
    }

    func updateUIView(_ uiView: OutlinedSubtitleLabel, context: Context) {
        var needsRedraw = false
        if uiView.attributedText != fillAttributedText {
            uiView.attributedText = fillAttributedText
            needsRedraw = true
        }
        if uiView.outlineAttributedText != outlineAttributedText {
            uiView.outlineAttributedText = outlineAttributedText
            needsRedraw = true
        }
        if needsRedraw {
            uiView.setNeedsDisplay()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: OutlinedSubtitleLabel, context: Context) -> CGSize? {
        if uiView.attributedText != fillAttributedText { uiView.attributedText = fillAttributedText }
        let queryWidth = proposal.width.map { max(1, $0 - 8) } ?? CGFloat.greatestFiniteMagnitude
        let measured = uiView.sizeThatFits(CGSize(width: queryWidth, height: .greatestFiniteMagnitude))
        let paddedWidth = ceil(measured.width) + 8
        return CGSize(
            width: proposal.width.map { min(paddedWidth, $0) } ?? paddedWidth,
            height: ceil(measured.height) + 8
        )
    }
}
