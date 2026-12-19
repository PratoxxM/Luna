import SwiftUI
import UIKit
import LunaEngine

/// Pure two-pass CoreText subtitle styling helpers extracted from `SubtitleOverlayView`.
/// Preserves positive `strokeWidth` + `round` lineJoin + `NSShadow` behind opaque paper-white fill
/// so variable SF Pro glyphs never render internal overlapping-contour seams on HDR/Dolby Vision TVs.
extension SubtitleOverlayView {
    struct StyledCueCacheKey: Hashable {
        let cueID: LunaSubtitleCue.ID
        let startTime: Double
        let endTime: Double
        let textOverride: String?
        let pointSize: CGFloat
        let preset: HDRSubtitlePreset
        let rangeMode: SubtitleDynamicRangeMode
        let videoFormat: LunaVideoFormat
        let isDynamicRangeConfirmed: Bool
        let roomKind: LunaRoomKind
        let luminanceCurve: LunaSubtitleLuminanceCurve
        let applyOutline: Bool
        let fontRevision: UInt64
    }

    /// Two-pass CoreText glyph rendering preview for calibrated paper-white HDR subtitles.
    @ViewBuilder
    static func previewCueView(
        text: String,
        comfort: ComfortPreferences,
        rangeMode: SubtitleDynamicRangeMode,
        roomProfile: LunaRoomProfile = .standard
    ) -> some View {
        makeStyledPlainCue(text, comfort: comfort, rangeMode: rangeMode, roomProfile: roomProfile)
    }

    @ViewBuilder
    static func makeStyledPlainCue(
        _ text: String,
        comfort: ComfortPreferences,
        rangeMode: SubtitleDynamicRangeMode,
        roomProfile: LunaRoomProfile = .standard
    ) -> some View {
        let boxAlpha = comfort.subtitleBoxOpacity.alpha
        let styled = makePlainStyledPair(
            text, pointSize: comfort.subtitleFontSize.pointSize,
            preset: comfort.hdrSubtitlePreset, rangeMode: rangeMode,
            roomProfile: roomProfile, applyOutline: boxAlpha == 0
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
        roomProfile: LunaRoomProfile = .standard,
        applyOutline: Bool
    ) -> (fill: NSAttributedString, outline: NSAttributedString?) {
        let luminanceSpec = LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: rangeMode.lunaDynamicRangeState,
            roomProfile: roomProfile,
            preset: preset.lunaPreset
        )
        return makePlainStyledPair(
            text,
            pointSize: pointSize,
            luminanceSpec: luminanceSpec,
            applyOutline: applyOutline
        )
    }

    static func makePlainStyledPair(
        _ text: String,
        pointSize: CGFloat,
        luminanceSpec: LunaSubtitleLuminanceSpec,
        applyOutline: Bool
    ) -> (fill: NSAttributedString, outline: NSAttributedString?) {
        let font = LunaTheme.Font.subtitleCueUIFont(size: pointSize)
        let paragraph = subtitleParagraphStyle()
        let fillAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: luminanceSpec.fillUIColor,
            .paragraphStyle: paragraph,
        ]
        let fill = NSAttributedString(string: text, attributes: fillAttrs)
        guard applyOutline else { return (fill, nil) }
        let outlineStyle = SubtitleOverlayLayout.SubtitleOutlineStyle(luminanceSpec.outline)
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
        from runs: [LunaSubtitleTextRun],
        pointSize: CGFloat,
        luminanceSpec: LunaSubtitleLuminanceSpec,
        applyOutline: Bool
    ) -> (fill: NSAttributedString, outline: NSAttributedString?) {
        _ = fontRegistry?.registrationRevision
        let fillResult = NSMutableAttributedString()
        let outlineResult = applyOutline ? NSMutableAttributedString() : nil
        let paragraph = Self.subtitleParagraphStyle()
        let outlineStyle = applyOutline
            ? SubtitleOverlayLayout.SubtitleOutlineStyle(luminanceSpec.outline)
            : nil
        let shadow = outlineStyle.map { Self.subtitleDropShadow(style: $0) }

        for run in runs {
            let descriptor = run.fontName.flatMap { fontRegistry?.descriptor(forFontName: $0) }
            let font = LunaTheme.Font.subtitleCueUIFont(
                descriptor: descriptor, size: pointSize, isBold: run.isBold, isItalic: run.isItalic
            )
            let fgColor = luminanceSpec.richTextUIColor(for: run.color)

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
