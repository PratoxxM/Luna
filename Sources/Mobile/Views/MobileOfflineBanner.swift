import SwiftUI

struct MobileOfflineBanner: View {
    let pendingSyncCount: Int
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "airplane")
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(LunaTheme.champagneLight)

            VStack(alignment: .leading, spacing: 2) {
                Text("Frakoblet modus")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)
                Text(subtitleText)
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button(action: onRetry) {
                Text("Prøv igjen")
                    .font(LunaTheme.Font.compactPillLabel)
                    .foregroundStyle(LunaTheme.champagneLight)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(LunaTheme.champagneLight.opacity(0.14)))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LunaTheme.surfacePanel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(LunaTheme.champagneLight.opacity(0.28), lineWidth: 0.8)
        )
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var subtitleText: String {
        if pendingSyncCount > 0 {
            return "Viser nedlastede titler · \(pendingSyncCount) venter på synk"
        }
        return "Ingen kontakt med LunaCore · Nedlastinger fungerer"
    }
}
