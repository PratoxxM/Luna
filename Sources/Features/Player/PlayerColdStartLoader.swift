import Foundation
import LunaEngine

/// Bounded, non-blocking cold-start transport loader with single automatic teardown-and-retry
/// when a cold HDD/archive/VFS or heavy DV P7 FEL source stalls during init/probe.
@MainActor
enum PlayerColdStartLoader {
    private struct LoadTimeoutError: Error, Sendable {}

    @MainActor
    private final class TimeoutFlag {
        var didTimeOut = false
    }

    static func loadWithRecovery(
        transport: any PlayerTransportControlling,
        engine: LunaPlaybackEngine,
        startupState: PlayerStartupState,
        url: URL,
        startPosition: Double?,
        options: LunaLoadConfiguration,
        audioSourceStreamIndex: Int32? = nil,
        isFastLocalTier: Bool,
        isClosing: @escaping @MainActor () -> Bool,
        maxAutomaticRetries: Int = ColdStartLoadPolicy.maxAutomaticRetries,
        timeoutOverrideNanoseconds: UInt64? = nil,
        retryBackoffOverrideNanoseconds: UInt64? = nil
    ) async throws {
        let retries = max(0, maxAutomaticRetries)
        let maxAttempts = retries + 1
        let isHeavyDualLayer = options.preferDualLayerDolbyVision || options.foldsDolbyVisionFEL
        for attempt in 0..<maxAttempts {
            let timeoutNs = timeoutOverrideNanoseconds ?? ColdStartLoadPolicy.loadTimeoutNanoseconds(
                attempt: attempt,
                isFastLocalTier: isFastLocalTier,
                isHeavyDualLayer: isHeavyDualLayer
            )
            do {
                try await runBoundedLoad(
                    transport: transport,
                    url: url,
                    startPosition: startPosition,
                    options: options,
                    audioSourceStreamIndex: audioSourceStreamIndex,
                    timeoutNanoseconds: timeoutNs
                )
                return
            } catch {
                let isCancellation = Task.isCancelled || isClosing()
                    || (!(error is LoadTimeoutError) && LunaCoreError.isCancellation(error))
                let didTimeOut = error is LoadTimeoutError
                let errInfo = engine.errorInfo
                let category = errInfo.map { PlayerResolvePipeline.errorCategory(for: $0.kind) } ?? .unknown
                let underlyingCode = errInfo?.underlyingCode ?? (error as? URLError)?.errorCode
                let canRetry = attempt < retries
                    && ColdStartLoadPolicy.isRetryableColdStartFailure(
                        didTimeOut: didTimeOut,
                        category: category,
                        underlyingCode: underlyingCode,
                        isCancellation: isCancellation
                    )
                if canRetry {
                    transport.stop(resetDisplayCriteria: false, finalTeardown: false)
                    transport.discardSessionCaches(preservePrewarmedSources: false)
                    startupState.resolveStageLabel = "Kilden våkner – prøver igjen…"
                    let backoffNs = retryBackoffOverrideNanoseconds
                        ?? ColdStartLoadPolicy.defaultRetryBackoffNanoseconds
                    if backoffNs > 0 {
                        try await Task.sleep(nanoseconds: backoffNs)
                    }
                    try Task.checkCancellation()
                    guard !isClosing() else { throw CancellationError() }
                    continue
                }
                if didTimeOut {
                    throw URLError(.timedOut)
                }
                throw error
            }
        }
    }

    private static func runBoundedLoad(
        transport: any PlayerTransportControlling,
        url: URL,
        startPosition: Double?,
        options: LunaLoadConfiguration,
        audioSourceStreamIndex: Int32?,
        timeoutNanoseconds: UInt64
    ) async throws {
        let loadTask = Task { @MainActor in
            try await transport.loadStream(
                url: url,
                startPosition: startPosition,
                options: options,
                audioSourceStreamIndex: audioSourceStreamIndex
            )
        }
        let timedOutFlag = TimeoutFlag()
        let timerTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: timeoutNanoseconds)
            guard !Task.isCancelled else { return }
            timedOutFlag.didTimeOut = true
            loadTask.cancel()
        }
        defer {
            timerTask.cancel()
            loadTask.cancel()
        }
        do {
            try await withTaskCancellationHandler {
                try await loadTask.value
            } onCancel: {
                timerTask.cancel()
                loadTask.cancel()
            }
        } catch {
            if timedOutFlag.didTimeOut && !Task.isCancelled {
                throw LoadTimeoutError()
            }
            throw error
        }
    }
}
