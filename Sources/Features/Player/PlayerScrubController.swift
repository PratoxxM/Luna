import Foundation
import ImageIO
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

    @ObservationIgnored private weak var host: PlayerViewModel?
    @ObservationIgnored let engine: LunaPlaybackEngine
    @ObservationIgnored let transport: any PlayerTransportControlling

    @ObservationIgnored var wasPlayingBeforeScrub: Bool = false
    @ObservationIgnored var pendingScrubPreviewTarget: Double?
    @ObservationIgnored var scrubPreviewLoopTask: Task<Void, Never>?
    @ObservationIgnored weak var compositorPreviewView: LunaScrubPreviewView?
    @ObservationIgnored private var lastCompositorPreviewPlacement: LunaScrubPreviewPlacement?
    @ObservationIgnored private weak var lastCompositorPreviewView: LunaScrubPreviewView?
    @ObservationIgnored var coalescedSeekTask: Task<Void, Never>?
    @ObservationIgnored var chapterSeekTask: Task<Void, Never>?
    @ObservationIgnored var scrubCommitTask: Task<Void, Never>?
    @ObservationIgnored var scrubCommitToken: UInt64 = 0
    @ObservationIgnored var ringHoldLoopTask: Task<Void, Never>?
    @ObservationIgnored private var serverTrickplayCacheSessionId: String?
    @ObservationIgnored private var serverTrickplayFrames: [Int: CGImage] = [:]
    @ObservationIgnored private var serverTrickplayLRUOrder: [Int] = []
    @ObservationIgnored private var isServerTrickplayDisabledForSession: Bool = false
    @ObservationIgnored private var activeTrickplayTask: Task<TvScrubFrameResult, any Error>?
    @ObservationIgnored private var activeTrickplayBucket: Int?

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

    private func cancelActiveTrickplayFetch() {
        activeTrickplayTask?.cancel()
        activeTrickplayTask = nil
        activeTrickplayBucket = nil
    }

    func clearServerTrickplayCache() {
        cancelActiveTrickplayFetch()
        lastCompositorPreviewPlacement = nil
        lastCompositorPreviewView = nil
        serverTrickplayCacheSessionId = nil
        serverTrickplayFrames.removeAll(keepingCapacity: false)
        serverTrickplayLRUOrder.removeAll(keepingCapacity: false)
        isServerTrickplayDisabledForSession = false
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

    private func enqueueScrubPreview(at targetSeconds: Double) {
        if let activeBucket = activeTrickplayBucket {
            let nextBucket = PlaybackTrickplayPolicy.quantizedBucketSeconds(
                for: targetSeconds,
                durationSeconds: host?.sessionController.effectiveDurationSeconds ?? 0
            )
            if activeBucket != nextBucket {
                cancelActiveTrickplayFetch()
            }
        }
        pendingScrubPreviewTarget = targetSeconds
        guard scrubPreviewLoopTask == nil else { return }

        scrubPreviewLoopTask = Task { @MainActor [weak self] in
            defer { self?.scrubPreviewLoopTask = nil }

            while let self, !Task.isCancelled, self.isScrubbing, let requested = self.pendingScrubPreviewTarget {
                self.pendingScrubPreviewTarget = nil

                var didObtainEnginePreview = false
                if self.engine.scrubPreviewDrawsInView {
                    if self.compositorPreviewView == nil {
                        for _ in 0..<8 {
                            try? await Task.sleep(nanoseconds: 15_000_000)
                            if Task.isCancelled || !self.isScrubbing || self.compositorPreviewView != nil || self.pendingScrubPreviewTarget != nil {
                                break
                            }
                        }
                        guard !Task.isCancelled, self.isScrubbing else { return }
                    }
                    let effectiveRequested = self.pendingScrubPreviewTarget ?? requested
                    if self.pendingScrubPreviewTarget != nil {
                        self.pendingScrubPreviewTarget = nil
                    }
                    if let compView = self.compositorPreviewView {
                        if self.lastCompositorPreviewView === compView,
                           let cachedPlacement = self.lastCompositorPreviewPlacement,
                           cachedPlacement.validRange.contains(effectiveRequested) {
                            didObtainEnginePreview = true
                            if self.scrubState.previewImage != nil {
                                self.scrubState.previewImage = nil
                            }
                        } else {
                            let placement = await self.engine.showScrubPreview(atSeconds: effectiveRequested, in: compView)
                            guard !Task.isCancelled, self.isScrubbing else { return }
                            if let placement {
                                self.lastCompositorPreviewPlacement = placement
                                self.lastCompositorPreviewView = compView
                                didObtainEnginePreview = true
                                if self.scrubState.previewImage != nil {
                                    self.scrubState.previewImage = nil
                                }
                            } else if self.lastCompositorPreviewView === compView {
                                self.lastCompositorPreviewPlacement = nil
                                self.lastCompositorPreviewView = nil
                            }
                        }
                    }
                } else if self.engine.supportsCacheBackedStills {
                    let still = await self.engine.scrubThumbnail(atSeconds: requested, maxWidth: 480)
                    guard !Task.isCancelled, self.isScrubbing else { return }
                    if let still {
                        didObtainEnginePreview = true
                        if self.scrubState.previewImage !== still {
                            self.scrubState.previewImage = still
                        }
                    }
                }

                if !didObtainEnginePreview {
                    await self.fetchServerTrickplayFallback(for: requested)
                    guard !Task.isCancelled, self.isScrubbing else { return }
                }

                if self.pendingScrubPreviewTarget == nil {
                    try? await Task.sleep(nanoseconds: 45_000_000)
                }
            }
        }
    }

    private func fetchServerTrickplayFallback(for requested: Double) async {
        guard let session = host?.sessionController.activeSession,
              let client = host?.sessionController.activeClient,
              PlaybackTrickplayPolicy.shouldAttemptServerTrickplay(session: session) else {
            if scrubState.previewImage != nil {
                scrubState.previewImage = nil
            }
            return
        }

        if serverTrickplayCacheSessionId != session.sessionId {
            clearServerTrickplayCache()
            serverTrickplayCacheSessionId = session.sessionId
        }
        guard !isServerTrickplayDisabledForSession else {
            if scrubState.previewImage != nil {
                scrubState.previewImage = nil
            }
            return
        }

        let dur = host?.sessionController.effectiveDurationSeconds ?? 0
        guard let bucket = PlaybackTrickplayPolicy.quantizedBucketSeconds(
            for: requested,
            durationSeconds: dur
        ) else {
            cancelActiveTrickplayFetch()
            if scrubState.previewImage != nil {
                scrubState.previewImage = nil
            }
            return
        }

        if activeTrickplayBucket != bucket {
            cancelActiveTrickplayFetch()
        }

        if let cached = cachedTrickplayFrame(for: bucket) {
            if scrubState.previewImage !== cached {
                scrubState.previewImage = cached
            }
            return
        }

        try? await Task.sleep(nanoseconds: PlaybackTrickplayPolicy.httpDebounceNanoseconds)
        guard !Task.isCancelled, isScrubbing else { return }
        if pendingScrubPreviewTarget != nil {
            return
        }

        cancelActiveTrickplayFetch()
        let sessionId = session.sessionId
        let fetchTask = Task<TvScrubFrameResult, any Error> {
            try await client.fetchScrubFrame(
                sessionId: sessionId,
                atSeconds: Double(bucket)
            )
        }
        activeTrickplayBucket = bucket
        activeTrickplayTask = fetchTask
        defer {
            if activeTrickplayBucket == bucket {
                activeTrickplayTask = nil
                activeTrickplayBucket = nil
            }
        }

        do {
            let result = try await fetchTask.value
            guard !Task.isCancelled,
                  isScrubbing,
                  host?.sessionController.activeSession?.sessionId == session.sessionId else {
                return
            }
            switch result {
            case .image(let data, _):
                let decoded = await Task.detached(priority: .userInitiated) {
                    Self.decodeTrickplayCGImage(from: data, maxPixelSize: 480)
                }.value
                guard !Task.isCancelled,
                      isScrubbing,
                      host?.sessionController.activeSession?.sessionId == session.sessionId else {
                    return
                }
                if let decoded {
                    storeTrickplayFrame(decoded, for: bucket)
                    let latestTarget = pendingScrubPreviewTarget ?? scrubState.targetSeconds
                    let latestBucket = PlaybackTrickplayPolicy.quantizedBucketSeconds(
                        for: latestTarget,
                        durationSeconds: host?.sessionController.effectiveDurationSeconds ?? 0
                    )
                    if latestBucket == bucket || pendingScrubPreviewTarget == nil {
                        if scrubState.previewImage !== decoded {
                            scrubState.previewImage = decoded
                        }
                    }
                } else if scrubState.previewImage != nil {
                    scrubState.previewImage = nil
                }
            case .unavailable(let statusCode, let errorCode):
                if PlaybackTrickplayPolicy.shouldDisableTrickplayForSession(
                    statusCode: statusCode,
                    errorCode: errorCode
                ) {
                    isServerTrickplayDisabledForSession = true
                }
                if scrubState.previewImage != nil {
                    scrubState.previewImage = nil
                }
            }
        } catch where LunaCoreError.isCancellation(error) || Task.isCancelled {
            return
        } catch LunaCoreError.unauthorized {
            isServerTrickplayDisabledForSession = true
            if scrubState.previewImage != nil {
                scrubState.previewImage = nil
            }
        } catch {
            if scrubState.previewImage != nil {
                scrubState.previewImage = nil
            }
        }
    }

    private func cachedTrickplayFrame(for bucket: Int) -> CGImage? {
        guard let frame = serverTrickplayFrames[bucket] else { return nil }
        serverTrickplayLRUOrder.removeAll { $0 == bucket }
        serverTrickplayLRUOrder.append(bucket)
        return frame
    }

    private func storeTrickplayFrame(_ frame: CGImage, for bucket: Int) {
        serverTrickplayFrames[bucket] = frame
        serverTrickplayLRUOrder.removeAll { $0 == bucket }
        serverTrickplayLRUOrder.append(bucket)
        while serverTrickplayLRUOrder.count > PlaybackTrickplayPolicy.maxSessionCacheFrames {
            let evicted = serverTrickplayLRUOrder.removeFirst()
            serverTrickplayFrames.removeValue(forKey: evicted)
        }
    }

    nonisolated static func decodeTrickplayCGImage(from data: Data, maxPixelSize: Int = 480) -> CGImage? {
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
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
