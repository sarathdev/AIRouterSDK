import Foundation

/// An error produced by the SDK or returned by OpenRouter.
///
/// The original OpenRouter payload is preserved in ``code``, ``message``, ``errorType`` and
/// ``metadata`` whenever the server supplied one. Request headers are never stored, so an
/// error can be logged without exposing the API key.
public struct OpenRouterError: Error, Sendable, LocalizedError, CustomStringConvertible {
    /// A coarse classification suitable for `switch` statements.
    public enum Category: String, Sendable, Hashable {
        /// The client was configured incorrectly, for example with an empty API key.
        case invalidConfiguration
        /// HTTP 401: the API key is missing, disabled or invalid.
        case authentication
        /// HTTP 402: the account or key has insufficient credits.
        case insufficientCredits
        /// HTTP 403: insufficient permissions, a guardrail block or a moderation flag.
        case forbidden
        /// HTTP 400: invalid or missing parameters.
        case invalidRequest
        /// HTTP 429.
        case rateLimited
        /// HTTP 408, or the request timed out locally.
        case timeout
        /// HTTP 502: the chosen model is down or returned an invalid response.
        case providerFailure
        /// HTTP 503: no available provider meets the routing requirements.
        case noAvailableProvider
        /// Any other 5xx response.
        case server
        /// The request did not reach OpenRouter or the connection failed.
        case network
        /// A response body could not be decoded.
        case decoding
        /// A streaming response failed after it started.
        case streaming
        /// The calling task was cancelled.
        case cancelled
        /// Anything not covered above.
        case unknown
    }

    public var category: Category
    /// The HTTP status code, when a response was received.
    public var httpStatus: Int?
    /// `error.code` from the OpenRouter error body.
    public var code: Int?
    /// `error.message` from the OpenRouter error body, or an SDK-generated description.
    public var message: String
    /// `error.metadata.error_type`, when present.
    public var errorType: String?
    /// The raw `error.metadata` object, when present.
    public var metadata: JSONValue?
    /// The `Retry-After` response header, in seconds.
    public var retryAfter: TimeInterval?
    /// The `X-Generation-Id` response header.
    public var generationID: String?
    /// The underlying error, such as a `URLError` or `DecodingError`.
    public var underlying: (any Error)?

    public init(
        category: Category,
        message: String,
        httpStatus: Int? = nil,
        code: Int? = nil,
        errorType: String? = nil,
        metadata: JSONValue? = nil,
        retryAfter: TimeInterval? = nil,
        generationID: String? = nil,
        underlying: (any Error)? = nil
    ) {
        self.category = category
        self.message = message
        self.httpStatus = httpStatus
        self.code = code
        self.errorType = errorType
        self.metadata = metadata
        self.retryAfter = retryAfter
        self.generationID = generationID
        self.underlying = underlying
    }

    public var errorDescription: String? { message }

    public var description: String {
        var parts = ["OpenRouterError(\(category.rawValue)"]
        if let httpStatus { parts.append("status: \(httpStatus)") }
        if let errorType { parts.append("type: \(errorType)") }
        parts.append("message: \(message))")
        return parts.joined(separator: ", ")
    }
}
