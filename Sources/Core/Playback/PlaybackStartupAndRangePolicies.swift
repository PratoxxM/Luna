import Foundation

/// Platform-independent cold-start open/probe timeout and single-retry recovery policy
/// for heavy 4K remuxes (e.g. Dolby Vision Profile 7 FEL) and cold HDD/archive/VFS sources.
public enum ColdStartLoadPolicy: Sendable {
    public struct SourceOpenTimeouts: Equatable, Sendable {
        public let firstByteTimeoutSeconds: TimeInterval
        public let sizeProbeTimeoutSeconds: TimeInterval

        public init(firstByteTimeoutSeconds: TimeInterval, sizeProbeTimeoutSeconds: TimeInterval) {
            self.firstByteTimeoutSeconds = firstByteTimeoutSeconds
            self.sizeProbeTimeoutSeconds = sizeProbeTimeoutSeconds
        }
    }

    public static let maxAutomaticRetries: Int = 1
    public static let defaultRetryBackoffNanoseconds: UInt64 = 400_000_000

    private static let fastLocalFirstByteTimeoutSeconds: TimeInterval = 15
    private static let fastLocalSizeProbeTimeoutSeconds: TimeInterval = 25
    private static let coldArchiveFirstByteTimeoutSeconds: TimeInterval = 28
    private static let coldArchiveSizeProbeTimeoutSeconds: TimeInterval = 45

    private static let fastLocalAttempt1TimeoutSeconds: TimeInterval = 22
    private static let fastLocalAttempt2TimeoutSeconds: TimeInterval = 30
    private static let coldHeavyAttempt1TimeoutSeconds: TimeInterval = 35
    private static let coldHeavyAttempt2TimeoutSeconds: TimeInterval = 45

    public static func sourceOpenTimeouts(isFastLocalTier: Bool) -> SourceOpenTimeouts {
        if isFastLocalTier {
            return SourceOpenTimeouts(
                firstByteTimeoutSeconds: fastLocalFirstByteTimeoutSeconds,
                sizeProbeTimeoutSeconds: fastLocalSizeProbeTimeoutSeconds
            )
        }
        return SourceOpenTimeouts(
            firstByteTimeoutSeconds: coldArchiveFirstByteTimeoutSeconds,
            sizeProbeTimeoutSeconds: coldArchiveSizeProbeTimeoutSeconds
        )
    }

    public static func loadTimeoutSeconds(
        attempt: Int,
        isFastLocalTier: Bool,
        isHeavyDualLayer: Bool
    ) -> TimeInterval {
        let useExtendedBudget = !isFastLocalTier || isHeavyDualLayer
        if attempt <= 0 {
            return useExtendedBudget ? coldHeavyAttempt1TimeoutSeconds : fastLocalAttempt1TimeoutSeconds
        }
        return useExtendedBudget ? coldHeavyAttempt2TimeoutSeconds : fastLocalAttempt2TimeoutSeconds
    }

    public static func loadTimeoutNanoseconds(
        attempt: Int,
        isFastLocalTier: Bool,
        isHeavyDualLayer: Bool
    ) -> UInt64 {
        let seconds = loadTimeoutSeconds(
            attempt: attempt,
            isFastLocalTier: isFastLocalTier,
            isHeavyDualLayer: isHeavyDualLayer
        )
        return UInt64((seconds * 1_000_000_000).rounded())
    }

    private static let retryableNetworkCodes: Set<Int> = [
        -1001, // NSURLErrorTimedOut
        -1004, // NSURLErrorCannotConnectToHost
        -1005, // NSURLErrorNetworkConnectionLost
        -1011, // NSURLErrorBadServerResponse
        408,
        502,
        503,
        504,
    ]

    private static let nonRetryableHTTPStatuses: Set<Int> = [
        401, 403, 404, 410,
    ]

    public static func isRetryableColdStartFailure(
        didTimeOut: Bool,
        category: PlaybackErrorCategory,
        underlyingCode: Int?,
        isCancellation: Bool
    ) -> Bool {
        guard !isCancellation else { return false }
        if didTimeOut {
            return true
        }
        if let code = underlyingCode, nonRetryableHTTPStatuses.contains(code) {
            return false
        }
        switch category {
        case .sourceOpenFailed, .vodSourceFailed, .noPlayableTrackWithinBudget, .sourceRateLimited:
            return true
        case .sourceCertificateRejected, .sourceFabricatesRanges,
             .audioBridgeProducedNoOutput, .storageExhausted,
             .dolbyVisionRequiresHardware, .sourceRefused:
            return false
        case .unknown:
            if let code = underlyingCode {
                return retryableNetworkCodes.contains(code)
            }
            return false
        }
    }
}

public enum VideoOutputRangeKind: String, Equatable, Sendable {
    case sdr
    case hdr10
    case hdr10Plus
    case hlg
    case dolbyVision
}

public enum VideoOutputRangeState: Equatable, Sendable {
    case confirmed(VideoOutputRangeKind)
    case unconfirmedSent(VideoOutputRangeKind)

    fileprivate var rangeKind: VideoOutputRangeKind {
        switch self {
        case .confirmed(let kind), .unconfirmedSent(let kind):
            return kind
        }
    }

    fileprivate var isConfirmed: Bool {
        if case .confirmed = self { return true }
        return false
    }
}

public enum VideoConversionKind: Equatable, Sendable {
    case none
    case profile7ToProfile81
}

public enum VideoFELFoldKind: Equatable, Sendable {
    case none
    case active
    case paused
    case off
    case notApplicable
    case failed
    case notBuilt
}

public enum VideoRouteKind: String, Equatable, Sendable {
    case none
    case loopback
    case remoteBypass
    case software
    case audio
}

/// Pure, Linux-testable formatter distinguishing source Dolby Vision/HDR metadata (e.g. `DV P7 FEL`)
/// from the actual HDMI output driven by AetherEngine's `$dynamicRangeState`, `$dolbyVisionConversion`,
/// and `$dolbyVisionFoldState`.
public enum VideoDynamicRangeFormatter: Sendable {
    public struct Snapshot: Equatable, Sendable {
        public let sourceDVProfile: Int?
        public let sourceDVEnhancementLayer: String?
        public let sourceVideoRangeType: String?
        public let sourceVideoHeight: Int32
        public let conversion: VideoConversionKind
        public let foldState: VideoFELFoldKind
        public let route: VideoRouteKind
        public let dynamicRangeState: VideoOutputRangeState

        public init(
            sourceDVProfile: Int?,
            sourceDVEnhancementLayer: String? = nil,
            sourceVideoRangeType: String? = nil,
            sourceVideoHeight: Int32 = 2160,
            conversion: VideoConversionKind = .none,
            foldState: VideoFELFoldKind = .none,
            route: VideoRouteKind = .loopback,
            dynamicRangeState: VideoOutputRangeState
        ) {
            self.sourceDVProfile = sourceDVProfile
            self.sourceDVEnhancementLayer = sourceDVEnhancementLayer
            self.sourceVideoRangeType = sourceVideoRangeType
            self.sourceVideoHeight = sourceVideoHeight
            self.conversion = conversion
            self.foldState = foldState
            self.route = route
            self.dynamicRangeState = dynamicRangeState
        }
    }

    public static func sourceProfileBadge(for snapshot: Snapshot) -> String {
        if let profile = snapshot.sourceDVProfile {
            return formattedSourceDVProfile(
                profile: profile,
                enhancementLayer: snapshot.sourceDVEnhancementLayer,
                conversion: snapshot.conversion,
                foldState: snapshot.foldState,
                route: snapshot.route
            )
        }
        let rangeLower = (snapshot.sourceVideoRangeType ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if rangeLower.contains("hdr10+") || rangeLower.contains("hdr10plus") {
            return "HDR10+"
        }
        if rangeLower.contains("dv") || rangeLower.contains("dolby") || rangeLower.contains("dovi") {
            return "Dolby Vision"
        }
        if rangeLower.contains("hdr10") || rangeLower.contains("pq") || rangeLower == "hdr" {
            return "HDR10"
        }
        if rangeLower.contains("hlg") {
            return "HLG"
        }
        return plainRangeLabel(snapshot.dynamicRangeState.rangeKind, sourceVideoHeight: snapshot.sourceVideoHeight)
    }

    public static func outputRangeBadge(
        for snapshot: Snapshot,
        includeFoldDetail: Bool = true,
        includeConfirmationHint: Bool = false
    ) -> String {
        let base: String
        switch snapshot.dynamicRangeState.rangeKind {
        case .dolbyVision:
            if snapshot.conversion == .profile7ToProfile81 {
                if includeFoldDetail && snapshot.foldState == .active {
                    base = "DV P8.1 (FEL-fold)"
                } else {
                    base = "DV P8.1"
                }
            } else if snapshot.route == .software && snapshot.sourceDVProfile == 7 {
                base = "Dolby Vision"
            } else if snapshot.sourceDVProfile == 8 {
                base = "DV P8.1"
            } else if let profile = snapshot.sourceDVProfile, profile != 7 {
                base = "DV P\(profile)"
            } else {
                base = "Dolby Vision"
            }
        case .hdr10Plus:
            base = "HDR10+"
        case .hdr10:
            base = "HDR10"
        case .hlg:
            base = "HLG"
        case .sdr:
            base = snapshot.sourceVideoHeight >= 2000 && snapshot.sourceDVProfile == nil ? "4K SDR" : "SDR"
        }

        if includeConfirmationHint && !snapshot.dynamicRangeState.isConfirmed {
            return "\(base) (venter på TV)"
        }
        return base
    }

    public static func hudDynamicRangeSummary(
        for snapshot: Snapshot,
        includeFoldDetail: Bool = true,
        includeConfirmationHint: Bool = true
    ) -> String {
        let source = sourceProfileBadge(for: snapshot)
        let output = outputRangeBadge(
            for: snapshot,
            includeFoldDetail: includeFoldDetail,
            includeConfirmationHint: includeConfirmationHint
        )
        if shouldDisplaySourceToOutputArrow(snapshot: snapshot, source: source, output: output) {
            return "\(source) → \(output)"
        }
        return output
    }

    public static func compactOutputAnnotation(for snapshot: Snapshot) -> String? {
        guard snapshot.route != .none,
              snapshot.sourceDVProfile != nil || snapshot.conversion == .profile7ToProfile81 else {
            return nil
        }
        let source = sourceProfileBadge(for: snapshot)
        let compactOutput = outputRangeBadge(
            for: snapshot,
            includeFoldDetail: false,
            includeConfirmationHint: false
        )
        guard shouldDisplaySourceToOutputArrow(snapshot: snapshot, source: source, output: compactOutput) else {
            return nil
        }
        return compactOutput
    }

    private static func shouldDisplaySourceToOutputArrow(
        snapshot: Snapshot,
        source: String,
        output: String
    ) -> Bool {
        if snapshot.conversion == .profile7ToProfile81 {
            return true
        }
        if snapshot.sourceDVProfile == 7 {
            return true
        }
        if snapshot.sourceDVProfile != nil && snapshot.dynamicRangeState.rangeKind != .dolbyVision {
            return true
        }
        return source.caseInsensitiveCompare(output) != .orderedSame && !output.hasPrefix(source)
    }

    private static func formattedSourceDVProfile(
        profile: Int,
        enhancementLayer: String?,
        conversion: VideoConversionKind,
        foldState: VideoFELFoldKind,
        route: VideoRouteKind
    ) -> String {
        if profile == 7 {
            let layerUpper = (enhancementLayer ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            if layerUpper == "FEL" || foldState == .active || (route == .software && conversion == .none) {
                return "DV P7 FEL"
            }
            if layerUpper == "MEL" || foldState == .notApplicable {
                return "DV P7 MEL"
            }
            return "DV P7"
        }
        if profile == 8 {
            return "DV P8.1"
        }
        return "DV P\(profile)"
    }

    private static func plainRangeLabel(_ kind: VideoOutputRangeKind, sourceVideoHeight: Int32) -> String {
        switch kind {
        case .dolbyVision: return "Dolby Vision"
        case .hdr10Plus: return "HDR10+"
        case .hdr10: return "HDR10"
        case .hlg: return "HLG"
        case .sdr: return sourceVideoHeight >= 2000 ? "4K SDR" : "SDR"
        }
    }
}
