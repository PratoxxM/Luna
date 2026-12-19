import Foundation

public enum PersonFilmographySortOption: String, CaseIterable, Identifiable, Sendable {
    case popular
    case rating
    case newest
    case title

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .popular: return "Mest populære"
        case .rating: return "Høyest vurdert"
        case .newest: return "Nyeste"
        case .title: return "Alfabetisk"
        }
    }

    public var subtitle: String {
        switch self {
        case .popular: return "Standard rekkefølge fra katalogen"
        case .rating: return "Sortert etter høyeste vurdering"
        case .newest: return "Nyeste utgivelser først"
        case .title: return "A til Å etter tittel"
        }
    }

    public nonisolated static func sort(_ items: [TvMediaCard], by option: PersonFilmographySortOption) -> [TvMediaCard] {
        switch option {
        case .popular:
            return items
        case .rating:
            return items.sorted { lhs, rhs in
                let r0 = lhs.imdbRating ?? -1
                let r1 = rhs.imdbRating ?? -1
                if r0 != r1 { return r0 > r1 }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .newest:
            return items.sorted { lhs, rhs in
                let y0 = lhs.year ?? -1
                let y1 = rhs.year ?? -1
                if y0 != y1 { return y0 > y1 }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .title:
            return items.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        }
    }
}

public enum CustomRowContextPolicy: Sendable {
    public nonisolated static func extractRowId(from pathOrRowId: String) -> String {
        let stripped = pathOrRowId
            .replacingOccurrences(of: "/api/tv/v2/rows/", with: "")
            .split(separator: "?").first.map(String.init) ?? pathOrRowId
        return stripped.removingPercentEncoding ?? stripped
    }

    public nonisolated static func isPersonRow(_ pathOrRowId: String) -> Bool {
        extractRowId(from: pathOrRowId).lowercased().hasPrefix("person:")
    }

    public nonisolated static func pageSize(for pathOrRowId: String) -> Int {
        isPersonRow(pathOrRowId) ? 80 : 36
    }

    public nonisolated static func isOngoingList(
        explicitFlag: Bool,
        rowId: String,
        sourceKind: String?
    ) -> Bool {
        if explicitFlag { return true }
        if sourceKind == "active_series" || sourceKind == "system_continue" || sourceKind == "system_upcoming" {
            return true
        }
        let lower = rowId.lowercased()
        return lower == "medialogg-continue"
            || lower == "continue-watching"
            || lower == "upcoming-episodes"
            || lower == "medialogg-upcoming"
            || lower.contains("pagaende")
            || lower.contains("active")
            || lower.contains("continue")
    }

    public nonisolated static func removeActionTitle(
        explicitFlag: Bool,
        rowId: String,
        sourceKind: String?
    ) -> String? {
        if isOngoingList(explicitFlag: explicitFlag, rowId: rowId, sourceKind: sourceKind) {
            return "Fjern fra pågående"
        }
        if isPersonRow(rowId)
            || rowId.hasPrefix("genre:")
            || rowId.hasPrefix("popular-")
            || sourceKind == "genre"
            || sourceKind == "local_library"
            || sourceKind == "person"
            || sourceKind == "catalog"
            || (sourceKind?.hasPrefix("system_") ?? false) {
            return nil
        }
        return "Fjern fra listen"
    }
}
