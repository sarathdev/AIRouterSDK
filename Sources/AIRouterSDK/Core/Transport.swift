import Foundation

/// Sends HTTP requests on behalf of an ``OpenRouterClient``.
///
/// Supply your own conformance to route requests through a custom networking stack or to
/// return canned responses in tests.
public protocol Transport: Sendable {
    /// Sends `request` and returns the complete response body.
    ///
    /// Implementations return every HTTP response, including non-2xx statuses, and throw
    /// only when no response was received.
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// The default ``Transport``, backed by `URLSession`.
public struct URLSessionTransport: Transport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // A completion-handler data task wrapped in a continuation keeps the package on its
    // iOS 13 / macOS 10.15 deployment targets (`URLSession.data(for:)` needs iOS 15 /
    // macOS 12). Cancelling the calling task cancels the data task.
    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let taskBox = DataTaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data, HTTPURLResponse), any Error>) in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let data, let response = response as? HTTPURLResponse {
                        continuation.resume(returning: (data, response))
                    } else {
                        continuation.resume(throwing: URLError(.badServerResponse))
                    }
                }
                taskBox.start(task)
            }
        } onCancel: {
            taskBox.cancel()
        }
    }
}

/// Holds the in-flight data task so a cancellation handler can reach it.
private final class DataTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var isCancelled = false

    /// Stores and resumes the task, or cancels it straight away if cancellation already happened.
    func start(_ task: URLSessionDataTask) {
        lock.lock()
        self.task = task
        let cancelled = isCancelled
        lock.unlock()

        task.resume()
        if cancelled {
            task.cancel()
        }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let task = self.task
        lock.unlock()

        task?.cancel()
    }
}
