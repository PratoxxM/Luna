import SwiftUI

/// Failed playback on iPhone and iPad. `onRetry == nil` leaves only «Lukk», for failures that a new
/// attempt cannot fix.
struct MobilePlaybackFailureView: View {
    let message: String
    let kind: PlaybackFailureKind
    let onRetry: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            MobileStateView(
                title: kind.title ?? "Kunne ikke spille av",
                message: message,
                systemImage: kind == .generic ? "exclamationmark.triangle" : "clock.arrow.circlepath",
                retryTitle: "Prøv igjen",
                onRetry: onRetry
            )
            Button("Lukk", action: onClose)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(onRetry == nil ? LunaTheme.linenPrimary : LunaTheme.sandMuted)
                .frame(minWidth: 88, minHeight: 44)
                .contentShape(Rectangle())
                .padding(.bottom, 16)
        }
    }
}
