import Foundation
@testable import AIRouterSDK

/// A ``Transport`` whose streamed body is delivered in caller-chosen chunks.
final class StreamingMockTransport: Transport, @unchecked Sendable {
    private let status: Int
    private let headers: [String: String]
    private let chunks: [Data]
    private let failure: (any Error)?
    private let keepOpen: Bool
    private let onTermination: (@Sendable () -> Void)?

    private let lock = NSLock()
    private var recorded: [URLRequest] = []

    /// - Parameters:
    ///   - chunks: The body, split wherever the test wants network boundaries to fall.
    ///   - failure: Thrown by the stream after the chunks.
    ///   - keepOpen: Leaves the stream open after the chunks, like a stalled connection.
    ///   - onTermination: Called when the stream ends or is cancelled.
    init(
        status: Int = 200,
        headers: [String: String] = ["Content-Type": "text/event-stream"],
        chunks: [Data],
        failure: (any Error)? = nil,
        keepOpen: Bool = false,
        onTermination: (@Sendable () -> Void)? = nil
    ) {
        self.status = status
        self.headers = headers
        self.chunks = chunks
        self.failure = failure
        self.keepOpen = keepOpen
        self.onTermination = onTermination
    }

    convenience init(status: Int = 200, headers: [String: String] = ["Content-Type": "text/event-stream"], body: String) {
        self.init(status: status, headers: headers, chunks: [Data(body.utf8)])
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(request)
        lock.unlock()
    }

    private func response(for request: URLRequest) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        record(request)
        return (chunks.reduce(into: Data()) { $0.append($1) }, response(for: request))
    }

    func stream(for request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, any Error>) {
        record(request)
        let chunks = self.chunks
        let failure = self.failure
        let keepOpen = self.keepOpen
        let onTermination = self.onTermination

        let body = AsyncThrowingStream<Data, any Error> { continuation in
            if let onTermination {
                continuation.onTermination = { _ in onTermination() }
            }
            for chunk in chunks {
                continuation.yield(chunk)
            }
            if keepOpen {
                return
            }
            continuation.finish(throwing: failure)
        }
        return (response(for: request), body)
    }
}
