import SwiftUI

/// Shared sort dropdown trigger button used across Catalog, Library & Person filter bars.
struct LunaFilterSortTriggerButton: View {
    nonisolated static let trailingIconName: String = "chevron.down"

    let label: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(LunaTheme.Font.pillIcon)
                Text(label)
                    .font(LunaTheme.Font.compactPillLabel)
                    .lineLimit(1)
                Image(systemName: Self.trailingIconName)
                    .font(LunaTheme.Font.pillIcon)
            }
        }
        .buttonStyle(LunaFilterPillButtonStyle(isSelected: isActive))
        .focusEffectDisabled(true)
    }
}

/// Shared `Skjul sette` toggle pill used across Catalog & Library filter bars.
struct LunaFilterHideWatchedButton: View {
    nonisolated static func iconName(isActive: Bool) -> String {
        isActive ? "eye.slash.fill" : "eye.slash"
    }

    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: Self.iconName(isActive: isActive))
                    .font(LunaTheme.Font.pillIcon)
                Text(LunaCopy.libraryHideWatchedLabel)
                    .font(LunaTheme.Font.compactPillLabel)
                    .lineLimit(1)
            }
        }
        .buttonStyle(LunaFilterPillButtonStyle(isSelected: isActive))
        .focusEffectDisabled(true)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }
}

/// Shared right-aligned monospaced result count label inside filter bars.
struct LunaFilterResultCountLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(LunaTheme.Font.caption.monospacedDigit())
            .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, 6)
    }
}

/// Shared bottom scrim protecting card progress capsules over bright artwork.
struct LunaCardProgressScrim: View {
    var startLocation: Double = 0.76
    var bottomOpacity: Double = 0.72

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: startLocation),
                .init(color: LunaTheme.espressoBase.opacity(bottomOpacity), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
