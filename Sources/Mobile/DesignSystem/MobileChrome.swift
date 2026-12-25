import SwiftUI

struct MobileAmbientBackground: View {
    var body: some View {
        ZStack {
            LunaTokens.Surface.canvas
            RadialGradient(
                colors: [
                    LunaTokens.Room.cinemaLamp.opacity(0.11),
                    LunaTokens.Room.cinemaTint.opacity(0.08),
                    .clear,
                ],
                center: .top,
                startRadius: 20,
                endRadius: 520
            )
        }
        .ignoresSafeArea()
    }
}

struct MobileBrandMark: View {
    var body: some View {
        HStack(spacing: 8) {
            LunaCrescentShape()
                .fill(LunaTheme.champagneLight)
                .frame(width: 20, height: 20)
            Text("Luna")
                .font(LunaTheme.Font.brandSerif)
                .foregroundStyle(LunaTheme.linenPrimary)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Keeps text, settings and lists at a comfortable line length on iPad.
    func mobileReadableWidth(_ width: CGFloat = 720, alignment: Alignment = .center) -> some View {
        frame(maxWidth: width, alignment: alignment)
            .frame(maxWidth: .infinity, alignment: alignment)
    }
}

struct MobileAudioRouteBadge: View {
    let classification: AudioRouteClassification

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName)
                .font(LunaTheme.Font.badge)
            Text(classification.shortBadgeLabel)
                .font(LunaTheme.Font.badge)
                .lineLimit(1)
        }
        .foregroundStyle(classification.effectiveBinauralEnabled ? LunaTheme.champagneLight : LunaTheme.sandMuted)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(LunaTheme.surfacePanel.opacity(0.88))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    classification.effectiveBinauralEnabled
                        ? LunaTheme.champagneLight.opacity(0.45)
                        : LunaTheme.warmSpecular.opacity(0.14),
                    lineWidth: 0.8
                )
        )
    }

    private var iconName: String {
        if classification.isSonosAce || classification.isHeadphoneOutput {
            return classification.effectiveBinauralEnabled ? "waveform.and.person.filled" : "headphones"
        }
        switch classification.primaryOutput?.portKind {
        case .airPlay: return "airplayaudio"
        case .hdmi: return "tv"
        default: return "speaker.wave.2"
        }
    }
}

struct MobileChipBadge: View {
    let text: String
    var highlighted: Bool = false

    var body: some View {
        Text(text)
            .font(LunaTheme.Font.badge)
            .foregroundStyle(highlighted ? LunaTheme.champagneLight : LunaTheme.sandMuted)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(highlighted ? LunaTheme.champagneLight.opacity(0.14) : LunaTheme.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        highlighted ? LunaTheme.champagneLight.opacity(0.35) : LunaTheme.warmSpecular.opacity(0.10),
                        lineWidth: 0.7
                    )
            )
    }
}

struct MobileFilterPill: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(LunaTheme.Font.compactPillLabel)
                .foregroundStyle(isSelected ? LunaTheme.linenPrimary : LunaTheme.sandMuted)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? LunaTheme.emphasizedSelectedPillFill : LunaTheme.surfacePanel)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            isSelected ? LunaTheme.champagneLight.opacity(0.55) : LunaTheme.warmSpecular.opacity(0.10),
                            lineWidth: 0.9
                        )
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct MobilePrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(LunaTheme.Font.primaryPlayIcon)
                }
                Text(title)
                    .font(LunaTheme.Font.primaryPlayLabel)
                    .accessibilityLabel(EpisodeTitleFormatter.spoken(title))
            }
            .foregroundStyle(LunaTokens.Text.onAccent)
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [LunaTheme.champagneLight, LunaTheme.champagneDeep],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

struct MobileSecondaryButton: View {
    let title: String
    var systemImage: String? = nil
    var isDestructive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(LunaTheme.Font.pillIcon)
                }
                Text(title)
                    .font(LunaTheme.Font.pillLabel)
            }
            .foregroundStyle(isDestructive ? LunaTheme.terracottaAlert : LunaTheme.linenPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LunaTheme.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isDestructive ? LunaTheme.terracottaAlert.opacity(0.35) : LunaTheme.warmSpecular.opacity(0.12),
                        lineWidth: 0.8
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

/// Icon over label. Tiles share the row equally, so the row stays on one line on every width.
struct MobileActionTile: View {
    let title: String
    let systemImage: String
    var isActive: Bool = false
    var isDestructive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(LunaTheme.Font.listRowIcon)
                    .frame(height: 22)
                Text(title)
                    .font(LunaTheme.Font.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LunaTheme.surfaceCard)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var tint: Color {
        if isDestructive { return LunaTheme.terracottaAlert }
        return isActive ? LunaTheme.champagneLight : LunaTheme.linenPrimary
    }
}

struct MobileStateView: View {
    let title: String
    var message: String? = nil
    var systemImage: String = "film"
    var retryTitle: String? = nil
    var onRetry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(LunaTheme.Font.largeStatusIcon)
                .foregroundStyle(LunaTheme.champagneLight.opacity(0.85))
            Text(title)
                .font(LunaTheme.Font.sectionSerif)
                .foregroundStyle(LunaTheme.linenPrimary)
                .multilineTextAlignment(.center)
            if let message, !message.isEmpty {
                Text(message)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.sandMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            if let retryTitle, let onRetry {
                MobileSecondaryButton(title: retryTitle, systemImage: "arrow.clockwise", action: onRetry)
                    .padding(.top, 4)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MobileLoadingView: View {
    var message: String = "Laster…"

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(LunaTheme.champagneLight)
            Text(message)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.sandMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
