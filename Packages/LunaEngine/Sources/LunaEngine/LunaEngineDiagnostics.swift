internal import AetherEngine
import Combine
import Foundation

@MainActor
public final class LunaEngineDiagnostics {
    private let source: EngineDiagnostics

    public let liveTelemetryPublisher: AnyPublisher<LunaTelemetrySnapshot?, Never>
    public let sessionCacheStatusPublisher: AnyPublisher<LunaSessionCacheSnapshot, Never>

    public var liveTelemetry: LunaTelemetrySnapshot? { source.liveTelemetry?.toLuna() }
    public var sessionCacheStatus: LunaSessionCacheSnapshot { source.sessionCacheStatus.toLuna() }

    internal init(source: EngineDiagnostics) {
        self.source = source
        self.liveTelemetryPublisher = source.$liveTelemetry
            .map { $0?.toLuna() }
            .removeDuplicates()
            .eraseToAnyPublisher()
        self.sessionCacheStatusPublisher = source.$sessionCacheStatus
            .map { $0.toLuna() }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }
}
