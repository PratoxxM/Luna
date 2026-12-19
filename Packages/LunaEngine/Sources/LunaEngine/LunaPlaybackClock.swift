internal import AetherEngine
import Combine
import Foundation

@MainActor
public final class LunaPlaybackClock {
    private let source: PlaybackClock

    public let currentTimePublisher: AnyPublisher<Double, Never>
    public let sourceTimePublisher: AnyPublisher<Double, Never>
    public let bufferedPositionPublisher: AnyPublisher<Double, Never>

    public var currentTime: Double { source.currentTime }
    public var sourceTime: Double { source.sourceTime }
    public var bufferedPosition: Double { source.bufferedPosition }

    internal init(source: PlaybackClock) {
        self.source = source
        self.currentTimePublisher = source.$currentTime
            .removeDuplicates()
            .eraseToAnyPublisher()
        self.sourceTimePublisher = source.$sourceTime
            .removeDuplicates()
            .eraseToAnyPublisher()
        self.bufferedPositionPublisher = source.$bufferedPosition
            .removeDuplicates()
            .eraseToAnyPublisher()
    }
}
