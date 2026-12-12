import Foundation

public struct TvCandidateInfo: Codable, Identifiable, Equatable, Sendable {
    public let candidateId: String
    public let displayHeadline: String
    public let releaseTitle: String
    public let source: String
    public let tier: String?
    public let resolution: String?
    public let videoRangeType: String?
    public let dvProfile: Int?
    public let dvEnhancementLayer: String?
    public let audioCodec: String?
    public let sizeBytes: Int64?
    public let tvScore: Int?
    public let isActive: Bool?
    public let explanationChips: [String]?
    public let releaseGroup: String?
    public let isNorwegian: Bool?
    public let videoCodec: String?
    public let sourceQuality: String?
    public let channels: String?

    public init(
        candidateId: String, displayHeadline: String, releaseTitle: String, source: String,
        tier: String?, resolution: String?, videoRangeType: String?, dvProfile: Int?,
        dvEnhancementLayer: String?, audioCodec: String?, sizeBytes: Int64?, tvScore: Int?,
        isActive: Bool?, explanationChips: [String]?, releaseGroup: String?, isNorwegian: Bool?,
        videoCodec: String? = nil, sourceQuality: String? = nil, channels: String? = nil
    ) {
        self.candidateId = candidateId; self.displayHeadline = displayHeadline
        self.releaseTitle = releaseTitle; self.source = source; self.tier = tier
        self.resolution = resolution; self.videoRangeType = videoRangeType; self.dvProfile = dvProfile
        self.dvEnhancementLayer = dvEnhancementLayer; self.audioCodec = audioCodec; self.sizeBytes = sizeBytes
        self.tvScore = tvScore; self.isActive = isActive; self.explanationChips = explanationChips
        self.releaseGroup = releaseGroup; self.isNorwegian = isNorwegian; self.videoCodec = videoCodec
        self.sourceQuality = sourceQuality; self.channels = channels
    }

    public var id: String { candidateId }

    enum CodingKeys: String, CodingKey {
        case candidateId, displayHeadline, releaseTitle, source, tier, resolution
        case videoRangeType, dvProfile, dvEnhancementLayer, audioCodec, sizeBytes
        case tvScore, isActive, explanationChips, releaseGroup, isNorwegian
        case videoCodec, sourceQuality, channels
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawRelease = c.decodeFlexString(.releaseTitle) ?? ""
        let rawHeadline = c.decodeFlexString(.displayHeadline)
        self.candidateId = c.decodeFlexString(.candidateId) ?? "unknown"
        self.releaseTitle = rawRelease
        self.displayHeadline = (rawHeadline?.isEmpty == false ? rawHeadline : nil)
            ?? (rawRelease.isEmpty ? "Ukjent utgave" : rawRelease)
        self.source = c.decodeFlexString(.source) ?? "unknown"
        self.tier = c.decodeFlexString(.tier)
        self.resolution = c.decodeFlexString(.resolution)
        self.videoRangeType = c.decodeFlexString(.videoRangeType)
        self.dvProfile = c.decodeFlexInt(.dvProfile)
        self.dvEnhancementLayer = c.decodeFlexString(.dvEnhancementLayer)
        self.audioCodec = c.decodeFlexString(.audioCodec)
        self.sizeBytes = c.decodeFlexInt(.sizeBytes)
        self.tvScore = c.decodeFlexInt(.tvScore)
        self.isActive = c.decodeFlexBool(.isActive)
        self.explanationChips = try? c.decodeIfPresent([String].self, forKey: .explanationChips)
        self.releaseGroup = c.decodeFlexString(.releaseGroup)
        self.isNorwegian = c.decodeFlexBool(.isNorwegian)
        self.videoCodec = c.decodeFlexString(.videoCodec)
        self.sourceQuality = c.decodeFlexString(.sourceQuality)
        self.channels = c.decodeFlexChannels(.channels)
    }
}

private extension KeyedDecodingContainer {
    func decodeFlexString(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return String(d) }
        return nil
    }

    func decodeFlexInt<T: FixedWidthInteger & Decodable & LosslessStringConvertible>(_ key: Key) -> T? {
        if let i = try? decodeIfPresent(T.self, forKey: key) { return i }
        if let d = try? decodeIfPresent(Double.self, forKey: key), d.isFinite { return T(exactly: d.rounded()) }
        if let s = try? decodeIfPresent(String.self, forKey: key) {
            return T(s.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    func decodeFlexBool(_ key: Key) -> Bool? {
        if let b = try? decodeIfPresent(Bool.self, forKey: key) { return b }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i != 0 }
        return nil
    }

    func decodeFlexChannels(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        guard let count: Int = decodeFlexInt(key), count > 0 else { return nil }
        switch count {
        case 1: return "1.0"
        case 2: return "2.0"
        case 3...5: return "\(count).0"
        case 6...7: return "5.1"
        default: return "7.1"
        }
    }
}

public struct TvStreamEndpoint: Codable, Equatable, Sendable {
    public let url: String
    public let container: String?
    public let supportsByteRanges: Bool?
    public let zeroCopyMode: String?
    public let canClientPrewarmBytes: Bool?
    public let startPositionSeconds: Double?
    public let declaredDurationSeconds: Double?

    public init(url: String, container: String? = nil, supportsByteRanges: Bool? = nil, zeroCopyMode: String? = nil, canClientPrewarmBytes: Bool? = nil, startPositionSeconds: Double? = nil, declaredDurationSeconds: Double? = nil) {
        self.url = url; self.container = container; self.supportsByteRanges = supportsByteRanges
        self.zeroCopyMode = zeroCopyMode; self.canClientPrewarmBytes = canClientPrewarmBytes
        self.startPositionSeconds = startPositionSeconds; self.declaredDurationSeconds = declaredDurationSeconds
    }
}

public struct TvExternalSubtitle: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let url: String
    public let format: String?
    public let language: String?
    public let name: String?
    public let isForced: Bool?
    public let isHearingImpaired: Bool?
    public let isDefault: Bool?

    public init(id: String, url: String, format: String? = nil, language: String? = nil, name: String? = nil, isForced: Bool? = nil, isHearingImpaired: Bool? = nil, isDefault: Bool? = nil) {
        self.id = id; self.url = url; self.format = format; self.language = language; self.name = name
        self.isForced = isForced; self.isHearingImpaired = isHearingImpaired; self.isDefault = isDefault
    }
}

public struct TvSessionVideoTrack: Codable, Equatable, Sendable {
    public let streamIndex: Int?
    public let codec: String?
    public let width: Int?
    public let height: Int?
    public let frameRate: Double?
    public let videoRangeType: String?
    public let dvProfile: Int?
    public let dvEnhancementLayer: String?
    public let hdr10Plus: Bool?

    public init(
        streamIndex: Int? = nil,
        codec: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        frameRate: Double? = nil,
        videoRangeType: String? = nil,
        dvProfile: Int? = nil,
        dvEnhancementLayer: String? = nil,
        hdr10Plus: Bool? = nil
    ) {
        self.streamIndex = streamIndex
        self.codec = codec
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.videoRangeType = videoRangeType
        self.dvProfile = dvProfile
        self.dvEnhancementLayer = dvEnhancementLayer
        self.hdr10Plus = hdr10Plus
    }
}

public struct TvSessionAudioTrack: Codable, Equatable, Sendable {
    public let streamIndex: Int
    public let codec: String?
    public let profile: String?
    public let spatialFormat: String?
    public let channels: Int?
    public let channelLayout: String?
    public let language: String?
    public let displayTitle: String?
    public let isDefault: Bool?

    public init(
        streamIndex: Int,
        codec: String? = nil,
        profile: String? = nil,
        spatialFormat: String? = nil,
        channels: Int? = nil,
        channelLayout: String? = nil,
        language: String? = nil,
        displayTitle: String? = nil,
        isDefault: Bool? = nil
    ) {
        self.streamIndex = streamIndex
        self.codec = codec
        self.profile = profile
        self.spatialFormat = spatialFormat
        self.channels = channels
        self.channelLayout = channelLayout
        self.language = language
        self.displayTitle = displayTitle
        self.isDefault = isDefault
    }
}

public struct TvSessionEmbeddedSubtitleTrack: Codable, Equatable, Sendable {
    public let streamIndex: Int
    public let codec: String?
    public let language: String?
    public let displayTitle: String?
    public let isForced: Bool?
    public let isDefault: Bool?

    public init(
        streamIndex: Int,
        codec: String? = nil,
        language: String? = nil,
        displayTitle: String? = nil,
        isForced: Bool? = nil,
        isDefault: Bool? = nil
    ) {
        self.streamIndex = streamIndex
        self.codec = codec
        self.language = language
        self.displayTitle = displayTitle
        self.isForced = isForced
        self.isDefault = isDefault
    }
}

public struct TvSessionTracks: Codable, Equatable, Sendable {
    public let probeConfidence: String?
    public let video: TvSessionVideoTrack?
    public let audio: [TvSessionAudioTrack]?
    public let embeddedSubtitles: [TvSessionEmbeddedSubtitleTrack]?
    public let externalSubtitles: [TvExternalSubtitle]?
    public let chapters: [TvProbeChapter]?
    public let subtitleDelayMs: Int?

    public init(
        probeConfidence: String? = nil,
        video: TvSessionVideoTrack? = nil,
        audio: [TvSessionAudioTrack]? = nil,
        embeddedSubtitles: [TvSessionEmbeddedSubtitleTrack]? = nil,
        externalSubtitles: [TvExternalSubtitle]? = nil,
        chapters: [TvProbeChapter]? = nil,
        subtitleDelayMs: Int? = nil
    ) {
        self.probeConfidence = probeConfidence
        self.video = video
        self.audio = audio
        self.embeddedSubtitles = embeddedSubtitles
        self.externalSubtitles = externalSubtitles
        self.chapters = chapters
        self.subtitleDelayMs = subtitleDelayMs
    }
}

public struct TvObjectAudioConfig: Codable, Equatable, Sendable {
    public let mode: String
    public let layout: String?

    public init(mode: String, layout: String? = nil) {
        self.mode = mode; self.layout = layout
    }
}

public struct TvAetherConfig: Codable, Equatable, Sendable {
    public let preferDualLayerDolbyVision: Bool
    public let foldsDolbyVisionFEL: Bool?
    public let dolbyVisionHandling: String
    public let matchContentEnabled: Bool
    public let objectAudioRendering: TvObjectAudioConfig?
    public let audioBridgeMode: String
    public let preferredAudioLanguages: [String]?
    public let preferredSubtitleLanguages: [String]?
    public let generatesBackgroundScrubPreviews: Bool?
    public let maxConcurrentSourceRequests: Int?
    public let declaredDurationSeconds: Double?

    public init(
        preferDualLayerDolbyVision: Bool,
        foldsDolbyVisionFEL: Bool? = nil,
        dolbyVisionHandling: String,
        matchContentEnabled: Bool,
        objectAudioRendering: TvObjectAudioConfig? = nil,
        audioBridgeMode: String,
        preferredAudioLanguages: [String]? = nil,
        preferredSubtitleLanguages: [String]? = nil,
        generatesBackgroundScrubPreviews: Bool? = nil,
        maxConcurrentSourceRequests: Int? = nil,
        declaredDurationSeconds: Double? = nil
    ) {
        self.preferDualLayerDolbyVision = preferDualLayerDolbyVision
        self.foldsDolbyVisionFEL = foldsDolbyVisionFEL
        self.dolbyVisionHandling = dolbyVisionHandling
        self.matchContentEnabled = matchContentEnabled
        self.objectAudioRendering = objectAudioRendering
        self.audioBridgeMode = audioBridgeMode
        self.preferredAudioLanguages = preferredAudioLanguages
        self.preferredSubtitleLanguages = preferredSubtitleLanguages
        self.generatesBackgroundScrubPreviews = generatesBackgroundScrubPreviews
        self.maxConcurrentSourceRequests = maxConcurrentSourceRequests
        self.declaredDurationSeconds = declaredDurationSeconds
    }
}

public struct TvPlaybackItemContext: Codable, Equatable, Sendable {
    public let itemId: String
    public let mediaType: String
    public let ids: TvMediaIds
    public let title: String
    public let seriesTitle: String?
    public let season: Int?
    public let episode: Int?
    public let year: Int?
    public let runtimeSeconds: Double?
    public let originalLanguage: String?
    public let posterUrl: String?
    public let backdropUrl: String?
    public let logoUrl: String?

    public init(
        itemId: String,
        mediaType: String,
        ids: TvMediaIds,
        title: String,
        seriesTitle: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        year: Int? = nil,
        runtimeSeconds: Double? = nil,
        originalLanguage: String? = nil,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        logoUrl: String? = nil
    ) {
        self.itemId = itemId; self.mediaType = mediaType; self.ids = ids; self.title = title
        self.seriesTitle = seriesTitle; self.season = season; self.episode = episode; self.year = year
        self.runtimeSeconds = runtimeSeconds; self.originalLanguage = originalLanguage
        self.posterUrl = posterUrl; self.backdropUrl = backdropUrl; self.logoUrl = logoUrl
    }
}

public struct TvNextEpisodeSummary: Codable, Equatable, Sendable {
    public let itemId: String
    public let season: Int
    public let episode: Int
    public let title: String?
    public let stillUrl: String?
    public let runtimeSeconds: Double?

    public init(
        itemId: String,
        season: Int,
        episode: Int,
        title: String? = nil,
        stillUrl: String? = nil,
        runtimeSeconds: Double? = nil
    ) {
        self.itemId = itemId
        self.season = season
        self.episode = episode
        self.title = title
        self.stillUrl = stillUrl
        self.runtimeSeconds = runtimeSeconds
    }
}

public struct TvPlaybackSession: Codable, Equatable, Sendable {
    public let sessionId: String
    public let streamToken: String
    public let roomName: String
    public let hardwareProfile: String
    public let item: TvPlaybackItemContext
    public let selectedCandidate: TvCandidateInfo
    public let stream: TvStreamEndpoint
    public let tracks: TvSessionTracks?
    public let chapters: [TvProbeChapter]?
    public let subtitleDelayMs: Int?
    public let aetherConfig: TvAetherConfig
    public let heartbeatIntervalSeconds: Int?
    public let nextEpisode: TvNextEpisodeSummary?

    public init(
        sessionId: String,
        streamToken: String,
        roomName: String,
        hardwareProfile: String,
        item: TvPlaybackItemContext,
        selectedCandidate: TvCandidateInfo,
        stream: TvStreamEndpoint,
        tracks: TvSessionTracks? = nil,
        chapters: [TvProbeChapter]? = nil,
        subtitleDelayMs: Int? = nil,
        aetherConfig: TvAetherConfig,
        heartbeatIntervalSeconds: Int? = nil,
        nextEpisode: TvNextEpisodeSummary? = nil
    ) {
        self.sessionId = sessionId; self.streamToken = streamToken; self.roomName = roomName
        self.hardwareProfile = hardwareProfile; self.item = item; self.selectedCandidate = selectedCandidate
        self.stream = stream; self.tracks = tracks; self.chapters = chapters; self.subtitleDelayMs = subtitleDelayMs
        self.aetherConfig = aetherConfig; self.heartbeatIntervalSeconds = heartbeatIntervalSeconds; self.nextEpisode = nextEpisode
    }

    enum CodingKeys: String, CodingKey {
        case sessionId, streamToken, roomName, hardwareProfile, item, selectedCandidate
        case stream, tracks, chapters, subtitleDelayMs, aetherConfig
        case heartbeatIntervalSeconds, nextEpisode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sessionId = try c.decode(String.self, forKey: .sessionId)
        self.streamToken = try c.decode(String.self, forKey: .streamToken)
        self.roomName = try c.decodeIfPresent(String.self, forKey: .roomName) ?? ""
        self.hardwareProfile = try c.decodeIfPresent(String.self, forKey: .hardwareProfile) ?? ""
        self.item = try c.decode(TvPlaybackItemContext.self, forKey: .item)
        self.selectedCandidate = try c.decode(TvCandidateInfo.self, forKey: .selectedCandidate)
        self.stream = try c.decode(TvStreamEndpoint.self, forKey: .stream)
        self.tracks = try c.decodeIfPresent(TvSessionTracks.self, forKey: .tracks)
        self.chapters = try c.decodeIfPresent([TvProbeChapter].self, forKey: .chapters)
        self.subtitleDelayMs = try c.decodeIfPresent(Int.self, forKey: .subtitleDelayMs)
        self.aetherConfig = try c.decode(TvAetherConfig.self, forKey: .aetherConfig)
        self.heartbeatIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .heartbeatIntervalSeconds)
        self.nextEpisode = try c.decodeIfPresent(TvNextEpisodeSummary.self, forKey: .nextEpisode)
    }
}

public struct TvPrepareResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let prepareToken: String?
    public let playbackSession: TvPlaybackSession?

    public init(ok: Bool, prepareToken: String? = nil, playbackSession: TvPlaybackSession? = nil) {
        self.ok = ok; self.prepareToken = prepareToken; self.playbackSession = playbackSession
    }
}

public struct TvResolveStartResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let resolveId: String
    public let wsPath: String?
    public let playbackSession: TvPlaybackSession?
    public let error: String?

    public init(ok: Bool, resolveId: String, wsPath: String? = nil, playbackSession: TvPlaybackSession? = nil, error: String? = nil) {
        self.ok = ok; self.resolveId = resolveId; self.wsPath = wsPath; self.playbackSession = playbackSession; self.error = error
    }
}

public struct TvResolveSocketEvent: Codable, Equatable, Sendable {
    public let type: String
    public let resolveId: String?
    public let stage: String?
    public let percent: Int?
    public let candidateCount: Int?
    public let winnerHeadline: String?
    public let message: String?
    public let error: String?
    public let playbackSession: TvPlaybackSession?

    public init(type: String, resolveId: String? = nil, stage: String? = nil, percent: Int? = nil, candidateCount: Int? = nil, winnerHeadline: String? = nil, message: String? = nil, error: String? = nil, playbackSession: TvPlaybackSession? = nil) {
        self.type = type; self.resolveId = resolveId; self.stage = stage; self.percent = percent
        self.candidateCount = candidateCount; self.winnerHeadline = winnerHeadline
        self.message = message; self.error = error; self.playbackSession = playbackSession
    }
}

public struct TvVfsTelemetry: Codable, Equatable, Sendable {
    public let streamSource: String?

    public init(streamSource: String? = nil) {
        self.streamSource = streamSource
    }
}

public struct TvPendingCommand: Codable, Equatable, Sendable {
    public let type: String
    public let commandId: String?
    public let language: String?
    public let issuedAt: String?
    public let switchedAt: String?
    public let playbackSession: TvPlaybackSession?
    public let itemId: String?
    public let title: String?
    public let seriesTitle: String?
    public let season: Int?
    public let episode: Int?
    public let positionSeconds: Double?
    public let startPositionSeconds: Double?
    public let candidateId: String?
    public let prepareToken: String?
    public let backdropUrl: String?
    public let logoUrl: String?
    public let sourceRoomName: String?
    public let targetRoomName: String?
    public let reason: String?

    public var resolvedStartPositionSeconds: Double? {
        startPositionSeconds ?? positionSeconds
    }

    public init(
        type: String,
        commandId: String? = nil,
        language: String? = nil,
        issuedAt: String? = nil,
        switchedAt: String? = nil,
        playbackSession: TvPlaybackSession? = nil,
        itemId: String? = nil,
        title: String? = nil,
        seriesTitle: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        positionSeconds: Double? = nil,
        startPositionSeconds: Double? = nil,
        candidateId: String? = nil,
        prepareToken: String? = nil,
        backdropUrl: String? = nil,
        logoUrl: String? = nil,
        sourceRoomName: String? = nil,
        targetRoomName: String? = nil,
        reason: String? = nil
    ) {
        self.type = type
        self.commandId = commandId
        self.language = language
        self.issuedAt = issuedAt
        self.switchedAt = switchedAt
        self.playbackSession = playbackSession
        self.itemId = itemId
        self.title = title
        self.seriesTitle = seriesTitle
        self.season = season
        self.episode = episode
        self.positionSeconds = positionSeconds
        self.startPositionSeconds = startPositionSeconds
        self.candidateId = candidateId
        self.prepareToken = prepareToken
        self.backdropUrl = backdropUrl
        self.logoUrl = logoUrl
        self.sourceRoomName = sourceRoomName
        self.targetRoomName = targetRoomName
        self.reason = reason
    }
}

public struct TvNextEpisodePrewarmInfo: Codable, Equatable, Sendable {
    public let itemId: String?
    public let sessionId: String?
    public let streamToken: String?
    public let streamUrl: String?
    public let canClientPrewarmBytes: Bool?
    public let nextEpisode: TvNextEpisodeSummary?
    public let source: String?
    public let tier: String?
    public let playbackSession: TvPlaybackSession?

    public init(
        itemId: String? = nil,
        sessionId: String? = nil,
        streamToken: String? = nil,
        streamUrl: String? = nil,
        canClientPrewarmBytes: Bool? = nil,
        nextEpisode: TvNextEpisodeSummary? = nil,
        source: String? = nil,
        tier: String? = nil,
        playbackSession: TvPlaybackSession? = nil
    ) {
        self.itemId = itemId
        self.sessionId = sessionId
        self.streamToken = streamToken
        self.streamUrl = streamUrl
        self.canClientPrewarmBytes = canClientPrewarmBytes
        self.nextEpisode = nextEpisode
        self.source = source
        self.tier = tier
        self.playbackSession = playbackSession
    }
}

public struct TvPlaybackQosPayload: Encodable, Equatable, Sendable {
    public let videoRoute: String?
    public let forwardBufferSeconds: Double?
    public let droppedVideoFrames: Int?
    public let stallCount: Int?

    public init(
        videoRoute: String? = nil,
        forwardBufferSeconds: Double? = nil,
        droppedVideoFrames: Int? = nil,
        stallCount: Int? = nil
    ) {
        self.videoRoute = videoRoute
        self.forwardBufferSeconds = forwardBufferSeconds
        self.droppedVideoFrames = droppedVideoFrames
        self.stallCount = stallCount
    }
}

public struct TvHeartbeatResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let sessionId: String?
    public let state: String
    public let watchCompleted: Bool?
    public let subtitleDelayMs: Int?
    public let pendingCommand: TvPendingCommand?
    public let vfsTelemetry: TvVfsTelemetry?
    public let nextEpisodePrewarm: TvNextEpisodePrewarmInfo?

    public init(
        ok: Bool,
        sessionId: String? = nil,
        state: String,
        watchCompleted: Bool? = nil,
        subtitleDelayMs: Int? = nil,
        pendingCommand: TvPendingCommand? = nil,
        vfsTelemetry: TvVfsTelemetry? = nil,
        nextEpisodePrewarm: TvNextEpisodePrewarmInfo? = nil
    ) {
        self.ok = ok; self.sessionId = sessionId; self.state = state
        self.watchCompleted = watchCompleted; self.subtitleDelayMs = subtitleDelayMs
        self.pendingCommand = pendingCommand; self.vfsTelemetry = vfsTelemetry; self.nextEpisodePrewarm = nextEpisodePrewarm
    }
}
