import AVKit
import CoreMedia
import CoreVideo
import Foundation
import QuartzCore
import UIKit
import LunaEngine

private final class MenuDisplayLinkTarget: NSObject {
    let onTick: (CADisplayLink) -> Void

    init(onTick: @escaping (CADisplayLink) -> Void) {
        self.onTick = onTick
    }

    @objc func handleTick(_ link: CADisplayLink) {
        onTick(link)
    }
}

enum MenuHDRDynamicRange: Equatable, Sendable {
    case pqHDR
    case hlg
    case dolbyVision

    init?(videoFormat: LunaVideoFormat) {
        switch videoFormat {
        case .sdr: return nil
        case .hdr10, .hdr10Plus: self = .pqHDR
        case .hlg: self = .hlg
        case .dolbyVision: self = .dolbyVision
        }
    }
}

@MainActor
final class TVDisplayCriteriaDriver: DisplayCriteriaDriving {
    private var isHoldingDisplayCriteriaReset: Bool = false
    private var pendingResetCheck: (@MainActor () -> Bool)?
    private var pendingResetAction: (@MainActor () -> Void)?
    fileprivate(set) var cachedMenuRefreshRateHz: Float?
    fileprivate(set) var appliedMenuDisplayCriteriaState: (refreshRateHz: Float, dynamicRange: MenuHDRDynamicRange)?
    fileprivate(set) var lastAppliedMenuDisplayCriteria: AVDisplayCriteria?
    private var menuRateDisplayLink: CADisplayLink?
    private var menuRateTickCount: Int = 0

    var effectiveMenuRefreshRateHz: Float {
        cachedMenuRefreshRateHz ?? PlayerAudioSessionCoordinator.fallbackMenuRefreshRateHz
    }

    private nonisolated static func canSampleMenuRefreshRate(
        hasPreferredDisplayCriteria: Bool,
        isDisplayModeSwitchInProgress: Bool,
        hasActivePlayback: Bool
    ) -> Bool {
        !hasPreferredDisplayCriteria && !isDisplayModeSwitchInProgress && !hasActivePlayback
    }

    @discardableResult
    func recordSampledMenuRefreshRate(
        rawHz: Double,
        hasPreferredDisplayCriteria: Bool,
        isDisplayModeSwitchInProgress: Bool,
        hasActivePlayback: Bool
    ) -> Bool {
        guard Self.canSampleMenuRefreshRate(
            hasPreferredDisplayCriteria: hasPreferredDisplayCriteria,
            isDisplayModeSwitchInProgress: isDisplayModeSwitchInProgress,
            hasActivePlayback: hasActivePlayback
        ), let snapped = PlayerAudioSessionCoordinator.snappedMenuRefreshRate(fromHz: rawHz) else {
            return false
        }
        cachedMenuRefreshRateHz = snapped
        return true
    }

    func sampleMenuRefreshRateIfIdle(hasActivePlayback: Bool, force: Bool) {
        guard (force || cachedMenuRefreshRateHz == nil),
              menuRateDisplayLink == nil,
              let window = Self.activeKeyWindow() else {
            return
        }
        let dm = window.avDisplayManager
        guard Self.canSampleMenuRefreshRate(
            hasPreferredDisplayCriteria: dm.preferredDisplayCriteria != nil,
            isDisplayModeSwitchInProgress: dm.isDisplayModeSwitchInProgress,
            hasActivePlayback: hasActivePlayback
        ) else {
            return
        }

        menuRateTickCount = 0
        let target = MenuDisplayLinkTarget { [weak self] link in
            MainActor.assumeIsolated {
                guard let self else {
                    link.invalidate()
                    return
                }
                self.handleMenuDisplayLinkTick(link)
            }
        }
        let link = CADisplayLink(target: target, selector: #selector(MenuDisplayLinkTarget.handleTick(_:)))
        menuRateDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func handleMenuDisplayLinkTick(_ link: CADisplayLink) {
        guard let window = Self.activeKeyWindow() else {
            stopMenuRateSampling()
            return
        }
        let dm = window.avDisplayManager
        guard Self.canSampleMenuRefreshRate(
            hasPreferredDisplayCriteria: dm.preferredDisplayCriteria != nil,
            isDisplayModeSwitchInProgress: dm.isDisplayModeSwitchInProgress,
            hasActivePlayback: false
        ) else {
            stopMenuRateSampling()
            return
        }

        menuRateTickCount += 1
        if menuRateTickCount > 8 {
            stopMenuRateSampling()
            return
        }

        guard link.timestamp > 0 else { return }
        let dt = link.targetTimestamp - link.timestamp
        guard dt > 0 else { return }

        _ = recordSampledMenuRefreshRate(
            rawHz: 1.0 / dt,
            hasPreferredDisplayCriteria: false,
            isDisplayModeSwitchInProgress: false,
            hasActivePlayback: false
        )
        stopMenuRateSampling()
    }

    private func stopMenuRateSampling() {
        menuRateDisplayLink?.invalidate()
        menuRateDisplayLink = nil
        menuRateTickCount = 0
    }

    func cancelDeferredDisplayCriteriaReset() {
        isHoldingDisplayCriteriaReset = false
        pendingResetCheck = nil
        pendingResetAction = nil
        appliedMenuDisplayCriteriaState = nil
        lastAppliedMenuDisplayCriteria = nil
    }

    func applyMenu60HzHDRCriteriaIfNeeded(videoFormat: LunaVideoFormat) {
        guard let window = Self.activeKeyWindow() else {
            return
        }
        let displayManager = window.avDisplayManager
        applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: videoFormat,
            isDisplayCriteriaMatchingEnabled: displayManager.isDisplayCriteriaMatchingEnabled,
            currentDisplayCriteria: { displayManager.preferredDisplayCriteria },
            setDisplayCriteria: { displayManager.preferredDisplayCriteria = $0 }
        )
    }

    func applyMenu60HzCriteriaForMode(
        _ mode: MenuDisplayMode,
        outgoingVideoFormat: LunaVideoFormat,
        supportsDolbyVision: Bool
    ) {
        switch mode.effectiveMode(supportsDolbyVision: supportsDolbyVision) {
        case .dolbyVision60Hz:
            applyMenu60HzHDRCriteriaIfNeeded(videoFormat: .dolbyVision)
        case .preserveHDR60HzQMS:
            applyMenu60HzHDRCriteriaIfNeeded(videoFormat: outgoingVideoFormat)
        case .sdr60Hz, .preserveExactMatch:
            break
        }
    }

    func applyMenu60HzHDRCriteriaIfNeeded(
        videoFormat: LunaVideoFormat,
        isDisplayCriteriaMatchingEnabled: Bool,
        currentDisplayCriteria: () -> AVDisplayCriteria?,
        setDisplayCriteria: (AVDisplayCriteria?) -> Void
    ) {
        guard isDisplayCriteriaMatchingEnabled,
              let targetRange = MenuHDRDynamicRange(videoFormat: videoFormat),
              let desc = PlayerAudioSessionCoordinator.hdrMenuFormatDescription(for: videoFormat) else {
            return
        }
        stopMenuRateSampling()

        let targetRate = effectiveMenuRefreshRateHz
        let candidate = AVDisplayCriteria(
            refreshRate: targetRate,
            formatDescription: desc
        )
        let existing = currentDisplayCriteria()
        let matchesCandidate = existing != nil && (existing === candidate || existing == candidate)
        let matchesLastApplied = existing != nil
            && lastAppliedMenuDisplayCriteria != nil
            && (existing === lastAppliedMenuDisplayCriteria || existing == lastAppliedMenuDisplayCriteria)
        guard PlayerAudioSessionCoordinator.shouldApplyMenuDisplayCriteria(
            hasCurrentCriteria: existing != nil,
            currentCriteriaMatchesCandidate: matchesCandidate,
            currentCriteriaMatchesLastApplied: matchesLastApplied,
            lastAppliedRefreshRate: appliedMenuDisplayCriteriaState?.refreshRateHz,
            lastAppliedDynamicRange: appliedMenuDisplayCriteriaState?.dynamicRange,
            targetRefreshRate: targetRate,
            targetDynamicRange: targetRange
        ) else {
            return
        }
        setDisplayCriteria(candidate)
        lastAppliedMenuDisplayCriteria = currentDisplayCriteria() ?? candidate
        appliedMenuDisplayCriteriaState = (targetRate, targetRange)
    }

    func holdDisplayCriteriaUntilBackground(engine: LunaPlaybackEngine) {
        holdDisplayCriteriaUntilBackground(
            shouldExecute: { [weak engine] in
                guard let engine else { return false }
                return engine.state == .idle
            },
            performReset: { [weak self, weak engine] in
                engine?.stop(resetDisplayCriteria: true)
                if let dm = Self.activeKeyWindow()?.avDisplayManager,
                   dm.preferredDisplayCriteria != nil {
                    dm.preferredDisplayCriteria = nil
                }
                self?.appliedMenuDisplayCriteriaState = nil
                self?.lastAppliedMenuDisplayCriteria = nil
            }
        )
    }

    func holdDisplayCriteriaUntilBackground(
        shouldExecute: @escaping @MainActor () -> Bool,
        performReset: @escaping @MainActor () -> Void
    ) {
        isHoldingDisplayCriteriaReset = false
        pendingResetCheck = nil
        pendingResetAction = nil
        isHoldingDisplayCriteriaReset = true
        pendingResetCheck = shouldExecute
        pendingResetAction = performReset
    }

    func flushDeferredDisplayCriteriaResetIfIdle() {
        guard isHoldingDisplayCriteriaReset else { return }
        if pendingResetCheck?() == true {
            executePendingResetIfEligible()
        }
    }

    func flushDeferredDisplayCriteriaResetIfIdle(engine: LunaPlaybackEngine) {
        guard isHoldingDisplayCriteriaReset else { return }
        if engine.state == .idle {
            executePendingResetIfEligible()
        }
    }

    private func executePendingResetIfEligible() {
        let shouldExecute = pendingResetCheck
        let action = pendingResetAction
        isHoldingDisplayCriteriaReset = false
        pendingResetCheck = nil
        pendingResetAction = nil
        if shouldExecute?() == true {
            action?()
            appliedMenuDisplayCriteriaState = nil
            lastAppliedMenuDisplayCriteria = nil
        }
    }

    private static func activeKeyWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }
}

extension PlayerAudioSessionCoordinator {
    fileprivate nonisolated static let fallbackMenuRefreshRateHz: Float = 60.0

    private var tvDriver: TVDisplayCriteriaDriver? {
        displayCriteriaDriver as? TVDisplayCriteriaDriver
    }

    var cachedMenuRefreshRateHz: Float? {
        tvDriver?.cachedMenuRefreshRateHz
    }

    var appliedMenuDisplayCriteriaState: (refreshRateHz: Float, dynamicRange: MenuHDRDynamicRange)? {
        tvDriver?.appliedMenuDisplayCriteriaState
    }

    var lastAppliedMenuDisplayCriteria: AVDisplayCriteria? {
        tvDriver?.lastAppliedMenuDisplayCriteria
    }

    var effectiveMenuRefreshRateHz: Float {
        tvDriver?.effectiveMenuRefreshRateHz ?? Self.fallbackMenuRefreshRateHz
    }

    nonisolated static func shouldResetHeldDisplayCriteriaOnScenePhase(
        isBackgroundScene: Bool,
        hasActivePlayback: Bool,
        engineState: LunaPlaybackState
    ) -> Bool {
        isBackgroundScene && !hasActivePlayback && engineState == .idle
    }

    /// Snaps a measured VSync refresh rate strictly to valid tvOS HDMI menu rates
    /// (`50.0`, `59.94`, or `60.0 Hz`), rejecting cinema rates and invalid zero ticks.
    nonisolated static func snappedMenuRefreshRate(fromHz rawHz: Double?) -> Float? {
        guard let rawHz, rawHz.isFinite, rawHz > 0 else { return nil }
        if (49.5...50.5).contains(rawHz) { return 50.0 }
        if (59.88..<59.97).contains(rawHz) { return Float(60_000.0 / 1_001.0) }
        if (59.97...60.5).contains(rawHz) { return 60.0 }
        return nil
    }

    nonisolated static func hdrMenuFormatDescription(for videoFormat: LunaVideoFormat) -> CMVideoFormatDescription? {
        guard videoFormat != .sdr else { return nil }
        let transferFunction: CFString = switch videoFormat {
        case .hlg:
            kCVImageBufferTransferFunction_ITU_R_2100_HLG
        case .hdr10, .hdr10Plus, .dolbyVision, .sdr:
            kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ
        }
        var extDict: [CFString: Any] = [
            kCMFormatDescriptionExtension_ColorPrimaries: kCVImageBufferColorPrimaries_ITU_R_2020,
            kCMFormatDescriptionExtension_TransferFunction: transferFunction,
            kCMFormatDescriptionExtension_YCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_2020,
        ]
        if videoFormat == .dolbyVision {
            var doviConfig = [UInt8](repeating: 0, count: 24)
            doviConfig[0] = 0x01
            doviConfig[1] = 0x00
            doviConfig[2] = 0x10
            doviConfig[3] = 0x4D // Profile 8.1 Level 9 (4K@60p)
            doviConfig[4] = 0x10
            extDict[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] = [
                "dvcC": Data(doviConfig),
            ] as NSDictionary
        }
        var formatDesc: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: (videoFormat == .dolbyVision) ? CMVideoCodecType(0x64766831) : kCMVideoCodecType_HEVC,
            width: 3840,
            height: 2160,
            extensions: extDict as NSDictionary,
            formatDescriptionOut: &formatDesc
        )
        return formatDesc
    }

    nonisolated static func shouldApplyMenuDisplayCriteria(
        hasCurrentCriteria: Bool,
        currentCriteriaMatchesCandidate: Bool,
        currentCriteriaMatchesLastApplied: Bool,
        lastAppliedRefreshRate: Float?,
        lastAppliedDynamicRange: MenuHDRDynamicRange?,
        targetRefreshRate: Float,
        targetDynamicRange: MenuHDRDynamicRange
    ) -> Bool {
        guard hasCurrentCriteria else { return true }
        if currentCriteriaMatchesCandidate { return false }
        guard let lastRate = lastAppliedRefreshRate,
              let lastRange = lastAppliedDynamicRange,
              abs(lastRate - targetRefreshRate) < 0.05,
              lastRange == targetDynamicRange else {
            return true
        }
        return !currentCriteriaMatchesLastApplied
    }

    @discardableResult
    func recordSampledMenuRefreshRate(
        rawHz: Double,
        hasPreferredDisplayCriteria: Bool,
        isDisplayModeSwitchInProgress: Bool,
        hasActivePlayback: Bool
    ) -> Bool {
        tvDriver?.recordSampledMenuRefreshRate(
            rawHz: rawHz,
            hasPreferredDisplayCriteria: hasPreferredDisplayCriteria,
            isDisplayModeSwitchInProgress: isDisplayModeSwitchInProgress,
            hasActivePlayback: hasActivePlayback
        ) ?? false
    }

    func applyMenu60HzHDRCriteriaIfNeeded(
        videoFormat: LunaVideoFormat,
        isDisplayCriteriaMatchingEnabled: Bool,
        currentDisplayCriteria: () -> AVDisplayCriteria?,
        setDisplayCriteria: (AVDisplayCriteria?) -> Void
    ) {
        tvDriver?.applyMenu60HzHDRCriteriaIfNeeded(
            videoFormat: videoFormat,
            isDisplayCriteriaMatchingEnabled: isDisplayCriteriaMatchingEnabled,
            currentDisplayCriteria: currentDisplayCriteria,
            setDisplayCriteria: setDisplayCriteria
        )
    }

    func holdDisplayCriteriaUntilBackground(
        shouldExecute: @escaping @MainActor () -> Bool,
        performReset: @escaping @MainActor () -> Void
    ) {
        tvDriver?.holdDisplayCriteriaUntilBackground(
            shouldExecute: shouldExecute,
            performReset: performReset
        )
    }
}
