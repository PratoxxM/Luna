import SwiftUI

/// Non-focusable compact storage capacity summary card (`NVMe SSD` + `Arkiv HDD`)
/// displaying cached NAS usage numbers without triggering HDD wakeups.
struct LibraryStorageCapacityCard: View {
    let storage: TvLibraryStorageSummary

    private static let trackWidth: CGFloat = 172

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        if storage.nvme != nil || storage.archive != nil {
            VStack(alignment: .trailing, spacing: 8) {
                if let nvme = storage.nvme {
                    tierRow(
                        label: "NVMe SSD:",
                        usage: nvme,
                        labelColor: LunaTheme.linen,
                        fillColor: LunaTheme.amber
                    )
                }

                if let archive = storage.archive {
                    tierRow(
                        label: "Arkiv HDD:",
                        usage: archive,
                        labelColor: LunaTheme.muted,
                        fillColor: LunaTheme.muted.opacity(0.85)
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(shape.fill(LunaTheme.surface.opacity(0.92)))
            .overlay(
                shape
                    .strokeBorder(LunaTheme.warmBorder, lineWidth: 1.0)
                    .allowsHitTesting(false)
            )
            .allowsHitTesting(false)
        }
    }

    private func tierRow(
        label: String,
        usage: TvStorageTierUsage,
        labelColor: Color,
        fillColor: Color
    ) -> some View {
        HStack(spacing: 14) {
            Text("\(label) \(usage.formattedCapacityRange)")
                .font(LunaTheme.Font.badge.monospacedDigit())
                .foregroundStyle(labelColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LunaTheme.warmBorder)
                Capsule()
                    .fill(fillColor)
                    .frame(width: Self.trackWidth * CGFloat(usage.clampedUsedFraction))
            }
            .frame(width: Self.trackWidth, height: 8)
        }
    }
}
