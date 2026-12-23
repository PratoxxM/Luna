import Foundation
import Network
import Observation

@MainActor
@Observable
final class MobileNetworkMonitor {
    private(set) var isNetworkAvailable: Bool = true
    private(set) var isOnWiFiOrEthernet: Bool = true

    @ObservationIgnored var onBecameSatisfied: (@MainActor () -> Void)?
    @ObservationIgnored var onBecameUnavailable: (@MainActor () -> Void)?
    @ObservationIgnored nonisolated(unsafe) private let monitor = NWPathMonitor()
    @ObservationIgnored private let queue = DispatchQueue(label: "local.lunacore.luna.netmonitor", qos: .utility)
    @ObservationIgnored private var didStart = false

    func start() {
        guard !didStart else { return }
        didStart = true
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            let unmetered = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasAvailable = self.isNetworkAvailable
                let wasUnmetered = self.isOnWiFiOrEthernet
                self.isNetworkAvailable = available
                self.isOnWiFiOrEthernet = unmetered
                switch NetworkTransition.resolve(
                    wasAvailable: wasAvailable,
                    isAvailable: available,
                    wasUnmetered: wasUnmetered,
                    isUnmetered: unmetered
                ) {
                case .reprobe: self.onBecameSatisfied?()
                case .lost: self.onBecameUnavailable?()
                case .none: break
                }
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
