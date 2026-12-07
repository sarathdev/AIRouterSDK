//
//  NetworkManager.swift
//  AIRouterSDK
//
//  Created by Sarath Sasi on 05/02/25.
//

import Foundation

public final class NetworkManager: Sendable {
    public static let `default` = NetworkManager()

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Performs the request on the injected session.
    ///
    /// Uses a completion-handler data task so the package keeps its iOS 13 / macOS 10.15
    /// deployment targets (`URLSession.data(for:)` needs iOS 15 / macOS 12). Cancelling the
    /// calling task cancels the underlying data task.
    func performRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let taskBox = DataTaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data, URLResponse), any Error>) in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let data, let response {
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
