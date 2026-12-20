import Foundation

public struct PlaybackLaunchRequest: Identifiable, Equatable, Sendable {
    public let id: String
    public let itemId: String
    public let title: String
    public let seriesTitle: String?
    public let season: Int?
    public let episode: Int?
    public let startPositionSeconds: Double?
    public let candidateId: String?
    public let prepareToken: String?
    public let preparedSession: TvPlaybackSession?
    public let inflightPrepareTask: Task<TvPrepareResponse?, Never>?
    public let inflightPrepareToken: String?
    public let preparedStreamSecretRegistered: Bool
    public let backdropUrl: String?
    public let logoUrl: String?

    public init(
        itemId: String,
        title: String,
        seriesTitle: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        startPositionSeconds: Double? = nil,
        candidateId: String? = nil,
        prepareToken: String? = nil,
        preparedSession: TvPlaybackSession? = nil,
        inflightPrepareTask: Task<TvPrepareResponse?, Never>? = nil,
        inflightPrepareToken: String? = nil,
        preparedStreamSecretRegistered: Bool = false,
        backdropUrl: String? = nil,
        logoUrl: String? = nil
    ) {
        self.id = "\(itemId)#\(candidateId ?? "auto")#\(UUID().uuidString)"
        self.itemId = itemId
        self.title = title
        self.seriesTitle = seriesTitle
        let parsed = EpisodeTitleFormatter.resolveSeasonAndEpisode(itemId: itemId, season: season, episode: episode)
        self.season = parsed.season
        self.episode = parsed.episode
        self.startPositionSeconds = startPositionSeconds
        self.candidateId = candidateId
        self.prepareToken = prepareToken
        self.preparedSession = preparedSession
        self.inflightPrepareTask = inflightPrepareTask
        self.inflightPrepareToken = inflightPrepareToken
        self.preparedStreamSecretRegistered = preparedStreamSecretRegistered
        self.backdropUrl = backdropUrl
        self.logoUrl = logoUrl
    }

    public static func == (lhs: PlaybackLaunchRequest, rhs: PlaybackLaunchRequest) -> Bool {
        lhs.id == rhs.id && lhs.itemId == rhs.itemId && lhs.title == rhs.title &&
            lhs.seriesTitle == rhs.seriesTitle && lhs.season == rhs.season && lhs.episode == rhs.episode &&
            lhs.startPositionSeconds == rhs.startPositionSeconds && lhs.candidateId == rhs.candidateId &&
            lhs.prepareToken == rhs.prepareToken && lhs.preparedSession == rhs.preparedSession &&
            lhs.preparedStreamSecretRegistered == rhs.preparedStreamSecretRegistered &&
            lhs.backdropUrl == rhs.backdropUrl && lhs.logoUrl == rhs.logoUrl
    }

    public var formattedEpisodeCode: String? {
        EpisodeTitleFormatter.formatEpisodeCode(season: season, episode: episode)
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
}

public enum TvScrubFrameResult: Equatable, Sendable {
    case image(data: Data, cacheHit: Bool)
    case unavailable(statusCode: Int, code: String?)
}

public struct TvDeviceOverrides: Codable, Equatable, Sendable {
    public var dualLayerOverride: String?
    public var preferHDR10PlusOverForcedDolbyVision: String?
    public var speakerLayoutOverride: String?
    public var roomProfileLock: String?
    public var hdrSubtitlePreset: String?
    public var subtitleFontScale: Double?
    public var subtitleBoxOpacity: Double?
    public var autoPlayNextEpisode: Bool?
    public var smartNordicSubtitleRule: Bool?
    public var lowResUpscaleMode: String?
    public var upscalesFullHDVideo: Bool?
    public var menuDisplayMode: String?
    public var audioEnhancement: String?
    public var showNerdHUD: Bool?
    public var recognizesBitmapSubtitleText: Bool?
    public var hardwareAv1Override: String?

    public init(
        dualLayerOverride: String? = nil,
        preferHDR10PlusOverForcedDolbyVision: String? = nil,
        speakerLayoutOverride: String? = nil,
        hdrSubtitlePreset: String? = nil,
        subtitleFontScale: Double? = nil,
        subtitleBoxOpacity: Double? = nil,
        autoPlayNextEpisode: Bool? = nil,
        smartNordicSubtitleRule: Bool? = nil,
        lowResUpscaleMode: String? = nil,
        upscalesFullHDVideo: Bool? = nil,
        menuDisplayMode: String? = nil,
        audioEnhancement: String? = nil,
        showNerdHUD: Bool? = nil,
        recognizesBitmapSubtitleText: Bool? = nil,
        roomProfileLock: String? = nil,
        hardwareAv1Override: String? = nil
    ) {
        self.dualLayerOverride = dualLayerOverride
        self.preferHDR10PlusOverForcedDolbyVision = preferHDR10PlusOverForcedDolbyVision
        self.speakerLayoutOverride = speakerLayoutOverride
        self.roomProfileLock = roomProfileLock
        self.hdrSubtitlePreset = hdrSubtitlePreset
        self.subtitleFontScale = subtitleFontScale
        self.subtitleBoxOpacity = subtitleBoxOpacity
        self.autoPlayNextEpisode = autoPlayNextEpisode
        self.smartNordicSubtitleRule = smartNordicSubtitleRule
        self.lowResUpscaleMode = lowResUpscaleMode
        self.upscalesFullHDVideo = upscalesFullHDVideo
        self.menuDisplayMode = menuDisplayMode
        self.audioEnhancement = audioEnhancement
        self.showNerdHUD = showNerdHUD
        self.recognizesBitmapSubtitleText = recognizesBitmapSubtitleText
        self.hardwareAv1Override = hardwareAv1Override
    }
}

public struct TvPairingRequestResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let pairingCode: String
    public let displayCode: String
    public let expiresAt: String
    public let pollIntervalSeconds: Int?

    public static func codeTileGroups(from displayCode: String, isExpired: Bool) -> [String] {
        if isExpired {
            return ["–––", "–––"]
        }
        let compact = displayCode.filter { $0.isLetter || $0.isNumber }
        if compact.count == 6 {
            let splitIdx = compact.index(compact.startIndex, offsetBy: 3)
            return [String(compact[..<splitIdx]), String(compact[splitIdx...])]
        }
        let parts = displayCode
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "–" })
            .map(String.init)
            .filter { !$0.isEmpty }
        if !parts.isEmpty {
            return parts
        }
        let trimmed = displayCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? ["–––", "–––"] : [trimmed]
    }

    public func codeTileGroups(isExpired: Bool) -> [String] {
        Self.codeTileGroups(from: displayCode, isExpired: isExpired)
    }

    public static func pairingApprovalURL(
        baseURL: URL,
        displayCode: String,
        pairingCode: String? = nil
    ) -> URL {
        let compactDigits = displayCode.filter { $0.isLetter || $0.isNumber }
        let codeValue = compactDigits.isEmpty ? (pairingCode ?? "") : compactDigits
        var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        comps?.path = "/tv/pair"
        comps?.queryItems = codeValue.isEmpty
            ? nil
            : [URLQueryItem(name: "code", value: codeValue)]
        return comps?.url ?? baseURL
    }
}

public struct TvDeviceCapabilities: Codable, Equatable, Sendable {
    public var supportsHardwareAv1: Bool?
    public var physicalMemoryGB: Int?
    public var supportsHdr: Bool?
    public var supportsDolbyVision: Bool?
    public var supportsHdr10: Bool?
    public var supportsHdr10Plus: Bool?
    public var supportsHlg: Bool?
    public var supportsAtmos: Bool?
    public var maxAudioChannels: Int?

    public init(
        supportsHardwareAv1: Bool? = nil,
        physicalMemoryGB: Int? = nil,
        supportsHdr: Bool? = nil,
        supportsDolbyVision: Bool? = nil,
        supportsHdr10: Bool? = nil,
        supportsHdr10Plus: Bool? = nil,
        supportsHlg: Bool? = nil,
        supportsAtmos: Bool? = nil,
        maxAudioChannels: Int? = nil
    ) {
        self.supportsHardwareAv1 = supportsHardwareAv1
        self.physicalMemoryGB = physicalMemoryGB
        self.supportsHdr = supportsHdr
        self.supportsDolbyVision = supportsDolbyVision
        self.supportsHdr10 = supportsHdr10
        self.supportsHdr10Plus = supportsHdr10Plus
        self.supportsHlg = supportsHlg
        self.supportsAtmos = supportsAtmos
        self.maxAudioChannels = maxAudioChannels
    }
}

extension DeviceHardwareCapabilities {
    public static var asTvCapabilities: TvDeviceCapabilities {
        TvDeviceCapabilities(
            supportsHardwareAv1: supportsHardwareAV1,
            physicalMemoryGB: physicalMemoryGB
        )
    }

    public static func makeDetectedTvCapabilities(
        supportsHdr: Bool?,
        supportsDolbyVision: Bool?,
        supportsHdr10: Bool?,
        supportsHdr10Plus: Bool? = nil,
        supportsHlg: Bool?,
        hasHDMI: Bool,
        maxAudioChannels: Int,
        isAudioSessionMultichannelReady: Bool = true
    ) -> TvDeviceCapabilities {
        let validHDMIAudio = isAudioSessionMultichannelReady && hasHDMI && maxAudioChannels > 0
        return TvDeviceCapabilities(
            supportsHardwareAv1: supportsHardwareAV1,
            physicalMemoryGB: physicalMemoryGB,
            supportsHdr: supportsHdr,
            supportsDolbyVision: supportsDolbyVision,
            supportsHdr10: supportsHdr10,
            supportsHdr10Plus: supportsHdr10Plus,
            supportsHlg: supportsHlg,
            supportsAtmos: validHDMIAudio ? (maxAudioChannels >= 6) : nil,
            maxAudioChannels: validHDMIAudio ? maxAudioChannels : nil
        )
    }

    public static func makeHDMIAudioCapabilities(
        isAudioSessionMultichannelReady: Bool,
        hasPureHDMIOutput: Bool,
        maxAudioChannels: Int
    ) -> TvDeviceCapabilities? {
        guard isAudioSessionMultichannelReady, hasPureHDMIOutput, maxAudioChannels > 0 else {
            return nil
        }
        return TvDeviceCapabilities(
            supportsAtmos: maxAudioChannels >= 6,
            maxAudioChannels: maxAudioChannels
        )
    }
}

public struct TvPairedDeviceInfo: Codable, Equatable, Sendable {
    public let deviceId: String
    public let deviceName: String
    public let deviceKind: String?
    public let platform: String?
    public let roomName: String
    public let roomUnassigned: Bool?
    public let hardwareProfile: String
    public let storedRoomName: String?
    public let storedHardwareProfile: String?
    public let hardwareProfileExplicit: Bool?
    public let equipmentLabel: String?
    public let atmosphere: String?
    public let speakerLayout: String?
    public let model: String?
    public let osVersion: String?
    public let appVersion: String?
    public let appBuild: String?
    public let overrides: TvDeviceOverrides?
    public let capabilities: TvDeviceCapabilities?

    public var isMobileDevice: Bool {
        deviceKind?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "mobile"
    }

    public init(
        deviceId: String,
        deviceName: String,
        roomName: String,
        roomUnassigned: Bool? = nil,
        hardwareProfile: String,
        equipmentLabel: String? = nil,
        atmosphere: String? = nil,
        speakerLayout: String? = nil,
        overrides: TvDeviceOverrides? = nil,
        capabilities: TvDeviceCapabilities? = nil,
        hardwareProfileExplicit: Bool? = nil,
        model: String? = nil,
        osVersion: String? = nil,
        appVersion: String? = nil,
        appBuild: String? = nil,
        storedRoomName: String? = nil,
        storedHardwareProfile: String? = nil,
        deviceKind: String? = nil,
        platform: String? = nil
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.deviceKind = deviceKind
        self.platform = platform
        self.roomName = roomName
        self.roomUnassigned = roomUnassigned
        self.hardwareProfile = hardwareProfile
        self.storedRoomName = storedRoomName
        self.storedHardwareProfile = storedHardwareProfile
        self.hardwareProfileExplicit = hardwareProfileExplicit
        self.equipmentLabel = equipmentLabel
        self.atmosphere = atmosphere
        self.speakerLayout = speakerLayout
        self.model = model
        self.osVersion = osVersion
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.overrides = overrides
        self.capabilities = capabilities
    }
}

public struct TvPairingPollResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let status: String
    public let deviceToken: String?
    public let device: TvPairedDeviceInfo?
    public let error: String?
}

public struct TvSubtitleSearchAttachResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let requestId: String?
    public let sessionId: String
    public let attached: Bool
    public let status: String
    public let provider: String?
    public let written: Bool?
    public let alignedNorwegian: Bool?
    public let downloadedCount: Int?
    public let subtitle: TvExternalSubtitle?
    public let externalSubtitles: [TvExternalSubtitle]
    public let subtitleDelayMs: Int?

    public init(
        ok: Bool = true,
        requestId: String? = nil,
        sessionId: String,
        attached: Bool,
        status: String,
        provider: String? = nil,
        written: Bool? = nil,
        alignedNorwegian: Bool? = nil,
        downloadedCount: Int? = nil,
        subtitle: TvExternalSubtitle? = nil,
        externalSubtitles: [TvExternalSubtitle] = [],
        subtitleDelayMs: Int? = nil
    ) {
        self.ok = ok
        self.requestId = requestId
        self.sessionId = sessionId
        self.attached = attached
        self.status = status
        self.provider = provider
        self.written = written
        self.alignedNorwegian = alignedNorwegian
        self.downloadedCount = downloadedCount
        self.subtitle = subtitle
        self.externalSubtitles = externalSubtitles
        self.subtitleDelayMs = subtitleDelayMs
    }

    enum CodingKeys: String, CodingKey {
        case ok, requestId, sessionId, attached, status, provider, written
        case alignedNorwegian, downloadedCount, subtitle, externalSubtitles, subtitleDelayMs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        self.requestId = try c.decodeIfPresent(String.self, forKey: .requestId)
        self.sessionId = try c.decode(String.self, forKey: .sessionId)
        self.attached = try c.decode(Bool.self, forKey: .attached)
        self.status = try c.decode(String.self, forKey: .status)
        self.provider = try c.decodeIfPresent(String.self, forKey: .provider)
        self.written = try c.decodeIfPresent(Bool.self, forKey: .written)
        self.alignedNorwegian = try c.decodeIfPresent(Bool.self, forKey: .alignedNorwegian)
        self.downloadedCount = try c.decodeIfPresent(Int.self, forKey: .downloadedCount)
        self.subtitle = try c.decodeIfPresent(TvExternalSubtitle.self, forKey: .subtitle)
        self.externalSubtitles = try c.decodeLossyArrayIfPresent(TvExternalSubtitle.self, forKey: .externalSubtitles)
        self.subtitleDelayMs = try c.decodeIfPresent(Int.self, forKey: .subtitleDelayMs)
    }
}

public struct TvEmbeddedSubtitleTrackInfo: Codable, Equatable, Sendable {
    public let streamIndex: Int
    public let codec: String?
    public let language: String?

    public init(streamIndex: Int, codec: String? = nil, language: String? = nil) {
        self.streamIndex = streamIndex
        self.codec = codec
        self.language = language
    }
}

public struct TvSubtitleAutoAlignResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let requestId: String?
    public let sessionId: String
    public let applied: Bool
    public let appliedToFile: Bool?
    public let mode: String?
    public let method: String?
    public let reason: String?
    public let confidence: Double?
    public let offsetMs: Double
    public let scale: Double?
    public let subtitleDelayMs: Int
    public let subtitle: TvExternalSubtitle?
    public let embeddedTrack: TvEmbeddedSubtitleTrackInfo?

    public init(
        ok: Bool = true,
        requestId: String? = nil,
        sessionId: String,
        applied: Bool,
        appliedToFile: Bool? = nil,
        mode: String? = nil,
        method: String? = nil,
        reason: String? = nil,
        confidence: Double? = nil,
        offsetMs: Double = 0,
        scale: Double? = nil,
        subtitleDelayMs: Int = 0,
        subtitle: TvExternalSubtitle? = nil,
        embeddedTrack: TvEmbeddedSubtitleTrackInfo? = nil
    ) {
        self.ok = ok
        self.requestId = requestId
        self.sessionId = sessionId
        self.applied = applied
        self.appliedToFile = appliedToFile
        self.mode = mode
        self.method = method
        self.reason = reason
        self.confidence = confidence
        self.offsetMs = offsetMs
        self.scale = scale
        self.subtitleDelayMs = subtitleDelayMs
        self.subtitle = subtitle
        self.embeddedTrack = embeddedTrack
    }

    enum CodingKeys: String, CodingKey {
        case ok, requestId, sessionId, applied, appliedToFile, mode, method
        case reason, confidence, offsetMs, scale, subtitleDelayMs, subtitle, embeddedTrack
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        self.requestId = try c.decodeIfPresent(String.self, forKey: .requestId)
        self.sessionId = try c.decode(String.self, forKey: .sessionId)
        self.applied = try c.decode(Bool.self, forKey: .applied)
        self.appliedToFile = try c.decodeIfPresent(Bool.self, forKey: .appliedToFile)
        self.mode = try c.decodeIfPresent(String.self, forKey: .mode)
        self.method = try c.decodeIfPresent(String.self, forKey: .method)
        self.reason = try c.decodeIfPresent(String.self, forKey: .reason)
        self.confidence = try c.decodeIfPresent(Double.self, forKey: .confidence)
        self.offsetMs = (try? c.decodeIfPresent(Double.self, forKey: .offsetMs)) ?? 0
        self.scale = try c.decodeIfPresent(Double.self, forKey: .scale)
        self.subtitleDelayMs = (try? c.decodeIfPresent(Int.self, forKey: .subtitleDelayMs)) ?? 0
        self.subtitle = try c.decodeIfPresent(TvExternalSubtitle.self, forKey: .subtitle)
        self.embeddedTrack = try c.decodeIfPresent(TvEmbeddedSubtitleTrackInfo.self, forKey: .embeddedTrack)
    }
}

public struct TvAlternativesResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let sessionId: String
    public let roomName: String
    public let hardwareProfile: String
    public let activeCandidateId: String?
    public let alternatives: [TvCandidateInfo]

    public init(ok: Bool, sessionId: String, roomName: String, hardwareProfile: String, activeCandidateId: String? = nil, alternatives: [TvCandidateInfo]) {
        self.ok = ok
        self.sessionId = sessionId
        self.roomName = roomName
        self.hardwareProfile = hardwareProfile
        self.activeCandidateId = activeCandidateId
        self.alternatives = alternatives
    }

    private enum CodingKeys: String, CodingKey {
        case ok, sessionId, roomName, hardwareProfile, activeCandidateId, alternatives
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = (try c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        self.sessionId = (try c.decodeIfPresent(String.self, forKey: .sessionId)) ?? ""
        self.roomName = (try c.decodeIfPresent(String.self, forKey: .roomName)) ?? ""
        self.hardwareProfile = (try c.decodeIfPresent(String.self, forKey: .hardwareProfile)) ?? ""
        self.activeCandidateId = try c.decodeIfPresent(String.self, forKey: .activeCandidateId)
        self.alternatives = (try c.decodeIfPresent([TvCandidateInfo].self, forKey: .alternatives)) ?? []
    }
}

public struct TvFailoverInfo: Codable, Equatable, Sendable {
    public let mode: String?
    public let reason: String?
    public let failedCandidateId: String?
    public let excludedCandidateIds: [String]?
    public let selectedCandidateId: String?
    public let blacklistedCandidateId: String?

    public init(
        mode: String? = nil,
        reason: String? = nil,
        failedCandidateId: String? = nil,
        excludedCandidateIds: [String]? = nil,
        selectedCandidateId: String? = nil,
        blacklistedCandidateId: String? = nil
    ) {
        self.mode = mode
        self.reason = reason
        self.failedCandidateId = failedCandidateId
        self.excludedCandidateIds = excludedCandidateIds
        self.selectedCandidateId = selectedCandidateId
        self.blacklistedCandidateId = blacklistedCandidateId
    }
}

public struct TvSwitchResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let switched: Bool?
    public let alreadySwitched: Bool?
    public let playbackSession: TvPlaybackSession
    public let failoverInfo: TvFailoverInfo?

    public init(
        ok: Bool = true,
        switched: Bool? = nil,
        alreadySwitched: Bool? = nil,
        playbackSession: TvPlaybackSession,
        failoverInfo: TvFailoverInfo? = nil
    ) {
        self.ok = ok
        self.switched = switched
        self.alreadySwitched = alreadySwitched
        self.playbackSession = playbackSession
        self.failoverInfo = failoverInfo
    }

    private enum CodingKeys: String, CodingKey {
        case ok, switched, alreadySwitched, playbackSession, failoverInfo
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        self.switched = try c.decodeIfPresent(Bool.self, forKey: .switched)
        self.alreadySwitched = try c.decodeIfPresent(Bool.self, forKey: .alreadySwitched)
        self.playbackSession = try c.decode(TvPlaybackSession.self, forKey: .playbackSession)
        self.failoverInfo = try c.decodeIfPresent(TvFailoverInfo.self, forKey: .failoverInfo)
    }
}
