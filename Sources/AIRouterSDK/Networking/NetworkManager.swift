//
//  NetworkManager.swift
//  AIRouterSDK
//
//  Created by Sarath Sasi on 05/02/25.
//

import Foundation

public final class NetworkManager: Sendable {
    public static let `default` = NetworkManager()

    private let transport: URLSessionTransport

    public init(session: URLSession = .shared) {
        self.transport = URLSessionTransport(session: session)
    }

    func performRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let (data, response) = try await transport.data(for: request)
        return (data, response)
    }
}
