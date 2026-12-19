import SwiftUI
import UIKit
import AetherBridge

/// Pure two-pass CoreText subtitle styling helpers extracted from `SubtitleOverlayView`.
/// Preserves positive `strokeWidth` + `round` lineJoin + `NSShadow` behind opaque paper-white fill
/// so variable SF Pro glyphs never render internal overlapping-contour seams on HDR/Dolby Vision TVs.
extension SubtitleOverlayView {
    struct StyledCueCacheKey: Hashable {
        let cueID: SubtitleCue.ID
        let textOverride: String?
        let pointSize: CGFloat
        let preset: HDRSubtitlePreset
        let rangeMode: SubtitleDynamicRangeMode
        let applyOutline: Bool
        let fontRevision: UInt64
    }

    /// Two-pass CoreText glyph rendering preview for calibrated paper-white HDR subtitles.
    @ViewBuilder
    static func previewCueView(
        text: String,
        comfort: ComfortPreferences,
        rangeMode: SubtitleDynamicRangeMode
    ) -> some View {
        makeStyledPlainCue(text, comfort: comfort, rangeMode: rangeMode)
    }

    @ViewBuilder
    static func makeStyledPlainCue(
        _ text: String,
        comfort: ComfortPreferences,
        rangeMode: SubtitleDynamicRangeMode
    ) -> some View {
        let boxAlpha = comfort.subtitleBoxOpacity.alpha
        let styled = makePlainStyledPair(
            text, pointSize: comfort.subtitleFontSize.pointSize,
            preset: comfort.hdrSubtitlePreset, rangeMode: rangeMode, applyOutline: boxAlpha == 0
        )
        styledCueContainer(
            fillAttributedText: styled.fill,
            outlineAttributedText: styled.outline,
            boxAlpha: boxAlpha
        )
    }

    @ViewBuilder
    static func styledCueContainer(
        fillAttributedText: NSAttributedString,
        outlineAttributedText: NSAttributedString?,
        boxAlpha: Double
    ) -> some View {
        if boxAlpha > 0 {
            SubtitleCueLabelView(fillAttributedText: fillAttributedText, outlineAttributedText: nil)
                .padding(.horizontal, 22)
                .padding(.vertical, 6)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LunaTheme.pureBlack.opacity(boxAlpha))
                }
        } else {
            SubtitleCueLabelView(
                fillAttributedText: fillAttributedText,
                outlineAttributedText: outlineAttributedText
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
        }
    }

    static func subtitleParagraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        style.lineSpacing = 4
        return style
    }

    static func outlinePassAttributes(
        font: UIFont,
        paragraph: NSParagraphStyle,
        shadow: NSShadow,
        style: SubtitleOverlayLayout.SubtitleOutlineStyle
    ) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: UIColor.clear,
            .strokeColor: UIColor.black.withAlphaComponent(style.strokeAlpha),
            .strokeWidth: NSNumber(value: style.strokeWidthPercent),
            .paragraphStyle: paragraph,
            .shadow: shadow,
        ]
    }

    static func subtitleDropShadow(
        style: SubtitleOverlayLayout.SubtitleOutlineStyle
    ) -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(style.shadowAlpha)
        shadow.shadowBlurRadius = style.shadowBlurRadius
        shadow.shadowOffset = CGSize(width: 0, height: style.shadowOffsetY)
        return shadow
    }

    static func makePlainStyledPair(
        _ text: String,
        pointSize: CGFloat,
        preset: HDRSubtitlePreset,
        rangeMode: SubtitleDynamicRangeMode,
        applyOutline: Bool
    ) -> (fill: NSAttributedString, outline: NSAttributedString?) {
        let mult = preset.paperWhiteComponents(for: rangeMode)
        let font = LunaTheme.Font.subtitleCueUIFont(size: pointSize)
        let paragraph = subtitleParagraphStyle()
        let fillAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor(red: mult.r, green: mult.g, blue: mult.b, alpha: 1.0),
            .paragraphStyle: paragraph,
        ]
        let fill = NSAttributedString(string: text, attributes: fillAttrs)
        guard applyOutline else { return (fill, nil) }
        let outlineStyle = SubtitleOverlayLayout.SubtitleOutlineStyle.resolve(preset: preset, rangeMode: rangeMode)
        let outline = NSAttributedString(
            string: text,
            attributes: outlinePassAttributes(
                font: font,
                paragraph: paragraph,
                shadow: subtitleDropShadow(style: outlineStyle),
                style: outlineStyle
            )
        )
        return (fill, outline)
    }

    func buildRichStyledPair(
        from runs: [SubtitleTextRun],
        pointSize: CGFloat,
        rangeMode: SubtitleDynamicRangeMode,
        applyOutline: Bool
    ) -> (fill: NSAttributedString, outline: NSAttributedString?) {
        _ = fontRegistry?.registrationRevision
        let fillResult = NSMutableAttributedString()
        let outlineResult = applyOutline ? NSMutableAttributedString() : nil
        let mult = comfort.hdrSubtitlePreset.paperWhiteComponents(for: rangeMode)
        let paragraph = Self.subtitleParagraphStyle()
        let outlineStyle = applyOutline
            ? SubtitleOverlayLayout.SubtitleOutlineStyle.resolve(preset: comfort.hdrSubtitlePreset, rangeMode: rangeMode)
            : nil
        let shadow = outlineStyle.map { Self.subtitleDropShadow(style: $0) }

        for run in runs {
            let descriptor = run.fontName.flatMap { fontRegistry?.descriptor(forFontName: $0) }
            let font = LunaTheme.Font.subtitleCueUIFont(
                descriptor: descriptor, size: pointSize, isBold: run.isBold, isItalic: run.isItalic
            )
            let fgColor = run.color.map { c in
                UIColor(
                    red: (Double(c.r) / 255.0) * mult.r,
                    green: (Double(c.g) / 255.0) * mult.g,
                    blue: (Double(c.b) / 255.0) * mult.b,
                    alpha: 1.0
                )
            } ?? UIColor(red: mult.r, green: mult.g, blue: mult.b, alpha: 1.0)

            var fillAttrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: fgColor,
                .paragraphStyle: paragraph,
            ]
            if run.isUnderlined { fillAttrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if run.isStruckThrough { fillAttrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            fillResult.append(NSAttributedString(string: run.text, attributes: fillAttrs))

            if let outlineResult, let shadow, let outlineStyle {
                outlineResult.append(NSAttributedString(
                    string: run.text,
                    attributes: Self.outlinePassAttributes(
                        font: font,
                        paragraph: paragraph,
                        shadow: shadow,
                        style: outlineStyle
                    )
                ))
            }
        }
        return (fillResult, outlineResult)
    }
}
