import Foundation

public struct SubtitleQuickPanelPartition: Equatable, Sendable {
    public let pinned: [PlayerDrawerSubtitleOption]
    public let others: [PlayerDrawerSubtitleOption]

    public init(pinned: [PlayerDrawerSubtitleOption], others: [PlayerDrawerSubtitleOption]) {
        self.pinned = pinned
        self.others = others
    }
}

public struct PlayerDrawerSubtitleOption: Identifiable, Equatable, Sendable {
    public let id: Int
    public let languageCode: String?
    public let rawTitle: String
    public let codec: String?
    public let isForced: Bool
    public let isHearingImpaired: Bool
    public let isExternal: Bool
    public let isOCRConverted: Bool

    public init(
        id: Int,
        languageCode: String? = nil,
        rawTitle: String = "",
        codec: String? = nil,
        isForced: Bool = false,
        isHearingImpaired: Bool = false,
        isExternal: Bool = false,
        isOCRConverted: Bool = false
    ) {
        self.id = id
        self.languageCode = languageCode
        self.rawTitle = rawTitle
        self.codec = codec
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.isExternal = isExternal
        self.isOCRConverted = isOCRConverted
    }

    public static func isBitmapCodec(_ codec: String?) -> Bool {
        SubtitleCodecClassifier.isBitmap(codec)
    }

    public var humanLanguageTitle: String {
        let lang = LunaCopy.localizedLanguageName(languageCode) ?? {
            let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Undertekst \(id + 1)" : trimmed
        }()
        if isForced {
            var base = lang
                .replacingOccurrences(of: #"\s*\((?:kun skilt|tvunget|forced)\)"#, with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"\s*·\s*(?:kun skilt|tvunget|forced)"#, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if base.isEmpty {
                base = lang
            }
            return "\(base)\u{00A0}· Kun skilt"
        }
        return lang
    }

    public var compactSourceBadge: String {
        if isExternal {
            let codecLower = (codec ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let titleTokens = Set(
                rawTitle.lowercased()
                    .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
                    .map(String.init)
            )
            if codecLower.contains("ass")
                || codecLower.contains("ssa")
                || titleTokens.contains("ass")
                || titleTokens.contains("ssa") {
                return "ASS"
            }
            if codecLower.contains("vtt") || titleTokens.contains("vtt") {
                return "VTT"
            }
            return "SRT"
        }
        if isOCRConverted {
            return "OCR"
        }
        if Self.isBitmapCodec(codec) {
            let lower = (codec ?? "").lowercased()
            return lower.contains("pgs") ? "PGS" : "Innebygd"
        }
        return "Innebygd"
    }

    public var optionalSpecialSubtitle: String? {
        var flags: [String] = []
        if isForced {
            flags.append("Kun skilt")
        }
        if isHearingImpaired {
            flags.append("Hørselshemmede (SDH)")
        }
        return flags.isEmpty ? nil : flags.joined(separator: "\u{00A0}· ")
    }

    private var pinnedPriority: Int? {
        let normalizedCode = (languageCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let baseCode = normalizedCode.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? normalizedCode
        if ["nb", "nn", "no", "nob", "nno", "nor"].contains(baseCode) || humanLanguageTitle.hasPrefix("Norsk") {
            return 0
        }
        if ["en", "eng"].contains(baseCode) || humanLanguageTitle.hasPrefix("Engelsk") {
            return 1
        }
        return nil
    }

    public static func partitionedForQuickPanel(_ options: [PlayerDrawerSubtitleOption]) -> SubtitleQuickPanelPartition {
        var pinnedIndexed: [(priority: Int, index: Int, option: PlayerDrawerSubtitleOption)] = []
        var othersIndexed: [(index: Int, option: PlayerDrawerSubtitleOption)] = []

        for (index, option) in options.enumerated() {
            if let priority = option.pinnedPriority {
                pinnedIndexed.append((priority, index, option))
            } else {
                othersIndexed.append((index, option))
            }
        }

        pinnedIndexed.sort { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority < rhs.priority
            }
            let lhsForced = lhs.option.isForced ? 1 : 0
            let rhsForced = rhs.option.isForced ? 1 : 0
            if lhsForced != rhsForced {
                return lhsForced < rhsForced
            }
            let lhsHI = lhs.option.isHearingImpaired ? 1 : 0
            let rhsHI = rhs.option.isHearingImpaired ? 1 : 0
            if lhsHI != rhsHI {
                return lhsHI < rhsHI
            }
            return lhs.index < rhs.index
        }

        let nbLocale = Locale(identifier: "nb_NO")
        othersIndexed.sort { lhs, rhs in
            let order = lhs.option.humanLanguageTitle.compare(
                rhs.option.humanLanguageTitle,
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: nbLocale
            )
            if order != .orderedSame {
                return order == .orderedAscending
            }
            let lhsForced = lhs.option.isForced ? 1 : 0
            let rhsForced = rhs.option.isForced ? 1 : 0
            if lhsForced != rhsForced {
                return lhsForced < rhsForced
            }
            let lhsHI = lhs.option.isHearingImpaired ? 1 : 0
            let rhsHI = rhs.option.isHearingImpaired ? 1 : 0
            if lhsHI != rhsHI {
                return lhsHI < rhsHI
            }
            return lhs.index < rhs.index
        }

        return SubtitleQuickPanelPartition(
            pinned: pinnedIndexed.map(\.option),
            others: othersIndexed.map(\.option)
        )
    }

    public var quickPanelSingleLineTitle: String {
        let base = humanLanguageTitle
        if isHearingImpaired && !base.localizedCaseInsensitiveContains("sdh") {
            return "\(base) (SDH)"
        }
        return base
    }

    public static func filteredForQuickPanel(
        _ options: [PlayerDrawerSubtitleOption],
        activeTrackID: Int?
    ) -> [PlayerDrawerSubtitleOption] {
        let partition = partitionedForQuickPanel(options)
        if partition.pinned.isEmpty {
            return partition.others
        }
        var visible = partition.pinned
        if let activeTrackID,
           !visible.contains(where: { $0.id == activeTrackID }),
           let activeOther = partition.others.first(where: { $0.id == activeTrackID }) {
            visible.append(activeOther)
        }
        return visible
    }
}
