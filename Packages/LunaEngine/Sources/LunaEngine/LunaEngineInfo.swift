@_exported import LunaEngineCore
internal import AetherEngine
import Foundation

public enum LunaEngineInfo {
    public static let pinnedAetherEngineVersion = "7.85.0"

    public static var runtimeVersion: String {
        AetherEngine.version
    }
}

public enum LunaEngineSecurity {
    @discardableResult
    public static func registerSecret(_ secret: String) -> Bool {
        EngineLog.registerSecret(secret)
    }

    public static func unregisterSecret(_ secret: String) {
        EngineLog.unregisterSecret(secret)
    }

    public static func setServerTrustEvaluator(_ evaluator: (@Sendable (URLProtectionSpace) -> Bool)?) {
        EngineTLS.serverTrustEvaluator = evaluator
    }
}
