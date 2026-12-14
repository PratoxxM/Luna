import Foundation

/// Shared classifier identifying bitmap-based subtitle codecs (PGS, DVD/VobSub, DVB).
public enum SubtitleCodecClassifier: Sendable {
    public static func isBitmap(_ codec: String?) -> Bool {
        let lower = (codec ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return lower.contains("pgs")
            || lower.contains("dvd")
            || lower.contains("vobsub")
            || lower.contains("dvb")
    }
}
