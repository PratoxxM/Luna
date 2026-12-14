import Foundation

/// Shared same-origin matcher treating `http`/`ws` (port 80) and `https`/`wss` (port 443),
/// as well as paired LunaCore Caddy HTTP (`:8090`) and HTTPS (`:8920`) listeners on the same host,
/// as the same authenticated LAN origin.
public enum OriginMatcher: Sendable {
    private static func normalizedHTTPScheme(_ scheme: String?) -> String? {
        switch scheme?.lowercased() {
        case "ws", "http": return "http"
        case "wss", "https": return "https"
        default: return nil
        }
    }

    public static func isSameOrigin(_ candidateURL: URL, _ baseURL: URL) -> Bool {
        guard let targetScheme = normalizedHTTPScheme(candidateURL.scheme),
              let baseScheme = normalizedHTTPScheme(baseURL.scheme),
              let targetHost = candidateURL.host?.lowercased(),
              let baseHost = baseURL.host?.lowercased(),
              !targetHost.isEmpty,
              targetHost == baseHost else {
            return false
        }
        let targetPort = candidateURL.port ?? (targetScheme == "https" ? 443 : 80)
        let basePort = baseURL.port ?? (baseScheme == "https" ? 443 : 80)
        if targetScheme == baseScheme && targetPort == basePort {
            return true
        }
        let isBaseCaddyOrigin = (baseScheme == "https" && basePort == 8920) || (baseScheme == "http" && basePort == 8090)
        let isTargetCaddyOrigin = (targetScheme == "https" && targetPort == 8920) || (targetScheme == "http" && targetPort == 8090)
        return isBaseCaddyOrigin && isTargetCaddyOrigin
    }
}
