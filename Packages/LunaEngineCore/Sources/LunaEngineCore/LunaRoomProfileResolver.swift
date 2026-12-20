import Foundation

public enum LunaRoomProfileResolver: Sendable {
    public static func resolve(_ input: LunaRoomProfileInput) -> LunaRoomProfile {
        let baseProfile: LunaRoomProfile
        let sessionProfileNorm = input.sessionHardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if sessionProfileNorm == LunaRoomProfile.mobileHeadphone.hardwareProfileID {
            baseProfile = input.isBinauralRouteActive ? .mobileHeadphone : .mobileSpeaker
        } else {
            baseProfile = resolveDisplayProfile(
                roomLock: input.roomLock,
                displayCapabilities: input.displayCapabilities,
                sessionRoomName: input.sessionRoomName,
                sessionHardwareProfile: input.sessionHardwareProfile
            )
        }
        let videoPolicy = resolveVideoPolicy(base: baseProfile, input: input)
        let audioPolicy = resolveAudioPolicy(base: baseProfile, input: input)
        let bufferPolicy = resolveBufferPolicy(input: input)

        return LunaRoomProfile(
            kind: baseProfile.kind,
            displayName: baseProfile.displayName,
            hardwareProfileID: baseProfile.hardwareProfileID,
            videoPolicy: videoPolicy,
            audioPolicy: audioPolicy,
            bufferPolicy: bufferPolicy,
            subtitleCurve: baseProfile.subtitleCurve
        )
    }

    public static func resolveDisplayProfile(
        roomLock: LunaRoomLockSelection,
        displayCapabilities: LunaDisplayCapabilities?,
        sessionRoomName: String = "",
        sessionHardwareProfile: String = ""
    ) -> LunaRoomProfile {
        switch roomLock {
        case .stua:
            return .stua
        case .kjellerstua:
            return .kjellerstua
        case .auto:
            if let caps = displayCapabilities {
                if caps.supportsDolbyVision {
                    return .kjellerstua
                }
                let hasHDRWithoutDV = !caps.supportsDolbyVision
                    && (caps.supportsHDR || caps.supportsHDR10 || caps.supportsHLG)
                if hasHDRWithoutDV {
                    return .stua
                }
            }
            // Guard against transient tvOS background capability revocation when all HDMI booleans flip false.
            return fallbackProfile(
                sessionRoomName: sessionRoomName,
                sessionHardwareProfile: sessionHardwareProfile
            )
        }
    }

    private static func fallbackProfile(
        sessionRoomName: String,
        sessionHardwareProfile: String
    ) -> LunaRoomProfile {
        let profileNorm = sessionHardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if profileNorm == "hdr10-512" || profileNorm.contains("512") || profileNorm.contains("living") {
            return .stua
        }
        if profileNorm == "dv-fel-714" || profileNorm.contains("714") || profileNorm.contains("cinema") {
            return .kjellerstua
        }

        let roomNorm = sessionRoomName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if roomNorm.contains("stua") && !roomNorm.contains("kjeller") {
            return .stua
        }
        if roomNorm.contains("kjeller") {
            return .kjellerstua
        }
        return .standard
    }

    private static func resolveVideoPolicy(
        base: LunaRoomProfile,
        input: LunaRoomProfileInput
    ) -> LunaRoomVideoPolicy {
        if base.kind == .mobileHeadphone || base.kind == .mobileSpeaker {
            return base.videoPolicy
        }
        var policy = base.videoPolicy
        let sessionProfile = input.sessionHardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let overridesSessionToStua = (input.roomLock == .stua)
            || (input.roomLock == .auto
                && base.kind == .stua
                && sessionProfile == LunaRoomProfile.kjellerstua.hardwareProfileID)
        let overridesSessionToKjellerstua = (input.roomLock == .kjellerstua)
            || (input.roomLock == .auto
                && base.kind == .kjellerstua
                && sessionProfile == LunaRoomProfile.stua.hardwareProfileID)
        let panelBlocksDolbyVision = (base.videoPolicy.dolbyVisionHandling == .baseLayerOnly)

        if panelBlocksDolbyVision {
            policy.preferDualLayerDolbyVision = false
            policy.foldsDolbyVisionFEL = false
            policy.dolbyVisionHandling = .baseLayerOnly
            if !overridesSessionToStua {
                policy.preferHDR10PlusOverForcedDolbyVision =
                    input.serverPreferHDR10PlusOverForcedDolbyVision ?? base.videoPolicy.preferHDR10PlusOverForcedDolbyVision
                policy.hdr10PlusHandling = input.serverHDR10PlusHandling ?? .keep
            } else {
                policy.hdr10PlusHandling = .keep
            }
            return policy
        }

        switch input.dualLayerPreference {
        case .auto:
            if overridesSessionToKjellerstua {
                policy.preferDualLayerDolbyVision = input.allowsDualLayerDolbyVision
                policy.foldsDolbyVisionFEL = input.allowsDualLayerDolbyVision
                policy.dolbyVisionHandling = .automatic
                policy.preferHDR10PlusOverForcedDolbyVision = false
                policy.hdr10PlusHandling = .keep
            } else {
                let serverPreferDL = input.serverPreferDualLayerDolbyVision ?? base.videoPolicy.preferDualLayerDolbyVision
                let serverFoldFEL = input.serverFoldsDolbyVisionFEL ?? base.videoPolicy.foldsDolbyVisionFEL
                policy.preferDualLayerDolbyVision = serverPreferDL && input.allowsDualLayerDolbyVision
                policy.foldsDolbyVisionFEL = serverFoldFEL && input.allowsDualLayerDolbyVision
                policy.dolbyVisionHandling = input.serverDolbyVisionHandling ?? base.videoPolicy.dolbyVisionHandling
                policy.preferHDR10PlusOverForcedDolbyVision =
                    input.serverPreferHDR10PlusOverForcedDolbyVision ?? base.videoPolicy.preferHDR10PlusOverForcedDolbyVision
                policy.hdr10PlusHandling = input.serverHDR10PlusHandling
                    ?? (policy.preferHDR10PlusOverForcedDolbyVision ? .keep : base.videoPolicy.hdr10PlusHandling)
            }
        case .forceOn:
            policy.preferDualLayerDolbyVision = input.allowsForcedDualLayerDolbyVision
            policy.foldsDolbyVisionFEL = input.allowsForcedDualLayerDolbyVision
            policy.dolbyVisionHandling = .automatic
            policy.hdr10PlusHandling = .keep
        case .forceOff:
            policy.preferDualLayerDolbyVision = false
            policy.foldsDolbyVisionFEL = false
            // Keep DV Profile 8.1 / Profile 5 playing in Dolby Vision when falling back from P7 FEL.
            policy.dolbyVisionHandling = .baseLayerOnlyForProfile7
            policy.hdr10PlusHandling = policy.preferHDR10PlusOverForcedDolbyVision ? .keep : .strip
        }
        return policy
    }

    private static func resolveAudioPolicy(
        base: LunaRoomProfile,
        input: LunaRoomProfileInput
    ) -> LunaRoomAudioPolicy {
        // When binaural headphone rendering is active (Sonos Ace BT/USB-C or headphones),
        // never let a 2-channel output route clamp objectAudioRendering to .off — keep the
        // 7.1.4/5.1.2 bed rendered for AUSpatialMixer unless stereo 2.0 is explicitly selected
        // on a TV room profile.
        let serverRequestsStereo = (input.serverObjectAudioLayout ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == "2.0"
            || (input.serverObjectAudioMode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "off"
        if input.isBinauralRouteActive
            && input.speakerLayoutPreference != .stereo
            && (base.kind == .mobileHeadphone || !serverRequestsStereo) {
            var shaping = input.baseAudioShaping
            shaping.maxChannels = nil
            shaping.binaural = true
            let layout = (base.kind == .stua || input.speakerLayoutPreference == .atmos512) ? "5.1.2" : "7.1.4"
            return LunaRoomAudioPolicy(
                effectiveSpeakerLayout: layout,
                objectAudioRendering: .render(mapSpeakerLayout(layout)),
                audioShaping: shaping,
                confirmAtmos: false
            )
        }
        if base.kind == .mobileSpeaker {
            var shaping = input.baseAudioShaping
            shaping.maxChannels = 2
            shaping.binaural = false
            if shaping.lfeMixDB == nil {
                shaping.lfeMixDB = -6.0
            }
            return LunaRoomAudioPolicy(
                effectiveSpeakerLayout: "2.0",
                objectAudioRendering: .off,
                audioShaping: shaping,
                confirmAtmos: false
            )
        }
        let effectiveLayout = resolveEffectiveSpeakerLayout(base: base, input: input)
        let rendering = resolveObjectAudioRendering(
            effectiveLayout: effectiveLayout,
            input: input
        )
        let isStereo = (effectiveLayout == "2.0")
        var shaping = input.baseAudioShaping
        if isStereo {
            shaping.maxChannels = 2
            shaping.binaural = false
            if shaping.lfeMixDB == nil {
                shaping.lfeMixDB = -6.0
            }
        } else {
            shaping.maxChannels = nil
            shaping.binaural = false
        }

        return LunaRoomAudioPolicy(
            effectiveSpeakerLayout: effectiveLayout,
            objectAudioRendering: rendering,
            audioShaping: shaping,
            confirmAtmos: true
        )
    }

    private static func resolveEffectiveSpeakerLayout(
        base: LunaRoomProfile,
        input: LunaRoomProfileInput
    ) -> String {
        switch input.speakerLayoutPreference {
        case .atmos512:
            return "5.1.2"
        case .atmos714:
            return "7.1.4"
        case .stereo:
            return "2.0"
        case .auto:
            break
        }

        if let manual = input.manualSpeakerLayoutOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !manual.isEmpty {
            return manual
        }

        switch input.roomLock {
        case .stua:
            return "5.1.2"
        case .kjellerstua:
            return "7.1.4"
        case .auto:
            break
        }

        let cfgLayout = (input.serverObjectAudioLayout ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cfgMode = (input.serverObjectAudioMode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasLiveAudioCap = input.supportsAtmosAudio != nil || (input.maxAudioChannels ?? 0) > 0
        if input.supportsAtmosAudio == false {
            return "2.0"
        }
        if let maxCh = input.maxAudioChannels, maxCh > 0, maxCh <= 6 {
            return "5.1.2"
        }
        if !hasLiveAudioCap && (cfgLayout == "2.0" || cfgMode == "off") {
            return "2.0"
        }

        let sessionProfile = input.sessionHardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasLive8ChAtmos = input.supportsAtmosAudio != false && (input.maxAudioChannels ?? 0) > 6
        let isBaseStale = (cfgLayout == "2.0" || cfgMode == "off")
        let isStale512 = hasLive8ChAtmos
            && cfgLayout == "5.1.2"
            && base.kind == .kjellerstua

        if input.displayCapabilities != nil {
            if !sessionProfile.isEmpty && base.hardwareProfileID != sessionProfile && base.kind != .standard {
                return base.audioPolicy.effectiveSpeakerLayout
            }
            return (isBaseStale || isStale512 || cfgLayout.isEmpty)
                ? base.audioPolicy.effectiveSpeakerLayout
                : cfgLayout
        }
        if !isBaseStale && !isStale512 && !cfgLayout.isEmpty {
            return cfgLayout
        }
        return base.audioPolicy.effectiveSpeakerLayout
    }

    private static func resolveObjectAudioRendering(
        effectiveLayout: String,
        input: LunaRoomProfileInput
    ) -> LunaObjectAudioRendering {
        if input.speakerLayoutPreference == .stereo || effectiveLayout == "2.0" {
            return .off
        }
        let targetLayout = mapSpeakerLayout(effectiveLayout)
        let cfgMode = (input.serverObjectAudioMode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasLiveMultichannelAtmos = input.supportsAtmosAudio == true && (input.maxAudioChannels ?? 0) > 2
        switch cfgMode {
        case "off" where input.speakerLayoutPreference == .auto && input.roomLock == .auto && !hasLiveMultichannelAtmos:
            return .off
        case "apac":
            return .apac(targetLayout)
        case "lpcm":
            return .lpcm(targetLayout)
        default:
            return .render(targetLayout)
        }
    }

    private static func resolveBufferPolicy(input: LunaRoomProfileInput) -> LunaRoomBufferPolicy {
        let forwardSegments = input.availableMemoryBytes >= LunaRoomBufferPolicy.forwardBufferPressureThresholdBytes
            ? 96
            : 48
        let reserve = UInt64(max(0, input.sessionCacheMemoryReserveBytes))
        let maxBudget = UInt64(max(0, input.maxSessionCacheByteBudget))
        let budget: Int = {
            guard input.availableMemoryBytes > reserve else { return 0 }
            let headroom = input.availableMemoryBytes - reserve
            guard headroom >= LunaRoomBufferPolicy.minimumUsableSessionCacheBytes else { return 0 }
            let bounded = min(maxBudget, headroom)
            return Int(min(bounded, UInt64(Int.max)))
        }()
        let hardLimit: Int? = {
            guard budget > 0 else { return nil }
            let clamped = min(
                Int64(min(maxBudget, UInt64(Int64.max))),
                Int64(budget) + Int64(LunaRoomBufferPolicy.defaultHardLimitSlackBytes)
            )
            return Int(clamping: clamped)
        }()
        let maxConcurrent: Int = {
            if let configured = input.serverMaxConcurrentSourceRequests, configured <= 1 {
                return max(1, configured)
            }
            let base = max(1, input.serverMaxConcurrentSourceRequests ?? 2)
            if input.isFastLocalTier {
                return max(base, 8)
            }
            return base
        }()

        return LunaRoomBufferPolicy(
            forwardBufferSegments: forwardSegments,
            sessionCacheByteBudget: budget,
            sessionCacheHardLimitBytes: hardLimit,
            sessionCacheFreeReserveBytes: input.sessionCacheFreeReserveBytes,
            maxConcurrentSourceRequests: maxConcurrent,
            firstByteTimeoutSeconds: input.isFastLocalTier ? 15 : 28,
            sizeProbeTimeoutSeconds: input.isFastLocalTier ? 25 : 45,
            sourceTailPrefetchBytes: max(65_536, input.sourceTailPrefetchBytes),
            boundsResumedHeadFetch: input.boundsResumedHeadFetch,
            progressiveSegmentDelivery: true,
            retainsSessionCacheAfterStop: input.retainsSessionCacheAfterStop
        )
    }

    private static func mapSpeakerLayout(_ raw: String) -> LunaSpatialSpeakerLayout {
        switch raw {
        case "5.1.2": return .l512
        case "5.1.4": return .l514
        case "7.1.2": return .l712
        case "9.1.6": return .l916
        default: return .l714
        }
    }
}
