import AVFoundation
import Foundation
import Observation
import UIKit
import AetherBridge
import os

private struct DarwinSessionPlatformAdapter: SessionPlatformAdapting {
    private static let logger = Logger(subsystem: "local.lunacore.luna", category: "SessionSync")

    func registerSecret(_ secret: String) {
        _ = EngineLog.registerSecret(secret)
    }

    func unregisterSecret(_ secret: String) {
        EngineLog.unregisterSecret(secret)
    }

    func discardEngineSessionCaches() {
        MainActor.assumeIsolated {
            AetherEngine.discardPrewarmedSources()
            AetherEngine.discardRetainedSessionCache()
        }
    }

    func flushDeferredDisplayCriteriaResetIfIdle() {
        MainActor.assumeIsolated {
            PlayerAudioSessionCoordinator.shared.flushDeferredDisplayCriteriaResetIfIdle()
        }
    }

    func applyLANServerTrustPolicy(configuredHost: String?, allowSelfSignedLanTLS: Bool) {
        if allowSelfSignedLanTLS {
            EngineTLS.serverTrustEvaluator = { space in
                ServerFailoverPolicy.shouldTrustServerHost(
                    space.host,
                    configuredHost: configuredHost,
                    allowSelfSignedLanTLS: true
                )
            }
        } else {
            EngineTLS.serverTrustEvaluator = nil
        }
    }

    func appVersionString() -> String {
        SideloadSafeStorage.currentAppVersionString()
    }

    func systemVersionString() -> String {
        MainActor.assumeIsolated {
            "tvOS \(UIDevice.current.systemVersion)"
        }
    }

    func hardwareModelString() -> String {
        var sysinfo = utsname()
        uname(&sysinfo)
        let machine = withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(validatingCString: $0)
            }
        }
        return machine ?? MainActor.assumeIsolated { UIDevice.current.model }
    }

    @MainActor
    func currentDeviceCapabilities() -> TvDeviceCapabilities {
        let display = AetherEngine.displayCapabilities
        let audio = AVAudioSession.sharedInstance()
        let maxChannels = max(audio.maximumOutputNumberOfChannels, audio.outputNumberOfChannels)
        let hasPureHDMI = PlayerAudioSessionCoordinator.isPureHDMIOutput(
            portTypes: audio.currentRoute.outputs.map(\.portType)
        )
        let isMultichannelReady = PlayerAudioSessionCoordinator.isMultichannelAudioSessionReady(audio)
        return DeviceHardwareCapabilities.makeDetectedTvCapabilities(
            supportsHdr: display.supportsHDR,
            supportsDolbyVision: display.supportsDolbyVision,
            supportsHdr10: display.supportsHDR10,
            supportsHdr10Plus: nil,
            supportsHlg: display.supportsHLG,
            hasHDMI: hasPureHDMI,
            maxAudioChannels: maxChannels,
            isAudioSessionMultichannelReady: isMultichannelReady
        )
    }

    func logNonFatalWarning(_ message: String) {
        Self.logger.warning("\(message, privacy: .public)")
    }

    func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String
    ) -> LunaCoreClient {
        LunaCoreClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: appVersion,
            osVersion: osVersion
        )
    }

    func makeClient(
        baseURL: URL,
        deviceID: String,
        deviceToken: String?,
        allowSelfSignedLanTLS: Bool,
        appVersion: String,
        osVersion: String,
        profileScope: String
    ) -> LunaCoreClient {
        LunaCoreClient(
            baseURL: baseURL,
            deviceID: deviceID,
            deviceToken: deviceToken,
            allowSelfSignedLanTLS: allowSelfSignedLanTLS,
            appVersion: appVersion,
            osVersion: osVersion,
            profileScope: profileScope
        )
    }
}

@MainActor
@Observable
final class AppSessionStore {
    let core: ServerSessionCore

    var serverBaseURL: URL? { core.serverBaseURL }
    var serverLocalHostnameURL: URL? { core.serverLocalHostnameURL }
    var fallbackServerURL: URL? { core.fallbackServerURL }
    var roomName: String {
        get { core.roomName }
        set { core.roomName = newValue }
    }
    var isRoomUnassigned: Bool { core.isRoomUnassigned }
    var hardwareProfile: String {
        get { core.hardwareProfile }
        set { core.hardwareProfile = newValue }
    }
    var detectedDeviceCapabilities: TvDeviceCapabilities { core.detectedDeviceCapabilities }
    var serverStorageSummary: TvLibraryStorageSummary? { core.serverStorageSummary }
    var homeRefreshNonce: Int { core.homeRefreshNonce }
    var catalogRefreshNonce: Int { core.catalogRefreshNonce }
    var libraryRefreshNonce: Int { core.libraryRefreshNonce }
    var detailRefreshNonce: Int { core.detailRefreshNonce }
    var lastContentInvalidation: TvContentInvalidationEvent? { core.lastContentInvalidation }
    var comfort: ComfortPreferences { core.comfort }

    var activePlaybackTarget: PlaybackLaunchRequest? {
        get { core.activePlaybackTarget }
        set { core.activePlaybackTarget = newValue }
    }

    var pendingHandoffPlaybackTarget: PlaybackLaunchRequest? {
        get { core.pendingHandoffPlaybackTarget }
        set { core.pendingHandoffPlaybackTarget = newValue }
    }

    var handoffDismissNonce: Int {
        core.handoffDismissNonce
    }

    var lastPlaybackStopReceipt: PlaybackStopReceipt? {
        core.lastPlaybackStopReceipt
    }

    var isPaired: Bool {
        core.isPaired
    }

    var pairingEpoch: UInt64 {
        core.pairingEpoch
    }

    var effectiveRoomAtmosphere: LunaRoomAtmosphere {
        if core.isRoomUnassigned {
            return .neutral
        }
        return LunaRoomAtmosphere.resolve(
            atmosphere: core.effectiveAtmosphereRawValue,
            hardwareProfile: core.hardwareProfile,
            roomName: core.roomName
        )
    }

    init(defaults: UserDefaults = .standard) {
        self.core = ServerSessionCore(defaults: defaults, platform: DarwinSessionPlatformAdapter())
    }

    init(previewConfiguration: PreviewLaunchConfiguration) {
        self.core = ServerSessionCore(
            previewConfiguration: previewConfiguration,
            platform: DarwinSessionPlatformAdapter()
        )
    }

    func loadRecentSearches() -> [String] { core.loadRecentSearches() }

    @discardableResult
    func recordRecentSearch(_ term: String) -> [String] { core.recordRecentSearch(term) }

    func clearRecentSearches() { core.clearRecentSearches() }

    func notifyContentMutated() { core.notifyContentMutated() }

    func recordPlaybackStopReceipt(_ receipt: PlaybackStopReceipt) {
        core.recordPlaybackStopReceipt(receipt)
    }

    func awaitPlaybackStopReceipt(
        for itemId: String,
        timeout: Duration = .seconds(3),
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        await core.awaitPlaybackStopReceipt(
            for: itemId,
            tmdbId: nil,
            timeout: timeout,
            recordedAfter: recordedAfter,
            excluding: preLaunchReceipt
        )
    }

    func awaitPlaybackStopReceipt(
        for itemId: String,
        tmdbId: Int?,
        timeout: Duration = .seconds(3),
        recordedAfter: Date?,
        excluding preLaunchReceipt: PlaybackStopReceipt?
    ) async -> PlaybackStopReceipt? {
        await core.awaitPlaybackStopReceipt(
            for: itemId,
            tmdbId: tmdbId,
            timeout: timeout,
            recordedAfter: recordedAfter,
            excluding: preLaunchReceipt
        )
    }

    func makeClient() -> LunaCoreClient? { core.makeClient() }

    func setFallbackServerURL(_ rawURL: String?) {
        core.setFallbackServerURL(rawURL)
    }

    @discardableResult
    func probeAndFailoverServerURLIfNeeded(timeoutSeconds: TimeInterval = 3.0) async -> Bool {
        await core.probeAndFailoverServerURLIfNeeded(timeoutSeconds: timeoutSeconds)
    }

    func completePairing(
        baseURL: URL,
        token: String,
        pairedDevice: TvPairedDeviceInfo,
        localHostnameURL: URL? = nil
    ) {
        core.completePairing(
            baseURL: baseURL,
            token: token,
            pairedDevice: pairedDevice,
            localHostnameURL: localHostnameURL
        )
    }

    func setAppForegroundActive(_ active: Bool) {
        core.setAppForegroundActive(active)
    }

    func registerActivePlayerEventHandler(
        token: UUID,
        handler: @escaping @MainActor (TvDeviceSocketEvent) -> Bool
    ) {
        core.registerActivePlayerEventHandler(token: token, handler: handler)
    }

    func unregisterActivePlayerEventHandler(token: UUID) {
        core.unregisterActivePlayerEventHandler(token: token)
    }

    @discardableResult
    func claimDeviceCommand(commandId: String?) -> Bool {
        core.claimDeviceCommand(commandId: commandId)
    }

    func acknowledgeDeviceCommand(sessionId: String?, commandId: String?) {
        core.acknowledgeDeviceCommand(sessionId: sessionId, commandId: commandId)
    }

    func promotePendingHandoffPlaybackTarget() {
        core.promotePendingHandoffPlaybackTarget()
    }

    func refreshProfileFromServer() async {
        await core.refreshProfileFromServer()
    }

    @discardableResult
    func refreshDetectedDeviceCapabilities(forceSync: Bool = false) -> Bool {
        core.refreshDetectedDeviceCapabilities(forceSync: forceSync)
    }

    nonisolated static func currentAppVersionString() -> String {
        SideloadSafeStorage.currentAppVersionString()
    }

    nonisolated static func currentAppVersionDisplayString() -> String {
        SideloadSafeStorage.currentAppVersionDisplayString()
    }

    func unpairDevice() { core.unpairDevice() }

    func resetAllConnectionSettings() { core.resetAllConnectionSettings() }

    static func currentSystemVersionString() -> String {
        "tvOS \(UIDevice.current.systemVersion)"
    }

    static func currentHardwareModelString() -> String {
        var sysinfo = utsname()
        uname(&sysinfo)
        let machine = withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(validatingCString: $0)
            }
        }
        return machine ?? UIDevice.current.model
    }
}

extension AppSessionStore: TabSessionContext, SearchSessionContext, PairingSessionContext {
    var hasActivePlayback: Bool {
        core.hasActivePlayback
    }

    func makeHomeClient() -> (any HomeClientProviding)? { core.makeHomeClient() }
    func makeCatalogClient() -> (any CatalogClientProviding)? { core.makeCatalogClient() }
    func makeLibraryClient() -> (any LibraryClientProviding)? { core.makeLibraryClient() }
    func makeSearchClient() -> (any SearchClientProviding)? { core.makeSearchClient() }

    func probeAndFailoverServerURLIfNeeded() async -> Bool {
        await core.probeAndFailoverServerURLIfNeeded()
    }

    var deviceMetadata: PairingDeviceMetadata {
        PairingDeviceMetadata(
            model: Self.currentHardwareModelString(),
            osVersion: Self.currentSystemVersionString(),
            appVersion: Self.currentAppVersionString()
        )
    }

    func makePairingClient(baseURL: URL) -> (any PairingClientProviding)? {
        core.makePairingClient(baseURL: baseURL)
    }
}
