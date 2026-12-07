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

    /// Sends `request` and returns the response head plus the body as it arrives.
    ///
    /// The default implementation calls ``data(for:)`` and delivers the whole body as one
    /// chunk, which is enough for tests and canned responses. Implement it yourself to get
    /// incremental delivery. Terminating the returned stream must cancel the request.
    func stream(for request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, any Error>)
}

extension Transport {
    public func stream(for request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, any Error>) {
        let (data, response) = try await self.data(for: request)
        let body = AsyncThrowingStream<Data, any Error> { continuation in
            continuation.yield(data)
            continuation.finish()
        }
        return (response, body)
    }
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

extension URLSessionTransport {
    // `URLSession.bytes(for:)` needs iOS 15 / macOS 12, so streaming uses a data delegate.
    // Delegates are per session before iOS 15, so each stream gets a short-lived session
    // that copies the configuration of the injected one and is invalidated when the
    // stream ends.
    public func stream(for request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, any Error>) {
        var continuation: AsyncThrowingStream<Data, any Error>.Continuation!
        let body = AsyncThrowingStream<Data, any Error> { continuation = $0 }

        let delegate = StreamingDelegate(body: continuation)
        let streamingSession = URLSession(configuration: session.configuration, delegate: delegate, delegateQueue: nil)
        let task = streamingSession.dataTask(with: request)
        continuation.onTermination = { _ in task.cancel() }

        let response = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (head: CheckedContinuation<HTTPURLResponse, any Error>) in
                delegate.awaitHead(head)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        return (response, body)
    }
}

/// Forwards a data task's response head and body chunks.
private final class StreamingDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var head: CheckedContinuation<HTTPURLResponse, any Error>?
    private let body: AsyncThrowingStream<Data, any Error>.Continuation

    init(body: AsyncThrowingStream<Data, any Error>.Continuation) {
        self.body = body
    }

    func awaitHead(_ continuation: CheckedContinuation<HTTPURLResponse, any Error>) {
        lock.lock()
        head = continuation
        lock.unlock()
    }

    /// Resumes the head continuation once, with the task's response or the failure.
    private func deliverHead(for task: URLSessionTask, error: (any Error)?) {
        lock.lock()
        let continuation = head
        head = nil
        lock.unlock()

        guard let continuation else { return }
        if let response = task.response as? HTTPURLResponse {
            continuation.resume(returning: response)
        } else {
            continuation.resume(throwing: error ?? URLError(.badServerResponse))
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        deliverHead(for: dataTask, error: nil)
        body.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        deliverHead(for: task, error: error)
        body.finish(throwing: error)
        session.finishTasksAndInvalidate()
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
