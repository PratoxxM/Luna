import Foundation

public struct LunaTrackInfo: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public let codec: String
    public let profile: String?
    public let language: String?
    public let channelLayout: String?
    public let channels: Int
    public let isAtmos: Bool
    public let isDTSX: Bool
    public let isForced: Bool
    public let isHearingImpaired: Bool
    public let isCommentary: Bool
    public let isExternal: Bool
    public let isDefault: Bool
    public let isNativelyRenderedSubtitle: Bool

    public init(
        id: Int,
        name: String,
        codec: String,
        profile: String? = nil,
        language: String? = nil,
        channelLayout: String? = nil,
        channels: Int = 0,
        isAtmos: Bool = false,
        isDTSX: Bool = false,
        isForced: Bool = false,
        isHearingImpaired: Bool = false,
        isCommentary: Bool = false,
        isExternal: Bool = false,
        isDefault: Bool = false,
        isNativelyRenderedSubtitle: Bool = false
    ) {
        self.id = id
        self.name = name
        self.codec = codec
        self.profile = profile
        self.language = language
        self.channelLayout = channelLayout
        self.channels = channels
        self.isAtmos = isAtmos
        self.isDTSX = isDTSX
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.isCommentary = isCommentary
        self.isExternal = isExternal
        self.isDefault = isDefault
        self.isNativelyRenderedSubtitle = isNativelyRenderedSubtitle
    }
}

public struct LunaChapterInfo: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public let startSeconds: Double
    public let durationSeconds: Double

    public init(
        id: Int,
        name: String,
        startSeconds: Double,
        durationSeconds: Double
    ) {
        self.id = id
        self.name = name
        self.startSeconds = startSeconds
        self.durationSeconds = durationSeconds
    }
}

public struct LunaFontAttachment: Equatable, Sendable {
    public let filename: String
    public let mimeType: String
    public let data: Data

    public init(filename: String, mimeType: String, data: Data) {
        self.filename = filename
        self.mimeType = mimeType
        self.data = data
    }
}

public enum LunaNativeSubtitleSelectionState: Equatable, Sendable {
    case idle
    case preparing(ordinal: Int?)
    case selected(ordinal: Int?)
    case refused(ordinal: Int?)

    public var ordinal: Int? {
        switch self {
        case .idle:
            return nil
        case .preparing(let ordinal), .selected(let ordinal), .refused(let ordinal):
            return ordinal
        }
    }

    public var emptySelectionMeansOff: Bool {
        switch self {
        case .idle, .selected(nil):
            return true
        case .preparing, .selected(.some), .refused:
            return false
        }
    }
}

public struct LunaSystemCaptionRequest: Equatable, Sendable {
    public let language: String?
    public let trackID: Int?

    public init(language: String?, trackID: Int? = nil) {
        self.language = language
        self.trackID = trackID
    }
}

public struct LunaSubtitleColor: Equatable, Hashable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }
}

public struct LunaSubtitleTextRun: Equatable, Sendable {
    public let text: String
    public let color: LunaSubtitleColor?
    public let isBold: Bool
    public let isItalic: Bool
    public let isUnderlined: Bool
    public let isStruckThrough: Bool
    public let fontName: String?
    public let fontSize: Int?

    public var isStyled: Bool {
        color != nil || isBold || isItalic || isUnderlined || isStruckThrough || fontName != nil || fontSize != nil
    }

    public init(
        text: String,
        color: LunaSubtitleColor? = nil,
        isBold: Bool = false,
        isItalic: Bool = false,
        isUnderlined: Bool = false,
        isStruckThrough: Bool = false,
        fontName: String? = nil,
        fontSize: Int? = nil
    ) {
        self.text = text
        self.color = color
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderlined = isUnderlined
        self.isStruckThrough = isStruckThrough
        self.fontName = fontName
        self.fontSize = fontSize
    }
}

public struct LunaSubtitleTextPlacement: Equatable, Sendable {
    public let alignment: Int?
    public let normalizedY: Double?

    public init(alignment: Int? = nil, normalizedY: Double? = nil) {
        self.alignment = alignment
        self.normalizedY = normalizedY
    }
}

public struct LunaSubtitleRecognizedLine: Equatable, Sendable {
    public let text: String
    public let confidence: Double
    public let minX: Double
    public let minY: Double
    public let width: Double
    public let height: Double

    public init(
        text: String,
        confidence: Double,
        minX: Double,
        minY: Double,
        width: Double,
        height: Double
    ) {
        self.text = text
        self.confidence = confidence
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
    }
}

public struct LunaSubtitleRecognizedText: Equatable, Sendable {
    public let text: String?
    public let lines: [LunaSubtitleRecognizedLine]

    public init(text: String?, lines: [LunaSubtitleRecognizedLine]) {
        self.text = text
        self.lines = lines
    }
}
