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
    var isNerdHUDVisible: Bool = false
    var activeSeriesOverlay: ActiveSeriesOverlayKind = .none
    var isScrubbing: Bool = false

    @State private var clockBox = SubtitleClockBox()
    @State private var visibleCues: [SubtitleCue] = []
    @State private var tracks: [TrackInfo] = []
    @State private var activeTrackID: Int?
    @State private var videoFormat: VideoFormat = .sdr

    var body: some View {
        let placement = SubtitleOverlayLayout.verticalPlacement(
            isBottomBarVisible: isBottomBarVisible,
            isQuickPanelOpen: isQuickPanelOpen,
            isNerdHUDVisible: isNerdHUDVisible,
            activeSeriesOverlay: activeSeriesOverlay,
            isScrubbing: isScrubbing
        )

        GeometryReader { geo in
            if !isNativeSubtitleActive {
                let rangeMode = SubtitleDynamicRangeMode(videoFormat: videoFormat)
                let partitioned = Self.partitionVisibleCues(
                    visibleCues,
                    relocateToTop: placement.relocateToTop,
                    useBitmapOCR: usesBitmapSubtitleOCR
                )

                ZStack {
                    Color.clear

                    ForEach(partitioned.bitmap) { cue in
                        renderBitmapCue(cue, containerSize: geo.size, rangeMode: rangeMode, placement: placement)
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
        .allowsHitTesting(false)
        .onAppear {
            clockBox.lastSourceTime = engine.clock.sourceTime
            tracks = engine.subtitleTracks
            activeTrackID = engine.activeSubtitleTrackIndex
            videoFormat = engine.videoFormat
            if !engine.subtitleCues.isEmpty {
                clockBox.cues = engine.subtitleCues
                clockBox.index = SubtitleCueIndex(engine.subtitleCues, startTime: \.startTime, endTime: \.endTime)
                clockBox.lastActiveIndices = []
                recomputeVisibleCues(at: clockBox.lastSourceTime, cueSource: engine.subtitleCues)
            }
        }
        .onReceive(engine.clock.$sourceTime) { time in
            clockBox.lastSourceTime = time
            recomputeVisibleCues(at: time)
        }
        .onReceive(engine.$subtitleCues) { nextCues in
            clockBox.cues = nextCues
            clockBox.index = SubtitleCueIndex(nextCues, startTime: \.startTime, endTime: \.endTime)
            clockBox.lastActiveIndices = []
            recomputeVisibleCues(at: clockBox.lastSourceTime, cueSource: nextCues)
        }
        .onReceive(engine.$subtitleTracks) { nextTracks in
            if tracks != nextTracks {
                tracks = nextTracks
            }
        }
        .onReceive(engine.$activeSubtitleTrackIndex) { nextID in
            if activeTrackID != nextID {
                activeTrackID = nextID
                clockBox.lastActiveIndices = []
                if nextID == nil {
                    if !visibleCues.isEmpty {
                        visibleCues = []
                    }
                } else {
                    recomputeVisibleCues(at: clockBox.lastSourceTime)
                }
            }
        }
        .onReceive(engine.$videoFormat) { nextFormat in
            if videoFormat != nextFormat {
                videoFormat = nextFormat
            }
        }
        .onChange(of: subtitleDelaySeconds) { _, _ in
            recomputeVisibleCues(at: clockBox.lastSourceTime)
        }
        .onChange(of: seekGeneration) { _, _ in
            clockBox.lastActiveIndices = []
            if !visibleCues.isEmpty {
                visibleCues = []
            }
        }
        .onChange(of: activeSeekTargetSeconds) { _, newTarget in
            if newTarget == nil {
                clockBox.lastSourceTime = engine.clock.sourceTime
                clockBox.lastActiveIndices = []
                recomputeVisibleCues(at: clockBox.lastSourceTime)
            }
        }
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
        comfort.effectiveRecognizesBitmapSubtitleText()
    }

    nonisolated static func isTextCue(_ cue: SubtitleCue) -> Bool {
        switch cue.body {
        case .text, .richText:
            return true
        case .image:
            return false
        }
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

    nonisolated static func resolvedOCRText(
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

    nonisolated static func partitionVisibleCues(
        _ cues: [SubtitleCue],
        relocateToTop: Bool,
        useBitmapOCR: Bool = false
    ) -> (top: [SubtitleCue], center: [SubtitleCue], bottom: [SubtitleCue], bitmap: [SubtitleCue]) {
        var top: [SubtitleCue] = []
        var center: [SubtitleCue] = []
        var bottom: [SubtitleCue] = []
        var bitmap: [SubtitleCue] = []
        for cue in cues {
            let slot: VerticalSlot? = {
                switch cue.body {
                case .text, .richText:
                    return resolveVerticalSlot(for: cue.placement)
                case .image(let bitmapImage):
                    guard resolvedOCRText(for: cue, bitmap: bitmapImage, useBitmapOCR: useBitmapOCR) != nil else {
                        return nil
                    }
                    let midY = (bitmapImage.position.height > 0) ? Double(bitmapImage.position.midY) : nil
                    return resolveVerticalSlot(alignment: cue.placement?.alignment, positionY: midY)
                }
            }()
            guard let slot else {
                bitmap.append(cue)
                continue
            }
            switch slot {
            case .top:
                top.append(cue)
            case .center:
                center.append(cue)
            case .bottom:
                if relocateToTop {
                    top.append(cue)
                } else {
                    bottom.append(cue)
                }
            }
        }
        return (top, center, bottom, bitmap)
    }

    private func stackedTextSlot(
        _ slotCues: [SubtitleCue],
        verticalSlot: VerticalSlot,
        rangeMode: SubtitleDynamicRangeMode,
        placement: SubtitleOverlayLayout.VerticalPlacement
    ) -> some View {
        let alignment: Alignment = {
            switch verticalSlot {
            case .top: return .top
            case .center: return .center
            case .bottom: return .bottom
            }
        }()

        return VStack(spacing: 8) {
            ForEach(slotCues) { cue in
                renderTextCue(cue, rangeMode: rangeMode)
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
    private func renderTextCue(_ cue: SubtitleCue, rangeMode: SubtitleDynamicRangeMode) -> some View {
        let pointSize = comfort.subtitleFontSize.pointSize
        let boxAlpha = comfort.subtitleBoxOpacity.alpha
        let applyOutline = (boxAlpha == 0)

        switch cue.body {
        case .text(let plain):
            Self.styledCueContainer(
                attributedText: Self.makePlainNSAttributedString(
                    plain,
                    pointSize: pointSize,
                    preset: comfort.hdrSubtitlePreset,
                    rangeMode: rangeMode,
                    applyOutline: applyOutline
                ),
                boxAlpha: boxAlpha
            )

        case .richText(let runs):
            Self.styledCueContainer(
                attributedText: buildRichNSAttributedString(
                    from: runs,
                    pointSize: pointSize,
                    rangeMode: rangeMode,
                    applyOutline: applyOutline
                ),
                boxAlpha: boxAlpha
            )

        case .image(let bitmap):
            if let ocrText = Self.resolvedOCRText(
                for: cue,
                bitmap: bitmap,
                useBitmapOCR: usesBitmapSubtitleOCR
            ) {
                Self.styledCueContainer(
                    attributedText: Self.makePlainNSAttributedString(
                        ocrText,
                        pointSize: pointSize,
                        preset: comfort.hdrSubtitlePreset,
                        rangeMode: rangeMode,
                        applyOutline: applyOutline
                    ),
                    boxAlpha: boxAlpha
                )
            } else {
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func renderBitmapCue(
        _ cue: SubtitleCue,
        containerSize: CGSize,
        rangeMode: SubtitleDynamicRangeMode,
        placement: SubtitleOverlayLayout.VerticalPlacement
    ) -> some View {
        if case .image(let bitmap) = cue.body {
            let baseRect = Self.computeBitmapFrame(
                position: bitmap.position,
                canvasSize: bitmap.canvasSize,
                containerSize: containerSize
            )
            let adjusted = Self.adjustedBitmapRect(
                baseRect: baseRect,
                containerSize: containerSize,
                placement: placement,
                isNerdHUDVisible: isNerdHUDVisible
            )

            Image(decorative: bitmap.cgImage, scale: 1.0)
                .resizable()
                .interpolation(.high)
                .colorMultiply(comfort.hdrSubtitlePreset.bitmapMultiplyColor(for: rangeMode))
                .frame(width: max(1, adjusted.width), height: max(1, adjusted.height))
                .position(x: adjusted.midX, y: adjusted.midY)
                .animation(LunaFocusStyle.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: placement)
        }
    }

    enum VerticalSlot: Equatable {
        case top
        case center
        case bottom
    }

    nonisolated static func resolveVerticalSlot(for placement: SubtitleTextPlacement?) -> VerticalSlot {
        resolveVerticalSlot(alignment: placement?.alignment, positionY: placement?.position.map { Double($0.y) })
    }

    nonisolated static func resolveVerticalSlot(alignment: Int?, positionY: Double?) -> VerticalSlot {
        if let align = alignment {
            if (7...9).contains(align) { return .top }
            if (4...6).contains(align) { return .center }
        }
        if let y = positionY, y >= 0, y <= 0.30 {
            return .top
        }
        return .bottom
    }

    /// Single-pass CoreText glyph outline (`strokeWidth: -2.6`) + tight `NSShadow` via UIKit `UILabel`
    /// for calibrated paper-white HDR subtitles on A19 Apple TV 4K (preserving 4K DV P7 FEL headroom):
    /// - SwiftUI `Text(AttributedString)` silently drops `UIKitAttributes.strokeWidth`/`strokeColor`;
    ///   using `UILabel` + `NSAttributedString` draws outline, fill, and shadow in **one** CoreText pass.
    /// - When `boxAlpha > 0`, the dark rounded background box provides full contrast with zero blur passes.
    @ViewBuilder
    static func previewCueView(
        text: String,
        comfort: ComfortPreferences,
        rangeMode: SubtitleDynamicRangeMode
    ) -> some View {
        let boxAlpha = comfort.subtitleBoxOpacity.alpha
        styledCueContainer(
            attributedText: makePlainNSAttributedString(
                text,
                pointSize: comfort.subtitleFontSize.pointSize,
                preset: comfort.hdrSubtitlePreset,
                rangeMode: rangeMode,
                applyOutline: boxAlpha == 0
            ),
            boxAlpha: boxAlpha
        )
    }

    @ViewBuilder
    private static func styledCueContainer(
        attributedText: NSAttributedString,
        boxAlpha: Double
    ) -> some View {
        if boxAlpha > 0 {
            SubtitleCueLabelView(attributedText: attributedText)
                .padding(.horizontal, 22)
                .padding(.vertical, 6)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LunaTheme.pureBlack.opacity(boxAlpha))
                }
        } else {
            SubtitleCueLabelView(attributedText: attributedText)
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

    private static func subtitleDropShadow() -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.92)
        shadow.shadowBlurRadius = 2.0
        shadow.shadowOffset = CGSize(width: 0, height: 1.5)
        return shadow
    }

    private static func makePlainNSAttributedString(
        _ text: String, pointSize: CGFloat, preset: HDRSubtitlePreset,
        rangeMode: SubtitleDynamicRangeMode, applyOutline: Bool
    ) -> NSAttributedString {
        let mult = preset.paperWhiteComponents(for: rangeMode)
        var attrs: [NSAttributedString.Key: Any] = [
            .font: LunaTheme.Font.subtitleCueUIFont(size: pointSize),
            .foregroundColor: UIColor(red: mult.r, green: mult.g, blue: mult.b, alpha: 1.0),
            .paragraphStyle: subtitleParagraphStyle(),
        ]
        if applyOutline {
            attrs[.strokeColor] = UIColor.black.withAlphaComponent(0.95)
            attrs[.strokeWidth] = NSNumber(value: -2.6)
            attrs[.shadow] = subtitleDropShadow()
        }
        return NSAttributedString(string: text, attributes: attrs)
    }

    private func buildRichNSAttributedString(
        from runs: [SubtitleTextRun], pointSize: CGFloat,
        rangeMode: SubtitleDynamicRangeMode, applyOutline: Bool
    ) -> NSAttributedString {
        _ = fontRegistry?.registrationRevision
        let result = NSMutableAttributedString()
        let mult = comfort.hdrSubtitlePreset.paperWhiteComponents(for: rangeMode)
        let paragraph = Self.subtitleParagraphStyle()
        let shadow = applyOutline ? Self.subtitleDropShadow() : nil

        for run in runs {
            let descriptor = run.fontName.flatMap { fontRegistry?.descriptor(forFontName: $0) }
            let fgColor = run.color.map { c in
                UIColor(
                    red: (Double(c.r) / 255.0) * mult.r,
                    green: (Double(c.g) / 255.0) * mult.g,
                    blue: (Double(c.b) / 255.0) * mult.b,
                    alpha: 1.0
                )
            } ?? UIColor(red: mult.r, green: mult.g, blue: mult.b, alpha: 1.0)

            var attrs: [NSAttributedString.Key: Any] = [
                .font: LunaTheme.Font.subtitleCueUIFont(descriptor: descriptor, size: pointSize, isBold: run.isBold, isItalic: run.isItalic),
                .foregroundColor: fgColor,
                .paragraphStyle: paragraph,
            ]
            if applyOutline {
                attrs[.strokeColor] = UIColor.black.withAlphaComponent(0.95)
                attrs[.strokeWidth] = NSNumber(value: -2.6)
                if let shadow { attrs[.shadow] = shadow }
            }
            if run.isUnderlined { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if run.isStruckThrough { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            result.append(NSAttributedString(string: run.text, attributes: attrs))
        }
        return result
    }

    /// Matches `SubtitleFrameCompositor.imageRect` so cropped Blu-ray / Remux PGS canvases
    /// align width-wise and center vertically on 16:9 displays.
    static func computeBitmapFrame(
        position: CGRect,
        canvasSize: CGSize,
        containerSize: CGSize
    ) -> CGRect {
        let fw = max(1, containerSize.width)
        let fh = max(1, containerSize.height)
        guard canvasSize != .zero, canvasSize.width > 0 else {
            return CGRect(
                x: position.minX * fw,
                y: position.minY * fh,
                width: position.width * fw,
                height: position.height * fh
            )
        }
        let px = position.minX * canvasSize.width
        let py = position.minY * canvasSize.height
        let scale = fw / canvasSize.width
        let frameCenterY = fh / 2.0
        let canvasCenterY = canvasSize.height / 2.0
        return CGRect(
            x: px * scale,
            y: frameCenterY + (py - canvasCenterY) * scale,
            width: position.width * canvasSize.width * scale,
            height: position.height * canvasSize.height * scale
        )
    }

    /// Lifts or relocates PGS/DVB bitmap subtitles cleanly above bottom OSD / series continuity
    /// cards (`placement.bottomInset`) and outside `NerdHUDView` (`x = 90..830, y = 60..428`).
    static func adjustedBitmapRect(
        baseRect: CGRect,
        containerSize: CGSize,
        placement: SubtitleOverlayLayout.VerticalPlacement,
        isNerdHUDVisible: Bool
    ) -> CGRect {
        let fw = max(1, containerSize.width)
        let fh = max(1, containerSize.height)
        var width = max(1, baseRect.width)
        var height = max(1, baseRect.height)
        var midX = baseRect.midX
        var midY = baseRect.midY

        let isRelocatedBottomCue = placement.relocateToTop && baseRect.midY > fh * 0.48
        let isTopZoneCue = isRelocatedBottomCue || baseRect.minY < placement.topInset

        if isTopZoneCue {
            if placement.leadingInset > 120 {
                let corridorMinX = placement.leadingInset
                let corridorMaxX = max(corridorMinX + 60, fw - placement.trailingInset)
                let corridorWidth = corridorMaxX - corridorMinX
                if width > corridorWidth {
                    let scale = corridorWidth / width
                    width *= scale
                    height *= scale
                }
                if isRelocatedBottomCue {
                    midX = (corridorMinX + corridorMaxX) * 0.5
                } else {
                    midX = min(max(corridorMinX + width * 0.5, midX), corridorMaxX - width * 0.5)
                }
            }
            if isRelocatedBottomCue {
                midY = max(height * 0.5 + 24, placement.topInset + height * 0.5)
            } else if isNerdHUDVisible && midY - height * 0.5 < placement.topInset && midX - width * 0.5 < 856 {
                midY = max(height * 0.5 + 24, placement.topInset + height * 0.5)
            }
        } else if placement.bottomInset > 74 {
            let safeBottomY = fh - placement.bottomInset
            if baseRect.maxY > safeBottomY {
                let shift = baseRect.maxY - safeBottomY
                midY = max(height * 0.5 + 24, baseRect.midY - shift)
            }
        }

        return CGRect(
            x: midX - width * 0.5,
            y: midY - height * 0.5,
            width: width,
            height: height
        )
    }
}

@MainActor
private struct SubtitleCueLabelView: UIViewRepresentable {
    let attributedText: NSAttributedString

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.backgroundColor = .clear
        label.clipsToBounds = false
        label.layer.masksToBounds = false
        label.lineBreakMode = .byWordWrapping
        label.textAlignment = .center
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .vertical)
        label.attributedText = attributedText
        return label
    }

    func updateUIView(_ uiView: UILabel, context: Context) {
        if uiView.attributedText != attributedText {
            uiView.attributedText = attributedText
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        if uiView.attributedText != attributedText { uiView.attributedText = attributedText }
        let queryWidth = proposal.width.map { max(1, $0 - 8) } ?? CGFloat.greatestFiniteMagnitude
        let measured = uiView.sizeThatFits(CGSize(width: queryWidth, height: .greatestFiniteMagnitude))
        let paddedWidth = ceil(measured.width) + 8
        return CGSize(
            width: proposal.width.map { min(paddedWidth, $0) } ?? paddedWidth,
            height: ceil(measured.height) + 8
        )
    }
}

@MainActor
private final class SubtitleClockBox {
    var lastSourceTime: Double = 0
    var cues: [SubtitleCue] = []
    var index = SubtitleCueIndex([SubtitleCue](), startTime: \.startTime, endTime: \.endTime)
    var lastActiveIndices: [Int] = []
}
