import Foundation

protocol OfflineDownloadDelegateHandling: AnyObject, Sendable {
    func didFinishDownloadingTo(
        taskIdentifier: Int,
        downloadId: String,
        httpStatusCode: Int?,
        retryAfterSeconds: TimeInterval?,
        stagedFileURL: URL?,
        error: Error?
    )
    func didWriteData(
        taskIdentifier: Int,
        downloadId: String,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    )
    func didCompleteWithError(
        taskIdentifier: Int,
        downloadId: String,
        httpStatusCode: Int?,
        retryAfterSeconds: TimeInterval?,
        resumeData: Data?,
        error: Error?
    )
    func didFinishBackgroundEvents()
    func configuredServerHostForTrust() -> String?
    func stageTemporaryDownloadFile(from tempLocation: URL, downloadId: String) throws -> URL
}

final class OfflineDownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, URLSessionDelegate, @unchecked Sendable {
    weak var handler: (any OfflineDownloadDelegateHandling)?

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        if space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = space.serverTrust,
           ServerFailoverPolicy.shouldTrustServerHost(
               space.host,
               configuredHost: handler?.configuredServerHostForTrust(),
               allowSelfSignedLanTLS: true
           ) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let downloadId = downloadTask.taskDescription, !downloadId.isEmpty else { return }
        handler?.didWriteData(
            taskIdentifier: downloadTask.taskIdentifier,
            downloadId: downloadId,
            totalBytesWritten: totalBytesWritten,
            totalBytesExpectedToWrite: totalBytesExpectedToWrite
        )
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let downloadId = downloadTask.taskDescription, !downloadId.isEmpty else { return }
        let http = downloadTask.response as? HTTPURLResponse
        let status = http?.statusCode
        let retryAfter = Self.parseRetryAfter(http?.value(forHTTPHeaderField: "Retry-After"))

        if let status, status >= 400 {
            handler?.didFinishDownloadingTo(
                taskIdentifier: downloadTask.taskIdentifier,
                downloadId: downloadId,
                httpStatusCode: status,
                retryAfterSeconds: retryAfter,
                stagedFileURL: nil,
                error: nil
            )
            return
        }

        do {
            // CRITICAL: Move synchronously out of iOS temp dir before returning from delegate callback.
            guard let staged = try handler?.stageTemporaryDownloadFile(from: location, downloadId: downloadId) else {
                return
            }
            handler?.didFinishDownloadingTo(
                taskIdentifier: downloadTask.taskIdentifier,
                downloadId: downloadId,
                httpStatusCode: status,
                retryAfterSeconds: retryAfter,
                stagedFileURL: staged,
                error: nil
            )
        } catch {
            handler?.didFinishDownloadingTo(
                taskIdentifier: downloadTask.taskIdentifier,
                downloadId: downloadId,
                httpStatusCode: status,
                retryAfterSeconds: retryAfter,
                stagedFileURL: nil,
                error: error
            )
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let downloadId = task.taskDescription, !downloadId.isEmpty else { return }
        let http = task.response as? HTTPURLResponse
        let status = http?.statusCode
        let retryAfter = Self.parseRetryAfter(http?.value(forHTTPHeaderField: "Retry-After"))
        let resumeData = (error as NSError?)?.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        handler?.didCompleteWithError(
            taskIdentifier: task.taskIdentifier,
            downloadId: downloadId,
            httpStatusCode: status,
            retryAfterSeconds: retryAfter,
            resumeData: resumeData,
            error: error
        )
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        handler?.didFinishBackgroundEvents()
    }

    static func parseRetryAfter(_ header: String?) -> TimeInterval? {
        guard let trimmed = header?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if let seconds = TimeInterval(trimmed), seconds >= 0 {
            return min(seconds, 300)
        }
        return nil
    }
}
