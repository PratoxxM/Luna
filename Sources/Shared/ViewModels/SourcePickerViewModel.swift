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
                       !mismatchedSid.isEmpty {
                        preResolve.discardHandedOverPrewarmedSources()
                        if let client {
                            DetailPreResolveController.stopSessionDetached(sessionId: mismatchedSid, client: client)
                        }
                    }
                    effectiveToken = nil
                    effectiveCandidateId = picked.candidateId
                }
            } else {
                effectiveToken = nil
                effectiveCandidateId = picked.candidateId
            }
        } else if let reusedPrepareToken {
            if let preResolve {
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
    func fetchAlternatives(sessionId: String) async throws -> TvAlternativesResponse
    func fetchItemCandidates(
        itemId: String,
        title: String,
        seriesTitle: String?
    ) async throws -> TvAlternativesResponse
}

extension LunaCoreClient: SourcePickerSessionClient {}

@MainActor
@Observable
internal final class SourcePickerViewModel {
    private(set) var candidates: [TvCandidateInfo] = []
    private(set) var activeCandidateId: String?
    @ObservationIgnored private(set) var resolvedPrepareToken: String?
    @ObservationIgnored private(set) var existingTokenFailed: Bool = false
    @ObservationIgnored private(set) var loadedViaFastItemCandidates: Bool = false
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
            guard let sessionToken = SourcePickerTokenPolicy.effectiveExistingPrepareToken(
                rawExistingToken: context.existingPrepareToken,
                existingTokenFailed: existingTokenFailed
            ) else {
                let fastAlt = try await client.fetchItemCandidates(
                    itemId: context.itemId,
                    title: context.apiTitle,
                    seriesTitle: context.seriesTitle
                )
                if Task.isCancelled || isDismissed { return }
                applyFastItemCandidates(fastAlt)
                isLoading = false
                return
            }

            resolvedPrepareToken = sessionToken
            usedExistingToken = true

            if Task.isCancelled || isDismissed {
                return
            }

            let alt = try await client.fetchAlternatives(sessionId: sessionToken)
            if Task.isCancelled || isDismissed {
                return
            }
            candidates = alt.alternatives
            activeCandidateId = alt.activeCandidateId
                ?? alt.alternatives.first(where: { $0.isActive == true })?.candidateId
        } catch where LunaCoreError.isCancellation(error) {
            return
        } catch LunaCoreError.unauthorized {
            if !Task.isCancelled && !isDismissed {
                onUnauthorized()
            }
        } catch {
            if Task.isCancelled || isDismissed {
                return
            }
            if usedExistingToken {
                existingTokenFailed = true
                resolvedPrepareToken = nil
                do {
                    let fastAlt = try await client.fetchItemCandidates(
                        itemId: context.itemId,
                        title: context.apiTitle,
                        seriesTitle: context.seriesTitle
                    )
                    if Task.isCancelled || isDismissed { return }
                    applyFastItemCandidates(fastAlt)
                    isLoading = false
                    return
                } catch where LunaCoreError.isCancellation(error) {
                    return
                } catch LunaCoreError.unauthorized {
                    if !Task.isCancelled && !isDismissed {
                        onUnauthorized()
                    }
                    isLoading = false
                    return
                } catch {
                    if Task.isCancelled || isDismissed { return }
                    errorMessage = LunaCopy.friendlyErrorMessage(error)
                }
            } else {
                errorMessage = LunaCopy.friendlyErrorMessage(error)
            }
        }
        isLoading = false
    }

    private func applyFastItemCandidates(_ fastAlt: TvAlternativesResponse) {
        let nonEmptySid = fastAlt.sessionId.trimmingCharacters(in: .whitespacesAndNewlines)
        resolvedPrepareToken = nonEmptySid.isEmpty ? nil : nonEmptySid
        loadedViaFastItemCandidates = true
        candidates = fastAlt.alternatives
        activeCandidateId = fastAlt.activeCandidateId
            ?? fastAlt.alternatives.first(where: { $0.isActive == true })?.candidateId
    }

    func selectCandidate(
        _ candidate: TvCandidateInfo,
        isCurrent: Bool,
        onSelectCandidate: (TvCandidateInfo, String?) -> Void
    ) {
        if isCurrent, let tok = resolvedPrepareToken, !tok.isEmpty {
            onSelectCandidate(candidate, tok)
        } else if isCurrent, loadedViaFastItemCandidates {
            onSelectCandidate(candidate, SourcePickerTokenPolicy.adoptInflightDefaultSentinel)
        } else {
            onSelectCandidate(candidate, nil)
        }
    }

    func handleDisappear() {
        isDismissed = true
    }
}
