import SwiftUI

/// Failed playback start on iPhone and iPad.
struct MobilePlaybackFailureView: View {
    let message: String
    let kind: PlaybackFailureKind
    let onRetry: () -> Void
    let onClose: () -> Void

    var body: some View {
        if let title = kind.title {
            VStack(spacing: 0) {
                MobileStateView(
                    title: title,
                    message: message,
                    systemImage: "clock.arrow.circlepath",
                    retryTitle: "Prøv igjen",
                    onRetry: onRetry
                )
                Button("Lukk", action: onClose)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.sandMuted)
                    .padding(.bottom, 24)
            }
        } else {
            MobileStateView(
                title: "Kunne ikke spille av",
                message: message,
                systemImage: "exclamationmark.triangle",
                retryTitle: "Lukk",
                onRetry: onClose
            )
        }
    }
}
