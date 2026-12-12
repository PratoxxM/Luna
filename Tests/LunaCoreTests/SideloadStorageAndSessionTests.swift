import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import XCTest
@testable import LunaCore

private final class SpySessionPlatformAdapter: SessionPlatformAdapting {
    struct State: Sendable {
        var registeredSecrets: [String] = []
        var unregisteredSecrets: [String] = []
        var discardCacheCount: Int = 0
        var flushCriteriaCount: Int = 0
        var appliedTLSPolicies: [(host: String?, allowLAN: Bool)] = []
        var warnings: [String] = []
        var capabilities: TvDeviceCapabilities = DeviceHardwareCapabilities.asTvCapabilities
    }

    let state = Mutex(State())
    let session: URLSession

    init(session: URLSession = LunaCoreMockURLProtocol.makeSession()) {
        self.session = session
    }

    func registerSecret(_ secret: String) {
        state.withLock { $0.registeredSecrets.append(secret) }
    }

    func unregisterSecret(_ secret: String) {
        state.withLock { $0.unregisteredSecrets.append(secret) }
    }

    func discardEngineSessionCaches() {
        state.withLock { $0.discardCacheCount += 1 }
    }

    func flushDeferredDisplayCriteriaResetIfIdle() {
        state.withLock { $0.flushCriteriaCount += 1 }
    }

    func applyLANServerTrustPolicy(configuredHost: String?, allowSelfSignedLanTLS: Bool) {
        state.withLock { $0.appliedTLSPolicies.append((configuredHost, allowSelfSignedLanTLS)) }
    }

    func appVersionString() -> String { SideloadSafeStorage.appMarketingVersion }
    func systemVersionString() -> String { "tvOS 26.0" }
    func hardwareModelString() -> String { "AppleTV14,1" }
    @MainActor func currentDeviceCapabilities() -> TvDeviceCapabilities {
        state.withLock { $0.capabilities }
    }

    func logNonFatalWarning(_ message: String) {
        state.withLock { $0.warnings.append(message) }
    }

    func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        roomName: String,
        hardwareProfile: String,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String
    ) -> LunaCoreClient {
        LunaCoreClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            roomName: roomName,
            hardwareProfile: hardwareProfile,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: appVersion,
            osVersion: osVersion,
            session: session,
            imageSession: session,
            externalImageSession: session
        )
    }
}

final class SideloadStorageAndSessionTests: XCTestCase {
    // MARK: - SideloadSafeStorage Keys, Token Roundtrip & Isolated Recent Searches

    @MainActor
    func testSideloadSafeStorageLunaV1NamespaceTokenFallbackAndRecentSearches() throws {
        let allKeys = [
            SideloadSafeStorage.serverURLKey,
            SideloadSafeStorage.serverLocalHostnameURLKey,
            SideloadSafeStorage.fallbackServerURLKey,
            SideloadSafeStorage.deviceIDKey,
            SideloadSafeStorage.deviceNameKey,
            SideloadSafeStorage.roomNameKey,
            SideloadSafeStorage.hardwareProfileKey,
            SideloadSafeStorage.allowSelfSignedLanTLSKey,
            SideloadSafeStorage.hdrSubtitlePresetKey,
            SideloadSafeStorage.subtitleFontScaleKey,
            SideloadSafeStorage.subtitleBoxOpacityKey,
            SideloadSafeStorage.dualLayerOverrideKey,
            SideloadSafeStorage.speakerLayoutOverrideKey,
            SideloadSafeStorage.roomProfileLockKey,
            SideloadSafeStorage.autoPlayNextEpisodeKey,
            SideloadSafeStorage.smartNordicSubtitleRuleKey,
            SideloadSafeStorage.recognizesBitmapSubtitleTextKey,
            SideloadSafeStorage.showNerdHUDKey,
            SideloadSafeStorage.lowResUpscaleModeKey,
            SideloadSafeStorage.fullHDUpscaleEnabledKey,
            SideloadSafeStorage.audioDelayMsKey,
            SideloadSafeStorage.audioEnhancementModeKey,
            SideloadSafeStorage.menuDisplayModeKey,
            SideloadSafeStorage.skipStepSecondsKey,
            SideloadSafeStorage.subtitlePlacementKey,
            SideloadSafeStorage.hideEpisodeSpoilersKey,
            SideloadSafeStorage.recentSearchesKey,
            SideloadSafeStorage.preferNorwegianAudioPrefix,
            SideloadSafeStorage.candidateSubtitleDelayPrefix,
            SideloadSafeStorage.candidateSubtitleDelayIndexKey,
        ]
        XCTAssertEqual(allKeys.count, 30)
        XCTAssertEqual(Set(allKeys).count, 30)
        for key in allKeys {
            XCTAssertTrue(key.hasPrefix("luna.v1."), "Key \(key) must keep luna.v1. namespace")
            XCTAssertFalse(key.contains("local.lunacore"))
            XCTAssertFalse(key.contains("lunacore.luna"))
        }
        XCTAssertEqual(SideloadSafeStorage.keychainService, "luna.v1.credentials")
        XCTAssertEqual(SideloadSafeStorage.tokenAccount, "device_bearer_token")
        XCTAssertEqual(SideloadSafeStorage.fallbackPrefix, "luna.v1.keychain_fallback.")

        let suiteA = "luna.v1.test.sideload.a.\(UUID().uuidString)"
        let suiteB = "luna.v1.test.sideload.b.\(UUID().uuidString)"
        let defaultsA = try XCTUnwrap(UserDefaults(suiteName: suiteA))
        let defaultsB = try XCTUnwrap(UserDefaults(suiteName: suiteB))
        let previousToken = SideloadSafeStorage.loadDeviceToken(defaults: defaultsA)
        defer {
            if let previousToken {
                SideloadSafeStorage.saveDeviceToken(previousToken, defaults: defaultsA)
            } else {
                SideloadSafeStorage.deleteDeviceToken(defaults: defaultsA)
            }
            defaultsA.removePersistentDomain(forName: suiteA)
            defaultsB.removePersistentDomain(forName: suiteB)
        }

        let firstID = SideloadSafeStorage.ensurePersistentDeviceID(defaults: defaultsA)
        XCTAssertTrue(firstID.hasPrefix("luna-"))
        XCTAssertEqual(SideloadSafeStorage.ensurePersistentDeviceID(defaults: defaultsA), firstID)
        #if !canImport(Security)
        XCTAssertEqual(defaultsA.string(forKey: "luna.v1.keychain_fallback.device_id"), firstID)
        #endif

        let customID = "luna-custom-\(UUID().uuidString.lowercased())"
        defaultsA.set(customID, forKey: SideloadSafeStorage.deviceIDKey)
        XCTAssertEqual(SideloadSafeStorage.ensurePersistentDeviceID(defaults: defaultsA), customID)

        let sampleToken = "tok_\(UUID().uuidString)"
        SideloadSafeStorage.saveDeviceToken(sampleToken, defaults: defaultsA)
        XCTAssertEqual(SideloadSafeStorage.loadDeviceToken(defaults: defaultsA), sampleToken)
        SideloadSafeStorage.deleteDeviceToken(defaults: defaultsA)
        XCTAssertNil(SideloadSafeStorage.loadDeviceToken(defaults: defaultsA))

        // Isolated recent searches & prefix sanitization
        XCTAssertEqual(SideloadSafeStorage.loadRecentSearches(defaults: defaultsA), [])
        _ = SideloadSafeStorage.recordRecentSearch("  Dune  ", defaults: defaultsA)
        _ = SideloadSafeStorage.recordRecentSearch("Lykkeland", defaults: defaultsA)
        XCTAssertEqual(SideloadSafeStorage.recordRecentSearch("dune", defaults: defaultsA), ["dune", "Lykkeland"])
        XCTAssertEqual(SideloadSafeStorage.loadRecentSearches(defaults: defaultsB), [])
        defaultsA.set(["legevakta", "legevak", "legev", "lege", "a", "Dune", "dune", "Exit"], forKey: SideloadSafeStorage.recentSearchesKey)
        XCTAssertEqual(SideloadSafeStorage.loadRecentSearches(defaults: defaultsA), ["legevakta", "Dune", "Exit"])
        _ = SideloadSafeStorage.recordRecentSearch("tarza", defaults: defaultsA)
        XCTAssertEqual(SideloadSafeStorage.recordRecentSearch("Tarzan", defaults: defaultsA), ["Tarzan", "legevakta", "Dune", "Exit"])
        XCTAssertEqual(SideloadSafeStorage.sanitizeRecentSearches(["Dune", "Dune: Part Two"], maxCount: 8), ["Dune", "Dune: Part Two"])
        XCTAssertEqual(SideloadSafeStorage.sanitizeRecentSearches(["Åse", "ås", "Øyvind", "øy", "Ærlig", "ær"], maxCount: 8), ["Åse", "Øyvind", "Ærlig"])
        XCTAssertEqual(SideloadSafeStorage.sanitizeRecentSearches(["ås", "Åse"], maxCount: 8), ["ås", "Åse"])
        XCTAssertEqual(SideloadSafeStorage.sanitizeRecentSearches(["Dune", "Exit"], maxCount: 0), [])
        XCTAssertEqual(SideloadSafeStorage.sanitizeRecentSearches((1...12).map { "Tittel \($0)" }), (1...8).map { "Tittel \($0)" })
        XCTAssertEqual(SideloadSafeStorage.sanitizeRecentSearches(["A", "B", "C", "D"].map { "\($0)\($0)" }, maxCount: 2), ["AA", "BB"])
        SideloadSafeStorage.clearRecentSearches(defaults: defaultsA)
        XCTAssertEqual(SideloadSafeStorage.loadRecentSearches(defaults: defaultsA), [])

        // Locked allowSelfSignedLanTLS = true in ServerSessionCore
        defaultsA.set(false, forKey: SideloadSafeStorage.allowSelfSignedLanTLSKey)
        let lockedSession = ServerSessionCore(defaults: defaultsA, platform: SpySessionPlatformAdapter())
        XCTAssertTrue(lockedSession.allowSelfSignedLanTLS)
        lockedSession.allowSelfSignedLanTLS = false
        XCTAssertTrue(lockedSession.allowSelfSignedLanTLS)
        XCTAssertTrue(defaultsA.bool(forKey: SideloadSafeStorage.allowSelfSignedLanTLSKey))
    }

    // MARK: - ServerSessionCore Pairing, Failover & Lifecycle Races

    @MainActor
    private static func drainUnpairDiskSWRClear() async {
        await Task.yield()
        try? await Task.sleep(nanoseconds: 25_000_000)
        await DiskSWRStore.clearAllAsync()
    }

    @MainActor
    func testServerSessionCorePairingShortTokenGuardAndFailoverProfileSync() async throws {
        try await DiskSWRTestGate.shared.withLock { @MainActor in
            await DiskSWRStore.clearAllAsync()
            let primaryHost = "primary-\(UUID().uuidString.lowercased()).invalid"
            let backupHost = "backup-\(UUID().uuidString.lowercased()).invalid"
            let suite = "luna.v1.test.session.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer {
                LunaCoreMockURLProtocol.unregister(host: primaryHost)
                LunaCoreMockURLProtocol.unregister(host: backupHost)
                defaults.removePersistentDomain(forName: suite)
            }

            do {
                let patchStatus = CoreLockedBox(500)
                LunaCoreMockURLProtocol.register(host: primaryHost) { req in
                    if req.url?.path == "/api/tv/v2/bootstrap" { throw URLError(.cannotConnectToHost) }
                    let url = try XCTUnwrap(req.url)
                    let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: patchStatus.get(), httpVersion: nil, headerFields: nil))
                    return (resp, Data(#"{"error":"sync error"}"#.utf8))
                }
                LunaCoreMockURLProtocol.register(host: backupHost) { req in
                    let url = try XCTUnwrap(req.url)
                    if url.path == "/api/tv/v2/bootstrap" {
                        let json = #"{"ok":true,"device":{"deviceId":"dev-1","deviceName":"Loft TV","roomName":"Loft","hardwareProfile":"hdr10-512","hardwareProfileExplicit":false,"speakerLayout":"5.1.2","atmosphere":"cinema"},"defaultRooms":[{"roomName":"Loft","hardwareProfile":"hdr10-512","atmosphere":"cinema","speakerLayout":"5.1.2"}]}"#
                        let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                        return (resp, Data(json.utf8))
                    }
                    let code = patchStatus.get()
                    if code == -999 { throw URLError(.cancelled) }
                    let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil))
                    return (resp, Data(#"{"ok":false,"error":"sync failed"}"#.utf8))
                }

                let spy = SpySessionPlatformAdapter()
                let core = ServerSessionCore(defaults: defaults, platform: spy)
                core.overrideSyncDebounceNs = 10_000_000

                // Short token (< 8 chars) skips secret registration
                let primaryURL = try XCTUnwrap(URL(string: "https://\(primaryHost):8920"))
                core.completePairing(
                    baseURL: primaryURL,
                    token: "short",
                    pairedDevice: TvPairedDeviceInfo(deviceId: core.deviceID, deviceName: "Stua TV", roomName: "Stua", hardwareProfile: "hdr10-512", speakerLayout: "5.1.2")
                )
                XCTAssertTrue(core.isPaired)
                XCTAssertTrue(spy.state.withLock { $0.registeredSecrets }.isEmpty)

                // Valid token registers secret and fails over to backupHost
                let secretToken = "super-secret-bearer-token-9999"
                core.completePairing(
                    baseURL: primaryURL,
                    token: secretToken,
                    pairedDevice: TvPairedDeviceInfo(deviceId: core.deviceID, deviceName: "Old TV", roomName: "Stua", hardwareProfile: "dv-fel-714", capabilities: DeviceHardwareCapabilities.asTvCapabilities)
                )
                core.setFallbackServerURL("https://\(backupHost):8920")

                let failedOver = await core.probeAndFailoverServerURLIfNeeded(timeoutSeconds: 2.0)
                XCTAssertTrue(failedOver)
                XCTAssertEqual(core.serverBaseURL?.host?.lowercased(), backupHost)
                XCTAssertEqual(core.roomName, "Loft")
                XCTAssertFalse(core.isHardwareProfileExplicit)
                await core.capabilitiesSyncTask?.value

                // Non-fatal 500 logs redacted warning; cancellation is silent; 401 unpairs cleanly
                core.comfort.hdrSubtitlePreset = .soft50
                await core.overrideSyncTask?.value
                let warnings = spy.state.withLock { $0.warnings }
                XCTAssertEqual(warnings.count, 1)
                XCTAssertTrue(warnings[0].contains("http_status=500"))
                XCTAssertFalse(warnings[0].contains(secretToken))
                XCTAssertFalse(warnings[0].contains(backupHost))

                patchStatus.set(-999)
                core.setRoomAndProfile(roomName: "Loft", hardwareProfile: "hdr10-512")
                await core.profileSyncTask?.value
                XCTAssertTrue(core.isPaired)

                patchStatus.set(401)
                core.setRoomAndProfile(roomName: "Loft", hardwareProfile: "hdr10-512")
                await core.profileSyncTask?.value
                XCTAssertFalse(core.isPaired)
                XCTAssertEqual(spy.state.withLock { $0.unregisteredSecrets }, [secretToken])

                core.resetAllConnectionSettings()
                XCTAssertNil(core.serverBaseURL)
                XCTAssertNil(core.fallbackServerURL)
                await Self.drainUnpairDiskSWRClear()
            } catch {
                await Self.drainUnpairDiskSWRClear()
                throw error
            }
        }
    }

    @MainActor
    func testServerSessionCoreRepairingAndUnpairMidFlightRaces() async throws {
        try await DiskSWRTestGate.shared.withLock { @MainActor in
            await DiskSWRStore.clearAllAsync()
            let hostA = "race-a-\(UUID().uuidString.lowercased()).invalid"
            let hostB = "race-b-\(UUID().uuidString.lowercased()).invalid"
            let suite = "luna.v1.test.race.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer {
                LunaCoreMockURLProtocol.unregister(host: hostA)
                LunaCoreMockURLProtocol.unregister(host: hostB)
                defaults.removePersistentDomain(forName: suite)
            }

            do {
                let gateA = WireGate()
                LunaCoreMockURLProtocol.register(host: hostA, background: true) { req in
                    gateA.suspendHandlerOnWire()
                    let url = try XCTUnwrap(req.url)
                    let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil))
                    return (resp, Data(#"{"ok":false,"error":"unauthorized"}"#.utf8))
                }
                LunaCoreMockURLProtocol.register(host: hostB, background: true) { req in
                    let url = try XCTUnwrap(req.url)
                    let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                    return (resp, Data(#"{"ok":true}"#.utf8))
                }

                let spy = SpySessionPlatformAdapter()
                let core = ServerSessionCore(defaults: defaults, platform: spy)
                core.overrideSyncDebounceNs = 1_000_000
                let urlA = try XCTUnwrap(URL(string: "https://\(hostA):8920"))
                let urlB = try XCTUnwrap(URL(string: "https://\(hostB):8920"))

                core.completePairing(
                    baseURL: urlA,
                    token: "host-a-token-12345678",
                    pairedDevice: TvPairedDeviceInfo(deviceId: core.deviceID, deviceName: "Host A", roomName: "Stua", hardwareProfile: "hdr10-512")
                )
                core.comfort.hdrSubtitlePreset = .soft50
                await gateA.waitUntilRequestOnWire()
                let suspendedTask = try XCTUnwrap(core.overrideSyncTask)

                core.completePairing(
                    baseURL: urlB,
                    token: "host-b-token-87654321",
                    pairedDevice: TvPairedDeviceInfo(deviceId: core.deviceID, deviceName: "Host B", roomName: "Loft", hardwareProfile: "dv-fel-714")
                )
                gateA.release()
                await suspendedTask.value
                XCTAssertTrue(core.isPaired)
                XCTAssertEqual(core.deviceToken, "host-b-token-87654321")
                XCTAssertEqual(core.serverBaseURL, urlB)

                // Unpair while refreshProfileFromServer is suspended on wire ignores 200 OK ghost payload
                let refreshGate = WireGate()
                LunaCoreMockURLProtocol.register(host: hostB, background: true) { req in
                    refreshGate.suspendHandlerOnWire()
                    let url = try XCTUnwrap(req.url)
                    let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                    return (resp, Data(#"{"ok":true,"device":{"deviceId":"ghost","deviceName":"GhostTV","roomName":"GhostRoom","hardwareProfile":"hdr10-512","atmosphere":"cinema"}}"#.utf8))
                }
                let refreshTask = Task { @MainActor in await core.refreshProfileFromServer() }
                await refreshGate.waitUntilRequestOnWire()
                core.unpairDevice()
                refreshGate.release()
                await refreshTask.value

                XCTAssertFalse(core.isPaired)
                XCTAssertNil(core.deviceToken)
                XCTAssertEqual(core.roomName, "Loft")
                XCTAssertNil(core.serverAtmosphere)
                await Self.drainUnpairDiskSWRClear()
            } catch {
                await Self.drainUnpairDiskSWRClear()
                throw error
            }
        }
    }

    @MainActor
    func testServerSessionCoreDetectedCapabilitiesSyncAndRevocationGuard() async throws {
        let host = "cap-sync-\(UUID().uuidString.lowercased()).invalid"
        let suite = "luna.v1.test.capsync.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            LunaCoreMockURLProtocol.unregister(host: host)
            defaults.removePersistentDomain(forName: suite)
        }

        let patchPayloads = CoreLockedBox<[String]>([])
        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            if req.httpMethod == "PATCH" && url.path == "/api/tv/v2/device/profile" {
                let body = LunaCoreMockURLProtocol.bodyString(for: req)
                patchPayloads.withLock { $0.append(body) }
            }
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (resp, Data(#"{"ok":true}"#.utf8))
        }

        let spy = SpySessionPlatformAdapter()
        let hdr10Caps = TvDeviceCapabilities(
            supportsHardwareAv1: true, physicalMemoryGB: 8,
            supportsHdr: true, supportsDolbyVision: false, supportsHdr10: true, supportsHlg: true,
            supportsAtmos: true, maxAudioChannels: 6
        )
        spy.state.withLock { $0.capabilities = hdr10Caps }

        let core = ServerSessionCore(defaults: defaults, platform: spy)
        core.overrideSyncDebounceNs = 5_000_000
        let url = try XCTUnwrap(URL(string: "https://\(host):8920"))
        core.completePairing(
            baseURL: url,
            token: "cap-sync-token-12345678",
            pairedDevice: TvPairedDeviceInfo(deviceId: core.deviceID, deviceName: "A19 TV", roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")
        )
        // Auto mode resolves to Stua (5.1.2) on HDR10-only HDMI EDID
        XCTAssertEqual(core.roomName, "Stua")
        XCTAssertEqual(core.hardwareProfile, "hdr10-512")
        XCTAssertEqual(core.effectiveRoomSpeakerLayout, "5.1.2")

        XCTAssertFalse(core.refreshDetectedDeviceCapabilities())
        await core.capabilitiesSyncTask?.value
        XCTAssertEqual(patchPayloads.withLock { $0.count }, 1)
        let firstPatch = patchPayloads.withLock { $0[0] }
        XCTAssertTrue(firstPatch.contains("\"supportsDolbyVision\":false"))
        XCTAssertFalse(firstPatch.contains("\"roomName\""))
        XCTAssertFalse(firstPatch.contains("\"hardwareProfile\""))

        // Transient tvOS background revocation (all false) neither switches profile nor emits a bogus PATCH
        let revokedCaps = TvDeviceCapabilities(
            supportsHardwareAv1: true, physicalMemoryGB: 8,
            supportsHdr: false, supportsDolbyVision: false, supportsHdr10: false, supportsHlg: false
        )
        spy.state.withLock { $0.capabilities = revokedCaps }
        XCTAssertTrue(core.refreshDetectedDeviceCapabilities())
        XCTAssertEqual(core.roomName, "Kjellerstua")
        XCTAssertEqual(patchPayloads.withLock { $0.count }, 1)

        // Real Dolby Vision display restores Kjellerstua (7.1.4) and syncs capabilities without overwriting paired room
        let dvCaps = TvDeviceCapabilities(
            supportsHardwareAv1: true, physicalMemoryGB: 8,
            supportsHdr: true, supportsDolbyVision: true, supportsHdr10: true, supportsHlg: true,
            supportsAtmos: true, maxAudioChannels: 8
        )
        spy.state.withLock { $0.capabilities = dvCaps }
        XCTAssertFalse(core.refreshDetectedDeviceCapabilities())
        await core.capabilitiesSyncTask?.value
        XCTAssertEqual(core.roomName, "Kjellerstua")
        XCTAssertEqual(core.hardwareProfile, "dv-fel-714")
        XCTAssertEqual(patchPayloads.withLock { $0.count }, 2)
        let secondPatch = patchPayloads.withLock { $0[1] }
        XCTAssertTrue(secondPatch.contains("\"supportsDolbyVision\":true"))
        XCTAssertFalse(secondPatch.contains("\"roomName\""))
        XCTAssertFalse(secondPatch.contains("\"hardwareProfile\""))

        // Locking to .stua updates local room/profile and syncs roomProfileLock override without mutating paired room on server
        core.comfort.roomProfileLock = .stua
        await core.overrideSyncTask?.value
        XCTAssertEqual(core.roomName, "Stua")
        XCTAssertEqual(core.hardwareProfile, "hdr10-512")
        XCTAssertEqual(patchPayloads.withLock { $0.count }, 3)
        let thirdPatch = patchPayloads.withLock { $0[2] }
        XCTAssertTrue(thirdPatch.contains("\"roomProfileLock\":\"stua\""))
        XCTAssertFalse(thirdPatch.contains("\"roomName\""))
        XCTAssertFalse(thirdPatch.contains("\"hardwareProfile\""))

        // setRoomAndProfile while locked to .kjellerstua preserves active Kjellerstua profile locally and sends paired room to server
        core.comfort.roomProfileLock = .kjellerstua
        await core.overrideSyncTask?.value
        XCTAssertEqual(core.roomName, "Kjellerstua")
        let lockPatch = patchPayloads.withLock { $0.last ?? "" }
        XCTAssertTrue(lockPatch.contains("\"roomProfileLock\":\"kjellerstua\""))
        XCTAssertFalse(lockPatch.contains("\"roomName\""))
        XCTAssertFalse(lockPatch.contains("\"hardwareProfile\""))

        core.setRoomAndProfile(roomName: "Stua", hardwareProfile: "hdr10-512")
        XCTAssertEqual(core.roomName, "Kjellerstua")
        XCTAssertEqual(core.hardwareProfile, "dv-fel-714")
        await core.profileSyncTask?.value
        let roomPatch = patchPayloads.withLock { $0.last ?? "" }
        XCTAssertTrue(roomPatch.contains("\"roomName\":\"Stua\""))
        XCTAssertTrue(roomPatch.contains("\"hardwareProfile\":\"hdr10-512\""))
        XCTAssertFalse(core.refreshDetectedDeviceCapabilities())
        XCTAssertEqual(core.roomName, "Kjellerstua")
        spy.state.withLock { $0.capabilities = revokedCaps }
        core.comfort.roomProfileLock = .auto
        await core.overrideSyncTask?.value
        XCTAssertEqual(core.roomName, "Stua")
        XCTAssertEqual(core.hardwareProfile, "hdr10-512")

        // Gap 1: syncFromBootstrap with locked .stua + storedHardwareProfile preserves paired Kjellerstua in memory and UserDefaults across unlock & offline relaunch
        spy.state.withLock { $0.capabilities = dvCaps }
        let lockedBootstrapDevice = TvPairedDeviceInfo(
            deviceId: core.deviceID,
            deviceName: "A19 TV",
            roomName: "Stua",
            hardwareProfile: "hdr10-512",
            equipmentLabel: "Samsung Frame · HDR10+ · 5.1.2",
            atmosphere: "living",
            speakerLayout: "5.1.2",
            overrides: TvDeviceOverrides(dualLayerOverride: "auto", speakerLayoutOverride: "auto", roomProfileLock: "stua"),
            capabilities: dvCaps,
            storedRoomName: "Kjellerstua",
            storedHardwareProfile: "dv-fel-714"
        )
        core.syncFromBootstrap(lockedBootstrapDevice, defaultRooms: HardwareProfilePreset.fallbackRooms)
        XCTAssertEqual(core.comfort.roomProfileLock, .stua)
        XCTAssertEqual(core.roomName, "Stua")
        XCTAssertEqual(core.hardwareProfile, "hdr10-512")
        XCTAssertEqual(defaults.string(forKey: SideloadSafeStorage.roomNameKey), "Kjellerstua")
        XCTAssertEqual(defaults.string(forKey: SideloadSafeStorage.hardwareProfileKey), "dv-fel-714")

        spy.state.withLock { $0.capabilities = revokedCaps }
        core.comfort.roomProfileLock = .auto
        await core.overrideSyncTask?.value
        XCTAssertEqual(core.roomName, "Kjellerstua")
        XCTAssertEqual(core.hardwareProfile, "dv-fel-714")
        XCTAssertEqual(core.effectiveRoomSpeakerLayout, "7.1.4")
        let offlineRecovered = ServerSessionCore(defaults: defaults, platform: spy)
        XCTAssertEqual(offlineRecovered.roomName, "Kjellerstua")
        XCTAssertEqual(offlineRecovered.hardwareProfile, "dv-fel-714")

        // Gap 2: effectiveRoomSpeakerLayout + ComfortPreferences sync clamp to 5.1.2 (maxCh <= 6) and 2.0 (supportsAtmos == false) under .auto
        let dvWith512Audio = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsHdr10: true, supportsHlg: true, supportsAtmos: true, maxAudioChannels: 6)
        spy.state.withLock { $0.capabilities = dvWith512Audio }
        _ = core.refreshDetectedDeviceCapabilities()
        await core.capabilitiesSyncTask?.value
        XCTAssertEqual(core.hardwareProfile, "dv-fel-714")
        XCTAssertEqual(core.effectiveRoomSpeakerLayout, "5.1.2")
        XCTAssertEqual(core.comfort.roomAutoSpeakerLayout, "5.1.2")
        XCTAssertEqual(core.comfort.effectiveSpeakerLayout, "5.1.2")

        let dvWithStereoAudio = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsHdr10: true, supportsHlg: true, supportsAtmos: false, maxAudioChannels: 2)
        spy.state.withLock { $0.capabilities = dvWithStereoAudio }
        _ = core.refreshDetectedDeviceCapabilities()
        await core.capabilitiesSyncTask?.value
        XCTAssertEqual(core.effectiveRoomSpeakerLayout, "2.0")
        XCTAssertEqual(core.comfort.roomAutoSpeakerLayout, "2.0")
        XCTAssertEqual(core.comfort.effectiveSpeakerLayout, "2.0")

        // Case G: syncFromBootstrap with dv-fel-714 + stale server speakerLayout "2.0" upgrades to "7.1.4" on 8ch HDMI hot-plug
        let stereoBootstrapDv = TvPairedDeviceInfo(
            deviceId: core.deviceID, deviceName: "A19 TV", roomName: "Kjellerstua",
            hardwareProfile: "dv-fel-714", speakerLayout: "2.0",
            overrides: TvDeviceOverrides(dualLayerOverride: "auto", speakerLayoutOverride: "auto", roomProfileLock: "auto"),
            capabilities: dvWithStereoAudio
        )
        core.syncFromBootstrap(stereoBootstrapDv, defaultRooms: HardwareProfilePreset.fallbackRooms)
        XCTAssertEqual(core.effectiveRoomSpeakerLayout, "2.0")
        spy.state.withLock { $0.capabilities = dvCaps }
        _ = core.refreshDetectedDeviceCapabilities()
        await core.capabilitiesSyncTask?.value
        XCTAssertEqual(core.effectiveRoomSpeakerLayout, "7.1.4")
        XCTAssertEqual(core.comfort.effectiveSpeakerLayout, "7.1.4")

        // Gap 3: Non-HDMI audio routes (AirPods / Bluetooth) keep supportsAtmos/maxAudioChannels nil
        let nonHDMICaps = DeviceHardwareCapabilities.makeDetectedTvCapabilities(supportsHdr: true, supportsDolbyVision: true, supportsHdr10: true, supportsHlg: true, hasHDMI: false, maxAudioChannels: 2)
        XCTAssertNil(nonHDMICaps.supportsAtmos)
        XCTAssertNil(nonHDMICaps.maxAudioChannels)
        XCTAssertEqual(nonHDMICaps.supportsDolbyVision, true)

        let hdmiStereoCaps = DeviceHardwareCapabilities.makeDetectedTvCapabilities(supportsHdr: true, supportsDolbyVision: false, supportsHdr10: true, supportsHlg: true, hasHDMI: true, maxAudioChannels: 2)
        XCTAssertEqual(hdmiStereoCaps.supportsAtmos, false)
        XCTAssertEqual(hdmiStereoCaps.maxAudioChannels, 2)

        let hdmiAtmos512Caps = DeviceHardwareCapabilities.makeDetectedTvCapabilities(supportsHdr: true, supportsDolbyVision: true, supportsHdr10: true, supportsHlg: true, hasHDMI: true, maxAudioChannels: 6)
        XCTAssertEqual(hdmiAtmos512Caps.supportsAtmos, true)
        XCTAssertEqual(hdmiAtmos512Caps.maxAudioChannels, 6)

        // Bug 1: Unconfigured AVAudioSession (not .playback or !supportsMultichannelContent) never clamps HDMI audio to 2.0 / false
        let unreadySessionCaps = DeviceHardwareCapabilities.makeDetectedTvCapabilities(
            supportsHdr: true, supportsDolbyVision: true, supportsHdr10: true, supportsHlg: true,
            hasHDMI: true, maxAudioChannels: 2, isAudioSessionMultichannelReady: false
        )
        XCTAssertNil(unreadySessionCaps.supportsAtmos)
        XCTAssertNil(unreadySessionCaps.maxAudioChannels)
        XCTAssertEqual(unreadySessionCaps.supportsDolbyVision, true)

        XCTAssertNil(DeviceHardwareCapabilities.makeHDMIAudioCapabilities(isAudioSessionMultichannelReady: false, hasPureHDMIOutput: true, maxAudioChannels: 2))
        XCTAssertNil(DeviceHardwareCapabilities.makeHDMIAudioCapabilities(isAudioSessionMultichannelReady: true, hasPureHDMIOutput: false, maxAudioChannels: 2))
        let readyStereoHDMI = DeviceHardwareCapabilities.makeHDMIAudioCapabilities(isAudioSessionMultichannelReady: true, hasPureHDMIOutput: true, maxAudioChannels: 2)
        XCTAssertEqual(readyStereoHDMI?.supportsAtmos, false)
        XCTAssertEqual(readyStereoHDMI?.maxAudioChannels, 2)
        let readyAtmosHDMI = DeviceHardwareCapabilities.makeHDMIAudioCapabilities(isAudioSessionMultichannelReady: true, hasPureHDMIOutput: true, maxAudioChannels: 32)
        XCTAssertEqual(readyAtmosHDMI?.supportsAtmos, true)
        XCTAssertEqual(readyAtmosHDMI?.maxAudioChannels, 32)
    }

    @MainActor
    func testDeviceEventSocketLifecycleProfileUpdatedAndStartHandoff() async throws {
        let suite = "luna.v1.test.devws.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let host = "devws-\(UUID().uuidString.lowercased()).invalid"
        LunaCoreMockURLProtocol.register(host: host) { req in
            let url = try XCTUnwrap(req.url)
            let resp = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (resp, Data(#"{"ok":true}"#.utf8))
        }
        defer {
            LunaCoreMockURLProtocol.unregister(host: host)
            defaults.removePersistentDomain(forName: suite)
        }

        let conn = MockDeviceWSConnection()
        conn.pushText(#"{"type":"device.hello","deviceId":"dev-x","roomName":"Kjellerstua","pingIntervalMs":60000}"#)
        let transport = MockDeviceWSTransport { _, _ in conn }
        let spy = SpySessionPlatformAdapter()
        let core = ServerSessionCore(defaults: defaults, platform: spy, deviceEventTransport: transport)
        let baseURL = try XCTUnwrap(URL(string: "https://\(host):8920"))
        core.completePairing(
            baseURL: baseURL,
            token: "tok-devws-12345678",
            pairedDevice: TvPairedDeviceInfo(deviceId: core.deviceID, deviceName: "A19 TV", roomName: "Kjellerstua", hardwareProfile: "dv-fel-714")
        )
        XCTAssertFalse(core.isDeviceEventSocketConnected)

        core.setAppForegroundActive(true)
        for _ in 0..<80 where !core.isDeviceEventSocketConnected { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(core.isDeviceEventSocketConnected)
        XCTAssertEqual(transport.configs.withLock { $0.first?.wsPath }, "/api/tv/v2/ws/device")

        let nonceBefore = core.homeRefreshNonce
        let ignoredDevice = TvPairedDeviceInfo(deviceId: "other-device", deviceName: "X", roomName: "Stua", hardwareProfile: "hdr10-512")
        core.handleIncomingDeviceEvent(.profileUpdated(deviceId: "other-device", device: ignoredDevice, serverTime: nil))
        XCTAssertEqual(core.roomName, "Kjellerstua")

        let updatedDevice = TvPairedDeviceInfo(
            deviceId: core.deviceID, deviceName: "A19 TV", roomName: "Stua", hardwareProfile: "hdr10-512",
            overrides: TvDeviceOverrides(dualLayerOverride: "auto", speakerLayoutOverride: "auto", roomProfileLock: "stua")
        )
        core.handleIncomingDeviceEvent(.profileUpdated(deviceId: core.deviceID, device: updatedDevice, serverTime: nil))
        XCTAssertEqual(core.roomName, "Stua")
        XCTAssertEqual(core.hardwareProfile, "hdr10-512")
        XCTAssertEqual(core.homeRefreshNonce, nonceBefore + 1)

        var forwardedEvents: [TvDeviceSocketEvent] = []
        let token = UUID()
        core.registerActivePlayerEventHandler(token: token) { forwardedEvents.append($0) }
        core.handleIncomingDeviceEvent(.playbackCommand(sessionId: "sess-1", commandId: "cmd-ws-1", command: TvPendingCommand(type: "pause", commandId: "cmd-ws-1"), serverTime: nil))
        for _ in 0..<50 where conn.state.withLock({ $0.sentTexts.isEmpty }) { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(conn.state.withLock { $0.sentTexts.first ?? "" }.contains("cmd-ws-1"))
        XCTAssertEqual(forwardedEvents.count, 1)
        XCTAssertFalse(core.claimDeviceCommand(commandId: "cmd-ws-1"))

        let dismissBefore = core.handoffDismissNonce
        let handoffCmd = TvPendingCommand(
            type: "start_handoff", commandId: "cmd-ho-1", itemId: "movie:tmdb:550", title: "Fight Club",
            startPositionSeconds: 1234, candidateId: "cand-2", prepareToken: "prep-ho-1"
        )
        core.handleIncomingDeviceEvent(.playbackCommand(sessionId: "", commandId: "cmd-ho-1", command: handoffCmd, serverTime: nil))
        XCTAssertEqual(core.handoffDismissNonce, dismissBefore + 1)
        XCTAssertEqual(core.pendingHandoffPlaybackTarget?.itemId, "movie:tmdb:550")
        XCTAssertEqual(core.pendingHandoffPlaybackTarget?.startPositionSeconds, 1234)
        XCTAssertEqual(core.pendingHandoffPlaybackTarget?.candidateId, "cand-2")
        XCTAssertEqual(core.pendingHandoffPlaybackTarget?.prepareToken, "prep-ho-1")

        core.promotePendingHandoffPlaybackTarget()
        XCTAssertNil(core.pendingHandoffPlaybackTarget)
        XCTAssertEqual(core.activePlaybackTarget?.itemId, "movie:tmdb:550")

        core.setAppForegroundActive(false)
        XCTAssertFalse(core.isDeviceEventSocketConnected)
        XCTAssertTrue(conn.state.withLock { $0.closeCodes.contains(1000) })
    }
}
