import SwiftUI
import LunaEngine

/// Leaf clock subscriber drawing the timeline without re-rendering the player shell.
/// Dragging moves relative to the current position, so a stray tap never seeks.
struct MobilePlayerScrubberView: View {
    let engine: LunaPlaybackEngine
    let viewModel: PlayerViewModel
    var onScrubbingChanged: (Bool) -> Void = { _ in }

    @State private var currentTime: Double = 0
    @State private var dragValue: Double? = nil
    @State private var dragOrigin: Double = 0
    /// Resets even when the system cancels the gesture, unlike `onEnded`.
    @GestureState private var isDragging = false

    private var duration: Double {
        max(1, viewModel.effectiveDurationSeconds)
    }

    private var displayedTime: Double {
        min(duration, max(0, dragValue ?? currentTime))
    }

    var body: some View {
        VStack(spacing: 6) {
            timeline

            HStack {
                Text(formatClock(displayedTime))
                    .font(LunaTheme.Font.roundedTimeBadge)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                Spacer()
                Text("−\(formatClock(max(0, duration - displayedTime)))")
                    .font(LunaTheme.Font.roundedTimeBadge)
                    .foregroundStyle(LunaTheme.sandMuted)
            }
        }
        .onReceive(engine.clock.currentTimePublisher) { time in
            if dragValue == nil {
                currentTime = max(0, time)
            }
        }
        .onChange(of: isDragging) { _, dragging in
            onScrubbingChanged(dragging)
            if !dragging, let target = dragValue {
                seek(to: target)
                dragValue = nil
            }
        }
    }

    private var timeline: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(LunaTheme.hdrSafeTextPrimary.opacity(0.24))
                Capsule()
                    .fill(LunaTheme.champagneLight)
                    .frame(width: geo.size.width * CGFloat(displayedTime / duration))
            }
            .frame(height: isDragging ? 10 : 5)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .updating($isDragging) { _, state, _ in state = true }
                    .onChanged { value in
                        if dragValue == nil { dragOrigin = currentTime }
                        let delta = Double(value.translation.width / max(1, geo.size.width)) * duration
                        dragValue = min(duration, max(0, dragOrigin + delta))
                    }
            )
        }
        .frame(height: 30)
        .animation(.easeOut(duration: 0.15), value: isDragging)
        .accessibilityElement()
        .accessibilityLabel("Tidslinje")
        .accessibilityValue(formatClock(displayedTime))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: seek(to: displayedTime + 15)
            case .decrement: seek(to: displayedTime - 15)
            @unknown default: break
            }
        }
    }

    private func seek(to seconds: Double) {
        let target = min(duration, max(0, seconds))
        currentTime = target
        viewModel.seekToPosition(target, exact: true)
    }

    private func formatClock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
