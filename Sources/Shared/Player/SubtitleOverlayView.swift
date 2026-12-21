import SwiftUI
import UIKit
import LunaEngine

/// Leaf subtitle overlay subscribing exclusively to `engine.clock.sourceTimePublisher`
/// so 10 Hz clock ticks never re-render the surrounding player UI.
struct SubtitleOverlayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let engine: LunaPlaybackEngine
    let comfort: ComfortPreferences
    var roomProfile: LunaRoomProfile = .standard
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
    var horizontalMarginOverride: CGFloat? = nil

    @State private var clockBox = SubtitleClockBox()
    @State private var visibleCues: [LunaSubtitleCue] = []
    @State private var tracks: [LunaTrackInfo] = []
    @State private var activeTrackID: Int?
    @State private var dynamicRangeState: LunaDynamicRangeState = .confirmed(.sdr)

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
                let luminanceSpec = LunaSubtitleLuminancePolicy.resolve(
                    dynamicRange: dynamicRangeState,
                    roomProfile: roomProfile,
                    preset: comfort.hdrSubtitlePreset.lunaPreset
                )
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
                        renderBitmapCue(cue, adjustedRect: rect, luminanceSpec: luminanceSpec, placement: placement)
                    }

                    if !partitioned.top.isEmpty {
                        stackedTextSlot(partitioned.top, verticalSlot: .top, rangeMode: rangeMode, luminanceSpec: luminanceSpec, placement: placement)
                    }
                    if !partitioned.center.isEmpty {
                        stackedTextSlot(partitioned.center, verticalSlot: .center, rangeMode: rangeMode, luminanceSpec: luminanceSpec, placement: placement)
                    }
                    if !partitioned.bottom.isEmpty {
                        stackedTextSlot(partitioned.bottom, verticalSlot: .bottom, rangeMode: rangeMode, luminanceSpec: luminanceSpec, placement: placement)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .opacity(subtitleOpacity)
        .animation(
            LunaTheme.calmEaseOut(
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
            let initialCues = engine.subtitleCues
            if clockBox.cues != initialCues {
                installCues(initialCues)
            } else if !initialCues.isEmpty {
                recomputeVisibleCues(at: clockBox.lastSourceTime)
            }
        }
        .onReceive(engine.clock.sourceTimePublisher) { time in
            clockBox.lastSourceTime = time
            recomputeVisibleCues(at: time)
        }
        .onReceive(engine.$subtitleCues) { installCues($0) }
        .onReceive(engine.$subtitleTracks) { if tracks != $0 { tracks = $0 } }
        .onReceive(engine.$activeSubtitleTrackIndex) { nextID in
            guard activeTrackID != nextID else { return }
            activeTrackID = nextID
            clockBox.lastActiveIndices = []
            clockBox.clearStyledPairCache()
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

    private func installCues(_ nextCues: [LunaSubtitleCue]) {
        guard clockBox.cues != nextCues else { return }
        clockBox.cues = nextCues
        clockBox.index = SubtitleCueIndex(nextCues, startTime: \.startTime, endTime: \.endTime)
        clockBox.lastActiveIndices = []
        if nextCues.isEmpty {
            clockBox.clearStyledPairCache()
        }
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

    private func recomputeVisibleCues(at sourceTime: Double, cueSource: [LunaSubtitleCue]? = nil) {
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
        for cue: LunaSubtitleCue,
        bitmap: LunaSubtitleImage,
        useBitmapOCR: Bool
    ) -> String? {
        guard useBitmapOCR,
              let recognized = bitmap.recognizedText ?? cue.recognizedText else {
            return nil
        }
        let lines = recognized.lines.map { line in
            SubtitleOCRLineInput(
                text: line.text,
                confidence: line.confidence,
                minX: line.minX,
                minY: line.minY,
                width: line.width,
                height: line.height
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
        let cue: LunaSubtitleCue
        let overrideText: String?
        var id: LunaSubtitleCue.ID { cue.id }
    }

    private nonisolated static func partitionVisibleCues(
        _ cues: [LunaSubtitleCue],
        relocateToTop: Bool,
        useBitmapOCR: Bool = false
    ) -> (top: [PartitionedTextCue], center: [PartitionedTextCue], bottom: [PartitionedTextCue], bitmap: [LunaSubtitleCue]) {
        var top: [PartitionedTextCue] = []
        var center: [PartitionedTextCue] = []
        var bottom: [PartitionedTextCue] = []
        var bitmap: [LunaSubtitleCue] = []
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
        luminanceSpec: LunaSubtitleLuminanceSpec,
        placement: SubtitleOverlayLayout.VerticalPlacement
    ) -> some View {
        let alignment: Alignment = verticalSlot == .top ? .top : (verticalSlot == .center ? .center : .bottom)
        return VStack(spacing: 8) {
            ForEach(slotCues) { entry in
                renderTextCue(entry, rangeMode: rangeMode, luminanceSpec: luminanceSpec)
            }
        }
        .padding(.leading, horizontalMarginOverride ?? (verticalSlot == .top ? placement.leadingInset : 120))
        .padding(.trailing, horizontalMarginOverride ?? (verticalSlot == .top ? placement.trailingInset : 120))
        .padding(.top, verticalSlot == .top ? placement.topInset : 0)
        .padding(.bottom, verticalSlot == .bottom ? placement.bottomInset : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .animation(LunaTheme.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: placement)
    }

    @ViewBuilder
    private func renderTextCue(
        _ entry: PartitionedTextCue,
        rangeMode: SubtitleDynamicRangeMode,
        luminanceSpec: LunaSubtitleLuminanceSpec
    ) -> some View {
        let boxAlpha = comfort.subtitleBoxOpacity.alpha
        let applyOutline = (boxAlpha == 0)
        let pointSize = comfort.subtitleFontSize.pointSize
        let preset = comfort.hdrSubtitlePreset
        let cacheKey = StyledCueCacheKey(
            cueID: entry.cue.id,
            startTime: entry.cue.startTime,
            endTime: entry.cue.endTime,
            textOverride: entry.overrideText,
            pointSize: pointSize,
            preset: preset,
            rangeMode: rangeMode,
            videoFormat: luminanceSpec.videoFormat,
            isDynamicRangeConfirmed: luminanceSpec.isDynamicRangeConfirmed,
            roomKind: luminanceSpec.roomKind,
            luminanceCurve: luminanceSpec.curve,
            applyOutline: applyOutline,
            fontRevision: fontRegistry?.registrationRevision ?? 0
        )

        switch entry.cue.body {
        case .text(let plain):
            let styled = clockBox.cachedStyledPair(for: cacheKey) {
                Self.makePlainStyledPair(
                    plain, pointSize: pointSize, luminanceSpec: luminanceSpec, applyOutline: applyOutline
                )
            }
            Self.styledCueContainer(
                fillAttributedText: styled.fill,
                outlineAttributedText: styled.outline,
                boxAlpha: boxAlpha
            )
        case .richText(let runs):
            let styled = clockBox.cachedStyledPair(for: cacheKey) {
                buildRichStyledPair(
                    from: runs, pointSize: pointSize, luminanceSpec: luminanceSpec, applyOutline: applyOutline
                )
            }
            Self.styledCueContainer(
                fillAttributedText: styled.fill,
                outlineAttributedText: styled.outline,
                boxAlpha: boxAlpha
            )
        case .image:
            if let ocrText = entry.overrideText {
                let styled = clockBox.cachedStyledPair(for: cacheKey) {
                    Self.makePlainStyledPair(
                        ocrText, pointSize: pointSize, luminanceSpec: luminanceSpec, applyOutline: applyOutline
                    )
                }
                Self.styledCueContainer(
                    fillAttributedText: styled.fill,
                    outlineAttributedText: styled.outline,
                    boxAlpha: boxAlpha
                )
            } else {
                EmptyView()
            }
        }
    }

    private static func layoutBitmapRects(
        for bitmapCues: [LunaSubtitleCue],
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
        _ cue: LunaSubtitleCue,
        adjustedRect: CGRect,
        luminanceSpec: LunaSubtitleLuminanceSpec,
        placement: SubtitleOverlayLayout.VerticalPlacement
    ) -> some View {
        if case .image(let bitmap) = cue.body {
            Image(decorative: bitmap.cgImage, scale: 1.0)
                .resizable()
                .interpolation(.high)
                .colorMultiply(luminanceSpec.bitmapMultiplyColor)
                .frame(width: max(1, adjustedRect.width), height: max(1, adjustedRect.height))
                .position(x: adjustedRect.midX, y: adjustedRect.midY)
                .animation(LunaTheme.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: placement)
        }
    }

    enum VerticalSlot: Equatable {
        case top
        case center
        case bottom
    }

    private nonisolated static func resolveVerticalSlot(for placement: LunaSubtitleTextPlacement?) -> VerticalSlot {
        resolveVerticalSlot(alignment: placement?.alignment, positionY: placement?.normalizedY)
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
    private static let maxCachedStyledPairs = 128

    fileprivate var lastSourceTime: Double = 0
    var cues: [LunaSubtitleCue] = []
    var index = SubtitleCueIndex([LunaSubtitleCue](), startTime: \.startTime, endTime: \.endTime)
    fileprivate var lastActiveIndices: [Int] = []
    private var styledPairCache: [SubtitleOverlayView.StyledCueCacheKey: (fill: NSAttributedString, outline: NSAttributedString?)] = [:]
    private var styledPairCacheOrder: [SubtitleOverlayView.StyledCueCacheKey] = []

    func clearStyledPairCache() {
        styledPairCache.removeAll(keepingCapacity: true)
        styledPairCacheOrder.removeAll(keepingCapacity: true)
    }

    func cachedStyledPair(
        for key: SubtitleOverlayView.StyledCueCacheKey,
        build: () -> (fill: NSAttributedString, outline: NSAttributedString?)
    ) -> (fill: NSAttributedString, outline: NSAttributedString?) {
        if let hit = styledPairCache[key] {
            return hit
        }
        let built = build()
        if styledPairCache.count >= Self.maxCachedStyledPairs,
           let evicted = styledPairCacheOrder.first {
            styledPairCacheOrder.removeFirst()
            styledPairCache.removeValue(forKey: evicted)
        }
        styledPairCache[key] = built
        styledPairCacheOrder.append(key)
        return built
    }
}
