import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
import Synchronization

/// Hands exactly one outcome to one waiter, whichever arrives first.
private final class SingleOutcome: Sendable {
    typealias Outcome = Result<(Data, URLResponse), any Error>

    private struct State {
        var waiter: CheckedContinuation<(Data, URLResponse), any Error>?
        var outcome: Outcome?
    }

    private let state = Mutex(State())

    func finish(_ outcome: Outcome) {
        let waiter = state.withLock { state -> CheckedContinuation<(Data, URLResponse), any Error>? in
            guard state.outcome == nil else { return nil }
            state.outcome = outcome
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(with: outcome)
    }

    func wait(_ waiter: CheckedContinuation<(Data, URLResponse), any Error>) {
        let outcome = state.withLock { state -> Outcome? in
            if state.outcome == nil { state.waiter = waiter }
            return state.outcome
        }
        if let outcome { waiter.resume(with: outcome) }
    }
}

extension URLSession {
    /// swift-corelibs-foundation crashes or hangs when a Swift task cancels a request that is just
    /// finishing, and its task registry is not safe to read while a sibling request starts or ends.
    /// The request therefore runs uncancelled in a session of its own; a cancelled caller returns at once.
    func lunaData(for request: URLRequest) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        let outcome = SingleOutcome()
        Task.detached { [configuration] in
            let isolated = URLSession(configuration: configuration)
            defer { isolated.finishTasksAndInvalidate() }
            do {
                outcome.finish(.success(try await isolated.data(for: request)))
            } catch {
                outcome.finish(.failure(error))
            }
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { outcome.wait($0) }
        } onCancel: {
            outcome.finish(.failure(CancellationError()))
        }
    }
}
#else
extension URLSession {
    /// Apple platforms use the session as it is. See the Linux variant for why this wrapper exists.
    @inline(__always)
    func lunaData(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request)
    }
}
#endif
