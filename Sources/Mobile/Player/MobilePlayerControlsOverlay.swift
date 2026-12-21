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
    let isAspectFill: Bool
    let isLandscapeLocked: Bool
    let onClose: () -> Void
    let onTogglePlayPause: () -> Void
    let onSkipBackward: () -> Void
    let onSkipForward: () -> Void
    let onStartPiP: () -> Void
    let onToggleAspectFill: () -> Void
    let onToggleLandscapeLock: () -> Void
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
            .allowsHitTesting(false)
        )
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            circleIconButton(systemImage: "xmark", action: onClose)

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

            Spacer(minLength: 8)

            if let sleepTimerBadgeText {
                MobileSleepTimerBadge(text: sleepTimerBadgeText)
            }

            MobileAudioRouteBadge(classification: viewModel.trackController.audioRouteClassification)

            if isPictureInPicturePossible {
                circleIconButton(systemImage: "pip.enter", action: onStartPiP)
            }

            circleIconButton(
                systemImage: isAspectFill
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right",
                highlighted: isAspectFill,
                action: onToggleAspectFill
            )

            circleIconButton(
                systemImage: isLandscapeLocked ? "lock.rotation" : "rectangle.landscape.rotate",
                highlighted: isLandscapeLocked,
                action: onToggleLandscapeLock
            )

            circleIconButton(systemImage: "slider.horizontal.3", action: onOpenTracks)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private func circleIconButton(
        systemImage: String,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(highlighted ? LunaTheme.champagneLight : LunaTheme.linenPrimary)
                .padding(10)
                .background(
                    Circle().fill(
                        highlighted
                            ? LunaTheme.emphasizedSelectedPillFill
                            : LunaTheme.surfacePanel.opacity(0.82)
                    )
                )
                .overlay(
                    Circle().strokeBorder(
                        highlighted ? LunaTheme.champagneLight.opacity(0.55) : .clear,
                        lineWidth: 0.9
                    )
                )
        }
        .buttonStyle(.plain)
    }

    private var centerControls: some View {
        HStack(spacing: 42) {
            Button(action: onSkipBackward) {
                Image(systemName: MobileSkipSymbol.backward(for: skipStep))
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
                Image(systemName: MobileSkipSymbol.forward(for: skipStep))
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
            }
            .buttonStyle(.plain)
        }
    }
}
