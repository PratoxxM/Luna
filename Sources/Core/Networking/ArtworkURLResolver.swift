import Foundation

extension LunaCoreClient {
    public enum ArtworkTargetWidth: Sendable {
        case preserve
        case poster2x
        case landscape2x
        case backdrop
        case hero4K

        public var targetPixels: Int {
            switch self {
            case .preserve: return 0
            case .poster2x: return 780
            case .landscape2x: return 1280
            case .backdrop: return 2560
            case .hero4K: return 3840
            }
        }

        fileprivate var tmdbMaxWidth: Int {
            switch self {
            case .preserve: return 0
            case .poster2x: return 780
            case .landscape2x, .backdrop: return 1280
            case .hero4K: return Int.max
            }
        }

        public var tmdbSizeSegment: String {
            switch self {
            case .preserve: return ""
            case .poster2x: return "w780"
            case .landscape2x: return "w1280"
            case .backdrop: return "w1280"
            case .hero4K: return "original"
            }
        }
    }

    internal static func hasHTTPOrHTTPSScheme(_ value: String) -> Bool {
        value.range(of: "http://", options: [.anchored, .caseInsensitive]) != nil
            || value.range(of: "https://", options: [.anchored, .caseInsensitive]) != nil
    }

    public func resolveArtworkURL(
        _ rawPathOrURL: String?,
        target: ArtworkTargetWidth = .preserve
    ) -> URL? {
        guard let raw = rawPathOrURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let baseResolved = Self.hasHTTPOrHTTPSScheme(raw)
            ? URL(string: raw)
            : buildAbsoluteURL(raw)
        guard let url = baseResolved, target != .preserve else {
            return baseResolved
        }
        return Self.upgradeArtworkURL(url, target: target)
    }

    public static func upgradeArtworkURL(_ url: URL, target: ArtworkTargetWidth) -> URL {
        guard target != .preserve else {
            return url
        }

        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }

        let imgPrefix = "/api/tv/v2/img/"
        if comps.path.hasPrefix(imgPrefix) {
            let suffix = comps.path.dropFirst(imgPrefix.count)
            if target == .hero4K {
                for variant in ["card/", "still/", "backdrop/"] where suffix.hasPrefix(variant) {
                    comps.path = imgPrefix + "backdrop4k/" + suffix.dropFirst(variant.count)
                    return comps.url ?? url
                }
            } else if target == .backdrop {
                for variant in ["card/", "still/", "backdrop4k/"] where suffix.hasPrefix(variant) {
                    comps.path = imgPrefix + "backdrop/" + suffix.dropFirst(variant.count)
                    return comps.url ?? url
                }
            }
            return url
        }
        var changed = false

        var segments = comps.path.components(separatedBy: "/")
        if let pIdx = segments.firstIndex(of: "p"),
           pIdx >= 1,
           segments[pIdx - 1] == "t",
           pIdx + 1 < segments.count {
            let sizeSegment = segments[pIdx + 1]
            if sizeSegment.hasPrefix("w"),
               let existingW = Int(sizeSegment.dropFirst()),
               existingW > 0,
               existingW < target.tmdbMaxWidth {
                segments[pIdx + 1] = target.tmdbSizeSegment
                comps.path = segments.joined(separator: "/")
                changed = true
            }
        }

        if let queryItems = comps.queryItems, !queryItems.isEmpty {
            var updatedItems = queryItems
            var queryChanged = false
            for idx in updatedItems.indices {
                let lowerName = updatedItems[idx].name.lowercased()
                if (lowerName == "w" || lowerName == "width"),
                   let rawVal = updatedItems[idx].value,
                   let existingW = Int(rawVal),
                   existingW > 0,
                   existingW < target.targetPixels {
                    updatedItems[idx].value = String(target.targetPixels)
                    queryChanged = true
                }
            }
            if queryChanged {
                comps.queryItems = updatedItems
                changed = true
            }
        }

        return changed ? (comps.url ?? url) : url
    }
}
