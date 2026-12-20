import Foundation
import Observation
import UIKit
import LunaEngine

/// Owns Siri Remote touch scrubbing, ring-hold progressive seeking, coalesced `±10 s` seek,
/// chapter jumping, and isolated `PlayerScrubState` preview frame fetching.
@MainActor
@Observable
final class PlayerScrubController {
    var previewPlayheadOverrideSeconds: Double?
    var coalescedSeekDelta: Double = 0
    var coalescedSeekPreviewTarget: Double?
    var activeSeekTargetSeconds: Double?
    var seekGeneration: UInt64 = 0
    var isScrubbing: Bool = false
    let scrubState = PlayerScrubState()

    @ObservationIgnored weak var host: PlayerViewModel?
    @ObservationIgnored let engine: LunaPlaybackEngine
    @ObservationIgnored let transport: any PlayerTransportControlling

    @ObservationIgnored var wasPlayingBeforeScrub: Bool = false
    @ObservationIgnored var pendingScrubPreviewTarget: Double?
    @ObservationIgnored var scrubPreviewLoopTask: Task<Void, Never>?
    @ObservationIgnored weak var compositorPreviewView: LunaScrubPreviewView?
    @ObservationIgnored var lastCompositorPreviewPlacement: LunaScrubPreviewPlacement?
    @ObservationIgnored weak var lastCompositorPreviewView: LunaScrubPreviewView?
    @ObservationIgnored var coalescedSeekTask: Task<Void, Never>?
    @ObservationIgnored var chapterSeekTask: Task<Void, Never>?
    @ObservationIgnored var scrubCommitTask: Task<Void, Never>?
    @ObservationIgnored var scrubCommitToken: UInt64 = 0
    @ObservationIgnored var ringHoldLoopTask: Task<Void, Never>?
    @ObservationIgnored var serverTrickplayCacheSessionId: String?
    @ObservationIgnored var serverTrickplayFrames: [Int: CGImage] = [:]
    @ObservationIgnored var serverTrickplayLRUOrder: [Int] = []
    @ObservationIgnored var isServerTrickplayDisabledForSession: Bool = false
    @ObservationIgnored var activeTrickplayTask: Task<TvScrubFrameResult, any Error>?
    @ObservationIgnored var activeTrickplayBucket: Int?

    init(
        engine: LunaPlaybackEngine,
        transport: any PlayerTransportControlling
    ) {
        self.engine = engine
        self.transport = transport
    }

    func bindHost(_ host: PlayerViewModel) {
        self.host = host
    }

    var hasInFlightSeek: Bool {
        scrubCommitTask != nil ||
            chapterSeekTask != nil ||
            ringHoldLoopTask != nil ||
            (coalescedSeekTask != nil && activeSeekTargetSeconds != nil)
    }

    nonisolated static func clampedSeekTarget(_ rawSeconds: Double, durationSeconds: Double) -> Double {
        PlayerTimelinePolicy.clampedSeekTarget(rawSeconds, durationSeconds: durationSeconds)
    }

    func cancelRingHoldTask() {
        ringHoldLoopTask?.cancel()
        ringHoldLoopTask = nil
    }

    func cancelPendingScrubCommit() {
        scrubCommitToken &+= 1
        if scrubCommitTask != nil {
            activeSeekTargetSeconds = nil
        }
        scrubCommitTask?.cancel()
        scrubCommitTask = nil
    }

    func cancelAllSeekTasks(preserveCoalescedPreview: Bool = false) {
        let hadSeekState = hasInFlightSeek || activeSeekTargetSeconds != nil
        cancelPendingScrubCommit()
        cancelRingHoldTask()
        chapterSeekTask?.cancel()
        chapterSeekTask = nil
        coalescedSeekTask?.cancel()
        coalescedSeekTask = nil
        if !preserveCoalescedPreview {
            coalescedSeekDelta = 0
            coalescedSeekPreviewTarget = nil
            activeSeekTargetSeconds = nil
            if hadSeekState {
                seekGeneration &+= 1
            }
        }
    }

    private func canFinishScrubCommit(expectedToken: UInt64, expectedSessionId: String?) -> Bool {
        guard let host else { return false }
        return !Task.isCancelled &&
            scrubCommitToken == expectedToken &&
            !host.sessionController.isTeardownCompleted &&
            host.sessionController.fatalError == nil &&
            !host.sessionController.isResolving &&
            !host.sessionController.isSwitchingSource &&
            !host.restoreController.isRestoringFromBackground &&
            !isScrubbing &&
            host.restoreController.isForegroundActive &&
            !transport.needsForegroundVideoRestore &&
            host.sessionController.activeSession?.sessionId == expectedSessionId
    }

    func beginTouchScrub() {
        guard let host, !host.sessionController.isResolving,
              host.sessionController.effectiveDurationSeconds > 5 else {
            return
        }
        cancelAllSeekTasks()
        if !isScrubbing {
            let origin = max(0, transport.currentTime)
            wasPlayingBeforeScrub = (host.qosReporter.playbackPhase == .playing)
            if wasPlayingBeforeScrub {
                transport.pause()
            }
            scrubState.originSeconds = origin
            scrubState.targetSeconds = origin
            scrubState.previewImage = nil
            isScrubbing = true
            host.restoreController.updateIdleTimer(for: host.qosReporter.playbackPhase)
            enqueueScrubPreview(at: origin)
        }
    }

    func configurePreviewScrub(
        originSeconds: Double = 1122,
        targetSeconds: Double = 2145,
        previewImage: CGImage?
    ) {
        scrubState.originSeconds = originSeconds
        scrubState.targetSeconds = targetSeconds
        scrubState.previewImage = previewImage
        isScrubbing = true
    }

    func updateTouchScrub(deltaSeconds: Double) {
        guard isScrubbing else { return }
        let dur = max(1, host?.sessionController.effectiveDurationSeconds ?? 1)
        let clamped = min(max(0, scrubState.targetSeconds + deltaSeconds), max(0, dur - 0.5))
        scrubState.targetSeconds = clamped
        enqueueScrubPreview(at: clamped)
    }

    func stepTouchScrub(by deltaSeconds: Double) {
        updateTouchScrub(deltaSeconds: deltaSeconds)
    }

    func beginRingHoldScrub(direction: Int) {
        guard let host, !host.sessionController.isResolving,
              host.sessionController.effectiveDurationSeconds > 5,
              direction != 0 else {
            return
        }
        let signedDir = direction > 0 ? 1.0 : -1.0
        beginTouchScrub()
        ringHoldLoopTask?.cancel()
        let startedAt = ProcessInfo.processInfo.systemUptime
        ringHoldLoopTask = Task { @MainActor [weak self] in
            var lastTick = startedAt
            while let self, !Task.isCancelled, self.isScrubbing {
                let now = ProcessInfo.processInfo.systemUptime
                let dt = min(0.12, max(0.01, now - lastTick))
                lastTick = now
                let speed = RemoteScrubMath.ringHoldSpeedSecondsPerSecond(holdDurationSeconds: now - startedAt)
                self.updateTouchScrub(deltaSeconds: signedDir * speed * dt)
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }

    func endRingHoldScrub(cancelled: Bool = false) {
        ringHoldLoopTask?.cancel()
        ringHoldLoopTask = nil
        guard isScrubbing else { return }
        if cancelled {
            cancelTouchScrub()
            return
        }
        if wasPlayingBeforeScrub {
            let target = scrubState.targetSeconds
            resetScrubStateOnSessionChange()
            performScrubSeekCommit(target: target, exact: false, shouldPlayAfterSeek: true)
        }
    }

    func commitTouchScrub() {
        ringHoldLoopTask?.cancel()
        ringHoldLoopTask = nil
        guard isScrubbing else { return }
        let target = scrubState.targetSeconds
        resetScrubStateOnSessionChange()
        performScrubSeekCommit(target: target, exact: true, shouldPlayAfterSeek: true)
    }

    func commitTouchScrubPaused() {
        ringHoldLoopTask?.cancel()
        ringHoldLoopTask = nil
        guard isScrubbing else { return }
        let origin = scrubState.originSeconds
        let target = scrubState.targetSeconds
        resetScrubStateOnSessionChange()
        host?.restoreController.updateIdleTimer(for: host?.qosReporter.playbackPhase ?? .paused)
        guard abs(target - origin) >= 0.25 else { return }
        performScrubSeekCommit(target: target, exact: true, shouldPlayAfterSeek: false)
    }

    func cancelTouchScrub() {
        ringHoldLoopTask?.cancel()
        ringHoldLoopTask = nil
        guard isScrubbing else { return }
        cancelAllSeekTasks()
        let origin = scrubState.originSeconds
        let shouldResume = wasPlayingBeforeScrub
        scrubState.targetSeconds = origin
        resetScrubStateOnSessionChange()
        host?.restoreController.updateIdleTimer(for: host?.qosReporter.playbackPhase ?? .paused)
        if abs(transport.currentTime - origin) > 0.25 {
            performScrubSeekCommit(target: origin, exact: true, shouldPlayAfterSeek: shouldResume)
        } else if shouldResume {
            transport.play()
        }
    }

    private func performScrubSeekCommit(target: Double, exact: Bool, shouldPlayAfterSeek: Bool) {
        guard let host else { return }
        cancelAllSeekTasks()
        let clampedTarget = Self.clampedSeekTarget(
            target,
            durationSeconds: host.sessionController.effectiveDurationSeconds
        )
        scrubCommitToken &+= 1
        let commitToken = scrubCommitToken
        let expectedSessionId = host.sessionController.activeSession?.sessionId
        seekGeneration &+= 1
        let expectedSeekGen = seekGeneration
        activeSeekTargetSeconds = clampedTarget

        scrubCommitTask = Task { @MainActor [weak self] in
            guard let self, let host = self.host else { return }
            await self.transport.seek(to: clampedTarget, exact: exact)
            if !Task.isCancelled && self.seekGeneration == expectedSeekGen {
                self.activeSeekTargetSeconds = nil
            }
            if !Task.isCancelled,
               self.seekGeneration == expectedSeekGen,
               !host.sessionController.isTeardownCompleted {
                host.trackController.syncSoftwareSubtitleDelayToTransport()
            }
            guard self.canFinishScrubCommit(expectedToken: commitToken, expectedSessionId: expectedSessionId) else {
                if self.scrubCommitToken == commitToken {
                    self.scrubCommitTask = nil
                }
                return
            }
            if self.scrubCommitToken == commitToken {
                self.scrubCommitTask = nil
            }
            if shouldPlayAfterSeek {
                if self.transport.state == .paused || self.transport.state == .loading {
                    self.transport.play()
                }
                if host.restoreController.isForegroundActive && !self.transport.needsForegroundVideoRestore {
                    host.restoreController.lastForegroundPlaybackWasPlaying = PlayerRestoreController.isActiveTransportIntent(
                        playbackPhase: self.transport.playbackPhase,
                        engineState: self.transport.state
                    )
                }
            }
            host.restoreController.updateIdleTimer(for: host.qosReporter.playbackPhase)
        }
    }

    func attachCompositorPreviewView(_ view: LunaScrubPreviewView?) {
        if compositorPreviewView !== view {
            lastCompositorPreviewPlacement = nil
            lastCompositorPreviewView = nil
        }
        compositorPreviewView = view
        guard view != nil else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isScrubbing else { return }
            self.enqueueScrubPreview(at: self.scrubState.targetSeconds)
        }
    }

    func detachCompositorPreviewView(_ view: LunaScrubPreviewView) {
        if compositorPreviewView === view {
            compositorPreviewView = nil
            lastCompositorPreviewPlacement = nil
            lastCompositorPreviewView = nil
        }
    }


    func resetScrubStateOnSessionChange() {
        ringHoldLoopTask?.cancel()
        ringHoldLoopTask = nil
        scrubPreviewLoopTask?.cancel()
        scrubPreviewLoopTask = nil
        cancelActiveTrickplayFetch()
        pendingScrubPreviewTarget = nil
        lastCompositorPreviewPlacement = nil
        lastCompositorPreviewView = nil
        compositorPreviewView?.clear()
        if isScrubbing { isScrubbing = false }
        if scrubState.previewImage != nil { scrubState.previewImage = nil }
        wasPlayingBeforeScrub = false
    }


    func coalesceRelativeSeek(delta: Double) {
        guard let host,
              !host.sessionController.isResolving,
              !host.sessionController.isSwitchingSource,
              !host.sessionController.isTeardownCompleted else { return }
        let dur = host.sessionController.effectiveDurationSeconds
        let base = coalescedSeekPreviewTarget ?? max(0, transport.currentTime)
        let accumulatedDelta = coalescedSeekDelta + delta
        let clampedTarget = Self.clampedSeekTarget(base + delta, durationSeconds: dur)

        cancelAllSeekTasks(preserveCoalescedPreview: true)
        coalescedSeekDelta = accumulatedDelta
        coalescedSeekPreviewTarget = clampedTarget
        activeSeekTargetSeconds = clampedTarget

        coalescedSeekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: PlayerViewModel.relativeSeekDebounceNs)
            guard !Task.isCancelled, let self else { return }
            guard let host = self.host,
                  !host.sessionController.isResolving,
                  !host.sessionController.isSwitchingSource,
                  !host.sessionController.isTeardownCompleted else {
                self.coalescedSeekTask = nil
                self.coalescedSeekDelta = 0
                self.coalescedSeekPreviewTarget = nil
                self.activeSeekTargetSeconds = nil
                return
            }
            let finalTarget = Self.clampedSeekTarget(
                self.coalescedSeekPreviewTarget ?? max(0, self.transport.currentTime),
                durationSeconds: host.sessionController.effectiveDurationSeconds
            )
            self.seekGeneration &+= 1
            let expectedSeekGen = self.seekGeneration
            self.activeSeekTargetSeconds = finalTarget
            await self.transport.seek(to: finalTarget, exact: false)
            if !Task.isCancelled && self.seekGeneration == expectedSeekGen {
                self.activeSeekTargetSeconds = nil
            }
            if !Task.isCancelled,
               self.seekGeneration == expectedSeekGen,
               !host.sessionController.isTeardownCompleted {
                host.trackController.syncSoftwareSubtitleDelayToTransport()
            }
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            self.coalescedSeekDelta = 0
            self.coalescedSeekPreviewTarget = nil
            if self.seekGeneration == expectedSeekGen {
                self.coalescedSeekTask = nil
            }
        }
    }

    func seekToChapter(_ chapter: PlaybackChapter) {
        seekToPosition(chapter.startSeconds, exact: true)
    }

    func seekToPosition(_ rawTargetSeconds: Double, exact: Bool = true) {
        guard let host,
              !host.sessionController.isResolving,
              !host.sessionController.isSwitchingSource,
              !host.sessionController.isTeardownCompleted else { return }
        cancelAllSeekTasks()
        let targetSeconds = Self.clampedSeekTarget(
            rawTargetSeconds,
            durationSeconds: host.sessionController.effectiveDurationSeconds
        )
        seekGeneration &+= 1
        let expectedSeekGen = seekGeneration
        activeSeekTargetSeconds = targetSeconds
        chapterSeekTask = Task { @MainActor [weak self] in
            guard !Task.isCancelled, let self, let host = self.host else { return }
            await self.transport.seek(to: targetSeconds, exact: exact)
            if !Task.isCancelled && self.seekGeneration == expectedSeekGen {
                self.activeSeekTargetSeconds = nil
            }
            if !Task.isCancelled,
               self.seekGeneration == expectedSeekGen,
               !host.sessionController.isTeardownCompleted {
                host.trackController.syncSoftwareSubtitleDelayToTransport()
            }
            if !Task.isCancelled && self.seekGeneration == expectedSeekGen {
                self.chapterSeekTask = nil
            }
        }
    }

    func cancelTasks() {
        cancelAllSeekTasks()
    }
}
