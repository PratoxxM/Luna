import Foundation

/// Unified decimal (`1000^n`) and binary (`1024^n`) byte formatting helpers preserving
/// exact NAS storage vs release/deletion unit conventions across LunaCore and Luna.
public enum LunaByteFormatter: Sendable {
    public static func formatBinarySize(
        bytes: Int64,
        gbDecimals: Int,
        zeroLabel: String? = nil
    ) -> String? {
        guard bytes > 0 else { return zeroLabel }
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return LunaCopy.formatGigabytes(gb, decimals: gbDecimals)
        }
        let mb = max(1, Int((Double(bytes) / 1_048_576.0).rounded()))
        return "\(mb) MB"
    }

    /// Formats binary GB cleanly without trailing `,0` decimals on whole numbers (`50 GB` vs `14,2 GB`).
    public static func formatBinaryCleanSize(
        bytes: Int64,
        zeroLabel: String = "0 GB"
    ) -> String {
        guard bytes > 0 else { return zeroLabel }
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            let roundedTenths = (gb * 10.0).rounded() / 10.0
            if abs(roundedTenths - roundedTenths.rounded()) < 0.05 {
                return "\(Int(roundedTenths.rounded())) GB"
            }
            return LunaCopy.formatGigabytes(roundedTenths, decimals: 1)
        }
        let mb = max(1, Int((Double(bytes) / 1_048_576.0).rounded()))
        return "\(mb) MB"
    }

    public static func formatBinaryMegabytes(bytes: Int64, decimals: Int = 1) -> String {
        guard bytes > 0 else { return "0 MB" }
        let mb = Double(bytes) / 1_048_576.0
        return LunaCopy.formatMegabytes(mb, decimals: decimals)
    }

    public static func formatBinaryMebibytes(bytes: Int64, decimals: Int = 1) -> String {
        guard bytes > 0 else { return "0 MiB" }
        let mib = Double(bytes) / 1_048_576.0
        return "\(LunaCopy.formatDecimal(mib, decimals: decimals)) MiB"
    }

    public static func formatDecimalCompactSize(bytes: Int64) -> String? {
        guard bytes > 0 else { return nil }
        let gb = Double(bytes) / 1_000_000_000.0
        if gb >= 1000.0 {
            return "\(LunaCopy.formatDecimal(gb / 1000.0, decimals: 1)) TB"
        }
        if gb >= 10.0 {
            return "\(Int(gb.rounded())) GB"
        }
        if gb >= 1.0 {
            return LunaCopy.formatGigabytes(gb, decimals: 1)
        }
        let mb = Double(bytes) / 1_000_000.0
        return "\(max(1, Int(mb.rounded()))) MB"
    }

    public static func formatDecimalCapacityRange(usedBytes: Int64, totalBytes: Int64) -> String {
        guard totalBytes > 0 else { return "–" }
        if totalBytes >= 1_000_000_000_000 {
            let usedTB = Double(max(0, usedBytes)) / 1_000_000_000_000.0
            let totalTB = Double(totalBytes) / 1_000_000_000_000.0
            let usedStr = LunaCopy.formatDecimal(usedTB, decimals: 1)
            let totalStr = totalTB >= 10.0 && abs(totalTB - totalTB.rounded()) < 0.05
                ? String(Int(totalTB.rounded()))
                : LunaCopy.formatDecimal(totalTB, decimals: 1)
            return "\(usedStr) / \(totalStr) TB"
        }
        let usedGB = Int((Double(max(0, usedBytes)) / 1_000_000_000.0).rounded())
        let totalGB = max(1, Int((Double(totalBytes) / 1_000_000_000.0).rounded()))
        return "\(usedGB) / \(totalGB) GB"
    }

    public static func formatDecimalCapacityWithFreeSpace(
        usedBytes: Int64,
        totalBytes: Int64,
        freeBytes: Int64
    ) -> String {
        guard totalBytes > 0 else { return "–" }
        let range: String
        if totalBytes >= 1_000_000_000_000 {
            let usedTB = Double(max(0, usedBytes)) / 1_000_000_000_000.0
            let totalTB = Double(totalBytes) / 1_000_000_000_000.0
            range = "\(LunaCopy.formatDecimal(usedTB, decimals: 1)) / \(LunaCopy.formatDecimal(totalTB, decimals: 1)) TB"
        } else {
            let usedGB = Int((Double(max(0, usedBytes)) / 1_000_000_000.0).rounded())
            let totalGB = max(1, Int((Double(totalBytes) / 1_000_000_000.0).rounded()))
            range = "\(usedGB) / \(totalGB) GB"
        }
        let resolvedFree = freeBytes > 0 ? freeBytes : max(0, totalBytes - usedBytes)
        if let freeLabel = formatDecimalCompactSize(bytes: resolvedFree) {
            return "\(range)\u{00A0}· \(freeLabel) ledig"
        }
        return range
    }
}
