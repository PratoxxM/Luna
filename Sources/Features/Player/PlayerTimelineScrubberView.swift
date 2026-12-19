import SwiftUI
import CoreGraphics
import AetherBridge

/// Isolated leaf timeline scrubber observing `engine.clock.$currentTime` and `$bufferedPosition`
/// (`0.5 s` / `2.0 s` buckets) and `PlayerScrubState` so scrub updates never re-render the bottom bar.
struct TimelineScrubberLeafView: View {
    struct ScrubTrackSegments: Equatable, Sendable {
        let solidStartRatio: Double
        let solidEndRatio: Double
        let deltaStartRatio: Double
        let deltaEndRatio: Double
    }

    nonisolated static let scrubDeltaFillOpacity: Double = 0.42

    nonisolated static func scrubTrackSegments(
        originRatio: Double,
        targetRatio: Double
    ) -> ScrubTrackSegments {
        let clampedOrigin = min(1.0, max(0.0, originRatio))
        let clampedTarget = min(1.0, max(0.0, targetRatio))
        if clampedTarget >= clampedOrigin {
            return ScrubTrackSegments(
                solidStartRatio: 0.0,
                solidEndRatio: clampedOrigin,
                deltaStartRatio: clampedOrigin,
                deltaEndRatio: clampedTarget
            )
        }
        return ScrubTrackSegments(
            solidStartRatio: 0.0,
            solidEndRatio: clampedTarget,
            deltaStartRatio: clampedTarget,
            deltaEndRatio: clampedOrigin
        )
    }

    nonisolated static func barHeight(isScrubbing: Bool, isTimelineFocused: Bool) -> CGFloat {
        if isScrubbing { return 8.0 }
        return isTimelineFocused ? 6.0 : 4.5
    }

    nonisolated static func knobDiameter(isScrubbing: Bool, isTimelineFocused: Bool) -> CGFloat {
        if isScrubbing { return 18.0 }
        return isTimelineFocused ? 16.0 : 10.0
    }

    nonisolated static func showsKnobFocusHalo(isScrubbing: Bool, isTimelineFocused: Bool) -> Bool {
        isScrubbing || isTimelineFocused
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewModel: PlayerViewModel
    let scrubState: PlayerScrubState
    let engine: AetherEngine
    let duration: Double
    let isPaused: Bool
    var isTimelineFocused: Bool = true
    var showPausedSwipeHint: Bool = false

    @State private var currentTime: Double = 0
    @State private var lastTimeBucket: Int = -1
    @State private var bufferedTime: Double = 0
    @State private var lastBufferBucket: Int = -1

    var body: some View {
        let effectiveDuration = max(duration, currentTime, 1)
        let isScrubbing = viewModel.isScrubbing
        let displayTime: Double = {
            if isScrubbing {
                return scrubState.targetSeconds
            }
            if let seekOverride = viewModel.coalescedSeekPreviewTarget {
                return seekOverride
            }
            if let previewOverride = viewModel.previewPlayheadOverrideSeconds {
                return previewOverride
            }
            return currentTime
        }()
        let barHeight = Self.barHeight(isScrubbing: isScrubbing, isTimelineFocused: isTimelineFocused)
        let effectiveBuffered = viewModel.previewPlayheadOverrideSeconds.map { $0 + 480 } ?? bufferedTime
        let progressRatio = min(1.0, max(0.0, displayTime / effectiveDuration))
        let bufferRatio = min(1.0, max(0.0, effectiveBuffered / effectiveDuration))
        let originRatio = min(1.0, max(0.0, scrubState.originSeconds / effectiveDuration))
        let segments = Self.scrubTrackSegments(originRatio: originRatio, targetRatio: progressRatio)
        let knobDiameter = Self.knobDiameter(isScrubbing: isScrubbing, isTimelineFocused: isTimelineFocused)
        let showsHalo = Self.showsKnobFocusHalo(isScrubbing: isScrubbing, isTimelineFocused: isTimelineFocused)

        VStack(alignment: .leading, spacing: 11) {
            GeometryReader { geo in
                let totalWidth = max(1, geo.size.width)
                let playheadX = totalWidth * CGFloat(progressRatio)
                let originX = totalWidth * CGFloat(originRatio)

                ZStack(alignment: .leading) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(LunaTheme.pureBlack.opacity(0.52))

                        Capsule()
                            .fill(LunaTheme.warmSpecular.opacity(0.18))

                        Capsule()
                            .fill(LunaTheme.warmSpecular.opacity(0.26))
                            .frame(width: totalWidth * CGFloat(bufferRatio))

                        if isScrubbing {
                            let solidW = max(0, totalWidth * CGFloat(segments.solidEndRatio - segments.solidStartRatio))
                            let deltaW = max(0, totalWidth * CGFloat(segments.deltaEndRatio - segments.deltaStartRatio))
                            let deltaX = totalWidth * CGFloat(segments.deltaStartRatio)

                            Rectangle()
                                .fill(LunaTheme.champagneLight)
                                .frame(width: solidW)

                            if deltaW > 0.5 {
                                Rectangle()
                                    .fill(LunaTheme.champagneLight.opacity(Self.scrubDeltaFillOpacity))
                                    .frame(width: deltaW)
                                    .offset(x: deltaX)
                            }
                        } else {
                            Capsule()
                                .fill(isTimelineFocused ? LunaTheme.champagneLight : LunaTheme.primaryRestingIconColor.opacity(0.86))
                                .frame(width: totalWidth * CGFloat(progressRatio))
                        }
                    }
                    .frame(height: barHeight)
                    .clipShape(Capsule())

                    if isScrubbing {
                        Capsule()
                            .fill(LunaTheme.hdrSafeTextPrimary.opacity(0.82))
                            .frame(width: 2.0, height: 12)
                            .offset(x: max(0, min(totalWidth - 2.0, originX - 1.0)))
                    }

                    if showsHalo {
                        let haloDiameter = knobDiameter + 14
                        Circle()
                            .fill(LunaTheme.cardFocusHaloColor.opacity(0.28))
                            .overlay(
                                Circle()
                                    .strokeBorder(LunaTheme.specularRimTop.opacity(0.55), lineWidth: 1.0)
                            )
                            .frame(width: haloDiameter, height: haloDiameter)
                            .offset(x: max(-7, min(totalWidth - haloDiameter + 7, playheadX - haloDiameter * 0.5)))
                    }

                    Circle()
                        .fill(showsHalo ? LunaTheme.champagneLight : LunaTheme.primaryRestingIconColor.opacity(0.85))
                        .frame(width: knobDiameter, height: knobDiameter)
                        .offset(x: max(0, min(totalWidth - knobDiameter, playheadX - knobDiameter * 0.5)))
                }
                .frame(height: barHeight)
                .overlay(alignment: .bottomLeading) {
                    if isScrubbing {
                        let bubble = ScrubPreviewBubbleView(
                            targetSeconds: displayTime,
                            originSeconds: scrubState.originSeconds,
                            previewImage: scrubState.previewImage,
                            drawsInCompositorView: engine.scrubPreviewDrawsInView && scrubState.previewImage == nil,
                            supportsCompositorView: engine.scrubPreviewDrawsInView,
                            onMountCompositorView: { compView in
                                viewModel.scrubController.attachCompositorPreviewView(compView)
                            },
                            onUnmountCompositorView: { compView in
                                viewModel.scrubController.detachCompositorPreviewView(compView)
                            }
                        )
                        let bubbleWidth = bubble.preferredWidth
                        let clampedOriginX = min(
                            max(0, playheadX - bubbleWidth / 2.0),
                            max(0, totalWidth - bubbleWidth)
                        )
                        bubble
                            .offset(x: clampedOriginX, y: -22)
                            .transition(.opacity)
                    }
                }
            }
            .frame(height: barHeight)
            .animation(LunaFocusStyle.calmEaseOut(duration: 0.16, reduceMotion: reduceMotion), value: isScrubbing)

            HStack(alignment: .center, spacing: 12) {
                Text(Self.formatSeconds(displayTime))
                    .font(LunaTheme.Font.subtitle.monospacedDigit())
                    .foregroundStyle(isScrubbing ? LunaTheme.champagneLight : LunaTheme.hdrSafeTextPrimary)
                    .lineLimit(1)
                    .layoutPriority(1)

                Spacer()

                if isScrubbing {
                    Text("Klikk for å spille herfra")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted.opacity(0.80))
                        .lineLimit(1)
                        .layoutPriority(1)
                } else if showPausedSwipeHint {
                    Text("Sveip for å spole")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.muted.opacity(0.72))
                        .lineLimit(1)
                        .layoutPriority(1)
                }

                Spacer()

                Text("−\(Self.formatSeconds(max(0, effectiveDuration - displayTime)))")
                    .font(LunaTheme.Font.subtitle.monospacedDigit())
                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.84))
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .onAppear {
            let initialTime = max(0, engine.currentTime)
            currentTime = initialTime
            lastTimeBucket = PlayerTimelinePolicy.timeBucket(initialTime)
            let initialBuf = max(0, engine.bufferedPosition)
            bufferedTime = initialBuf
            lastBufferBucket = PlayerTimelinePolicy.bufferBucket(initialBuf)
        }
        .onReceive(engine.clock.$currentTime) { t in
            let bucket = PlayerTimelinePolicy.timeBucket(t)
            if bucket != lastTimeBucket {
                lastTimeBucket = bucket
                currentTime = t
            }
        }
        .onReceive(engine.clock.$bufferedPosition) { b in
            let bucket = PlayerTimelinePolicy.bufferBucket(b)
            if bucket != lastBufferBucket {
                lastBufferBucket = bucket
                bufferedTime = b
            }
        }
    }

    static func formatSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0,
              let total = Int(exactly: seconds.rounded(.down)) else { return "--:--" }
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
