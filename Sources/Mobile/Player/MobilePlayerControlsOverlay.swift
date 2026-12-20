import SwiftUI
import LunaEngine

struct MobilePlayerControlsOverlay: View {
    let engine: LunaPlaybackEngine
    let viewModel: PlayerViewModel
    let title: String
    let subtitle: String?
    let onClose: () -> Void
    let onTogglePlayPause: () -> Void
    let onSkipBackward: () -> Void
    let onSkipForward: () -> Void
    let onOpenTracks: () -> Void

    var body: some View {
        VStack {
            topBar
            Spacer()
            centerControls
            Spacer()
            MobilePlayerScrubberView(engine: engine, viewModel: viewModel)
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
        }
        .background(
            LinearGradient(
                stops: [
                    .init(color: LunaTheme.oledBlack.opacity(0.72), location: 0.0),
                    .init(color: .clear, location: 0.30),
                    .init(color: .clear, location: 0.70),
                    .init(color: LunaTheme.oledBlack.opacity(0.80), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(LunaTheme.Font.pillIcon)
                    .foregroundStyle(LunaTheme.linenPrimary)
                    .padding(10)
                    .background(Circle().fill(LunaTheme.surfacePanel.opacity(0.82)))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(LunaTheme.Font.cardTitle)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .lineLimit(1)
                }
            }

            Spacer()

            MobileAudioRouteBadge(classification: viewModel.trackController.audioRouteClassification)

            Button(action: onOpenTracks) {
                Image(systemName: "slider.horizontal.3")
                    .font(LunaTheme.Font.pillIcon)
                    .foregroundStyle(LunaTheme.linenPrimary)
                    .padding(10)
                    .background(Circle().fill(LunaTheme.surfacePanel.opacity(0.82)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private var centerControls: some View {
        HStack(spacing: 42) {
            Button(action: onSkipBackward) {
                Image(systemName: "gobackward.10")
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
            }
            .buttonStyle(.plain)

            Button(action: onTogglePlayPause) {
                Image(systemName: viewModel.playbackPhase == .playing ? "pause.fill" : "play.fill")
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.linenPrimary)
                    .padding(20)
                    .background(Circle().fill(LunaTheme.surfacePanel.opacity(0.76)))
                    .overlay(Circle().strokeBorder(LunaTheme.champagneLight.opacity(0.4), lineWidth: 1.0))
            }
            .buttonStyle(.plain)

            Button(action: onSkipForward) {
                Image(systemName: "goforward.10")
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
            }
            .buttonStyle(.plain)
        }
    }
}
