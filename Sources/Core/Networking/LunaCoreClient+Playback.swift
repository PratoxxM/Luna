import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension LunaCoreClient {
    // MARK: - Pre-Resolve, Playback Resolve, Heartbeat & Source Switching

    public func preparePlayback(
        itemId: String,
        title: String,
        seriesTitle: String? = nil,
        startPositionSeconds: Double? = nil,
        prepareToken: String? = nil
    ) async throws -> TvPrepareResponse {
        struct PrepareBody: Encodable, Sendable {
            let itemId: String
            let title: String
            let seriesTitle: String?
            let startPositionSeconds: Double?
            let prepareToken: String?
        }
        let sanitizedTitle = EpisodeTitleFormatter.apiEpisodeTitle(
            rawTitle: title,
            seriesTitle: seriesTitle,
            itemId: itemId,
            season: nil,
            episode: nil
        )
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/playback/prepare",
            body: PrepareBody(
                itemId: itemId,
                title: sanitizedTitle,
                seriesTitle: seriesTitle,
                startPositionSeconds: startPositionSeconds,
                prepareToken: prepareToken
            )
        )
    }

    public func cancelInflightPlayback(
        sessionId: String? = nil,
        resolveId: String? = nil,
        itemId: String? = nil,
        prepareToken: String? = nil
    ) async throws {
        struct CancelBody: Encodable, Sendable {
            let sessionId: String?
            let resolveId: String?
            let itemId: String?
            let prepareToken: String?
        }
        struct CancelInflightLegacyBody: Encodable, Sendable {
            let sessionId: String?
            let resolveId: String?
            let itemId: String?
            let prepareToken: String?
            let state: String
            let cancelInflight: Bool
            let positionSeconds: Double
            let durationSeconds: Double
        }
        do {
            let _: TvMutationAckResponse = try await sendJSON(
                method: "POST",
                path: "/api/tv/v2/playback/cancel",
                body: CancelBody(
                    sessionId: sessionId,
                    resolveId: resolveId,
                    itemId: itemId,
                    prepareToken: prepareToken
                )
            )
        } catch let LunaCoreError.serverMessage(statusCode, _) where statusCode == 404 {
            do {
                let _: TvMutationAckResponse = try await sendJSON(
                    method: "POST",
                    path: "/api/tv/v2/playback/heartbeat",
                    body: CancelInflightLegacyBody(
                        sessionId: sessionId,
                        resolveId: resolveId,
                        itemId: itemId,
                        prepareToken: prepareToken,
                        state: "stopped",
                        cancelInflight: true,
                        positionSeconds: 0,
                        durationSeconds: 0
                    )
                )
            } catch let LunaCoreError.serverMessage(fallbackStatus, _) where fallbackStatus == 404 || fallbackStatus == 410 {
                return
            }
        }
    }

    public func resolvePlayback(
        itemId: String,
        title: String,
        seriesTitle: String?,
        startPositionSeconds: Double?,
        candidateId: String?,
        prepareToken: String? = nil
    ) async throws -> (httpStatus: Int, response: TvResolveStartResponse) {
        struct ResolveBody: Encodable, Sendable {
            let itemId: String
            let title: String
            let seriesTitle: String?
            let startPositionSeconds: Double?
            let candidateId: String?
            let prepareToken: String?
        }
        let sanitizedTitle = EpisodeTitleFormatter.apiEpisodeTitle(
            rawTitle: title,
            seriesTitle: seriesTitle,
            itemId: itemId,
            season: nil,
            episode: nil
        )
        return try await sendJSONWithStatus(
            method: "POST",
            path: "/api/tv/v2/playback/resolve",
            body: ResolveBody(
                itemId: itemId,
                title: sanitizedTitle,
                seriesTitle: seriesTitle,
                startPositionSeconds: startPositionSeconds,
                candidateId: candidateId,
                prepareToken: prepareToken
            )
        )
    }

    public func fetchResolveSnapshot(resolveId: String) async throws -> TvResolveSocketEvent {
        let encoded = resolveId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? resolveId
        return try await sendJSON(method: "GET", path: "/api/tv/v2/playback/resolve/\(encoded)")
    }

    public func sendHeartbeat(
        sessionId: String,
        state: String,
        positionSeconds: Double,
        durationSeconds: Double,
        completed: Bool? = nil
    ) async throws -> TvHeartbeatResponse {
        try await sendHeartbeat(
            sessionId: sessionId,
            state: state,
            positionSeconds: positionSeconds,
            durationSeconds: durationSeconds,
            completed: completed,
            subtitleDelayMs: nil,
            qos: nil
        )
    }

    public func sendHeartbeat(
        sessionId: String,
        state: String,
        positionSeconds: Double,
        durationSeconds: Double,
        completed: Bool? = nil,
        subtitleDelayMs: Int? = nil,
        qos: TvPlaybackQosPayload? = nil
    ) async throws -> TvHeartbeatResponse {
        struct HeartbeatBody: Encodable, Sendable {
            let sessionId: String
            let state: String
            let positionSeconds: Double
            let durationSeconds: Double
            let completed: Bool?
            let subtitleDelayMs: Int?
            let qos: TvPlaybackQosPayload?
        }
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/playback/heartbeat",
            body: HeartbeatBody(
                sessionId: sessionId,
                state: state,
                positionSeconds: positionSeconds,
                durationSeconds: durationSeconds,
                completed: completed,
                subtitleDelayMs: subtitleDelayMs,
                qos: qos
            )
        )
    }

    public func fetchAlternatives(sessionId: String) async throws -> TvAlternativesResponse {
        let encoded = sessionId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sessionId
        return try await sendJSON(method: "GET", path: "/api/tv/v2/playback/\(encoded)/alternatives")
    }

    public func fetchItemCandidates(
        itemId: String,
        title: String,
        seriesTitle: String? = nil
    ) async throws -> TvAlternativesResponse {
        struct CandidatesBody: Encodable, Sendable {
            let itemId: String
            let title: String
            let seriesTitle: String?
        }
        let sanitizedTitle = EpisodeTitleFormatter.apiEpisodeTitle(
            rawTitle: title,
            seriesTitle: seriesTitle,
            itemId: itemId,
            season: nil,
            episode: nil
        )
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/playback/candidates",
            body: CandidatesBody(
                itemId: itemId,
                title: sanitizedTitle,
                seriesTitle: seriesTitle
            )
        )
    }

    public func switchPlaybackSource(
        sessionId: String,
        candidateId: String? = nil,
        positionSeconds: Double,
        mode: String? = nil,
        failedCandidateId: String? = nil,
        excludeCandidateIds: [String]? = nil,
        reason: String? = nil
    ) async throws -> TvSwitchResponse {
        struct SwitchBody: Encodable, Sendable {
            let candidateId: String?
            let positionSeconds: Double
            let mode: String?
            let failedCandidateId: String?
            let excludeCandidateIds: [String]?
            let reason: String?
        }
        let encoded = sessionId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sessionId
        return try await sendJSONWithMappedError(
            method: "POST",
            path: "/api/tv/v2/playback/\(encoded)/switch",
            body: SwitchBody(
                candidateId: candidateId,
                positionSeconds: positionSeconds,
                mode: mode,
                failedCandidateId: failedCandidateId,
                excludeCandidateIds: excludeCandidateIds,
                reason: reason
            ),
            mapError: { status, code, message in
                PlaybackFailoverPolicy.friendlySwitchErrorMessage(
                    statusCode: status,
                    code: code,
                    serverMessage: message
                )
            }
        )
    }

    public func switchCandidate(
        sessionId: String,
        candidateId: String,
        positionSeconds: Double
    ) async throws -> TvPlaybackSession {
        try await switchPlaybackSource(
            sessionId: sessionId,
            candidateId: candidateId,
            positionSeconds: positionSeconds
        ).playbackSession
    }

    public func searchAndAttachSubtitles(
        sessionId: String,
        languages: [String] = ["nob", "nor", "no"],
        forced: Bool? = nil,
        cleanSdh: Bool? = nil
    ) async throws -> TvSubtitleSearchAttachResponse {
        struct SearchAttachBody: Encodable, Sendable {
            let languages: [String]
            let forced: Bool?
            let cleanSdh: Bool?
        }
        let encoded = sessionId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sessionId
        return try await sendJSON(
            method: "POST",
            path: "/api/tv/v2/playback/\(encoded)/subtitles/search-and-attach",
            body: SearchAttachBody(languages: languages, forced: forced, cleanSdh: cleanSdh)
        )
    }

    public func autoAlignSubtitles(
        sessionId: String,
        subtitleId: String? = nil,
        trackIndex: Int? = nil,
        language: String? = nil,
        subtitleDelayMs: Int? = nil,
        applyToFile: Bool? = nil
    ) async throws -> TvSubtitleAutoAlignResponse {
        struct AutoAlignBody: Encodable, Sendable {
            let subtitleId: String?
            let trackIndex: Int?
            let language: String?
            let subtitleDelayMs: Int?
            let applyToFile: Bool?
        }
        let encoded = sessionId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sessionId
        return try await sendJSONWithMappedError(
            method: "POST",
            path: "/api/tv/v2/playback/\(encoded)/subtitles/auto-align",
            body: AutoAlignBody(
                subtitleId: subtitleId,
                trackIndex: trackIndex,
                language: language,
                subtitleDelayMs: subtitleDelayMs,
                applyToFile: applyToFile
            ),
            mapError: { status, code, message in
                PlaybackSubtitleSyncActionPolicy.friendlyAlignErrorMessage(
                    statusCode: status,
                    code: code,
                    serverMessage: message
                )
            }
        )
    }

    public func fetchScrubFrame(
        sessionId: String,
        atSeconds seconds: Double,
        timeoutSeconds: TimeInterval = 6.0
    ) async throws -> TvScrubFrameResult {
        let bucket = PlaybackTrickplayPolicy.quantizedBucketSeconds(
            for: seconds,
            durationSeconds: 0
        ) ?? ((seconds.isFinite && seconds >= 0 ? Int(exactly: seconds.rounded(.down)) : nil) ?? 0)
        let path = PlaybackTrickplayPolicy.buildScrubFramePath(sessionId: sessionId, bucketSeconds: bucket)
        let (status, data, http) = try await executeRawAuthorizedGET(
            path: path,
            accept: "image/jpeg,image/*;q=0.9",
            timeoutSeconds: timeoutSeconds,
            useImageSession: true
        )
        if status == 401 {
            throw LunaCoreError.unauthorized
        }
        if status == 200, !data.isEmpty {
            let cacheHeader = http?.value(forHTTPHeaderField: "X-Trickplay-Cache")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            return .image(data: data, cacheHit: cacheHeader == "HIT")
        }
        let parsedErr = extractServerError(from: data)
        return .unavailable(statusCode: status, code: parsedErr.code)
    }
}
