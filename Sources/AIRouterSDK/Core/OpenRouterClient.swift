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

    /// Builds and sends a request, returning the response head and the body as it arrives.
    func openStream(_ request: APIRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, any Error>) {
        let urlRequest = try requestBuilder.makeURLRequest(request)
        return try await transport.stream(for: urlRequest)
    }

    /// Sends a request, validates the response and decodes its JSON body.
    ///
    /// Every failure is thrown as an ``OpenRouterError``.
    func send<Response: Decodable & Sendable>(
        _ request: APIRequest,
        as type: Response.Type = Response.self
    ) async throws -> Response {
        let result: (Data, HTTPURLResponse)
        do {
            result = try await perform(request)
        } catch {
            throw ResponseValidator.map(error)
        }
        let (data, response) = result

        try ResponseValidator.validate(data: data, response: response)

        do {
            return try JSONCoding.makeDecoder().decode(Response.self, from: data)
        } catch {
            throw OpenRouterError(
                category: .decoding,
                message: "The response from OpenRouter could not be decoded.",
                httpStatus: response.statusCode,
                generationID: response.value(forHTTPHeaderField: "X-Generation-Id"),
                underlying: error
            )
        }
    }

    /// Encodes a request body with the shared encoder.
    func encodeBody<Body: Encodable>(_ body: Body) throws -> Data {
        do {
            return try JSONCoding.makeEncoder().encode(body)
        } catch {
            throw OpenRouterError(
                category: .invalidRequest,
                message: "The request could not be encoded as JSON.",
                underlying: error
            )
        }
    }
}
