import Foundation

extension LunaCopy {
    private static let norwegianLanguageNamesByCode: [String: String] = [
        "nob": "Norsk",
        "nor": "Norsk",
        "no": "Norsk",
        "nb": "Norsk",
        "nno": "Norsk nynorsk",
        "nn": "Norsk nynorsk",
        "swe": "Svensk",
        "sv": "Svensk",
        "dan": "Dansk",
        "da": "Dansk",
        "eng": "Engelsk",
        "en": "Engelsk",
        "ara": "Arabisk",
        "ar": "Arabisk",
        "bul": "Bulgarsk",
        "bg": "Bulgarsk",
        "fin": "Finsk",
        "fi": "Finsk",
        "isl": "Islandsk",
        "ice": "Islandsk",
        "is": "Islandsk",
        "deu": "Tysk",
        "ger": "Tysk",
        "de": "Tysk",
        "fra": "Fransk",
        "fre": "Fransk",
        "fr": "Fransk",
        "spa": "Spansk",
        "es": "Spansk",
        "ita": "Italiensk",
        "it": "Italiensk",
        "por": "Portugisisk",
        "pt": "Portugisisk",
        "nld": "Nederlandsk",
        "dut": "Nederlandsk",
        "nl": "Nederlandsk",
        "pol": "Polsk",
        "pl": "Polsk",
        "rus": "Russisk",
        "ru": "Russisk",
        "ukr": "Ukrainsk",
        "uk": "Ukrainsk",
        "tur": "Tyrkisk",
        "tr": "Tyrkisk",
        "jpn": "Japansk",
        "ja": "Japansk",
        "kor": "Koreansk",
        "ko": "Koreansk",
        "zho": "Kinesisk",
        "chi": "Kinesisk",
        "zh": "Kinesisk",
        "hin": "Hindi",
        "hi": "Hindi",
        "tha": "Thai",
        "th": "Thai",
        "vie": "Vietnamesisk",
        "vi": "Vietnamesisk",
        "ell": "Gresk",
        "gre": "Gresk",
        "el": "Gresk",
        "ces": "Tsjekkisk",
        "cze": "Tsjekkisk",
        "cs": "Tsjekkisk",
        "hun": "Ungarsk",
        "hu": "Ungarsk",
        "ron": "Rumensk",
        "rum": "Rumensk",
        "ro": "Rumensk",
        "hrv": "Kroatisk",
        "hr": "Kroatisk",
        "lav": "Latvisk",
        "lv": "Latvisk",
        "lit": "Litauisk",
        "lt": "Litauisk",
        "srp": "Serbisk",
        "sr": "Serbisk",
        "heb": "Hebraisk",
        "he": "Hebraisk",
        "und": "Original",
    ]

    public nonisolated static func localizedLanguageName(_ rawCode: String?) -> String? {
        guard let rawCode else { return nil }
        let cleaned = rawCode
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
        guard !cleaned.isEmpty else { return nil }
        let primary = cleaned.split(separator: "-").first.map(String.init) ?? cleaned
        if let mapped = norwegianLanguageNamesByCode[primary] {
            return mapped
        }
        if let localized = norwegianLocale.localizedString(forLanguageCode: primary) {
            let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
            }
        }
        return rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static let norwegianGenreTranslations: [String: String] = [
        "action": "Action",
        "adventure": "Eventyr",
        "animation": "Animasjon",
        "comedy": "Komedie",
        "crime": "Krim",
        "documentary": "Dokumentar",
        "drama": "Drama",
        "family": "Familie",
        "kids": "Barn og familie",
        "fantasy": "Fantasy",
        "history": "Historie",
        "horror": "Skrekk",
        "music": "Musikk",
        "mystery": "Mystikk",
        "news": "Nyheter",
        "reality": "Reality",
        "romance": "Romantikk",
        "science fiction": "Sci-Fi",
        "sci-fi": "Sci-Fi",
        "soap": "Såpe",
        "talk": "Underholdning",
        "talk show": "Underholdning",
        "game show": "Underholdning",
        "thriller": "Spenning",
        "tv movie": "TV-film",
        "war": "Krig",
        "western": "Western",
        "action & adventure": "Action og eventyr",
        "action & eventyr": "Action og eventyr",
        "action og eventyr": "Action og eventyr",
        "sci-fi & fantasy": "Sci-Fi og fantasy",
        "science fiction & fantasy": "Sci-Fi og fantasy",
        "sci-fi og fantasy": "Sci-Fi og fantasy",
        "crime & thriller": "Krim og spenning",
        "krim & spenning": "Krim og spenning",
        "krim og spenning": "Krim og spenning",
        "crime & mystery": "Krim og mysterier",
        "krim & mysterier": "Krim og mysterier",
        "krim og mysterier": "Krim og mysterier",
        "thriller & spenning": "Thriller og spenning",
        "thriller og spenning": "Thriller og spenning",
        "thriller & mysterium": "Thriller og spenning",
        "war & politics": "Krig og politikk",
        "war & politikk": "Krig og politikk",
        "krig og politikk": "Krig og politikk",
        "history & war": "Historie og krig",
        "historie & krig": "Historie og krig",
        "historie og krig": "Historie og krig",
        "family & animation": "Familie og animasjon",
        "familie & animasjon": "Familie og animasjon",
        "familie og animasjon": "Familie og animasjon",
        "reality & lifestyle": "Reality og livsstil",
        "reality & livsstil": "Reality og livsstil",
        "reality og livsstil": "Reality og livsstil",
        "kids & family": "Barn og familie",
        "barn & familie": "Barn og familie",
        "barn og familie": "Barn og familie",
        "home & garden": "Oppussing og interiør",
        "home and garden": "Oppussing og interiør",
        "oppussing og hjem": "Oppussing og interiør",
        "oppussing & interiør": "Oppussing og interiør",
        "oppussing og interiør": "Oppussing og interiør",
        "reality & konkurranse": "Reality og konkurranse",
        "reality og konkurranse": "Reality og konkurranse",
        "livsstil, mat & reise": "Livsstil, mat og reise",
        "livsstil, mat og reise": "Livsstil, mat og reise",
        "true crime": "True Crime",
        "anime": "Anime",
    ]

    public nonisolated static func localizedGenreLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let key = trimmed.lowercased()
        if let mapped = norwegianGenreTranslations[key] {
            return mapped
        }
        if let range = trimmed.range(of: " & ") {
            let lhs = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let rhs = trimmed[range.upperBound...].trimmingCharacters(in: .whitespaces)
            let normalizedRhs: String = {
                guard let first = rhs.first else { return "" }
                if rhs == rhs.uppercased() && rhs.count <= 3 {
                    return rhs
                }
                return first.lowercased() + rhs.dropFirst()
            }()
            return "\(lhs) og \(normalizedRhs)"
        }
        return trimmed
    }

    public nonisolated static func localizedGenres(_ rawGenres: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in rawGenres {
            let label = localizedGenreLabel(raw)
            let dedupKey = label.lowercased()
            guard !label.isEmpty, seen.insert(dedupKey).inserted else { continue }
            result.append(label)
        }
        return result
    }
}
