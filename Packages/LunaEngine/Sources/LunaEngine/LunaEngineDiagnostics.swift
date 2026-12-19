internal import AetherEngine
import Combine
import Foundation

@MainActor
public final class LunaEngineDiagnostics: ObservableObject {
    @Published public private(set) var liveTelemetry: LunaTelemetrySnapshot?
    @Published public private(set) var sessionCacheStatus: LunaSessionCacheSnapshot

    private var cancellables = Set<AnyCancellable>()

    internal init(source: EngineDiagnostics) {
        self.liveTelemetry = source.liveTelemetry?.toLuna()
        self.sessionCacheStatus = source.sessionCacheStatus.toLuna()

        source.$liveTelemetry
            .sink { [weak self] next in
                guard let self else { return }
                let mapped = next?.toLuna()
                if self.liveTelemetry != mapped {
                    self.liveTelemetry = mapped
                }
            }
            .store(in: &cancellables)

        source.$sessionCacheStatus
            .sink { [weak self] next in
                guard let self else { return }
                let mapped = next.toLuna()
                if self.sessionCacheStatus != mapped {
                    self.sessionCacheStatus = mapped
                }
            }
            .store(in: &cancellables)
    }
}
