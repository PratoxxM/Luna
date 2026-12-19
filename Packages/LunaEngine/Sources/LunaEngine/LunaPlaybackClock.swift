internal import AetherEngine
import Combine
import Foundation

@MainActor
public final class LunaPlaybackClock: ObservableObject {
    @Published public private(set) var currentTime: Double
    @Published public private(set) var sourceTime: Double
    @Published public private(set) var bufferedPosition: Double

    private var cancellables = Set<AnyCancellable>()

    internal init(source: PlaybackClock) {
        self.currentTime = source.currentTime
        self.sourceTime = source.sourceTime
        self.bufferedPosition = source.bufferedPosition

        source.$currentTime
            .sink { [weak self] next in
                guard let self, self.currentTime != next else { return }
                self.currentTime = next
            }
            .store(in: &cancellables)

        source.$sourceTime
            .sink { [weak self] next in
                guard let self, self.sourceTime != next else { return }
                self.sourceTime = next
            }
            .store(in: &cancellables)

        source.$bufferedPosition
            .sink { [weak self] next in
                guard let self, self.bufferedPosition != next else { return }
                self.bufferedPosition = next
            }
            .store(in: &cancellables)
    }
}
