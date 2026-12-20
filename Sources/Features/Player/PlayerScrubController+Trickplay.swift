import Foundation
import ImageIO
import UIKit
import LunaEngine

extension PlayerScrubController {
    func cancelActiveTrickplayFetch() {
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

    func enqueueScrubPreview(at targetSeconds: Double) {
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

    func fetchServerTrickplayFallback(for requested: Double) async {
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

    func cachedTrickplayFrame(for bucket: Int) -> CGImage? {
        guard let frame = serverTrickplayFrames[bucket] else { return nil }
        serverTrickplayLRUOrder.removeAll { $0 == bucket }
        serverTrickplayLRUOrder.append(bucket)
        return frame
    }

    func storeTrickplayFrame(_ frame: CGImage, for bucket: Int) {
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
}
