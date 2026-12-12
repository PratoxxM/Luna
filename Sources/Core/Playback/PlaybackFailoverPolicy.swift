import Foundation

/// Active stall watchdog category evaluated against `AetherEngine.clock.currentTime`.
public enum PlaybackStallWatchdogKind: Equatable, Sendable {
    case none
    case stalled
    case rebuffering
}

/// Pure, Linux-testable policy governing automatic mid-stream failover on recoverable
/// stream errors and unrecovered playback stalls (`10 s` stalled / `14 s` rebuffering).
public struct PlaybackFailoverPolicy: Equatable, Sendable {
    public static let stalledThresholdSeconds: Double = 10.0
    public static let rebufferingThresholdSeconds: Double = 14.0
    public static let maxAutomaticAttempts: Int = 2
    public static let clockProgressEpsilonSeconds: Double = 0.05
    public static let noFailoverCandidateMessage = "Ingen romkompatibel reservekilde tilgjengelig for avspilling."

    public private(set) var automaticAttemptCount: Int = 0
    public private(set) var triedCandidateIds: [String] = []
    public private(set) var stallStartedAtSeconds: Double?
    public private(set) var lastObservedClockSeconds: Double?
    public private(set) var activeStallKind: PlaybackStallWatchdogKind = .none

    public init() {}

    public var canAttemptAutomaticFailover: Bool {
        automaticAttemptCount < Self.maxAutomaticAttempts
    }

    public mutating func reset() {
        automaticAttemptCount = 0
        triedCandidateIds.removeAll(keepingCapacity: false)
        clearWatchdog()
    }

    public mutating func clearWatchdog() {
        stallStartedAtSeconds = nil
        lastObservedClockSeconds = nil
        activeStallKind = .none
    }

    @discardableResult
    public mutating func registerAttempt(failedCandidateId: String?) -> [String] {
        automaticAttemptCount += 1
        recordExcludedCandidateIds(failedCandidateId.map { [$0] } ?? [])
        clearWatchdog()
        return triedCandidateIds
    }

    public mutating func refundAttemptIfAlreadySwitched() {
        if automaticAttemptCount > 0 {
            automaticAttemptCount -= 1
        }
    }

    public mutating func recordExcludedCandidateIds(_ ids: [String]) {
        for rawId in ids {
            let trimmed = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !triedCandidateIds.contains(trimmed) else { continue }
            triedCandidateIds.append(trimmed)
        }
    }

    /// Evaluates whether a stalled or rebuffering episode has exceeded its watchdog threshold
    /// without meaningful playback clock progression (`>= 0.05 s`).
    ///
    /// Transitions from `.rebuffering` to `.stalled` without clock progression preserve the
    /// earliest stall anchor (`stallStartedAtSeconds`) so total stall time remains bounded by `10 s`.
    public mutating func evaluateStallWatchdog(
        kind: PlaybackStallWatchdogKind,
        clockSeconds: Double,
        nowSeconds: Double,
        isBlocked: Bool
    ) -> PlaybackStallWatchdogKind? {
        guard !isBlocked, kind != .none, nowSeconds.isFinite else {
            clearWatchdog()
            return nil
        }

        if stallStartedAtSeconds == nil {
            stallStartedAtSeconds = nowSeconds
            lastObservedClockSeconds = clockSeconds.isFinite ? clockSeconds : nil
            activeStallKind = kind
            return nil
        }

        if clockSeconds.isFinite {
            if let lastClock = lastObservedClockSeconds {
                if clockSeconds - lastClock >= Self.clockProgressEpsilonSeconds {
                    lastObservedClockSeconds = clockSeconds
                    stallStartedAtSeconds = nowSeconds
                    activeStallKind = kind
                    return nil
                }
            } else {
                lastObservedClockSeconds = clockSeconds
            }
        }

        activeStallKind = kind
        guard canAttemptAutomaticFailover, let startedAt = stallStartedAtSeconds else {
            return nil
        }
        let threshold = kind == .stalled ? Self.stalledThresholdSeconds : Self.rebufferingThresholdSeconds
        if nowSeconds - startedAt >= threshold {
            clearWatchdog()
            return kind
        }
        return nil
    }

    // MARK: - Error Classification & Reason Mapping

    private static let recoverableStatusAndURLCodes: Set<Int> = [
        401, 403, 404, 408, 410, 429, 500, 502, 503, 504,
        -1001, // NSURLErrorTimedOut
        -1004, // NSURLErrorCannotConnectToHost
        -1005, // NSURLErrorNetworkConnectionLost
        -1011, // NSURLErrorBadServerResponse
    ]

    private static let fatalStatusAndURLCodes: Set<Int> = [
        -1009, // NSURLErrorNotConnectedToInternet
        -1200, -1201, -1202, -1203, -1204, -1205, -1206, // TLS / certificate failures
    ]

    private static let fatalMessageTokenSequences: [[String]] = [
        ["certificate"],
        ["tls"],
        ["ssl"],
        ["untrusted"],
        ["disk", "space"],
        ["no", "space", "left"],
        ["storage", "exhausted"],
        ["audio", "bridge"],
        ["not", "connected", "to", "the", "internet"],
        ["offline"],
    ]

    private static let recoverableMessageTokenSequences: [[String]] = [
        ["timeout"],
        ["timed", "out"],
        ["connection"],
        ["eof"],
        ["end", "of", "file"],
        ["broken", "pipe"],
        ["reset", "by", "peer"],
        ["rate", "limit"],
        ["range"],
        ["401"],
        ["403"],
        ["404"],
        ["408"],
        ["410"],
        ["429"],
        ["500"],
        ["502"],
        ["503"],
        ["504"],
    ]

    private static func normalizedMessageTokens(from rawMessage: String) -> [Substring] {
        rawMessage
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
    }

    private static func containsTokenSequence(_ tokens: [Substring], sequence: [String]) -> Bool {
        guard !sequence.isEmpty, tokens.count >= sequence.count else { return false }
        if sequence.count == 1, let single = sequence.first {
            return tokens.contains { $0 == single }
        }
        let limit = tokens.count - sequence.count
        for start in 0...limit {
            var matched = true
            for offset in 0..<sequence.count where tokens[start + offset] != sequence[offset] {
                matched = false
                break
            }
            if matched { return true }
        }
        return false
    }

    public static func isRecoverableMidStreamError(
        category: PlaybackErrorCategory,
        underlyingCode: Int? = nil,
        ffmpegErrorCode: Int? = nil,
        rawMessage: String = ""
    ) -> Bool {
        switch category {
        case .sourceOpenFailed,
             .sourceRefused,
             .sourceFabricatesRanges,
             .noPlayableTrackWithinBudget,
             .vodSourceFailed,
             .sourceRateLimited,
             .dolbyVisionRequiresHardware:
            return true
        case .sourceCertificateRejected,
             .audioBridgeProducedNoOutput,
             .storageExhausted:
            return false
        case .unknown:
            if let code = underlyingCode {
                if fatalStatusAndURLCodes.contains(code) {
                    return false
                }
                if recoverableStatusAndURLCodes.contains(code) {
                    return true
                }
            }
            let tokens = normalizedMessageTokens(from: rawMessage)
            if fatalMessageTokenSequences.contains(where: { containsTokenSequence(tokens, sequence: $0) }) {
                return false
            }
            if let ffmpegCode = ffmpegErrorCode, ffmpegCode != 0 {
                return true
            }
            return recoverableMessageTokenSequences.contains(where: { containsTokenSequence(tokens, sequence: $0) })
        }
    }

    public static func serverReason(for category: PlaybackErrorCategory) -> String {
        switch category {
        case .sourceOpenFailed: return "source_open_failed"
        case .sourceRefused: return "source_refused"
        case .sourceCertificateRejected: return "source_certificate_rejected"
        case .sourceFabricatesRanges: return "source_fabricates_ranges"
        case .noPlayableTrackWithinBudget: return "no_playable_track_within_budget"
        case .vodSourceFailed: return "vod_source_failed"
        case .sourceRateLimited: return "source_rate_limited"
        case .audioBridgeProducedNoOutput: return "audio_bridge_no_output"
        case .storageExhausted: return "storage_exhausted"
        case .dolbyVisionRequiresHardware: return "dolby_vision_requires_hardware"
        case .unknown: return "playback_error"
        }
    }

    public static func serverReason(forWatchdog kind: PlaybackStallWatchdogKind) -> String {
        switch kind {
        case .stalled: return "stall_timeout"
        case .rebuffering: return "rebuffering_timeout"
        case .none: return "playback_stall"
        }
    }

    public static func friendlySwitchErrorMessage(
        statusCode: Int,
        code: String?,
        serverMessage: String?
    ) -> String {
        let normalizedCode = (code ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if normalizedCode == "no_failover_candidate" {
            return noFailoverCandidateMessage
        }
        if let serverMessage {
            let trimmed = serverMessage.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if statusCode == 409 || statusCode == 503 {
            return noFailoverCandidateMessage
        }
        return "HTTP \(statusCode)"
    }

    public static func isNoFailoverCandidateError(_ error: Error) -> Bool {
        guard let lcError = error as? LunaCoreError,
              case .serverMessage(let status, let message) = lcError else {
            return false
        }
        return status == 409 ||
            status == 503 ||
            message == noFailoverCandidateMessage ||
            message.localizedCaseInsensitiveContains("no_failover_candidate")
    }
}
