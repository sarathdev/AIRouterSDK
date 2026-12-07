//
//  NetworkManager.swift
//  AIRouterSDK
//
//  Created by Sarath Sasi on 05/02/25.
//

import Foundation

/// The networking type used by the legacy ``AIRouterClient``.
///
/// New code passes a `URLSession` to ``URLSessionTransport`` instead.
public final class NetworkManager: Sendable {
    public static let `default` = NetworkManager()

    let transport: URLSessionTransport

    public init(session: URLSession = .shared) {
        self.transport = URLSessionTransport(session: session)
    }
}
