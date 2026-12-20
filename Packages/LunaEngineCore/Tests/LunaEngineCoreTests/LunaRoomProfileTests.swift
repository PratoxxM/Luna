import XCTest
@testable import LunaEngineCore

final class LunaRoomProfileTests: XCTestCase {
    private let dvCaps = LunaDisplayCapabilities(
        supportsHDR: true,
        supportsDolbyVision: true,
        supportsHDR10: true,
        supportsHLG: true
    )
    private let hdr10Caps = LunaDisplayCapabilities(
        supportsHDR: true,
        supportsDolbyVision: false,
        supportsHDR10: true,
        supportsHLG: true
    )
    private let hlgOnlyCaps = LunaDisplayCapabilities(
        supportsHDR: false,
        supportsDolbyVision: false,
        supportsHDR10: false,
        supportsHLG: true
    )
    private let giB: UInt64 = 1_073_741_824
    private let miB: UInt64 = 1_048_576

    func testStaticPresetsReflectStuaAndKjellerstuaContracts() {
        XCTAssertEqual(LunaRoomProfile.stua.kind, .stua)
        XCTAssertEqual(LunaRoomProfile.stua.videoPolicy.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertFalse(LunaRoomProfile.stua.videoPolicy.preferDualLayerDolbyVision)
        XCTAssertFalse(LunaRoomProfile.stua.videoPolicy.foldsDolbyVisionFEL)
        XCTAssertTrue(LunaRoomProfile.stua.videoPolicy.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(LunaRoomProfile.stua.videoPolicy.hdr10PlusHandling, .keep)
        XCTAssertEqual(LunaRoomProfile.stua.audioPolicy.objectAudioRendering, .render(.l512))

        XCTAssertEqual(LunaRoomProfile.kjellerstua.kind, .kjellerstua)
        XCTAssertEqual(LunaRoomProfile.kjellerstua.videoPolicy.dolbyVisionHandling, .automatic)
        XCTAssertTrue(LunaRoomProfile.kjellerstua.videoPolicy.preferDualLayerDolbyVision)
        XCTAssertTrue(LunaRoomProfile.kjellerstua.videoPolicy.foldsDolbyVisionFEL)
        XCTAssertFalse(LunaRoomProfile.kjellerstua.videoPolicy.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(LunaRoomProfile.kjellerstua.videoPolicy.hdr10PlusHandling, .keep)
        XCTAssertEqual(LunaRoomProfile.kjellerstua.audioPolicy.objectAudioRendering, .render(.l714))
        XCTAssertEqual(LunaRoomProfile.kjellerstua.bufferPolicy.sourceTailPrefetchBytes, 4_194_304)
        XCTAssertTrue(LunaRoomProfile.kjellerstua.bufferPolicy.boundsResumedHeadFetch)
    }

    func testStuaVsKjellerstuaAndForceOffProfile7Matrix() {
        let stuaForcedOn = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .stua,
                dualLayerPreference: .forceOn,
                displayCapabilities: dvCaps,
                sessionRoomName: "Kjellerstua",
                sessionHardwareProfile: "dv-fel-714",
                allowsDualLayerDolbyVision: true,
                allowsForcedDualLayerDolbyVision: true
            )
        )
        XCTAssertEqual(stuaForcedOn.kind, .stua)
        XCTAssertEqual(stuaForcedOn.videoPolicy.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertFalse(stuaForcedOn.videoPolicy.preferDualLayerDolbyVision)
        XCTAssertFalse(stuaForcedOn.videoPolicy.foldsDolbyVisionFEL)
        XCTAssertTrue(stuaForcedOn.videoPolicy.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(stuaForcedOn.videoPolicy.hdr10PlusHandling, .keep)
        XCTAssertEqual(stuaForcedOn.audioPolicy.effectiveSpeakerLayout, "5.1.2")

        let stuaForcedOff = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .stua,
                dualLayerPreference: .forceOff,
                displayCapabilities: hdr10Caps,
                sessionRoomName: "Stua",
                sessionHardwareProfile: "hdr10-512"
            )
        )
        XCTAssertEqual(stuaForcedOff.videoPolicy.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertEqual(stuaForcedOff.videoPolicy.hdr10PlusHandling, .keep)

        let kjellerForcedOff = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .kjellerstua,
                dualLayerPreference: .forceOff,
                displayCapabilities: dvCaps,
                sessionRoomName: "Kjellerstua",
                sessionHardwareProfile: "dv-fel-714",
                allowsDualLayerDolbyVision: true,
                allowsForcedDualLayerDolbyVision: true
            )
        )
        XCTAssertEqual(kjellerForcedOff.kind, .kjellerstua)
        XCTAssertEqual(kjellerForcedOff.videoPolicy.dolbyVisionHandling, .baseLayerOnlyForProfile7)
        XCTAssertFalse(kjellerForcedOff.videoPolicy.preferDualLayerDolbyVision)
        XCTAssertFalse(kjellerForcedOff.videoPolicy.foldsDolbyVisionFEL)
        XCTAssertFalse(kjellerForcedOff.videoPolicy.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(kjellerForcedOff.videoPolicy.hdr10PlusHandling, .strip)

        let kjellerLockedOnHdr10Panel = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .kjellerstua,
                dualLayerPreference: .auto,
                displayCapabilities: hdr10Caps,
                sessionRoomName: "Stua",
                sessionHardwareProfile: "hdr10-512",
                serverPreferDualLayerDolbyVision: false,
                serverFoldsDolbyVisionFEL: false,
                serverDolbyVisionHandling: .baseLayerOnly,
                allowsDualLayerDolbyVision: true,
                allowsForcedDualLayerDolbyVision: true
            )
        )
        XCTAssertEqual(kjellerLockedOnHdr10Panel.videoPolicy.dolbyVisionHandling, .automatic)
        XCTAssertTrue(kjellerLockedOnHdr10Panel.videoPolicy.preferDualLayerDolbyVision)
        XCTAssertTrue(kjellerLockedOnHdr10Panel.videoPolicy.foldsDolbyVisionFEL)
        XCTAssertEqual(kjellerLockedOnHdr10Panel.audioPolicy.objectAudioRendering, .render(.l714))

        let serverBaseOnlyRespected = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                dualLayerPreference: .auto,
                displayCapabilities: dvCaps,
                sessionRoomName: "Kjellerstua",
                sessionHardwareProfile: "dv-fel-714",
                serverDolbyVisionHandling: .baseLayerOnly,
                allowsDualLayerDolbyVision: true
            )
        )
        XCTAssertEqual(serverBaseOnlyRespected.videoPolicy.dolbyVisionHandling, .baseLayerOnly)
    }

    func testTransientCapabilityRevocationAndDisplayRouting() {
        let autoHLG = LunaRoomProfileResolver.resolveDisplayProfile(
            roomLock: .auto,
            displayCapabilities: hlgOnlyCaps,
            sessionRoomName: "Kjellerstua",
            sessionHardwareProfile: "dv-fel-714"
        )
        XCTAssertEqual(autoHLG.kind, .stua)

        let revokedKjeller = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                displayCapabilities: .sdrOnly,
                sessionRoomName: "Kjellerstua",
                sessionHardwareProfile: "dv-fel-714",
                serverPreferDualLayerDolbyVision: true,
                serverFoldsDolbyVisionFEL: true,
                allowsDualLayerDolbyVision: true
            )
        )
        XCTAssertEqual(revokedKjeller.kind, .kjellerstua)
        XCTAssertTrue(revokedKjeller.videoPolicy.preferDualLayerDolbyVision)
        XCTAssertEqual(revokedKjeller.audioPolicy.objectAudioRendering, .render(.l714))

        let revokedStua = LunaRoomProfileResolver.resolveDisplayProfile(
            roomLock: .auto,
            displayCapabilities: .sdrOnly,
            sessionRoomName: "Stua",
            sessionHardwareProfile: ""
        )
        XCTAssertEqual(revokedStua.kind, .stua)

        let revokedUnknown = LunaRoomProfileResolver.resolveDisplayProfile(
            roomLock: .auto,
            displayCapabilities: .sdrOnly,
            sessionRoomName: "",
            sessionHardwareProfile: ""
        )
        XCTAssertEqual(revokedUnknown.kind, .standard)
    }

    func testAudioPolicyAtmosPreservationStereoAndStaleUpgrades() {
        let shapedAtmos = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                displayCapabilities: dvCaps,
                supportsAtmosAudio: true,
                maxAudioChannels: 8,
                sessionRoomName: "Kjellerstua",
                sessionHardwareProfile: "dv-fel-714",
                serverObjectAudioMode: "render",
                serverObjectAudioLayout: "5.1.2",
                baseAudioShaping: LunaAudioShaping(
                    maxChannels: 6,
                    dialogueGainDB: 4.0,
                    compressor: .night,
                    loudnessTargetLUFS: -20.0,
                    binaural: false
                ),
                isBinauralRouteActive: true
            )
        )
        XCTAssertEqual(shapedAtmos.audioPolicy.effectiveSpeakerLayout, "7.1.4")
        XCTAssertEqual(shapedAtmos.audioPolicy.objectAudioRendering, .render(.l714))
        XCTAssertNil(shapedAtmos.audioPolicy.audioShaping.maxChannels)
        XCTAssertTrue(shapedAtmos.audioPolicy.audioShaping.binaural)
        XCTAssertEqual(shapedAtmos.audioPolicy.audioShaping.dialogueGainDB, 4.0)
        XCTAssertEqual(shapedAtmos.audioPolicy.audioShaping.compressor, .night)

        let stereoFallback = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                displayCapabilities: dvCaps,
                supportsAtmosAudio: false,
                maxAudioChannels: 2,
                sessionRoomName: "Kjellerstua",
                sessionHardwareProfile: "dv-fel-714",
                serverObjectAudioMode: "render",
                serverObjectAudioLayout: "7.1.4",
                isBinauralRouteActive: false
            )
        )
        XCTAssertEqual(stereoFallback.audioPolicy.effectiveSpeakerLayout, "2.0")
        XCTAssertEqual(stereoFallback.audioPolicy.objectAudioRendering, .off)
        XCTAssertEqual(stereoFallback.audioPolicy.audioShaping.maxChannels, 2)
        XCTAssertFalse(stereoFallback.audioPolicy.audioShaping.binaural)
        XCTAssertEqual(stereoFallback.audioPolicy.audioShaping.lfeMixDB, -6.0)

        let binauralAtmosPreserved = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                displayCapabilities: dvCaps,
                supportsAtmosAudio: false,
                maxAudioChannels: 2,
                sessionRoomName: "",
                sessionHardwareProfile: "mobile-oled-binaural",
                serverObjectAudioMode: "render",
                serverObjectAudioLayout: "7.1.4",
                isBinauralRouteActive: true
            )
        )
        XCTAssertEqual(binauralAtmosPreserved.kind, .mobileHeadphone)
        XCTAssertEqual(binauralAtmosPreserved.audioPolicy.effectiveSpeakerLayout, "7.1.4")
        XCTAssertEqual(binauralAtmosPreserved.audioPolicy.objectAudioRendering, .render(.l714))
        XCTAssertNil(binauralAtmosPreserved.audioPolicy.audioShaping.maxChannels)
        XCTAssertTrue(binauralAtmosPreserved.audioPolicy.audioShaping.binaural)
        XCTAssertFalse(binauralAtmosPreserved.audioPolicy.confirmAtmos)

        let mobileSpeaker = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                displayCapabilities: dvCaps,
                supportsAtmosAudio: false,
                maxAudioChannels: 2,
                sessionRoomName: "",
                sessionHardwareProfile: "mobile-oled-binaural",
                isBinauralRouteActive: false
            )
        )
        XCTAssertEqual(mobileSpeaker.kind, .mobileSpeaker)
        XCTAssertEqual(mobileSpeaker.audioPolicy.effectiveSpeakerLayout, "2.0")
        XCTAssertEqual(mobileSpeaker.audioPolicy.objectAudioRendering, .off)
        XCTAssertEqual(mobileSpeaker.audioPolicy.audioShaping.maxChannels, 2)
        XCTAssertFalse(mobileSpeaker.audioPolicy.audioShaping.binaural)
        XCTAssertEqual(mobileSpeaker.videoPolicy.dolbyVisionHandling, .baseLayerOnlyForProfile7)

        let max6Ch = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                displayCapabilities: dvCaps,
                supportsAtmosAudio: true,
                maxAudioChannels: 6,
                sessionHardwareProfile: "dv-fel-714",
                serverObjectAudioMode: "off",
                serverObjectAudioLayout: "2.0"
            )
        )
        XCTAssertEqual(max6Ch.audioPolicy.effectiveSpeakerLayout, "5.1.2")
        XCTAssertEqual(max6Ch.audioPolicy.objectAudioRendering, .render(.l512))
    }

    func testBufferPolicyTailPrefetchHardLimitAndReloadPreservation() {
        let p7 = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(isFastLocalTier: true, availableMemoryBytes: 7 * giB)
        )
        XCTAssertEqual(p7.bufferPolicy.sessionCacheByteBudget, Int(4 * giB))
        XCTAssertEqual(p7.bufferPolicy.sessionCacheHardLimitBytes, Int(4 * giB))
        XCTAssertEqual(p7.bufferPolicy.forwardBufferSegments, 96)
        XCTAssertEqual(p7.bufferPolicy.maxConcurrentSourceRequests, 8)
        XCTAssertEqual(p7.bufferPolicy.firstByteTimeoutSeconds, 15)
        XCTAssertEqual(p7.bufferPolicy.sizeProbeTimeoutSeconds, 25)
        XCTAssertEqual(p7.bufferPolicy.sourceTailPrefetchBytes, 4_194_304)
        XCTAssertTrue(p7.bufferPolicy.boundsResumedHeadFetch)

        let p4 = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(isFastLocalTier: false, isSameOrigin: true, availableMemoryBytes: 4 * giB)
        )
        XCTAssertEqual(p4.bufferPolicy.sessionCacheByteBudget, Int(3 * giB))
        XCTAssertEqual(p4.bufferPolicy.sessionCacheHardLimitBytes, Int(3 * giB + 256 * miB))
        XCTAssertEqual(p4.bufferPolicy.maxConcurrentSourceRequests, 2)
        XCTAssertEqual(p4.bufferPolicy.firstByteTimeoutSeconds, 28)
        XCTAssertEqual(p4.bufferPolicy.sizeProbeTimeoutSeconds, 45)

        let p2 = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                isFastLocalTier: false,
                isSameOrigin: false,
                serverMaxConcurrentSourceRequests: 1,
                availableMemoryBytes: 2 * giB,
                sourceTailPrefetchBytes: 1_024
            )
        )
        XCTAssertEqual(p2.bufferPolicy.sessionCacheByteBudget, Int(1 * giB))
        XCTAssertEqual(p2.bufferPolicy.sessionCacheHardLimitBytes, Int(1 * giB + 256 * miB))
        XCTAssertEqual(p2.bufferPolicy.maxConcurrentSourceRequests, 1)
        XCTAssertEqual(p2.bufferPolicy.sourceTailPrefetchBytes, 65_536)

        let pLow = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(availableMemoryBytes: 900 * miB)
        )
        XCTAssertEqual(pLow.bufferPolicy.sessionCacheByteBudget, 0)
        XCTAssertNil(pLow.bufferPolicy.sessionCacheHardLimitBytes)
        XCTAssertEqual(pLow.bufferPolicy.forwardBufferSegments, 48)

        var config = LunaLoadConfiguration()
        config.httpHeaders = ["Authorization": "Bearer test-token"]
        p7.apply(to: &config)
        XCTAssertEqual(config.httpHeaders["Authorization"], "Bearer test-token")
        XCTAssertEqual(config.sourceTailPrefetchBytes, 4_194_304)
        XCTAssertTrue(config.boundsResumedHeadFetch)
        XCTAssertEqual(config.sessionCacheByteBudget, Int(4 * giB))
        XCTAssertEqual(config.sessionCacheHardLimitBytes, Int(4 * giB))

        // Reload preserves httpHeaders and tightens cache budgets/segments when free RAM drops, without expanding upward.
        let kjellerForceOff = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .kjellerstua,
                dualLayerPreference: .forceOff,
                availableMemoryBytes: 900 * miB
            )
        )
        kjellerForceOff.applyReloadPolicies(to: &config)
        XCTAssertEqual(config.httpHeaders["Authorization"], "Bearer test-token")
        XCTAssertEqual(config.sessionCacheByteBudget, 0)
        XCTAssertNil(config.sessionCacheHardLimitBytes)
        XCTAssertEqual(config.forwardBufferSegments, 48)
        XCTAssertEqual(config.dolbyVisionHandling, .baseLayerOnlyForProfile7)
        XCTAssertEqual(config.hdr10PlusHandling, .strip)
        XCTAssertEqual(config.sourceTailPrefetchBytes, 4_194_304)
        XCTAssertTrue(config.boundsResumedHeadFetch)

        p7.applyReloadPolicies(to: &config)
        XCTAssertEqual(config.sessionCacheByteBudget, 0)
        XCTAssertNil(config.sessionCacheHardLimitBytes)
        XCTAssertEqual(config.forwardBufferSegments, 48)

        var midConfig = LunaLoadConfiguration()
        p4.apply(to: &midConfig)
        XCTAssertEqual(midConfig.sessionCacheByteBudget, Int(3 * giB))
        XCTAssertEqual(midConfig.sessionCacheHardLimitBytes, Int(3 * giB + 256 * miB))
        p2.applyReloadPolicies(to: &midConfig)
        XCTAssertEqual(midConfig.sessionCacheByteBudget, Int(1 * giB))
        XCTAssertEqual(midConfig.sessionCacheHardLimitBytes, Int(1 * giB + 256 * miB))
    }

    func testExplicitServerVideoAndHdr10PlusOverridesAndAudioOffFallback() {
        let serverHdr10PlusOnDvPanel = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                dualLayerPreference: .auto,
                displayCapabilities: dvCaps,
                sessionRoomName: "Kjellerstua",
                sessionHardwareProfile: "dv-fel-714",
                serverPreferDualLayerDolbyVision: false,
                serverFoldsDolbyVisionFEL: false,
                serverDolbyVisionHandling: .baseLayerOnly,
                serverPreferHDR10PlusOverForcedDolbyVision: true,
                serverHDR10PlusHandling: .strip,
                allowsDualLayerDolbyVision: true
            )
        )
        XCTAssertFalse(serverHdr10PlusOnDvPanel.videoPolicy.preferDualLayerDolbyVision)
        XCTAssertFalse(serverHdr10PlusOnDvPanel.videoPolicy.foldsDolbyVisionFEL)
        XCTAssertEqual(serverHdr10PlusOnDvPanel.videoPolicy.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertTrue(serverHdr10PlusOnDvPanel.videoPolicy.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(serverHdr10PlusOnDvPanel.videoPolicy.hdr10PlusHandling, .strip)

        let serverHdr10PlusOnHdr10Panel = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                dualLayerPreference: .auto,
                displayCapabilities: hdr10Caps,
                sessionRoomName: "Custom",
                sessionHardwareProfile: "custom",
                serverPreferDualLayerDolbyVision: true,
                serverPreferHDR10PlusOverForcedDolbyVision: false,
                serverHDR10PlusHandling: .strip
            )
        )
        // Non-DV panel guard remains authoritative while honoring explicit HDR10+ preference
        XCTAssertFalse(serverHdr10PlusOnHdr10Panel.videoPolicy.preferDualLayerDolbyVision)
        XCTAssertEqual(serverHdr10PlusOnHdr10Panel.videoPolicy.dolbyVisionHandling, .baseLayerOnly)
        XCTAssertFalse(serverHdr10PlusOnHdr10Panel.videoPolicy.preferHDR10PlusOverForcedDolbyVision)
        XCTAssertEqual(serverHdr10PlusOnHdr10Panel.videoPolicy.hdr10PlusHandling, .strip)

        let serverAudioOff = LunaRoomProfileResolver.resolve(
            LunaRoomProfileInput(
                roomLock: .auto,
                displayCapabilities: dvCaps,
                supportsAtmosAudio: false,
                maxAudioChannels: 2,
                sessionHardwareProfile: "dv-fel-714",
                serverObjectAudioMode: "off"
            )
        )
        XCTAssertEqual(serverAudioOff.audioPolicy.objectAudioRendering, .off)
    }
}
