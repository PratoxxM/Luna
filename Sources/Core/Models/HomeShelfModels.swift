import Foundation

public extension TvMediaCard {
    var upcomingPillText: String {
        if let badge = airDateBadge?.trimmingCharacters(in: .whitespacesAndNewlines),
           !badge.isEmpty {
            if let range = badge.range(of: " · ") {
                let datePart = String(badge[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                if !datePart.isEmpty {
                    return LunaCopy.formatShortNorwegianDate(datePart)
                }
            }
            return LunaCopy.formatShortNorwegianDate(badge)
        }
        if let daysUntil {
            if daysUntil <= 0 { return "I dag" }
            if daysUntil == 1 { return "I morgen" }
        }
        if let airDate {
            let normalized = LunaCopy.formatShortNorwegianDate(airDate)
            if !normalized.isEmpty {
                return normalized
            }
        }
        return "Kommer"
    }

    var isUrgentUpcoming: Bool {
        if let daysUntil, daysUntil <= 1 {
            return true
        }
        let lower = upcomingPillText.lowercased()
        return lower.hasPrefix("i dag") || lower.hasPrefix("i morgen")
    }

    private var remainingMinutesLabel: String? {
        if let prog = progress,
           prog.positionSeconds.isFinite,
           prog.durationSeconds.isFinite,
           prog.positionSeconds > 15,
           prog.durationSeconds > prog.positionSeconds,
           let rawMins = Int(exactly: ((prog.durationSeconds - prog.positionSeconds) / 60.0).rounded()) {
            let mins = max(1, rawMins)
            return "\(mins) min igjen"
        }
        if let ctx = contextSubtitle {
            for part in ctx.components(separatedBy: " · ") {
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                if trimmed.lowercased().contains("min igjen") {
                    return trimmed
                }
            }
        }
        return nil
    }

    var spacedEpisodeCode: String? {
        if let episodeCode,
           let formatted = LunaCopy.formatListEpisodeCode(episodeCode) {
            return formatted
        }
        if let nextUp,
           let formatted = LunaCopy.formatListEpisodeCode(season: nextUp.season, episode: nextUp.episode) {
            return formatted
        }
        if let prog = progress,
           let formatted = LunaCopy.formatListEpisodeCode(season: prog.season, episode: prog.episode) {
            return formatted
        }
        return nil
    }

    private var isResumeContinue: Bool {
        (progress?.percent ?? 0) > 1.0 || directPlayTarget?.mode == "resume"
    }

    var continueTopBadge: (label: String, showsAmberDot: Bool)? {
        if origin == "phone" {
            let trimmed = (originLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed.isEmpty ? "Fra iPhone" : trimmed, false)
        }
        if origin == "tonight" {
            let trimmed = (originLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed.isEmpty ? "I kveld" : trimmed, false)
        }
        if mediaType == "series" && !isResumeContinue && spacedEpisodeCode != nil {
            return ("Neste episode", false)
        }
        return nil
    }

    var cleanContinueSubtitle: String {
        let code = spacedEpisodeCode

        if mediaType == "movie" {
            if let rem = remainingMinutesLabel {
                return year.map { "\($0)\u{00A0}· \(rem)" } ?? rem
            }
            if let contextSubtitle, !contextSubtitle.isEmpty {
                return contextSubtitle
            }
            return formattedSubtitle
        }

        if let rem = remainingMinutesLabel {
            if let code {
                return "\(code)\u{00A0}· \(rem)"
            }
            return rem
        }

        if isResumeContinue {
            var parts: [String] = []
            if let code {
                parts.append(code)
            }
            if let epName = nonGenericEpisodeTitle {
                parts.append(epName)
            } else {
                parts.append("Fortsett")
            }
            return parts.joined(separator: "\u{00A0}· ")
        }

        if let code {
            return "\(code)\u{00A0}· Neste episode"
        }

        return formattedSubtitle
    }

    /// Second line under a resume card on iPhone and iPad. LunaCore words phone hand-offs for the TV
    /// («Klar fra iPhone …») and sends no device id, so that text never belongs on a handheld.
    var handheldContinueSubtitle: String? {
        if let known = remainingMinutesLabel ?? nonGenericEpisodeTitle { return known }
        if origin != "phone", let contextSubtitle, !contextSubtitle.isEmpty { return contextSubtitle }
        return mediaType == "series" && !isResumeContinue ? "Neste episode" : nil
    }

    var cleanUpcomingSubtitle: String {
        let code = spacedEpisodeCode
        if let epName = nonGenericEpisodeTitle {
            return code.map { "\($0)\u{00A0}· \(epName)" } ?? epName
        }
        if let code {
            return "\(code)\u{00A0}· Neste episode"
        }
        if let nextUp, nextUp.season >= 0, nextUp.episode > 0 {
            return nextUp.season == 0
                ? "Spesialer\u{00A0}· Episode \(nextUp.episode)"
                : "S\(nextUp.season) · E\(nextUp.episode)\u{00A0}· Neste episode"
        }
        return airDate.map { "Sendes \(LunaCopy.formatShortNorwegianDate($0))" } ?? "Kommende episode"
    }
}

public struct TvShelfRow: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let rowId: String
    public let title: String
    public let rowStyle: String
    public let sourceKind: String?
    public let listMode: String?
    public let hasMore: Bool?
    public let nextPath: String?
    public let items: [TvMediaCard]

    public var id: String { rowId }

    public var isContinueRow: Bool {
        rowId.lowercased().contains("continue") || rowStyle.lowercased() == "backdrop"
    }

    public var isUpcomingRow: Bool {
        rowStyle.lowercased().contains("upcoming") || sourceKind?.lowercased().contains("upcoming") == true
    }

    public init(
        rowId: String, title: String, rowStyle: String = "poster",
        sourceKind: String? = nil, listMode: String? = nil,
        hasMore: Bool? = nil, nextPath: String? = nil, items: [TvMediaCard]
    ) {
        self.rowId = rowId; self.title = title; self.rowStyle = rowStyle
        self.sourceKind = sourceKind; self.listMode = listMode
        self.hasMore = hasMore; self.nextPath = nextPath; self.items = items
    }
}

public extension Array where Element == TvShelfRow {
    /// Lifts one title out as the spotlight, so it is not repeated as a resume card right below.
    /// The row's own card wins over `preferred`: it carries the newest progress.
    func liftingSpotlight(preferred: TvMediaCard?) -> (spotlight: TvMediaCard?, rows: [TvShelfRow]) {
        guard let candidate = preferred ?? first?.items.first else { return (nil, self) }
        guard let index = firstIndex(where: \.isContinueRow),
              let card = self[index].items.first(where: { $0.itemId == candidate.itemId }) else {
            return (candidate, self)
        }
        let row = self[index]
        let remaining = row.items.filter { $0.itemId != card.itemId }
        var rows = self
        if remaining.isEmpty {
            rows.remove(at: index)
        } else {
            rows[index] = TvShelfRow(
                rowId: row.rowId, title: row.title, rowStyle: row.rowStyle,
                sourceKind: row.sourceKind, listMode: row.listMode,
                hasMore: row.hasMore, nextPath: row.nextPath, items: remaining
            )
        }
        return (card, rows)
    }
}

public struct TvTonightPayload: Codable, Equatable, Sendable {
    public let ok: Bool?
    public let roomName: String?
    public let hardwareProfile: String?
    public let equipmentLabel: String?
    public let atmosphere: String?
    public let reason: String?
    public let reasonLabel: String?
    public let preparedFromPhone: TvMediaCard?
    public let item: TvMediaCard?

    public init(
        ok: Bool? = nil, roomName: String? = nil, hardwareProfile: String? = nil,
        equipmentLabel: String? = nil, atmosphere: String? = nil,
        reason: String? = nil, reasonLabel: String? = nil,
        preparedFromPhone: TvMediaCard? = nil, item: TvMediaCard? = nil
    ) {
        self.ok = ok; self.roomName = roomName; self.hardwareProfile = hardwareProfile
        self.equipmentLabel = equipmentLabel; self.atmosphere = atmosphere
        self.reason = reason; self.reasonLabel = reasonLabel
        self.preparedFromPhone = preparedFromPhone; self.item = item
    }
}

public struct TvHomeResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let generatedAt: String?
    public let layout: String?
    public let roomName: String
    public let hardwareProfile: String
    public let equipmentLabel: String?
    public let atmosphere: String?
    public let tonight: TvTonightPayload?
    public let rows: [TvShelfRow]

    public init(
        ok: Bool, generatedAt: String? = nil, layout: String? = nil,
        roomName: String, hardwareProfile: String,
        equipmentLabel: String? = nil, atmosphere: String? = nil,
        tonight: TvTonightPayload? = nil, rows: [TvShelfRow]
    ) {
        self.ok = ok; self.generatedAt = generatedAt; self.layout = layout
        self.roomName = roomName; self.hardwareProfile = hardwareProfile
        self.equipmentLabel = equipmentLabel; self.atmosphere = atmosphere
        self.tonight = tonight; self.rows = rows
    }

    /// Ignores transient `generatedAt` timestamps when checking whether a home
    /// response actually changed the visible shelves or room/profile state.
    public func isSemanticallyEqual(to other: TvHomeResponse) -> Bool {
        ok == other.ok
            && layout == other.layout
            && roomName == other.roomName
            && hardwareProfile == other.hardwareProfile
            && equipmentLabel == other.equipmentLabel
            && atmosphere == other.atmosphere
            && tonight == other.tonight
            && rows == other.rows
    }
}

public struct TvRowPageResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let rowId: String
    public let sourceKind: String?
    public let title: String
    public let offset: Int
    public let limit: Int
    public let totalEstimate: Int?
    public let hasMore: Bool
    public let nextPath: String?
    public let items: [TvMediaCard]

    public init(
        ok: Bool, rowId: String, sourceKind: String? = nil, title: String,
        offset: Int, limit: Int, totalEstimate: Int? = nil,
        hasMore: Bool, nextPath: String? = nil, items: [TvMediaCard]
    ) {
        self.ok = ok; self.rowId = rowId; self.sourceKind = sourceKind; self.title = title
        self.offset = offset; self.limit = limit; self.totalEstimate = totalEstimate
        self.hasMore = hasMore; self.nextPath = nextPath; self.items = items
    }
}
