import Foundation
import Observation

public struct SourcePickerContext: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let itemId: String
    public let title: String
    public let seriesTitle: String?
    public let season: Int?
    public let episode: Int?
    public let startPositionSeconds: Double?
    public let existingPrepareToken: String?
    public let backdropUrl: String?
    public let logoUrl: String?

    public init(
        itemId: String,
        title: String,
        seriesTitle: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        startPositionSeconds: Double? = nil,
        existingPrepareToken: String? = nil,
        backdropUrl: String? = nil,
        logoUrl: String? = nil
    ) {
        self.id = "\(itemId)#\(UUID().uuidString)"
        self.itemId = itemId
        self.title = title
        self.seriesTitle = seriesTitle
        let parsed = EpisodeTitleFormatter.resolveSeasonAndEpisode(
            itemId: itemId,
            season: season,
            episode: episode
        )
        self.season = parsed.season
        self.episode = parsed.episode
        self.startPositionSeconds = startPositionSeconds
        self.existingPrepareToken = existingPrepareToken
        self.backdropUrl = backdropUrl
        self.logoUrl = logoUrl
    }

    public var apiTitle: String {
        EpisodeTitleFormatter.apiEpisodeTitle(
            rawTitle: title,
            seriesTitle: seriesTitle,
            itemId: itemId,
            season: season,
            episode: episode
        )
    }

    public var displaySubject: String {
        EpisodeTitleFormatter.sourcePickerSubject(
            title: title,
            seriesTitle: seriesTitle,
            itemId: itemId,
            season: season,
            episode: episode
        )
    }
}

internal enum SourcePickerTokenPolicy {
    nonisolated static let adoptInflightDefaultSentinel = "__luna_adopt_default_inflight__"

    nonisolated static func effectiveExistingPrepareToken(
        rawExistingToken: String?,
        existingTokenFailed: Bool
    ) -> String? {
        guard !existingTokenFailed,
              let existing = rawExistingToken?.trimmingCharacters(in: .whitespacesAndNewlines),
              !existing.isEmpty else {
            return nil
        }
        return existing
    }

    @MainActor
    static func makeLaunchRequest(
        picked: TvCandidateInfo,
        reusedPrepareToken: String?,
        createdPreparedSession: TvPlaybackSession? = nil,
        context target: SourcePickerContext,
        preResolve: DetailPreResolveController? = nil,
        client: LunaCoreClient? = nil,
        fallbackBackdropUrl: String? = nil,
        fallbackLogoUrl: String? = nil
    ) -> PlaybackLaunchRequest {
        var effectiveToken: String? = reusedPrepareToken
        var effectiveCandidateId: String? = reusedPrepareToken == nil ? picked.candidateId : nil
        var handedOverSession: TvPlaybackSession? = nil
        var handedOverInflight: Task<TvPrepareResponse?, Never>? = nil
        var handedOverInflightToken: String? = nil
        var handedOverSecretRegistered = false

        if reusedPrepareToken == adoptInflightDefaultSentinel {
            if let preResolve {
                let handoff = preResolve.consumeHandoffForPlayback(
                    itemId: target.itemId,
                    startPosition: target.startPositionSeconds,
                    client: client
                )
                if let readySession = handoff.preparedSession,
                   readySession.selectedCandidate.candidateId == picked.candidateId {
                    effectiveToken = handoff.prepareToken ?? readySession.sessionId
                    effectiveCandidateId = nil
                    handedOverSession = readySession
                    handedOverSecretRegistered = handoff.preparedStreamSecretRegistered
                } else if handoff.inflightPrepareTask != nil {
                    effectiveToken = nil
                    effectiveCandidateId = nil
                    handedOverInflight = handoff.inflightPrepareTask
                    handedOverInflightToken = handoff.inflightPrepareToken
                } else {
                    if handoff.preparedStreamSecretRegistered {
                        preResolve.unregisterHandedOverSecret(handoff.preparedSession?.streamToken)
                    }
                    if let mismatchedSid = handoff.preparedSession?.sessionId ?? handoff.prepareToken,
                       !mismatchedSid.isEmpty,
                       let client {
                        DetailPreResolveController.stopSessionDetached(sessionId: mismatchedSid, client: client)
                    }
                    effectiveToken = nil
                    effectiveCandidateId = picked.candidateId
                }
            } else {
                effectiveToken = nil
                effectiveCandidateId = picked.candidateId
            }
        } else if let reusedPrepareToken {
            if let createdPreparedSession {
                preResolve?.discardPreparedSession(
                    excludingSessionId: createdPreparedSession.sessionId,
                    client: client
                )
                handedOverSession = createdPreparedSession
            } else if let preResolve {
                let handoff = preResolve.consumeHandoffForPlayback(
                    itemId: target.itemId,
                    startPosition: target.startPositionSeconds,
                    client: client
                )
                if handoff.preparedSession == nil {
                    preResolve.discardPreparedSession(
                        excludingSessionId: reusedPrepareToken,
                        client: client
                    )
                }
                handedOverSession = handoff.preparedSession
                handedOverInflight = handoff.inflightPrepareTask
                handedOverInflightToken = handoff.inflightPrepareToken
                handedOverSecretRegistered = handoff.preparedStreamSecretRegistered
            }
        } else {
            preResolve?.discardPreparedSession(client: client)
        }

        return PlaybackLaunchRequest(
            itemId: target.itemId,
            title: target.title,
            seriesTitle: target.seriesTitle,
            season: target.season,
            episode: target.episode,
            startPositionSeconds: target.startPositionSeconds,
            candidateId: effectiveCandidateId,
            prepareToken: effectiveToken,
            preparedSession: handedOverSession,
            inflightPrepareTask: handedOverInflight,
            inflightPrepareToken: handedOverInflightToken,
            preparedStreamSecretRegistered: handedOverSecretRegistered,
            backdropUrl: target.backdropUrl ?? fallbackBackdropUrl,
            logoUrl: target.logoUrl ?? fallbackLogoUrl
        )
    }
}

internal protocol SourcePickerSessionClient: Sendable {
    func preparePlayback(
        itemId: String,
        title: String,
        seriesTitle: String?,
        startPositionSeconds: Double?,
        prepareToken: String?
    ) async throws -> TvPrepareResponse
    func cancelInflightPlayback(
        sessionId: String?,
        resolveId: String?,
        itemId: String?,
        prepareToken: String?
    ) async throws
    func fetchAlternatives(sessionId: String) async throws -> TvAlternativesResponse
    func fetchItemCandidates(
        itemId: String,
        title: String,
        seriesTitle: String?
    ) async throws -> TvAlternativesResponse
    func sendHeartbeat(
        sessionId: String,
        state: String,
        positionSeconds: Double,
        durationSeconds: Double,
        completed: Bool?
    ) async throws -> TvHeartbeatResponse
}

extension SourcePickerSessionClient {
    func fetchItemCandidates(
        itemId: String,
        title: String,
        seriesTitle: String?
    ) async throws -> TvAlternativesResponse {
        throw LunaCoreError.serverMessage(404, "unsupported")
    }
}

extension LunaCoreClient: SourcePickerSessionClient {}

@MainActor
@Observable
internal final class SourcePickerViewModel {
    private(set) var candidates: [TvCandidateInfo] = []
    private(set) var activeCandidateId: String?
    @ObservationIgnored private(set) var resolvedPrepareToken: String?
    @ObservationIgnored private(set) var existingTokenFailed: Bool = false
    @ObservationIgnored private(set) var createdOrphanSessionId: String?
    @ObservationIgnored private(set) var createdPreparedSession: TvPlaybackSession?
    @ObservationIgnored private(set) var inflightPrepareToken: String?
    @ObservationIgnored private(set) var loadedViaFastItemCandidates: Bool = false
    @ObservationIgnored private(set) var didSelectCandidate: Bool = false
    private(set) var isLoading: Bool = true
    private(set) var errorMessage: String?
    @ObservationIgnored private(set) var isDismissed: Bool = false

    func handleAppear() {
        isDismissed = false
    }

    func loadCandidates(
        context: SourcePickerContext,
        client: (any SourcePickerSessionClient)?,
        onUnauthorized: () -> Void
    ) async {
        guard !Task.isCancelled, !isDismissed else { return }
        if !didSelectCandidate {
            stopOrphanSessionIfNeeded(context: context, client: client)
        }
        guard let client else {
            isLoading = false
            errorMessage = "Mangler tilkobling til LunaCore."
            return
        }
        isLoading = true
        errorMessage = nil

        var usedExistingToken = false
        loadedViaFastItemCandidates = false
        do {
            let sessionToken: String
            if let existing = SourcePickerTokenPolicy.effectiveExistingPrepareToken(
                rawExistingToken: context.existingPrepareToken,
                existingTokenFailed: existingTokenFailed
            ) {
                sessionToken = existing
                resolvedPrepareToken = existing
                createdPreparedSession = nil
                usedExistingToken = true
            } else {
                do {
                    let fastAlt = try await client.fetchItemCandidates(
                        itemId: context.itemId,
                        title: context.apiTitle,
                        seriesTitle: context.seriesTitle
                    )
                    if Task.isCancelled || isDismissed { return }
                    let nonEmptySid = fastAlt.sessionId.trimmingCharacters(in: .whitespacesAndNewlines)
                    resolvedPrepareToken = nonEmptySid.isEmpty ? nil : nonEmptySid
                    createdOrphanSessionId = nil
                    createdPreparedSession = nil
                    loadedViaFastItemCandidates = true
                    candidates = fastAlt.alternatives
                    activeCandidateId = fastAlt.activeCandidateId
                        ?? fastAlt.alternatives.first(where: { $0.isActive == true })?.candidateId
                    isLoading = false
                    return
                } catch let LunaCoreError.serverMessage(status, _) where status == 404 || status == 405 {
                    // Fallback to full prepare + alternatives on older servers without /playback/candidates
                }

                let reqToken = UUID().uuidString
                inflightPrepareToken = reqToken
                defer {
                    if inflightPrepareToken == reqToken {
                        inflightPrepareToken = nil
                    }
                }
                let prep = try await client.preparePlayback(
                    itemId: context.itemId,
                    title: context.apiTitle,
                    seriesTitle: context.seriesTitle,
                    startPositionSeconds: context.startPositionSeconds,
                    prepareToken: reqToken
                )
                if Task.isCancelled || isDismissed {
                    if let orphanSid = prep.playbackSession?.sessionId {
                        Self.stopSessionDetached(sessionId: orphanSid, client: client)
                    }
                    return
                }
                guard let tok = prep.prepareToken, !tok.isEmpty else {
                    if let orphanSid = prep.playbackSession?.sessionId {
                        Self.stopSessionDetached(sessionId: orphanSid, client: client)
                    }
                    candidates = []
                    isLoading = false
                    return
                }
                sessionToken = tok
                resolvedPrepareToken = tok
                createdOrphanSessionId = prep.playbackSession?.sessionId
                createdPreparedSession = prep.playbackSession
            }

            if Task.isCancelled || isDismissed {
                if !didSelectCandidate {
                    stopOrphanSessionIfNeeded(context: context, client: client)
                }
                return
            }

            let alt = try await client.fetchAlternatives(sessionId: sessionToken)
            if Task.isCancelled || isDismissed {
                if !didSelectCandidate {
                    stopOrphanSessionIfNeeded(context: context, client: client)
                }
                return
            }
            candidates = alt.alternatives
            activeCandidateId = alt.activeCandidateId
                ?? alt.alternatives.first(where: { $0.isActive == true })?.candidateId
        } catch where LunaCoreError.isCancellation(error) {
            if !didSelectCandidate {
                stopOrphanSessionIfNeeded(context: context, client: client)
            }
            return
        } catch LunaCoreError.unauthorized {
            if !didSelectCandidate {
                stopOrphanSessionIfNeeded(context: context, client: client)
            }
            if !Task.isCancelled && !isDismissed {
                onUnauthorized()
            }
        } catch {
            if !didSelectCandidate {
                stopOrphanSessionIfNeeded(context: context, client: client)
            }
            if Task.isCancelled || isDismissed {
                return
            }
            if usedExistingToken {
                existingTokenFailed = true
                resolvedPrepareToken = nil
            }
            errorMessage = LunaCopy.friendlyErrorMessage(error)
        }
        isLoading = false
    }

    func selectCandidate(
        _ candidate: TvCandidateInfo,
        isCurrent: Bool,
        context: SourcePickerContext,
        client: (any SourcePickerSessionClient)?,
        onSelectCandidate: (TvCandidateInfo, String?, TvPlaybackSession?) -> Void
    ) {
        didSelectCandidate = true
        if isCurrent, let tok = resolvedPrepareToken, !tok.isEmpty {
            let handedOverSession = createdPreparedSession
            createdOrphanSessionId = nil
            createdPreparedSession = nil
            onSelectCandidate(candidate, tok, handedOverSession)
        } else if isCurrent, loadedViaFastItemCandidates {
            onSelectCandidate(candidate, SourcePickerTokenPolicy.adoptInflightDefaultSentinel, nil)
        } else {
            stopOrphanSessionIfNeeded(context: context, client: client)
            onSelectCandidate(candidate, nil, nil)
        }
    }

    func handleDisappear(
        context: SourcePickerContext,
        client: (any SourcePickerSessionClient)?
    ) {
        isDismissed = true
        if !didSelectCandidate {
            stopOrphanSessionIfNeeded(context: context, client: client)
        }
    }

    func stopOrphanSessionIfNeeded(
        context: SourcePickerContext,
        client: (any SourcePickerSessionClient)?
    ) {
        let activeExistingToken = SourcePickerTokenPolicy.effectiveExistingPrepareToken(
            rawExistingToken: context.existingPrepareToken,
            existingTokenFailed: existingTokenFailed
        )
        guard activeExistingToken == nil, let client else {
            return
        }
        if let pendingToken = inflightPrepareToken {
            inflightPrepareToken = nil
            let targetItemId = context.itemId
            Task.detached(priority: .utility) {
                try? await client.cancelInflightPlayback(
                    sessionId: nil,
                    resolveId: nil,
                    itemId: targetItemId,
                    prepareToken: pendingToken
                )
            }
        }
        guard let sid = createdOrphanSessionId else {
            createdPreparedSession = nil
            return
        }
        createdOrphanSessionId = nil
        createdPreparedSession = nil
        Self.stopSessionDetached(sessionId: sid, client: client)
    }

    private static func stopSessionDetached(
        sessionId: String,
        client: any SourcePickerSessionClient
    ) {
        Task.detached(priority: .utility) {
            _ = try? await client.sendHeartbeat(
                sessionId: sessionId,
                state: "stopped",
                positionSeconds: 0,
                durationSeconds: 0,
                completed: nil
            )
        }
    }
}
