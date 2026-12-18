import SwiftUI

/// Non-focusable NAS storage capacity summary rows (`NVMe SSD` + `Arkiv HDD`)
/// displaying cached usage numbers without triggering archive HDD disk wakeups.
struct SettingsStorageCapacityCard: View {
    nonisolated static let nvmeBarColor: Color = LunaTheme.champagneLight
    nonisolated static let archiveBarColor: Color = LunaTheme.sandMuted

    let storage: TvLibraryStorageSummary

    private static let trackWidth: CGFloat = 260

    var body: some View {
        if storage.nvme != nil || storage.archive != nil {
            VStack(spacing: 0) {
                if let nvme = storage.nvme {
                    tierRow(
                        label: "NVMe SSD",
                        usage: nvme,
                        labelColor: LunaTheme.linenPrimary,
                        fillColor: Self.nvmeBarColor
                    )
                }

                if storage.nvme != nil && storage.archive != nil {
                    LunaListDivider()
                }

                if let archive = storage.archive {
                    tierRow(
                        label: "Arkiv HDD",
                        usage: archive,
                        labelColor: LunaTheme.sandMuted,
                        fillColor: Self.archiveBarColor
                    )
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func tierRow(
        label: String,
        usage: TvStorageTierUsage,
        labelColor: Color,
        fillColor: Color
    ) -> some View {
        HStack(spacing: 18) {
            Text(label)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(labelColor)
                .lineLimit(1)

            Spacer(minLength: 16)

            Text(usage.formattedCapacityRange)
                .font(LunaTheme.Font.subtitle.monospacedDigit())
                .foregroundStyle(LunaTheme.sandMuted)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LunaTheme.linenPrimary.opacity(0.08))
                Capsule()
                    .fill(fillColor)
                    .frame(width: Self.trackWidth * CGFloat(usage.clampedUsedFraction))
            }
            .frame(width: Self.trackWidth, height: 8)
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, 14)
        .frame(minHeight: 60)
    }
}
