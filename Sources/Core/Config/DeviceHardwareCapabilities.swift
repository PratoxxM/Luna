import Foundation
#if canImport(VideoToolbox) && canImport(CoreMedia)
import CoreMedia
import VideoToolbox
#endif
#if canImport(Darwin) && (os(tvOS) || os(iOS))
import os
#endif

/// Hardware memory, concurrency, and prefetch profile calibrated for Apple TV 4K (4th gen, A19,
/// 8 GB RAM, 128 GB NVMe, Wi-Fi 7) with active `os_proc_available_memory()` Jetsam bounds.
public struct DeviceMemoryProfile: Sendable, Equatable {
    public let artworkMemoryBytes: Int
    public let artworkMemoryCountLimit: Int
    public let artworkDiskMaxBytes: Int64
    public let artworkDiskTrimWriteInterval: Int
    public let maxConcurrentDecodes: Int
    public let apiConnectionsPerHost: Int
    public let artworkConnectionsPerHost: Int
    public let externalArtworkConnectionsPerHost: Int
    public let catalogPageSize: Int
    public let libraryPageSize: Int
    public let catalogCacheMaxEntries: Int
    public let libraryCacheMaxEntries: Int
    public let itemDetailCacheMaxEntries: Int
    public let scrollPrefetchCardWindow: Int
    public let enableBackgroundCatalogMetadataWarmup: Bool
    public let playbackMemoryShedFloorBytes: UInt64
    public let sessionCacheByteBudget: Int
    public let sessionCacheFreeReserveBytes: Int
    public let sessionCacheMemoryReserveBytes: Int
    public let retainsSessionCacheAfterStop: Bool
    public let defaultLowResUpscaleEnabled: Bool
    public let defaultFullHDUpscaleEnabled: Bool

    public static let forwardBufferPressureThresholdBytes: UInt64 = 1_024 * 1_048_576
    public static let minimumUsableSessionCacheBytes: UInt64 = 64 * 1_048_576

    public init(
        physicalMemoryBytes: UInt64 = DeviceHardwareCapabilities.physicalMemoryBytes,
        activeProcessorCount: Int = ProcessInfo.processInfo.activeProcessorCount
    ) {
        _ = physicalMemoryBytes
        let cores = max(2, activeProcessorCount)
        self.artworkMemoryBytes = 640 * 1024 * 1024
        self.artworkMemoryCountLimit = 2_400
        self.artworkDiskMaxBytes = 2 * 1_073_741_824
        self.artworkDiskTrimWriteInterval = 128
        self.maxConcurrentDecodes = min(8, max(6, cores + 2))
        self.apiConnectionsPerHost = 12
        self.artworkConnectionsPerHost = 16
        self.externalArtworkConnectionsPerHost = 16
        self.catalogPageSize = 48
        self.libraryPageSize = 60
        self.catalogCacheMaxEntries = 128
        self.libraryCacheMaxEntries = 72
        self.itemDetailCacheMaxEntries = 64
        self.scrollPrefetchCardWindow = 24
        self.enableBackgroundCatalogMetadataWarmup = true
        self.playbackMemoryShedFloorBytes = 512 * 1024 * 1024
        self.sessionCacheByteBudget = 4 * 1_073_741_824
        self.sessionCacheFreeReserveBytes = 2 * 1_073_741_824
        self.sessionCacheMemoryReserveBytes = 1_024 * 1_048_576
        self.retainsSessionCacheAfterStop = false
        self.defaultLowResUpscaleEnabled = true
        self.defaultFullHDUpscaleEnabled = true
    }

    /// Bounds the A19 NVMe session segment cache budget against live `os_proc_available_memory()`
    /// while preserving `sessionCacheMemoryReserveBytes` (1,024 MiB) RAM headroom for artwork bitmaps
    /// and 4K Dolby Vision Profile 7 FEL decoding surfaces (up to 4 GiB for 80–120 Mbps 4K remuxes).
    /// Sub-segment headroom (< 64 MiB) snaps cleanly to 0 so `SegmentCache` never thrashes on a micro-budget.
    public func sessionCacheByteBudget(availableMemoryBytes: UInt64) -> Int {
        let reserve = UInt64(max(0, sessionCacheMemoryReserveBytes))
        guard availableMemoryBytes > reserve else { return 0 }
        let headroom = availableMemoryBytes - reserve
        guard headroom >= Self.minimumUsableSessionCacheBytes else { return 0 }
        let bounded = min(UInt64(max(0, sessionCacheByteBudget)), headroom)
        return Int(min(bounded, UInt64(Int.max)))
    }

    public func prewarmByteBudget(
        availableMemoryBytes: UInt64,
        isFastLocalTier: Bool = true
    ) -> Int {
        guard availableMemoryBytes >= playbackMemoryShedFloorBytes else {
            return 0
        }
        if availableMemoryBytes >= 1_024 * 1_048_576 {
            return isFastLocalTier ? (48 * 1024 * 1024) : (24 * 1024 * 1024)
        }
        return isFastLocalTier ? (24 * 1024 * 1024) : (12 * 1024 * 1024)
    }

    public func forwardBufferSegments(availableMemoryBytes: UInt64) -> Int {
        availableMemoryBytes >= Self.forwardBufferPressureThresholdBytes ? 96 : 48
    }

    public func maxConcurrentSourceRequests(
        isFastLocalTier: Bool,
        isSameOrigin: Bool,
        serverConfigured: Int?
    ) -> Int {
        if let serverConfigured, serverConfigured <= 1 {
            return max(1, serverConfigured)
        }
        let base = serverConfigured ?? 2
        if isFastLocalTier {
            return max(base, 8)
        }
        if isSameOrigin {
            return max(base, 4)
        }
        return base
    }

    public static let current = DeviceMemoryProfile(
        physicalMemoryBytes: DeviceHardwareCapabilities.physicalMemoryBytes,
        activeProcessorCount: ProcessInfo.processInfo.activeProcessorCount
    )
}

/// Runtime hardware capability detection (RAM budget profile & hardware AV1 decoding).
/// Shared across Darwin tvOS runtime and Linux unit tests without UIKit/SwiftUI coupling.
public enum DeviceHardwareCapabilities: Sendable {
    public static var physicalMemoryBytes: UInt64 {
        ProcessInfo.processInfo.physicalMemory
    }

    public static var physicalMemoryGB: Int {
        roundedGigabytes(for: physicalMemoryBytes)
    }

    public static var memoryProfile: DeviceMemoryProfile {
        DeviceMemoryProfile.current
    }

    public static let supportsHardwareAV1: Bool = {
        #if os(tvOS)
        return false
        #elseif canImport(VideoToolbox) && canImport(CoreMedia)
        #if os(macOS)
        VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_AV1)
        #endif
        return VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)
        #else
        return false
        #endif
    }()

    public static func roundedGigabytes(for physicalMemoryBytes: UInt64) -> Int {
        max(1, Int((Double(physicalMemoryBytes) / 1_073_741_824.0).rounded()))
    }

    public static func availableMemoryBytes() -> UInt64 {
        #if canImport(Darwin) && (os(tvOS) || os(iOS)) && !targetEnvironment(simulator)
        return resolvedAvailableMemoryBytes(
            procAvailableBytes: Int(clamping: os_proc_available_memory()),
            physicalMemoryBytes: physicalMemoryBytes,
            fallbackToHalfPhysicalWhenZero: false
        )
        #else
        return resolvedAvailableMemoryBytes(
            procAvailableBytes: 0,
            physicalMemoryBytes: physicalMemoryBytes,
            fallbackToHalfPhysicalWhenZero: true
        )
        #endif
    }

    internal static func resolvedAvailableMemoryBytes(
        procAvailableBytes: Int,
        physicalMemoryBytes: UInt64,
        fallbackToHalfPhysicalWhenZero: Bool
    ) -> UInt64 {
        if procAvailableBytes > 0 {
            return UInt64(procAvailableBytes)
        }
        return fallbackToHalfPhysicalWhenZero ? (physicalMemoryBytes / 2) : 0
    }
}

extension TvCandidateInfo {
    private static let nonHEVCCodecs: Set<String> = [
        "av1", "av01", "h264", "avc", "avc1", "x264",
        "vp9", "vp09", "vp8", "mpeg2", "mpeg2video", "vc1", "wmv3", "theora",
    ]

    private static let softwareOnlyCodecs: Set<String> = [
        "vp9", "vp09", "vp8", "mpeg2", "mpeg2video", "vc1", "wmv3", "theora",
    ]

    public var normalizedVideoCodec: String {
        (videoCodec ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// True only when the candidate can plausibly carry an HEVC Dolby Vision Profile 7 FEL layer.
    /// Prevents non-HEVC codecs (such as A19 hardware AV1 / AV1 DV P10), single-layer DV P5/P8,
    /// and plain HDR10/HLG/SDR streams from requesting dual-layer FEL probing.
    public var canCarryDualLayerDolbyVision: Bool {
        if !allowsDualLayerDolbyVisionWhenForced {
            return false
        }
        let layer = (dvEnhancementLayer ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if layer == "MEL" || layer == "NONE" {
            return false
        }
        if dvProfile == 7 || layer == "FEL" {
            return true
        }
        if let range = videoRangeType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !range.isEmpty,
           range != "unknown" {
            return range.contains("dv") || range.contains("dolby")
        }
        return true
    }

    /// Guards even `.forceOn` from enabling HEVC Profile 7 dual-layer on streams whose codec or
    /// Dolby Vision profile makes an HEVC FEL enhancement layer physically impossible.
    public var allowsDualLayerDolbyVisionWhenForced: Bool {
        let codec = normalizedVideoCodec
        if !codec.isEmpty, Self.nonHEVCCodecs.contains(codec) {
            return false
        }
        if let dvProfile, dvProfile != 7 {
            return false
        }
        return true
    }

    public func requiresSoftwareVideoDecode(
        supportsHardwareAV1: Bool = DeviceHardwareCapabilities.supportsHardwareAV1
    ) -> Bool {
        let codec = normalizedVideoCodec
        if codec == "av1" || codec == "av01" {
            return !supportsHardwareAV1
        }
        return Self.softwareOnlyCodecs.contains(codec)
    }

    public var isLikelyFullHDSDRForUpscale: Bool {
        guard isLikelySDRForUpscale else { return false }
        let res = (resolution ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return res == "1080p"
    }

    public var isLikelySub1080pSDRForUpscale: Bool {
        guard isLikelySDRForUpscale else { return false }
        let res = (resolution ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["720p", "576p", "480p", "sd", "hd"].contains(res)
    }

    private var isLikelySDRForUpscale: Bool {
        if dvProfile != nil {
            return false
        }
        if let range = videoRangeType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !range.isEmpty,
           range != "sdr",
           range != "unknown" {
            return false
        }
        return true
    }
}

/// Hardware-calibrated `@2x` artwork decode ceilings matching exact tvOS 4K display frames
/// (including `1.05x` focus zoom on cards and 4K detail hero scaling).
public enum ArtworkDecodeTargets: Sendable {
    public static let posterCardMaxPixelSize: Int = 820
    public static let backdropCardMaxPixelSize: Int = 1092
    public static let episodeCardMaxPixelSize: Int = 882
    public static let detailHeroMaxPixelSize: Int = 3840
}
