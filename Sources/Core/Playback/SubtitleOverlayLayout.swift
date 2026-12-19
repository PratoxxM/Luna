import Foundation
import LunaEngineCore
#if canImport(CoreGraphics)
import CoreGraphics
public typealias SubtitleLayoutScalar = CGFloat
#else
public typealias SubtitleLayoutScalar = Double
#endif

/// Pure subtitle placement rules preventing collisions with bottom OSD (`320 pt`),
/// series continuity overlays (`.skipPrompt` `168 pt`, `.nextEpisodeCard` `300 pt`, or
/// relocated to top when bottom OSD + series card are visible simultaneously), open quick-panel
/// popovers, and `NerdHUDView` (`x = 90..830 pt`, `y = 60..428 pt`).
public enum SubtitleOverlayLayout: Sendable {
    public static let skipPromptBottomInset: SubtitleLayoutScalar = 168
    public static let nextEpisodeBottomInset: SubtitleLayoutScalar = 300
    public static let scrubBottomInset: SubtitleLayoutScalar = 432

    public struct SubtitleOutlineStyle: Equatable, Sendable {
        public let strokeWidthPercent: Double
        public let strokeAlpha: Double
        public let shadowAlpha: Double
        public let shadowBlurRadius: Double
        public let shadowOffsetY: Double

        public init(
            strokeWidthPercent: Double,
            strokeAlpha: Double,
            shadowAlpha: Double,
            shadowBlurRadius: Double,
            shadowOffsetY: Double
        ) {
            self.strokeWidthPercent = strokeWidthPercent
            self.strokeAlpha = strokeAlpha
            self.shadowAlpha = shadowAlpha
            self.shadowBlurRadius = shadowBlurRadius
            self.shadowOffsetY = shadowOffsetY
        }

        public init(_ metrics: LunaSubtitleOutlineMetrics) {
            self.strokeWidthPercent = metrics.strokeWidthPercent
            self.strokeAlpha = metrics.strokeAlpha
            self.shadowAlpha = metrics.shadowAlpha
            self.shadowBlurRadius = metrics.shadowBlurRadius
            self.shadowOffsetY = metrics.shadowOffsetY
        }

        public static func resolve(
            preset: HDRSubtitlePreset,
            rangeMode: SubtitleDynamicRangeMode,
            roomProfile: LunaRoomProfile = .standard
        ) -> SubtitleOutlineStyle {
            let spec = LunaSubtitleLuminancePolicy.resolve(
                dynamicRange: rangeMode.lunaDynamicRangeState,
                roomProfile: roomProfile,
                preset: preset.lunaPreset
            )
            return SubtitleOutlineStyle(spec.outline)
        }
    }

    public struct VerticalPlacement: Equatable, Sendable {
        public let relocateToTop: Bool
        public let topInset: SubtitleLayoutScalar
        public let bottomInset: SubtitleLayoutScalar
        public let leadingInset: SubtitleLayoutScalar
        public let trailingInset: SubtitleLayoutScalar

        public init(
            relocateToTop: Bool,
            topInset: SubtitleLayoutScalar,
            bottomInset: SubtitleLayoutScalar,
            leadingInset: SubtitleLayoutScalar = 120,
            trailingInset: SubtitleLayoutScalar = 120
        ) {
            self.relocateToTop = relocateToTop
            self.topInset = topInset
            self.bottomInset = bottomInset
            self.leadingInset = leadingInset
            self.trailingInset = trailingInset
        }
    }

    public static func verticalPlacement(
        isBottomBarVisible: Bool,
        isQuickPanelOpen: Bool,
        isNerdHUDVisible: Bool,
        activeSeriesOverlay: ActiveSeriesOverlayKind = .none,
        isScrubbing: Bool = false,
        placementMode: SubtitlePlacementMode = .standard
    ) -> VerticalPlacement {
        if isQuickPanelOpen {
            if isNerdHUDVisible {
                return VerticalPlacement(
                    relocateToTop: true,
                    topInset: 72,
                    bottomInset: 0,
                    leadingInset: 856,
                    trailingInset: 90
                )
            }
            return VerticalPlacement(
                relocateToTop: true,
                topInset: 84,
                bottomInset: 0,
                leadingInset: 120,
                trailingInset: 120
            )
        }

        if isScrubbing {
            return VerticalPlacement(
                relocateToTop: false,
                topInset: isNerdHUDVisible ? 440 : 72,
                bottomInset: Self.scrubBottomInset,
                leadingInset: 120,
                trailingInset: 120
            )
        }

        if isBottomBarVisible && activeSeriesOverlay != .none {
            return VerticalPlacement(
                relocateToTop: true,
                topInset: isNerdHUDVisible ? 440 : 84,
                bottomInset: 0,
                leadingInset: 120,
                trailingInset: 120
            )
        }

        let resolvedBottomInset: SubtitleLayoutScalar = {
            if isBottomBarVisible {
                return 320
            }
            switch activeSeriesOverlay {
            case .none:
                switch placementMode {
                case .standard:
                    return 74
                case .cinemaLow:
                    return 28
                }
            case .skipPrompt:
                return Self.skipPromptBottomInset
            case .nextEpisodeCard:
                return Self.nextEpisodeBottomInset
            }
        }()

        return VerticalPlacement(
            relocateToTop: false,
            topInset: isNerdHUDVisible ? 440 : 72,
            bottomInset: resolvedBottomInset,
            leadingInset: 120,
            trailingInset: 120
        )
    }

    public struct BitmapRect: Equatable, Sendable {
        public let x: SubtitleLayoutScalar
        public let y: SubtitleLayoutScalar
        public let width: SubtitleLayoutScalar
        public let height: SubtitleLayoutScalar

        public var minX: SubtitleLayoutScalar { x }
        public var minY: SubtitleLayoutScalar { y }
        public var maxX: SubtitleLayoutScalar { x + width }
        public var maxY: SubtitleLayoutScalar { y + height }
        public var midX: SubtitleLayoutScalar { x + width * 0.5 }
        public var midY: SubtitleLayoutScalar { y + height * 0.5 }

        public init(
            x: SubtitleLayoutScalar,
            y: SubtitleLayoutScalar,
            width: SubtitleLayoutScalar,
            height: SubtitleLayoutScalar
        ) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// Computes aspect-fit frame for DVD/PGS bitmap subtitles (including 4:3 PAL/NTSC canvases)
    /// clamped unconditionally within the 1080p container.
    public static func computeBitmapFrame(
        normalizedPosition: BitmapRect,
        canvasWidth: SubtitleLayoutScalar,
        canvasHeight: SubtitleLayoutScalar,
        containerWidth: SubtitleLayoutScalar,
        containerHeight: SubtitleLayoutScalar
    ) -> BitmapRect {
        let fw = max(1, containerWidth)
        let fh = max(1, containerHeight)
        guard canvasWidth > 0, canvasHeight > 0 else {
            let rawW = max(1, min(fw, normalizedPosition.width * fw))
            let rawH = max(1, min(fh, normalizedPosition.height * fh))
            let safeX = min(max(0, normalizedPosition.minX * fw), max(0, fw - rawW))
            let safeY = min(max(0, normalizedPosition.minY * fh), max(0, fh - rawH))
            return BitmapRect(x: safeX, y: safeY, width: rawW, height: rawH)
        }
        let scale = min(fw / canvasWidth, fh / canvasHeight)
        let scaledCanvasW = canvasWidth * scale
        let scaledCanvasH = canvasHeight * scale
        let originX = (fw - scaledCanvasW) * 0.5
        let originY = (fh - scaledCanvasH) * 0.5
        let rawW = max(1, min(fw, normalizedPosition.width * scaledCanvasW))
        let rawH = max(1, min(fh, normalizedPosition.height * scaledCanvasH))
        let rawX = originX + normalizedPosition.minX * scaledCanvasW
        let rawY = originY + normalizedPosition.minY * scaledCanvasH
        let safeX = min(max(0, rawX), max(0, fw - rawW))
        let safeY = min(max(0, rawY), max(0, fh - rawH))
        return BitmapRect(x: safeX, y: safeY, width: rawW, height: rawH)
    }

    /// Lifts, avoids NerdHUD, and stacks simultaneous relocated bitmap cues with `+8 pt` spacing.
    public static func layoutBitmapCues(
        baseRects: [BitmapRect],
        containerWidth: SubtitleLayoutScalar,
        containerHeight: SubtitleLayoutScalar,
        placement: VerticalPlacement,
        isNerdHUDVisible: Bool
    ) -> [BitmapRect] {
        let fw = max(1, containerWidth)
        let fh = max(1, containerHeight)
        var nextRelocatedTopY: SubtitleLayoutScalar = max(24, placement.topInset)
        var results = Array<BitmapRect?>(repeating: nil, count: baseRects.count)
        var bottomZoneIndices: [(index: Int, baseRect: BitmapRect)] = []

        for (index, baseRect) in baseRects.enumerated() {
            var width = max(1, min(fw, baseRect.width))
            var height = max(1, min(fh, baseRect.height))
            var midX = baseRect.midX
            var midY = baseRect.midY

            let isRelocatedBottomCue = placement.relocateToTop && baseRect.midY > fh * 0.48
            let overlapsNerdHUD = isNerdHUDVisible && placement.leadingInset > 120
                && baseRect.minY < 440 && baseRect.minX < placement.leadingInset
            let isTopZoneCue = isRelocatedBottomCue || baseRect.minY < placement.topInset || overlapsNerdHUD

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
                    let minCenterY = height * 0.5 + 24
                    let maxCenterY = max(minCenterY, fh - 24 - height * 0.5)
                    let desiredTop = max(24, nextRelocatedTopY)
                    midY = min(max(minCenterY, desiredTop + height * 0.5), maxCenterY)
                    nextRelocatedTopY = (midY + height * 0.5) + 8.0
                } else if isNerdHUDVisible && midY - height * 0.5 < placement.topInset && midX - width * 0.5 < 856 {
                    let minCenterY = height * 0.5 + 24
                    midY = max(minCenterY, placement.topInset + height * 0.5)
                    nextRelocatedTopY = max(nextRelocatedTopY, (midY + height * 0.5) + 8.0)
                }
            } else if placement.bottomInset > 74 {
                bottomZoneIndices.append((index: index, baseRect: baseRect))
                continue
            }

            let safeX = min(max(0, midX - width * 0.5), max(0, fw - width))
            let safeY = min(max(0, midY - height * 0.5), max(0, fh - height))
            results[index] = BitmapRect(x: safeX, y: safeY, width: width, height: height)
        }

        if !bottomZoneIndices.isEmpty {
            var nextLiftedBottomY: SubtitleLayoutScalar = fh - placement.bottomInset
            for entry in bottomZoneIndices.sorted(by: {
                if $0.baseRect.maxY != $1.baseRect.maxY {
                    return $0.baseRect.maxY > $1.baseRect.maxY
                }
                return $0.index > $1.index
            }) {
                let baseRect = entry.baseRect
                let width = max(1, min(fw, baseRect.width))
                let height = max(1, min(fh, baseRect.height))
                var midY = baseRect.midY
                if baseRect.maxY > nextLiftedBottomY {
                    let shift = baseRect.maxY - nextLiftedBottomY
                    midY = max(height * 0.5 + 24, baseRect.midY - shift)
                    nextLiftedBottomY = max(24, (midY - height * 0.5) - 8.0)
                } else {
                    nextLiftedBottomY = min(nextLiftedBottomY, max(24, baseRect.minY - 8.0))
                }
                let safeX = min(max(0, baseRect.midX - width * 0.5), max(0, fw - width))
                let safeY = min(max(0, midY - height * 0.5), max(0, fh - height))
                results[entry.index] = BitmapRect(x: safeX, y: safeY, width: width, height: height)
            }
        }

        return results.compactMap { $0 }
    }
}

/// Pure-Swift interval index for subtitle cue lookup supporting `O(1)` amortized monotonic
/// 10 Hz forward playback and `O(log N + k)` binary-search + `prefixMaxEnd` seek/delay jumps,
/// including overlapping ASS/SRT cues and invalid/NaN span filtering.
public struct SubtitleCueIndex: Sendable {
    private struct Entry: Sendable {
        let originalIndex: Int
        let startTime: Double
        let endTime: Double
    }

    private let entries: [Entry]
    private let prefixMaxEnd: [Double]
    private var lastQueryTime: Double?
    private var nextEntryIndex: Int = 0
    private var activeEntryIndices: [Int] = []

    public init<C: Sequence>(
        _ cues: C,
        startTime: (C.Element) -> Double,
        endTime: (C.Element) -> Double
    ) {
        var collected: [Entry] = []
        var isSortedByStart = true
        var prevStart = -Double.infinity
        var idx = 0

        for cue in cues {
            let start = startTime(cue)
            let end = endTime(cue)
            if start.isFinite, end.isFinite, end > start {
                if start < prevStart {
                    isSortedByStart = false
                }
                prevStart = start
                collected.append(Entry(originalIndex: idx, startTime: start, endTime: end))
            }
            idx += 1
        }

        if !isSortedByStart {
            collected.sort { lhs, rhs in
                if lhs.startTime != rhs.startTime {
                    return lhs.startTime < rhs.startTime
                }
                if lhs.endTime != rhs.endTime {
                    return lhs.endTime < rhs.endTime
                }
                return lhs.originalIndex < rhs.originalIndex
            }
        }

        var maxEnds = [Double](repeating: 0, count: collected.count)
        var runningMax = -Double.infinity
        for i in collected.indices {
            if collected[i].endTime > runningMax {
                runningMax = collected[i].endTime
            }
            maxEnds[i] = runningMax
        }

        self.entries = collected
        self.prefixMaxEnd = maxEnds
    }

    public mutating func activeOriginalIndices(at effectiveTime: Double) -> [Int] {
        guard effectiveTime.isFinite else {
            lastQueryTime = nil
            nextEntryIndex = 0
            activeEntryIndices.removeAll(keepingCapacity: true)
            return []
        }
        guard !entries.isEmpty else {
            lastQueryTime = effectiveTime
            return []
        }

        let canStepMonotonically: Bool = {
            guard let prev = lastQueryTime, effectiveTime >= prev else {
                return false
            }
            let lookaheadIndex = nextEntryIndex + 32
            return lookaheadIndex >= entries.count || entries[lookaheadIndex].startTime > effectiveTime
        }()

        if canStepMonotonically {
            if !activeEntryIndices.isEmpty {
                activeEntryIndices.removeAll { entries[$0].endTime <= effectiveTime }
            }
            while nextEntryIndex < entries.count && entries[nextEntryIndex].startTime <= effectiveTime {
                if entries[nextEntryIndex].endTime > effectiveTime {
                    activeEntryIndices.append(nextEntryIndex)
                }
                nextEntryIndex += 1
            }
            lastQueryTime = effectiveTime
        } else {
            let upper = upperBound(for: effectiveTime)
            var matched: [Int] = []
            if upper > 0 {
                var i = upper - 1
                while true {
                    if prefixMaxEnd[i] <= effectiveTime {
                        break
                    }
                    if entries[i].endTime > effectiveTime {
                        matched.append(i)
                    }
                    if i == 0 {
                        break
                    }
                    i -= 1
                }
                if matched.count > 1 {
                    matched.reverse()
                }
            }
            activeEntryIndices = matched
            nextEntryIndex = upper
            lastQueryTime = effectiveTime
        }

        if activeEntryIndices.isEmpty {
            return []
        }
        if activeEntryIndices.count == 1 {
            return [entries[activeEntryIndices[0]].originalIndex]
        }
        var result = activeEntryIndices.map { entries[$0].originalIndex }
        result.sort()
        return result
    }

    private func upperBound(for effectiveTime: Double) -> Int {
        var low = 0
        var high = entries.count
        while low < high {
            let mid = low + (high - low) / 2
            if entries[mid].startTime <= effectiveTime {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }
}
