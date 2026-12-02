import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
public typealias SubtitleLayoutScalar = CGFloat
#else
public typealias SubtitleLayoutScalar = Double
#endif

public struct SubtitleLayoutRect: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func intersects(_ other: SubtitleLayoutRect) -> Bool {
        x < (other.x + other.width) && (x + width) > other.x &&
            y < (other.y + other.height) && (y + height) > other.y
    }
}

/// Pure subtitle placement rules preventing collisions with bottom OSD (`320 pt`),
/// series continuity overlays (`.skipPrompt` `168 pt`, `.nextEpisodeCard` `300 pt`, or
/// relocated to top when bottom OSD + series card are visible simultaneously), open quick-panel
/// popovers, and `NerdHUDView` (`x = 90..830 pt`, `y = 60..428 pt`).
public enum SubtitleOverlayLayout: Sendable {
    public static let nerdHUDProtectedLayoutRect = SubtitleLayoutRect(x: 90, y: 60, width: 740, height: 368)
    #if canImport(CoreGraphics)
    public static let nerdHUDProtectedRect = CGRect(x: 90, y: 60, width: 740, height: 368)
    #endif
    public static let skipPromptBottomInset: SubtitleLayoutScalar = 168
    public static let nextEpisodeBottomInset: SubtitleLayoutScalar = 300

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
        isScrubbing: Bool = false
    ) -> VerticalPlacement {
        if isQuickPanelOpen || isScrubbing {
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
                return 74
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

    public func queryOriginalIndices(at effectiveTime: Double) -> [Int] {
        guard effectiveTime.isFinite, !entries.isEmpty else {
            return []
        }
        let upper = upperBound(for: effectiveTime)
        guard upper > 0 else { return [] }
        var result: [Int] = []
        var i = upper - 1
        while true {
            if prefixMaxEnd[i] <= effectiveTime {
                break
            }
            if entries[i].endTime > effectiveTime {
                result.append(entries[i].originalIndex)
            }
            if i == 0 {
                break
            }
            i -= 1
        }
        if result.count > 1 {
            result.sort()
        }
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
