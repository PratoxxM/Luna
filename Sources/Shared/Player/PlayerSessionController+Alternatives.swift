import Foundation

extension PlayerSessionController {
    func scheduleAlternativesPrefetch(delayNanoseconds: UInt64 = 350_000_000) {
        guard let session = activeSession,
              alternativesSessionId != session.sessionId,
              !isDismissing,
              !isTeardownCompleted else {
            return
        }
        let expectedSessionId = session.sessionId
        alternativesPrefetchTask?.cancel()
        alternativesPrefetchTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled,
                  let self,
                  !self.isDismissing,
                  !self.isTeardownCompleted,
                  self.activeSession?.sessionId == expectedSessionId,
                  self.alternativesSessionId != expectedSessionId else {
                return
            }
            await self.loadAlternatives()
        }
    }

    func loadAlternatives(forceRefresh: Bool = false) async {
        guard let client = activeClient,
              let session = activeSession,
              !isDismissing,
              !isTeardownCompleted else {
            return
        }
        let targetSessionId = session.sessionId
        if !forceRefresh && alternativesSessionId == targetSessionId {
            return
        }
        if let existingTask = alternativesLoadTask,
           alternativesLoadingSessionId == targetSessionId {
            await existingTask.value
            return
        }
        alternativesLoadTask?.cancel()
        alternativesLoadingSessionId = targetSessionId
        isLoadingAlternatives = true

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.alternativesLoadingSessionId == targetSessionId {
                    self.isLoadingAlternatives = false
                    self.alternativesLoadTask = nil
                    self.alternativesLoadingSessionId = nil
                }
            }
            do {
                let res = try await client.fetchAlternatives(sessionId: targetSessionId)
                guard !Task.isCancelled,
                      !self.isDismissing,
                      !self.isTeardownCompleted,
                      self.activeSession?.sessionId == targetSessionId else {
                    return
                }
                self.alternatives = res.alternatives
                self.markAlternativesLoaded(forSessionId: targetSessionId)
            } catch LunaCoreError.unauthorized {
                guard !Task.isCancelled,
                      !self.isDismissing,
                      !self.isTeardownCompleted,
                      self.activeSession?.sessionId == targetSessionId else {
                    return
                }
                self.onUnauthorized?()
            } catch {
                // Not marked as loaded, so opening the panel again asks once more.
            }
        }
        alternativesLoadTask = task
        await task.value
    }
}
