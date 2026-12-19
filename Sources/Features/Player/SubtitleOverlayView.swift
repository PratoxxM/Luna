import SwiftUI
import UIKit
import AetherBridge

/// Leaf subtitle overlay subscribing exclusively to `engine.clock.$sourceTime`
/// so 10 Hz clock ticks never re-render the surrounding player UI.
struct SubtitleOverlayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let engine: AetherEngine
    let comfort: ComfortPreferences
    var fontRegistry: EmbeddedFontRegistry? = nil
    var subtitleDelaySeconds: Double = 0
    var seekGeneration: UInt64 = 0
    var activeSeekTargetSeconds: Double? = nil
    var isBottomBarVisible: Bool = false
    var isQuickPanelOpen: Bool = false
    var activeQuickPanel: PlayerQuickPanelTab? = nil
    var isNerdHUDVisible: Bool = false
    var activeSeriesOverlay: ActiveSeriesOverlayKind = .none
    var isScrubbing: Bool = false

    @State private var clockBox = SubtitleClockBox()
    @State private var visibleCues: [SubtitleCue] = []
    @State private var tracks: [TrackInfo] = []
    @State private var activeTrackID: Int?
    @State private var dynamicRangeState: VideoDynamicRangeState = .confirmed(.sdr)

    var body: some View {
        let placement = SubtitleOverlayLayout.verticalPlacement(
            isBottomBarVisible: isBottomBarVisible,
            isQuickPanelOpen: isQuickPanelOpen,
            isNerdHUDVisible: isNerdHUDVisible,
            activeSeriesOverlay: activeSeriesOverlay,
            isScrubbing: isScrubbing,
            placementMode: comfort.subtitlePlacement
        )
        let subtitleOpacity = PlayerOSDVisibilityPolicy.liveSubtitleOpacity(activeQuickPanel: activeQuickPanel)

        GeometryReader { geo in
            if !isNativeSubtitleActive {
                let rangeMode = SubtitleDynamicRangeMode(dynamicRangeState: dynamicRangeState)
                let partitioned = Self.partitionVisibleCues(
                    visibleCues,
                    relocateToTop: placement.relocateToTop,
                    useBitmapOCR: usesBitmapSubtitleOCR
                )
                let adjustedBitmapRects = Self.layoutBitmapRects(
                    for: partitioned.bitmap,
                    containerSize: geo.size,
                    placement: placement,
                    isNerdHUDVisible: isNerdHUDVisible
                )

                ZStack {
                    Color.clear

                    ForEach(Array(zip(partitioned.bitmap, adjustedBitmapRects)), id: \.0.id) { cue, rect in
                        renderBitmapCue(cue, adjustedRect: rect, rangeMode: rangeMode, placement: placement)
                    }

                    if !partitioned.top.isEmpty {
                        stackedTextSlot(partitioned.top, verticalSlot: .top, rangeMode: rangeMode, placement: placement)
                    }
                    if !partitioned.center.isEmpty {
                        stackedTextSlot(partitioned.center, verticalSlot: .center, rangeMode: rangeMode, placement: placement)
                    }
                    if !partitioned.bottom.isEmpty {
                        stackedTextSlot(partitioned.bottom, verticalSlot: .bottom, rangeMode: rangeMode, placement: placement)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .opacity(subtitleOpacity)
        .animation(
            LunaFocusStyle.calmEaseOut(
                duration: PlayerOSDVisibilityPolicy.subtitlePopoverFadeDurationSeconds,
                reduceMotion: reduceMotion
            ),
            value: subtitleOpacity
        )
        .allowsHitTesting(false)
        .onAppear {
            clockBox.lastSourceTime = engine.clock.sourceTime
            tracks = engine.subtitleTracks
            activeTrackID = engine.activeSubtitleTrackIndex
            dynamicRangeState = engine.dynamicRangeState
            if !engine.subtitleCues.isEmpty { installCues(engine.subtitleCues) }
        }
        .onReceive(engine.clock.$sourceTime) { time in
            clockBox.lastSourceTime = time
            recomputeVisibleCues(at: time)
        }
        .onReceive(engine.$subtitleCues) { installCues($0) }
        .onReceive(engine.$subtitleTracks) { if tracks != $0 { tracks = $0 } }
        .onReceive(engine.$activeSubtitleTrackIndex) { nextID in
            guard activeTrackID != nextID else { return }
            activeTrackID = nextID
            clockBox.lastActiveIndices = []
            if nextID == nil {
                if !visibleCues.isEmpty { visibleCues = [] }
            } else {
                recomputeVisibleCues(at: clockBox.lastSourceTime)
            }
        }
        .onReceive(engine.$dynamicRangeState) { if dynamicRangeState != $0 { dynamicRangeState = $0 } }
        .onChange(of: subtitleDelaySeconds) { _, _ in recomputeVisibleCues(at: clockBox.lastSourceTime) }
        .onChange(of: seekGeneration) { _, _ in
            clockBox.lastActiveIndices = []
            if !visibleCues.isEmpty { visibleCues = [] }
        }
        .onChange(of: activeSeekTargetSeconds) { _, newTarget in
            guard newTarget == nil else { return }
            clockBox.lastSourceTime = engine.clock.sourceTime
            clockBox.lastActiveIndices = []
            recomputeVisibleCues(at: clockBox.lastSourceTime)
        }
    }

    private func installCues(_ nextCues: [SubtitleCue]) {
        clockBox.cues = nextCues
        clockBox.index = SubtitleCueIndex(nextCues, startTime: \.startTime, endTime: \.endTime)
        clockBox.lastActiveIndices = []
        recomputeVisibleCues(at: clockBox.lastSourceTime, cueSource: nextCues)
    }

    nonisolated static func effectiveSubtitleTime(
        sourceTime: Double,
        subtitleDelaySeconds: Double
    ) -> Double {
        sourceTime - subtitleDelaySeconds
    }

    nonisolated static func shouldSuppressCueUpdate(
        activeTrackID: Int?,
        sourceTime: Double,
        activeSeekTargetSeconds: Double?
    ) -> Bool {
        guard activeTrackID != nil else { return true }
        if let target = activeSeekTargetSeconds,
           sourceTime.isFinite,
           target.isFinite,
           abs(sourceTime - target) > 1.0 {
            return true
        }
        return false
    }

    private func recomputeVisibleCues(at sourceTime: Double, cueSource: [SubtitleCue]? = nil) {
        if Self.shouldSuppressCueUpdate(
            activeTrackID: activeTrackID,
            sourceTime: sourceTime,
            activeSeekTargetSeconds: activeSeekTargetSeconds
        ) {
            clockBox.lastActiveIndices = []
            if !visibleCues.isEmpty {
                visibleCues = []
            }
            return
        }
        let activeCues = cueSource ?? clockBox.cues
        let effectiveTime = Self.effectiveSubtitleTime(
            sourceTime: sourceTime,
            subtitleDelaySeconds: subtitleDelaySeconds
        )
        let matchedIndices = clockBox.index.activeOriginalIndices(at: effectiveTime)
        if cueSource == nil && matchedIndices == clockBox.lastActiveIndices {
            return
        }
        clockBox.lastActiveIndices = matchedIndices
        let next = matchedIndices.map { activeCues[$0] }
        let changed = next.count != visibleCues.count || zip(next, visibleCues).contains(where: { $0 != $1 })
        if changed {
            visibleCues = next
        }
    }

    private var isNativeSubtitleActive: Bool {
        guard let activeTrackID,
              let track = tracks.first(where: { $0.id == activeTrackID }) else {
            return false
        }
        return track.isNativelyRenderedSubtitle
    }

    private var usesBitmapSubtitleOCR: Bool {
        comfort.recognizesBitmapSubtitleText
    }

    nonisolated static func resolveOCRCuePlacement(
        recognizedText: String?,
        lines: [SubtitleOCRLineInput],
        imagePosition: CGRect,
        placementAlignment: Int?,
        relocateToTop: Bool,
        useBitmapOCR: Bool
    ) -> (text: String, slot: VerticalSlot)? {
        let pos = SubtitleOCRRectInput(
            minX: Double(imagePosition.minX),
            minY: Double(imagePosition.minY),
            width: Double(imagePosition.width),
            height: Double(imagePosition.height)
        )
        guard let text = SubtitleOCRPolicy.resolveTextCue(
            recognizedText: recognizedText,
            lines: lines,
            imagePosition: pos,
            isOCRPrompted: useBitmapOCR
        ) else {
            return nil
        }
        let midY = (imagePosition.height > 0) ? Double(imagePosition.midY) : nil
        let rawSlot = resolveVerticalSlot(alignment: placementAlignment, positionY: midY)
        let effectiveSlot: VerticalSlot = (rawSlot == .bottom && relocateToTop) ? .top : rawSlot
        return (text, effectiveSlot)
    }

    private nonisolated static func resolvedOCRText(
        for cue: SubtitleCue,
        bitmap: SubtitleImage,
        useBitmapOCR: Bool
    ) -> String? {
        guard useBitmapOCR,
              let recognized = bitmap.recognizedText ?? cue.recognizedText else {
            return nil
        }
        let lines = recognized.lines.map { line in
            SubtitleOCRLineInput(
                text: line.text,
                confidence: Double(line.confidence),
                minX: Double(line.boundingBox.minX),
                minY: Double(line.boundingBox.minY),
                width: Double(line.boundingBox.width),
                height: Double(line.boundingBox.height)
            )
        }
        return resolveOCRCuePlacement(
            recognizedText: recognized.text,
            lines: lines,
            imagePosition: bitmap.position,
            placementAlignment: cue.placement?.alignment,
            relocateToTop: false,
            useBitmapOCR: useBitmapOCR
        )?.text
    }

    private struct PartitionedTextCue: Identifiable {
        let cue: SubtitleCue
        let overrideText: String?
        var id: SubtitleCue.ID { cue.id }
    }

    private nonisolated static func partitionVisibleCues(
        _ cues: [SubtitleCue],
        relocateToTop: Bool,
        useBitmapOCR: Bool = false
    ) -> (top: [PartitionedTextCue], center: [PartitionedTextCue], bottom: [PartitionedTextCue], bitmap: [SubtitleCue]) {
        var top: [PartitionedTextCue] = []
        var center: [PartitionedTextCue] = []
        var bottom: [PartitionedTextCue] = []
        var bitmap: [SubtitleCue] = []
        for cue in cues {
            let resolved: (slot: VerticalSlot, overrideText: String?)? = {
                switch cue.body {
                case .text, .richText:
                    return (resolveVerticalSlot(for: cue.placement), nil)
                case .image(let bitmapImage):
                    guard let ocrText = resolvedOCRText(for: cue, bitmap: bitmapImage, useBitmapOCR: useBitmapOCR) else {
                        return nil
                    }
                    let midY = (bitmapImage.position.height > 0) ? Double(bitmapImage.position.midY) : nil
                    return (resolveVerticalSlot(alignment: cue.placement?.alignment, positionY: midY), ocrText)
                }
            }()
            guard let resolved else {
                bitmap.append(cue)
                continue
            }
            let entry = PartitionedTextCue(cue: cue, overrideText: resolved.overrideText)
            switch resolved.slot {
            case .top: top.append(entry)
            case .center: center.append(entry)
            case .bottom: if relocateToTop { top.append(entry) } else { bottom.append(entry) }
            }
        }
        return (top, center, bottom, bitmap)
    }

    private func stackedTextSlot(
        _ slotCues: [PartitionedTextCue],
        verticalSlot: VerticalSlot,
        rangeMode: SubtitleDynamicRangeMode,
        placement: SubtitleOverlayLayout.VerticalPlacement
    ) -> some View {
        let alignment: Alignment = verticalSlot == .top ? .top : (verticalSlot == .center ? .center : .bottom)
        return VStack(spacing: 8) {
            ForEach(slotCues) { entry in
                renderTextCue(entry, rangeMode: rangeMode)
            }
        }
        .padding(.leading, verticalSlot == .top ? placement.leadingInset : 120)
        .padding(.trailing, verticalSlot == .top ? placement.trailingInset : 120)
        .padding(.top, verticalSlot == .top ? placement.topInset : 0)
        .padding(.bottom, verticalSlot == .bottom ? placement.bottomInset : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .animation(LunaFocusStyle.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: placement)
    }

    @ViewBuilder
    private func renderTextCue(_ entry: PartitionedTextCue, rangeMode: SubtitleDynamicRangeMode) -> some View {
        let boxAlpha = comfort.subtitleBoxOpacity.alpha
        switch entry.cue.body {
        case .text(let plain):
            Self.makeStyledPlainCue(plain, comfort: comfort, rangeMode: rangeMode)
        case .richText(let runs):
            let styled = buildRichStyledPair(
                from: runs, pointSize: comfort.subtitleFontSize.pointSize,
                rangeMode: rangeMode, applyOutline: boxAlpha == 0
            )
            Self.styledCueContainer(
                fillAttributedText: styled.fill,
                outlineAttributedText: styled.outline,
                boxAlpha: boxAlpha
            )
        case .image:
            if let ocrText = entry.overrideText {
                Self.makeStyledPlainCue(ocrText, comfort: comfort, rangeMode: rangeMode)
            } else {
                EmptyView()
            }
        }
    }

    private static func layoutBitmapRects(
        for bitmapCues: [SubtitleCue],
        containerSize: CGSize,
        placement: SubtitleOverlayLayout.VerticalPlacement,
        isNerdHUDVisible: Bool
    ) -> [CGRect] {
        let baseRects: [SubtitleOverlayLayout.BitmapRect] = bitmapCues.map { cue in
            guard case .image(let bitmap) = cue.body else {
                return SubtitleOverlayLayout.BitmapRect(x: 0, y: 0, width: 1, height: 1)
            }
            return SubtitleOverlayLayout.computeBitmapFrame(
                normalizedPosition: SubtitleOverlayLayout.BitmapRect(
                    x: bitmap.position.minX,
                    y: bitmap.position.minY,
                    width: bitmap.position.width,
                    height: bitmap.position.height
                ),
                canvasWidth: bitmap.canvasSize.width,
                canvasHeight: bitmap.canvasSize.height,
                containerWidth: containerSize.width,
                containerHeight: containerSize.height
            )
        }
        return SubtitleOverlayLayout.layoutBitmapCues(
            baseRects: baseRects,
            containerWidth: containerSize.width,
            containerHeight: containerSize.height,
            placement: placement,
            isNerdHUDVisible: isNerdHUDVisible
        ).map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
    }

    @ViewBuilder
    private func renderBitmapCue(
        _ cue: SubtitleCue,
        adjustedRect: CGRect,
        rangeMode: SubtitleDynamicRangeMode,
        placement: SubtitleOverlayLayout.VerticalPlacement
    ) -> some View {
        if case .image(let bitmap) = cue.body {
            Image(decorative: bitmap.cgImage, scale: 1.0)
                .resizable()
                .interpolation(.high)
                .colorMultiply(comfort.hdrSubtitlePreset.bitmapMultiplyColor(for: rangeMode))
                .frame(width: max(1, adjustedRect.width), height: max(1, adjustedRect.height))
                .position(x: adjustedRect.midX, y: adjustedRect.midY)
                .animation(LunaFocusStyle.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: placement)
        }
    }

    enum VerticalSlot: Equatable {
        case top
        case center
        case bottom
    }

    private nonisolated static func resolveVerticalSlot(for placement: SubtitleTextPlacement?) -> VerticalSlot {
        resolveVerticalSlot(alignment: placement?.alignment, positionY: placement?.position.map { Double($0.y) })
    }

    private nonisolated static func resolveVerticalSlot(alignment: Int?, positionY: Double?) -> VerticalSlot {
        if let align = alignment {
            if (7...9).contains(align) { return .top }
            if (4...6).contains(align) { return .center }
        }
        if let y = positionY, y >= 0, y <= 0.30 {
            return .top
        }
        return .bottom
    }

    /// Two-pass CoreText glyph rendering (positive `strokeWidth` + `round` lineJoin behind clean fill)
    /// via `OutlinedSubtitleLabel` for calibrated paper-white HDR subtitles on Apple TV 4K:
    /// - Single-pass negative `strokeWidth` (`fillStroke`) draws black seams across internal overlapping
    ///   contours of variable SF Pro glyphs (`e`, `a`, `k`, `m`, `n`, `r`, `b`, `p`, `g`).
    /// - Drawing a positive stroke-only pass (with drop shadow) first and opaque fill on top keeps a
    ///   crisp ~2.6% outer outline with zero internal seams.
    /// - When `boxAlpha > 0`, the dark rounded background box provides full contrast with zero outline pass.
    @ViewBuilder
    static func previewCueView(
        text: String,
        comfort: ComfortPreferences,
        rangeMode: SubtitleDynamicRangeMode
    ) -> some View {
        makeStyledPlainCue(text, comfort: comfort, rangeMode: rangeMode)
    }

    @ViewBuilder
    private static func makeStyledPlainCue(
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
    private static func styledCueContainer(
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

    private static func subtitleParagraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        style.lineSpacing = 4
        return style
    }

    private static func outlinePassAttributes(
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

    private static func subtitleDropShadow(
        style: SubtitleOverlayLayout.SubtitleOutlineStyle
    ) -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(style.shadowAlpha)
        shadow.shadowBlurRadius = style.shadowBlurRadius
        shadow.shadowOffset = CGSize(width: 0, height: style.shadowOffsetY)
        return shadow
    }

    static func makePlainStyledPair(
        _ text: String, pointSize: CGFloat, preset: HDRSubtitlePreset,
        rangeMode: SubtitleDynamicRangeMode, applyOutline: Bool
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

    private func buildRichStyledPair(
        from runs: [SubtitleTextRun], pointSize: CGFloat,
        rangeMode: SubtitleDynamicRangeMode, applyOutline: Bool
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

    static func adjustedBitmapRect(
        baseRect: CGRect,
        containerSize: CGSize,
        placement: SubtitleOverlayLayout.VerticalPlacement,
        isNerdHUDVisible: Bool
    ) -> CGRect {
        let layout = SubtitleOverlayLayout.layoutBitmapCues(
            baseRects: [
                SubtitleOverlayLayout.BitmapRect(
                    x: baseRect.minX,
                    y: baseRect.minY,
                    width: baseRect.width,
                    height: baseRect.height
                ),
            ],
            containerWidth: containerSize.width,
            containerHeight: containerSize.height,
            placement: placement,
            isNerdHUDVisible: isNerdHUDVisible
        )
        let first = layout.first ?? SubtitleOverlayLayout.BitmapRect(
            x: baseRect.minX, y: baseRect.minY, width: baseRect.width, height: baseRect.height
        )
        return CGRect(x: first.x, y: first.y, width: first.width, height: first.height)
    }
}

@MainActor
private final class SubtitleClockBox {
    fileprivate var lastSourceTime: Double = 0
    var cues: [SubtitleCue] = []
    var index = SubtitleCueIndex([SubtitleCue](), startTime: \.startTime, endTime: \.endTime)
    fileprivate var lastActiveIndices: [Int] = []
}
