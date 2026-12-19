import Foundation
import UIKit
import LunaEngine

struct PendingStopSnapshot {
    let client: LunaCoreClient?
    let sessionId: String?
    let abandonedPrewarmSessionId: String?
    let resolveId: String?
    let cancelItemId: String?
    let cancelPrepareToken: String?
    let inflightPrepareTask: Task<TvPrepareResponse?, Never>?
    let finalPos: Double
    let finalDur: Double
    let isCompleted: Bool
    let didStartPlayback: Bool
    let itemId: String?
    let tmdbId: Int?
    let mediaType: String
    let seasonNumber: Int?
    let episodeNumber: Int?
    let subtitleDelayMs: Int
    var wasStoppedForHandoff: Bool = false
}

private actor ResolveFirstEventLatch {
    private(set) var received = false

    func markReceived() {
        received = true
    }
}

/// Stateless WebSocket/HTTP resolve and asynchronous teardown-receipt helper
/// supporting `PlayerSessionController` while keeping every file `<= 420 LOC`.
@MainActor
enum PlayerResolvePipeline {
    static func extractResolvedSession(
        status: Int,
        startRes: TvResolveStartResponse,
        client: LunaCoreClient,
        onResolveIdChanged: (String?) -> Void,
        onProgress: @escaping @MainActor (TvResolveSocketEvent) -> Void
    ) async throws -> TvPlaybackSession {
        if status == 200, let immediate = startRes.playbackSession {
            onResolveIdChanged(nil)
            return immediate
        }
        if let wsPath = startRes.wsPath {
            onResolveIdChanged(startRes.resolveId)
            let resolved = try await awaitWebSocketResolution(
                wsPath: wsPath,
                resolveId: startRes.resolveId,
                client: client,
                onProgress: onProgress
            )
            onResolveIdChanged(nil)
            return resolved
        }
        onResolveIdChanged(nil)
        throw LunaCoreError.serverMessage(status, startRes.error ?? "Uventet svar ved klargjøring av strøm.")
    }

    private static func awaitWebSocketResolution(
        wsPath: String,
        resolveId: String,
        client: LunaCoreClient,
        onProgress: @escaping @MainActor (TvResolveSocketEvent) -> Void
    ) async throws -> TvPlaybackSession {
        let socket = PlaybackResolveSocket(
            baseURL: client.baseURL,
            wsPath: wsPath,
            headers: client.streamHTTPHeaders(),
            allowSelfSignedLanTLS: client.allowSelfSignedLanTLS
        )

        let latch = ResolveFirstEventLatch()
        let streamTask = Task { @MainActor () throws -> TvPlaybackSession? in
            for try await event in socket.events() {
                await latch.markReceived()
                onProgress(event)
                if event.type == "resolve.ready", let readySession = event.playbackSession {
                    return readySession
                }
                if event.type == "resolve.failed" {
                    throw LunaCoreError.serverMessage(502, event.error ?? "Kunne ikke klargjøre strøm.")
                }
            }
            return nil
        }

        let watchdogTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            if await !latch.received {
                streamTask.cancel()
            }
        }

        defer {
            watchdogTask.cancel()
            streamTask.cancel()
        }

        do {
            let ready = try await withTaskCancellationHandler {
                try await streamTask.value
            } onCancel: {
                watchdogTask.cancel()
                streamTask.cancel()
            }
            if let readySession = ready {
                return readySession
            }
        } catch let err as LunaCoreError {
            if case .serverMessage(502, _) = err {
                throw err
            }
            if case .decodingFailed = err {
                throw err
            }
        } catch {
            // Fall through to HTTP snapshot polling if WebSocket stalls or drops
        }

        try Task.checkCancellation()
        return try await pollHttpResolutionFallback(
            resolveId: resolveId,
            client: client,
            onProgress: onProgress
        )
    }

    private static func pollHttpResolutionFallback(
        resolveId: String,
        client: LunaCoreClient,
        onProgress: @escaping @MainActor (TvResolveSocketEvent) -> Void
    ) async throws -> TvPlaybackSession {
        let maxAttempts = 248
        for attempt in 0..<maxAttempts {
            try Task.checkCancellation()
            if attempt > 0 {
                try await Task.sleep(nanoseconds: 750_000_000)
            }
            let snap = try await client.fetchResolveSnapshot(resolveId: resolveId)
            onProgress(snap)
            if snap.type == "resolve.ready", let readySession = snap.playbackSession {
                return readySession
            }
            if snap.type == "resolve.failed" {
                throw LunaCoreError.serverMessage(502, snap.error ?? "Kunne ikke klargjøre strøm.")
            }
        }
        throw LunaCoreError.serverMessage(504, "Tidsavbrudd under klargjøring av strøm.")
    }

    static func dispatchTeardownNetworkAndReceipt(
        snapshot: PendingStopSnapshot,
        onComplete: (@MainActor @Sendable () -> Void)?,
        onStopReceipt: (@MainActor @Sendable (PlaybackStopReceipt) -> Void)?
    ) {
        let abandonedPrewarmId = snapshot.abandonedPrewarmSessionId
        if !snapshot.wasStoppedForHandoff,
           let client = snapshot.client,
           let sessionId = snapshot.sessionId,
           !sessionId.isEmpty {
            snapshot.inflightPrepareTask?.cancel()
            let finalPos = snapshot.finalPos
            let finalDur = snapshot.finalDur
            let isCompleted = snapshot.isCompleted
            let cancelResolveId = snapshot.resolveId
            let itemId = snapshot.itemId
            let tmdbId = snapshot.tmdbId
            let didStartPlayback = snapshot.didStartPlayback
            let mediaType = snapshot.mediaType
            let seasonNumber = snapshot.seasonNumber
            let episodeNumber = snapshot.episodeNumber
            let delayMs = snapshot.subtitleDelayMs

            Task.detached {
                if let cancelResolveId, !cancelResolveId.isEmpty {
                    try? await client.cancelInflightPlayback(
                        sessionId: sessionId,
                        resolveId: cancelResolveId
                    )
                }
                let hb = try? await client.sendHeartbeat(
                    sessionId: sessionId,
                    state: "stopped",
                    positionSeconds: finalPos,
                    durationSeconds: finalDur,
                    completed: isCompleted ? true : nil,
                    subtitleDelayMs: delayMs != 0 ? delayMs : nil,
                    qos: nil
                )
                if let abandonedPrewarmId, !abandonedPrewarmId.isEmpty, abandonedPrewarmId != sessionId {
                    _ = try? await client.sendHeartbeat(
                        sessionId: abandonedPrewarmId,
                        state: "stopped",
                        positionSeconds: 0,
                        durationSeconds: 0
                    )
                }
                let effectiveCompleted = isCompleted || (hb?.watchCompleted == true)
                let receipt: PlaybackStopReceipt? = if onStopReceipt != nil, let itemId, !itemId.isEmpty {
                    PlaybackStopReceipt(
                        itemId: itemId,
                        tmdbId: tmdbId,
                        mediaType: mediaType,
                        seasonNumber: seasonNumber,
                        episodeNumber: episodeNumber,
                        positionSeconds: finalPos,
                        durationSeconds: finalDur,
                        completed: effectiveCompleted,
                        didStartPlayback: didStartPlayback,
                        recordedAt: Date()
                    )
                } else {
                    nil
                }
                if receipt != nil || onComplete != nil {
                    await MainActor.run {
                        if let receipt, let onStopReceipt {
                            onStopReceipt(receipt)
                        }
                        onComplete?()
                    }
                }
            }
        } else if !snapshot.wasStoppedForHandoff,
                  let client = snapshot.client,
                  (snapshot.resolveId != nil || snapshot.inflightPrepareTask != nil || snapshot.cancelItemId != nil || abandonedPrewarmId != nil) {
            let inflightPrep = snapshot.inflightPrepareTask
            inflightPrep?.cancel()
            let cancelResolveId = snapshot.resolveId
            let cancelItemId = snapshot.cancelItemId
            let cancelPrepareToken = snapshot.cancelPrepareToken
            let itemId = snapshot.itemId
            let tmdbId = snapshot.tmdbId
            let didStartPlayback = snapshot.didStartPlayback
            let mediaType = snapshot.mediaType
            let seasonNumber = snapshot.seasonNumber
            let episodeNumber = snapshot.episodeNumber
            let finalPos = snapshot.finalPos
            let finalDur = snapshot.finalDur
            let isCompleted = snapshot.isCompleted

            Task.detached {
                if cancelResolveId != nil || cancelItemId != nil {
                    try? await client.cancelInflightPlayback(
                        resolveId: cancelResolveId,
                        itemId: cancelItemId,
                        prepareToken: cancelPrepareToken
                    )
                }
                var stoppedOrphanSid: String?
                if let latePrep = await inflightPrep?.value {
                    if let lateTok = latePrep.playbackSession?.streamToken, lateTok.count >= 8 {
                        LunaEngineSecurity.unregisterSecret(lateTok)
                    }
                    if let orphanSid = latePrep.playbackSession?.sessionId ?? latePrep.prepareToken,
                       !orphanSid.isEmpty {
                        stoppedOrphanSid = orphanSid
                        _ = try? await client.sendHeartbeat(
                            sessionId: orphanSid,
                            state: "stopped",
                            positionSeconds: 0,
                            durationSeconds: 0
                        )
                    }
                }
                if let abandonedPrewarmId, !abandonedPrewarmId.isEmpty, abandonedPrewarmId != stoppedOrphanSid {
                    _ = try? await client.sendHeartbeat(
                        sessionId: abandonedPrewarmId,
                        state: "stopped",
                        positionSeconds: 0,
                        durationSeconds: 0
                    )
                }
                let receipt: PlaybackStopReceipt? = if onStopReceipt != nil, let itemId, !itemId.isEmpty {
                    PlaybackStopReceipt(
                        itemId: itemId,
                        tmdbId: tmdbId,
                        mediaType: mediaType,
                        seasonNumber: seasonNumber,
                        episodeNumber: episodeNumber,
                        positionSeconds: finalPos,
                        durationSeconds: finalDur,
                        completed: isCompleted,
                        didStartPlayback: didStartPlayback,
                        recordedAt: Date()
                    )
                } else {
                    nil
                }
                if receipt != nil || onComplete != nil {
                    await MainActor.run {
                        if let receipt, let onStopReceipt {
                            onStopReceipt(receipt)
                        }
                        onComplete?()
                    }
                }
            }
        } else {
            snapshot.inflightPrepareTask?.cancel()
            if let onStopReceipt, let itemId = snapshot.itemId, !itemId.isEmpty {
                let receipt = PlaybackStopReceipt(
                    itemId: itemId,
                    tmdbId: snapshot.tmdbId,
                    mediaType: snapshot.mediaType,
                    seasonNumber: snapshot.seasonNumber,
                    episodeNumber: snapshot.episodeNumber,
                    positionSeconds: snapshot.finalPos,
                    durationSeconds: snapshot.finalDur,
                    completed: snapshot.isCompleted,
                    didStartPlayback: snapshot.didStartPlayback,
                    recordedAt: Date()
                )
                onStopReceipt(receipt)
            }
            onComplete?()
        }
    }

    nonisolated static func stopSessionDetached(sessionId: String, client: LunaCoreClient) {
        guard !sessionId.isEmpty else { return }
        Task.detached(priority: .utility) {
            _ = try? await client.sendHeartbeat(
                sessionId: sessionId,
                state: "stopped",
                positionSeconds: 0,
                durationSeconds: 0
            )
        }
    }

    nonisolated static func errorCategory(for kind: LunaPlaybackErrorKind) -> PlaybackErrorCategory {
        switch kind {
        case .sourceOpenFailed: return .sourceOpenFailed
        case .sourceRefused: return .sourceRefused
        case .sourceCertificateRejected: return .sourceCertificateRejected
        case .sourceFabricatesRanges: return .sourceFabricatesRanges
        case .noPlayableTrackWithinBudget: return .noPlayableTrackWithinBudget
        case .vodSourceFailed: return .vodSourceFailed
        case .sourceRateLimited: return .sourceRateLimited
        case .audioBridgeProducedNoOutput: return .audioBridgeProducedNoOutput
        case .storageExhausted: return .storageExhausted
        case .dolbyVisionRequiresHardware: return .dolbyVisionRequiresHardware
        case .unknown: return .unknown
        }
    }

    nonisolated static func friendlyEngineErrorMessage(
        rawMessage: String,
        errorInfo: LunaPlaybackErrorInfo?
    ) -> String {
        guard let errorInfo else {
            return LunaCopy.friendlyEngineErrorMessage(rawMessage)
        }
        let effectiveRaw = errorInfo.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? rawMessage
            : errorInfo.message
        return PlaybackErrorGuidancePolicy.userMessage(
            category: errorCategory(for: errorInfo.kind),
            underlyingCode: errorInfo.underlyingCode,
            ffmpegErrorCode: errorInfo.ffmpegErrorCode,
            rawMessage: effectiveRaw
        )
    }

    nonisolated static func friendlyEngineFailure(
        _ error: Error,
        engineErrorInfo: LunaPlaybackErrorInfo?,
        fallback: String = "Kunne ikke nå LunaCore akkurat nå. Prøv igjen om litt."
    ) -> String {
        if error is LunaCoreError || error is URLError {
            return LunaCopy.friendlyErrorMessage(error, fallback: fallback)
        }
        if let engineErrorInfo {
            return friendlyEngineErrorMessage(
                rawMessage: error.localizedDescription,
                errorInfo: engineErrorInfo
            )
        }
        return LunaCopy.friendlyErrorMessage(error, fallback: fallback)
    }

    nonisolated static func canDirectMountPreparedSession(
        _ request: PlaybackLaunchRequest,
        candidateSession: TvPlaybackSession? = nil
    ) -> Bool {
        guard request.candidateId == nil,
              let prep = candidateSession ?? request.preparedSession,
              !prep.sessionId.isEmpty,
              !prep.stream.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        if let reqStart = request.startPositionSeconds,
           let prepStart = prep.stream.startPositionSeconds {
            return abs(max(0, reqStart) - max(0, prepStart)) <= 1.5
        }
        return true
    }

    nonisolated static func curtainPreservedURLs(
        request: PlaybackLaunchRequest,
        session: TvPlaybackSession?,
        client: LunaCoreClient
    ) -> [URL] {
        let backdropRaw = request.backdropUrl ?? session?.item.backdropUrl ?? request.preparedSession?.item.backdropUrl
        let logoRaw = session?.item.logoUrl ?? request.logoUrl ?? request.preparedSession?.item.logoUrl
        return [
            client.resolveArtworkURL(backdropRaw, target: .backdrop),
            client.resolveArtworkURL(logoRaw),
        ].compactMap { $0 }
    }

    nonisolated static func shouldPauseEngineOnDismiss(
        engineState: LunaPlaybackState,
        playbackPhase: LunaPlaybackPhase
    ) -> Bool {
        switch engineState {
        case .playing, .loading, .seeking:
            return true
        case .paused, .idle, .ended, .error:
            break
        }
        switch playbackPhase {
        case .playing, .loading, .seeking, .rebuffering, .stalled:
            return true
        case .paused, .idle, .ended, .error:
            return false
        }
    }
}
