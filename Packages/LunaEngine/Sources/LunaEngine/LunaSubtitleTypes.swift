internal import AetherEngine
import CoreGraphics
import Foundation

public struct LunaSubtitleImage: @unchecked Sendable, Equatable {
    public let cgImage: CGImage
    public let position: CGRect
    public let canvasSize: CGSize
    public let isForced: Bool
    public let recognizedText: LunaSubtitleRecognizedText?

    public init(
        cgImage: CGImage,
        position: CGRect,
        canvasSize: CGSize,
        isForced: Bool = false,
        recognizedText: LunaSubtitleRecognizedText? = nil
    ) {
        self.cgImage = cgImage
        self.position = position
        self.canvasSize = canvasSize
        self.isForced = isForced
        self.recognizedText = recognizedText
    }

    public static func == (lhs: LunaSubtitleImage, rhs: LunaSubtitleImage) -> Bool {
        lhs.cgImage === rhs.cgImage
            && lhs.position == rhs.position
            && lhs.canvasSize == rhs.canvasSize
            && lhs.isForced == rhs.isForced
            && lhs.recognizedText == rhs.recognizedText
    }
}

public struct LunaSubtitleCue: Identifiable, Sendable, Equatable {
    public enum Body: Sendable, Equatable {
        case text(String)
        case richText([LunaSubtitleTextRun])
        case image(LunaSubtitleImage)
    }

    public let id: Int
    public let startTime: Double
    public let endTime: Double
    public let body: Body
    public let placement: LunaSubtitleTextPlacement?
    public let recognizedText: LunaSubtitleRecognizedText?
    public let isForced: Bool

    public var text: String? {
        if case .text(let value) = body {
            return value
        }
        return nil
    }

    public init(
        id: Int,
        startTime: Double,
        endTime: Double,
        body: Body,
        placement: LunaSubtitleTextPlacement? = nil,
        recognizedText: LunaSubtitleRecognizedText? = nil,
        isForced: Bool = false
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.body = body
        self.placement = placement
        self.recognizedText = recognizedText
        self.isForced = isForced
    }
}

internal extension SubtitleRecognizedText {
    func toLuna() -> LunaSubtitleRecognizedText {
        LunaSubtitleRecognizedText(
            text: text,
            lines: lines.map { line in
                LunaSubtitleRecognizedLine(
                    text: line.text,
                    confidence: Double(line.confidence),
                    minX: Double(line.boundingBox.minX),
                    minY: Double(line.boundingBox.minY),
                    width: Double(line.boundingBox.width),
                    height: Double(line.boundingBox.height)
                )
            }
        )
    }
}

internal extension SubtitleTextPlacement {
    func toLuna() -> LunaSubtitleTextPlacement {
        LunaSubtitleTextPlacement(
            alignment: alignment,
            normalizedY: position.map { Double($0.y) }
        )
    }
}

internal extension SubtitleTextRun {
    func toLuna() -> LunaSubtitleTextRun {
        LunaSubtitleTextRun(
            text: text,
            color: color.map { LunaSubtitleColor(r: $0.r, g: $0.g, b: $0.b) },
            isBold: isBold,
            isItalic: isItalic,
            isUnderlined: isUnderlined,
            isStruckThrough: isStruckThrough,
            fontName: fontName,
            fontSize: fontSize
        )
    }
}

internal extension SubtitleImage {
    func toLuna() -> LunaSubtitleImage {
        LunaSubtitleImage(
            cgImage: cgImage,
            position: position,
            canvasSize: canvasSize,
            isForced: isForced,
            recognizedText: recognizedText?.toLuna()
        )
    }
}

internal extension SubtitleCue {
    func toLuna() -> LunaSubtitleCue {
        let mappedBody: LunaSubtitleCue.Body
        let mappedRecognizedText: LunaSubtitleRecognizedText?
        switch body {
        case .text(let value):
            mappedBody = .text(value)
            mappedRecognizedText = recognizedText?.toLuna()
        case .richText(let runs):
            mappedBody = .richText(runs.map { $0.toLuna() })
            mappedRecognizedText = recognizedText?.toLuna()
        case .image(let bitmap):
            let mappedImage = bitmap.toLuna()
            mappedBody = .image(mappedImage)
            mappedRecognizedText = mappedImage.recognizedText ?? recognizedText?.toLuna()
        }
        return LunaSubtitleCue(
            id: id,
            startTime: startTime,
            endTime: endTime,
            body: mappedBody,
            placement: placement?.toLuna(),
            recognizedText: mappedRecognizedText,
            isForced: isForced
        )
    }
}
