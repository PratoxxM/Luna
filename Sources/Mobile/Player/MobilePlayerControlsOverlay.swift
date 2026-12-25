import SwiftUI
import LunaEngine

struct MobilePlayerControlsOverlay: View {
    let engine: LunaPlaybackEngine
    let viewModel: PlayerViewModel
    let title: String
    let subtitle: String?
    let skipStep: SkipStepPreset
    let sleepTimerBadgeText: String?
    let isPictureInPicturePossible: Bool
    let onClose: () -> Void
    let onTogglePlayPause: () -> Void
    let onSkipBackward: () -> Void
    let onSkipForward: () -> Void
    let onStartPiP: () -> Void
    /// Nil hides the button: there is no TV to send to.
    let onOpenHandoff: (() -> Void)?
    let onScrubbingChanged: (Bool) -> Void
    let onOpenTracks: () -> Void

    var body: some View {
        VStack {
            topBar
            Spacer()
            centerControls
            Spacer()
            VStack(alignment: .leading, spacing: 8) {
                titleBlock
                MobilePlayerScrubberView(engine: engine, viewModel: viewModel, onScrubbingChanged: onScrubbingChanged)
            }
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
            .allowsHitTesting(false)
        )
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            circleIconButton(systemImage: "xmark", label: "Lukk spilleren", action: onClose)

            Spacer(minLength: 8)

            if let sleepTimerBadgeText {
                MobileSleepTimerBadge(text: sleepTimerBadgeText)
            }

            if let onOpenHandoff {
                circleIconButton(systemImage: "appletv", label: "Fortsett på TV", action: onOpenHandoff)
            }

            if isPictureInPicturePossible {
                circleIconButton(systemImage: "pip.enter", label: "Bilde i bilde", action: onStartPiP)
            }

            circleIconButton(systemImage: "slider.horizontal.3", label: "Lyd, tekst og visning", action: onOpenTracks)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    /// Above the timeline, where the whole width is free for long episode names.
    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(LunaTheme.Font.cardTitle)
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .accessibilityLabel(EpisodeTitleFormatter.spoken(subtitle))
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary.opacity(0.78))
                    .lineLimit(1)
            }
        }
        .allowsHitTesting(false)
    }

    private func circleIconButton(
        systemImage: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(LunaTheme.linenPrimary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(LunaTheme.surfacePanel.opacity(0.82)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var centerControls: some View {
        HStack(spacing: 42) {
            Button(action: onSkipBackward) {
                Image(systemName: MobileSkipSymbol.backward(for: skipStep))
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Spol bakover")

            Button(action: onTogglePlayPause) {
                Image(systemName: viewModel.playbackPhase == .playing ? "pause.fill" : "play.fill")
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.linenPrimary)
                    .padding(20)
                    .background(Circle().fill(LunaTheme.surfacePanel.opacity(0.76)))
                    .overlay(Circle().strokeBorder(LunaTheme.champagneLight.opacity(0.4), lineWidth: 1.0))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.playbackPhase == .playing ? "Pause" : "Spill")

            Button(action: onSkipForward) {
                Image(systemName: MobileSkipSymbol.forward(for: skipStep))
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Spol fremover")
        }
    }
}
