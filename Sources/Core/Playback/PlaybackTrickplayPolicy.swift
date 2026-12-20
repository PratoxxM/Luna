import Foundation

/// Pure-Swift trickplay fallback policy for server-extracted scrub frames
/// (`GET /api/tv/v2/playback/:sessionId/scrub-frame?t=<seconds>`).
///
/// Used when `AetherEngine` local scrub previews are unavailable (VFS, Easynews,
/// or DV Profile 7 FEL `.softwareHost`), while protecting archive
/// storage from spindown.
public enum PlaybackTrickplayPolicy: Sendable {
    public static let defaultBucketSeconds: Int = 5
    public static let maxSessionCacheFrames: Int = 40
    public static let httpDebounceNanoseconds: UInt64 = 90_000_000

    public static func quantizedBucketSeconds(
        for rawSeconds: Double,
        durationSeconds: Double,
        bucketSeconds: Int = defaultBucketSeconds
    ) -> Int? {
        guard rawSeconds.isFinite, rawSeconds >= 0, bucketSeconds > 0 else {
            return nil
        }
        let clamped: Double
        if durationSeconds.isFinite, durationSeconds > 0 {
            clamped = min(rawSeconds, max(0, durationSeconds - 0.5))
        } else {
            clamped = rawSeconds
        }
        let step = Double(bucketSeconds)
        guard let bucketIndex = Int(exactly: (clamped / step).rounded(.down)) else {
            return nil
        }
        let multiplied = bucketIndex.multipliedReportingOverflow(by: bucketSeconds)
        guard !multiplied.overflow else {
            return nil
        }
        return max(0, multiplied.partialValue)
    }

    public static func shouldAttemptServerTrickplay(session: TvPlaybackSession?) -> Bool {
        guard let session,
              !session.sessionId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        let tier = (session.selectedCandidate.tier ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let source = session.selectedCandidate.source
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let forbiddenTokens = ["infinidysk", "easynews", "vfs", "remote", "archive", "usenet", "nzb"]
        if forbiddenTokens.contains(where: { source.contains($0) || tier.contains($0) }) {
            return false
        }
        let effective = tier.isEmpty ? source : tier
        return effective == "ssd" || effective == "nvme"
    }

    public static func shouldDisableTrickplayForSession(statusCode: Int, errorCode: String?) -> Bool {
        if statusCode == 403 || statusCode == 410 {
            return true
        }
        if statusCode == 404 {
            let normalized = (errorCode ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            return [
                "archive_spindown_protected",
                "vfs_scrub_disabled",
                "restricted_symlink_target",
                "scrub_source_unavailable",
                "session_not_found",
            ].contains(normalized)
        }
        return false
    }

    public static func buildScrubFramePath(sessionId: String, bucketSeconds: Int) -> String {
        let encoded = LunaCoreClient.percentEncodePathSegment(sessionId)
        return "/api/tv/v2/playback/\(encoded)/scrub-frame?t=\(max(0, bucketSeconds))"
    }
}

/// Fail-closed policy enabling `LoadOptions.generatesBackgroundScrubPreviews` on A19 Apple TV 4K
/// for fast local NVMe/SSD non-FEL hardware-decoded streams (including hardware AV1) with healthy
/// RAM headroom (protecting archive spindown, VFS, Easynews, and software-only decode).
public enum BackgroundScrubPreviewPolicy: Sendable {
    private static let forbiddenTierOrSourceTokens: [String] = [
        "archive",
        "vfs",
        "infinidysk",
        "easynews",
        "usenet",
        "nzb",
        "remote",
        "http",
    ]

    public static func isFastLocalNVMeTier(source: String?, tier: String?) -> Bool {
        let sourceLower = (source ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tierLower = (tier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for token in forbiddenTierOrSourceTokens {
            if sourceLower.contains(token) || tierLower.contains(token) {
                return false
            }
        }
        let effective = tierLower.isEmpty ? sourceLower : tierLower
        return effective == "nvme" || effective == "ssd"
    }

    public static func shouldGenerate(
        availableMemoryBytes: UInt64,
        playbackMemoryShedFloorBytes: UInt64,
        source: String?,
        tier: String?,
        supportsByteRanges: Bool?,
        preferDualLayerDolbyVision: Bool,
        dvProfile: Int?,
        dvEnhancementLayer: String?,
        requiresSoftwareVideoDecode: Bool,
        serverConfigured: Bool?
    ) -> Bool {
        guard availableMemoryBytes >= playbackMemoryShedFloorBytes else { return false }
        guard serverConfigured != false else { return false }
        guard supportsByteRanges != false else { return false }
        guard isFastLocalNVMeTier(source: source, tier: tier) else { return false }
        guard !preferDualLayerDolbyVision else { return false }

        let layerUpper = (dvEnhancementLayer ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if layerUpper == "FEL" {
            return false
        }
        if dvProfile == 7 && layerUpper != "MEL" && layerUpper != "NONE" {
            return false
        }
        guard !requiresSoftwareVideoDecode else { return false }
        return true
    }
}
