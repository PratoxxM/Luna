import SwiftUI

struct OfflineQualityRequest: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let isEpisode: Bool
    let isBatch: Bool
    let batchCount: Int
    let onConfirm: (OfflineQualityProfile) -> Void

    static func == (lhs: OfflineQualityRequest, rhs: OfflineQualityRequest) -> Bool {
        lhs.id == rhs.id
    }
}

struct OfflineQualitySheet: View {
    let request: OfflineQualityRequest
    let availableBytes: Int64?
    let allowCellular: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var selectedProfile: OfflineQualityProfile = .travel

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.title)
                        .accessibilityLabel(EpisodeTitleFormatter.spoken(request.title))
                        .font(LunaTheme.Font.sectionSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .lineLimit(2)
                    Text(request.isBatch
                         ? "Velg kvalitet for neste \(request.batchCount) usette episoder."
                         : "Velg nedlastingskvalitet for avspilling uten internett.")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                }

                VStack(spacing: 10) {
                    ForEach(OfflineQualityProfile.allCases) { profile in
                        profileRow(profile)
                    }
                }

                storageInfoRow

                if request.isBatch, let availableBytes,
                   selectedProfile.estimatedUpperBytes(isEpisode: true) * Int64(request.batchCount) > availableBytes {
                    Text("Alle får kanskje ikke plass. Episodene lastes ned i rekkefølge så langt det går.")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.terracottaAlert)
                }

                Spacer(minLength: 8)

                MobilePrimaryButton(
                    title: request.isBatch ? "Last ned \(String(localized: "episodes_count \(Int64(request.batchCount))"))" : "Start nedlasting",
                    systemImage: "arrow.down.circle.fill"
                ) {
                    let chosen = selectedProfile
                    dismiss()
                    request.onConfirm(chosen)
                }
            }
            .padding(20)
            .background(LunaTheme.surfacePanel)
            .navigationTitle("Nedlastingskvalitet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Avbryt") { dismiss() }
                        .foregroundStyle(LunaTheme.sandMuted)
                }
            }
        }
    }

    private func profileRow(_ profile: OfflineQualityProfile) -> some View {
        let isSelected = selectedProfile == profile
        return Button {
            selectedProfile = profile
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(LunaTheme.Font.listRowIcon)
                    .foregroundStyle(isSelected ? LunaTheme.champagneLight : LunaTheme.sandMuted)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(profile.displayTitle)
                            .font(LunaTheme.Font.subtitle)
                            .foregroundStyle(LunaTheme.linenPrimary)
                        MobileChipBadge(text: profile.compactLabel, highlighted: isSelected)
                    }
                    Text(profile.detailSubtitle)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                    Text(profile.estimatedSizeRangeLabel(isEpisode: request.isEpisode))
                        .font(LunaTheme.Font.badge)
                        .foregroundStyle(LunaTheme.champagneLight.opacity(0.9))
                }
                Spacer()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LunaTheme.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isSelected ? LunaTheme.champagneLight.opacity(0.55) : LunaTheme.warmSpecular.opacity(0.10),
                        lineWidth: isSelected ? 1.2 : 0.8
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var storageInfoRow: some View {
        HStack(spacing: 12) {
            Image(systemName: allowCellular ? "antenna.radiowaves.left.and.right" : "wifi")
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(LunaTheme.sandMuted)
            Text(allowCellular ? "Wi-Fi og mobildata tillatt" : "Kun Wi-Fi")
                .font(LunaTheme.Font.caption)
                .foregroundStyle(LunaTheme.sandMuted)
            Spacer()
            if let availableBytes, let formatted = LunaByteFormatter.formatBinarySize(bytes: availableBytes, gbDecimals: 1) {
                Text("\(formatted) ledig")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.linenPrimary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LunaTheme.surfaceCard.opacity(0.75))
        )
    }
}
