import Foundation

/// The entry point to the OpenRouter API.
///
/// ```swift
/// let client = OpenRouterClient(apiKey: apiKey)
/// ```
///
/// A client holds only immutable state and is safe to share across tasks.
public struct OpenRouterClient: Sendable {
    public let configuration: OpenRouterConfiguration
    let transport: any Transport
    let requestBuilder: RequestBuilder

    /// Creates a client.
    ///
    /// - Parameters:
    ///   - configuration: The API key, base URL, attribution, headers and timeout.
    ///   - transport: How requests are sent. Defaults to `URLSession.shared`.
    public init(
        configuration: OpenRouterConfiguration,
        transport: any Transport = URLSessionTransport()
    ) {
        self.configuration = configuration
        self.transport = transport
        self.requestBuilder = RequestBuilder(configuration: configuration)
    }

    /// Creates a client with default settings for the given API key.
    public init(apiKey: String, transport: any Transport = URLSessionTransport()) {
        self.init(configuration: OpenRouterConfiguration(apiKey: apiKey), transport: transport)
    }

    /// Builds and sends a request, returning the raw response.
    func perform(_ request: APIRequest) async throws -> (Data, HTTPURLResponse) {
        let urlRequest = try requestBuilder.makeURLRequest(request)
        return try await transport.data(for: urlRequest)
    }
}
