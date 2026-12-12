import Foundation
import Observation
import AetherBridge

public protocol NextEpisodeStreamPrewarming: Sendable {
    func isPrewarmed(url: URL) -> Bool
    func prewarm(url: URL, httpHeaders: [String: String], byteBudget: Int) async
}

public struct AetherNextEpisodeStreamPrewarmer: NextEpisodeStreamPrewarming {
    public init() {}

    public func isPrewarmed(url: URL) -> Bool {
        AetherEngine.isPrewarmed(url: url)
    }

    public func prewarm(url: URL, httpHeaders: [String: String], byteBudget: Int) async {
        _ = await AetherEngine.prewarm(url: url, httpHeaders: httpHeaders, byteBudget: byteBudget)
    }
}

/// Owns next-episode 48 MiB byte prewarming (driven immediately by WS `prewarm.ready`
/// and idempotently by the 15s HTTP heartbeat fallback) and 0-RTT prewarm handoff.
@MainActor
@Observable
final class PlayerNextEpisodePrewarmer {
    @ObservationIgnored weak var host: PlayerViewModel?
    @ObservationIgnored private let streamPrewarmer: any NextEpisodeStreamPrewarming

    @ObservationIgnored var nextEpisodePrewarmTask: Task<Void, Never>?
    @ObservationIgnored var prewarmedNextEpisodeURL: URL?
    @ObservationIgnored var prewarmedNextEpisodeItemId: String?
    @ObservationIgnored var prewarmedNextEpisodeSessionId: String?
    @ObservationIgnored var prewarmedNextEpisodeStreamToken: String?
    @ObservationIgnored var prewarmedNextEpisodeSession: TvPlaybackSession?
    @ObservationIgnored var prewarmedNextEpisodeSecretRegistered: Bool = false

    init(streamPrewarmer: any NextEpisodeStreamPrewarming = AetherNextEpisodeStreamPrewarmer()) {
        self.streamPrewarmer = streamPrewarmer
    }

    func bindHost(_ host: PlayerViewModel) {
        self.host = host
    }

    nonisolated static func nextEpisodePrewarmBudget(
        prewarmInfo: TvNextEpisodePrewarmInfo,
        fallbackCandidate: TvCandidateInfo?,
        availableMemoryBytes: UInt64 = DeviceHardwareCapabilities.availableMemoryBytes()
    ) -> Int {
        let effectiveSource = prewarmInfo.source
            ?? prewarmInfo.playbackSession?.selectedCandidate.source
            ?? fallbackCandidate?.source
        let effectiveTier = prewarmInfo.tier
            ?? prewarmInfo.playbackSession?.selectedCandidate.tier
            ?? fallbackCandidate?.tier
        return PlaybackPrewarmBudgetPolicy.nextEpisodeByteBudget(
            source: effectiveSource,
            tier: effectiveTier,
            availableMemoryBytes: availableMemoryBytes
        )
    }

    func handlePrewarmReadyEvent(
        parentSessionId: String?,
        prewarmInfo: TvNextEpisodePrewarmInfo,
        client: LunaCoreClient
    ) {
        guard let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted else {
            return
        }
        if let parentSid = parentSessionId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !parentSid.isEmpty,
           host.sessionController.activeSession?.sessionId != parentSid {
            return
        }
        handleNextEpisodePrewarm(prewarmInfo, client: client)
    }

    func handleNextEpisodePrewarm(_ prewarmInfo: TvNextEpisodePrewarmInfo, client: LunaCoreClient) {
        guard !Task.isCancelled,
              let host,
              !host.sessionController.isDismissing,
              !host.sessionController.isTeardownCompleted else {
            return
        }
        if let fallbackNext = prewarmInfo.nextEpisode,
           let cur = host.sessionController.activeSession,
           cur.nextEpisode == nil {
            host.sessionController.activeSession = TvPlaybackSession(
                sessionId: cur.sessionId, streamToken: cur.streamToken, roomName: cur.roomName,
                hardwareProfile: cur.hardwareProfile, item: cur.item, selectedCandidate: cur.selectedCandidate,
                stream: cur.stream, tracks: cur.tracks, chapters: cur.chapters,
                subtitleDelayMs: cur.subtitleDelayMs, aetherConfig: cur.aetherConfig,
                heartbeatIntervalSeconds: cur.heartbeatIntervalSeconds, nextEpisode: fallbackNext
            )
        }
        let resolvedSessionId = prewarmInfo.sessionId ?? prewarmInfo.playbackSession?.sessionId
        let resolvedItemId = prewarmInfo.itemId
            ?? prewarmInfo.playbackSession?.item.itemId
            ?? prewarmInfo.nextEpisode?.itemId
            ?? host.sessionController.activeSession?.nextEpisode?.itemId
        if resolvedSessionId != nil || prewarmInfo.playbackSession != nil || (prewarmInfo.canClientPrewarmBytes == true && prewarmInfo.streamUrl != nil) {
            if let sid = resolvedSessionId {
                let previousSid = prewarmedNextEpisodeSessionId ?? prewarmedNextEpisodeSession?.sessionId
                if let previousSid, !previousSid.isEmpty, previousSid != sid {
                    PlayerResolvePipeline.stopSessionDetached(sessionId: previousSid, client: client)
                    prewarmedNextEpisodeSession = nil
                    let incomingToken = prewarmInfo.streamToken ?? prewarmInfo.playbackSession?.streamToken
                    if incomingToken == nil,
                       let oldTok = prewarmedNextEpisodeStreamToken,
                       oldTok.count >= 8,
                       prewarmedNextEpisodeSecretRegistered {
                        EngineLog.unregisterSecret(oldTok)
                        prewarmedNextEpisodeStreamToken = nil
                        prewarmedNextEpisodeSecretRegistered = false
                    }
                }
                prewarmedNextEpisodeSessionId = sid
            }
            if let resolvedItemId {
                prewarmedNextEpisodeItemId = resolvedItemId
            }
            if let session = prewarmInfo.playbackSession {
                prewarmedNextEpisodeSession = session
            }
            if let tok = prewarmInfo.streamToken ?? prewarmInfo.playbackSession?.streamToken, tok.count >= 8 {
                if prewarmedNextEpisodeStreamToken != tok || !prewarmedNextEpisodeSecretRegistered {
                    if let oldTok = prewarmedNextEpisodeStreamToken, oldTok.count >= 8, oldTok != tok, prewarmedNextEpisodeSecretRegistered {
                        EngineLog.unregisterSecret(oldTok)
                    }
                    _ = EngineLog.registerSecret(tok)
                    prewarmedNextEpisodeStreamToken = tok
                    prewarmedNextEpisodeSecretRegistered = true
                }
            }
        }
        if prewarmInfo.canClientPrewarmBytes == true,
           let relPath = prewarmInfo.streamUrl ?? prewarmInfo.playbackSession?.stream.url,
           let streamURL = client.buildAbsoluteURL(relPath),
           prewarmedNextEpisodeURL != streamURL {
            prewarmedNextEpisodeURL = streamURL
            let prewarmBudget = Self.nextEpisodePrewarmBudget(
                prewarmInfo: prewarmInfo,
                fallbackCandidate: host.sessionController.activeSession?.selectedCandidate
            )
            if prewarmBudget > 0 {
                let headers = client.streamHTTPHeaders(for: streamURL)
                let prewarmer = streamPrewarmer
                nextEpisodePrewarmTask?.cancel()
                nextEpisodePrewarmTask = Task.detached(priority: .utility) {
                    guard !Task.isCancelled else { return }
                    if !prewarmer.isPrewarmed(url: streamURL) {
                        await prewarmer.prewarm(url: streamURL, httpHeaders: headers, byteBudget: prewarmBudget)
                    }
                }
            }
        }
    }

    func consumePrewarmForNextEpisode(
        itemId: String,
        client: LunaCoreClient? = nil
    ) -> (matchedSessionId: String?, streamToken: String?, preparedSession: TvPlaybackSession?, secretRegistered: Bool) {
        let isMatch = prewarmedNextEpisodeItemId == itemId
        let existingSid = prewarmedNextEpisodeSessionId ?? prewarmedNextEpisodeSession?.sessionId
        let matched = isMatch ? existingSid : nil
        let prepared = isMatch ? prewarmedNextEpisodeSession : nil
        let token = prewarmedNextEpisodeStreamToken
        let secretRegistered = isMatch && prewarmedNextEpisodeSecretRegistered && (token?.count ?? 0) >= 8
        if !isMatch {
            if let existingSid, !existingSid.isEmpty,
               let stopClient = client ?? host?.sessionController.activeClient {
                PlayerResolvePipeline.stopSessionDetached(sessionId: existingSid, client: stopClient)
            }
            if prewarmedNextEpisodeSecretRegistered, let token, token.count >= 8 {
                EngineLog.unregisterSecret(token)
            }
        }
        clearStateAndTasks()
        return (matched, isMatch ? token : nil, prepared, secretRegistered)
    }

    func unregisterPrewarmSecretOnTeardown() {
        nextEpisodePrewarmTask?.cancel()
        nextEpisodePrewarmTask = nil
        if let nextTok = prewarmedNextEpisodeStreamToken, nextTok.count >= 8 {
            EngineLog.unregisterSecret(nextTok)
        }
        clearStateAndTasks()
    }

    func cancelTasks() {
        nextEpisodePrewarmTask?.cancel()
        nextEpisodePrewarmTask = nil
    }

    private func clearStateAndTasks() {
        nextEpisodePrewarmTask?.cancel()
        nextEpisodePrewarmTask = nil
        prewarmedNextEpisodeURL = nil
        prewarmedNextEpisodeItemId = nil
        prewarmedNextEpisodeSessionId = nil
        prewarmedNextEpisodeStreamToken = nil
        prewarmedNextEpisodeSession = nil
        prewarmedNextEpisodeSecretRegistered = false
    }
}
