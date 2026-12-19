internal import AetherEngine
import Foundation

public enum LunaPrewarmService {
    @discardableResult
    public static func prewarmDualLayerDolbyVision() async -> Bool {
        await AetherEngine.prewarmDualLayerDolbyVision()
    }

    public static func isPrewarmed(url: URL) -> Bool {
        AetherEngine.isPrewarmed(url: url)
    }

    @discardableResult
    public static func prewarm(
        url: URL,
        httpHeaders: [String: String] = [:],
        byteBudget: Int? = nil
    ) async -> LunaPrewarmReport {
        await AetherEngine.prewarm(
            url: url,
            httpHeaders: httpHeaders,
            byteBudget: byteBudget
        ).toLuna()
    }

    public static func discardPrewarmedSources() {
        AetherEngine.discardPrewarmedSources()
    }

    public static func discardRetainedSessionCache() {
        AetherEngine.discardRetainedSessionCache()
    }

    public static var retainedSessionCacheBytes: Int {
        AetherEngine.retainedSessionCacheBytes
    }
}
