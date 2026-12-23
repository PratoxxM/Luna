import SwiftUI
import LunaEngine

/// Leaf clock subscriber updating scrub slider progress without re-rendering the player shell.
struct MobilePlayerScrubberView: View {
    let engine: LunaPlaybackEngine
    let viewModel: PlayerViewModel
    var onScrubbingChanged: (Bool) -> Void = { _ in }

    @State private var currentTime: Double = 0
    @State private var dragValue: Double? = nil

    private var duration: Double {
        max(1, viewModel.effectiveDurationSeconds)
    }

    private var displayedTime: Double {
        min(duration, max(0, dragValue ?? currentTime))
    }

    var body: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { displayedTime },
                    set: { dragValue = $0 }
                ),
                in: 0...duration,
                onEditingChanged: { editing in
                    onScrubbingChanged(editing)
                    if !editing, let target = dragValue {
                        dragValue = nil
                        viewModel.seekToPosition(target, exact: true)
                    }
                }
            )
            .tint(LunaTheme.champagneLight)

            HStack {
                Text(formatClock(displayedTime))
                    .font(LunaTheme.Font.roundedTimeBadge)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                Spacer()
                Text("-\(formatClock(max(0, duration - displayedTime)))")
                    .font(LunaTheme.Font.roundedTimeBadge)
                    .foregroundStyle(LunaTheme.sandMuted)
            }
        }
        .onReceive(engine.clock.currentTimePublisher) { time in
            if dragValue == nil {
                currentTime = max(0, time)
            }
        }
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
