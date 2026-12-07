import Foundation

/// Turns HTTP responses and transport failures into ``OpenRouterError`` values.
enum ResponseValidator {
    /// The `{"error": {...}}` body OpenRouter returns for failures.
    private struct ErrorEnvelope: Decodable {
        struct Body: Decodable {
            // Chat Completions uses a numeric code; other API formats can use a string.
            let code: JSONValue?
            let message: String?
            let metadata: JSONValue?
        }

        let error: Body
    }

    /// Throws when the response is a failure.
    ///
    /// A non-2xx status is always a failure. A 2xx status is also a failure when the body is
    /// an error envelope: OpenRouter reports errors that happen after generation has started
    /// inside an HTTP 200.
    static func validate(data: Data, response: HTTPURLResponse) throws {
        let envelope = try? JSONCoding.makeDecoder().decode(ErrorEnvelope.self, from: data)
        let isSuccessStatus = (200..<300).contains(response.statusCode)

        if isSuccessStatus, envelope == nil {
            return
        }

        let code = envelope?.error.code?.intValue
        let category: OpenRouterError.Category
        if isSuccessStatus {
            // The HTTP status says nothing here; fall back on the code inside the body.
            let bodyCategory = code.map(Self.category(forStatus:)) ?? .unknown
            category = bodyCategory == .unknown ? .providerFailure : bodyCategory
        } else {
            category = Self.category(forStatus: response.statusCode)
        }

        throw OpenRouterError(
            category: category,
            message: envelope?.error.message ?? "OpenRouter returned HTTP \(response.statusCode).",
            httpStatus: response.statusCode,
            code: code,
            errorType: envelope?.error.metadata?["error_type"]?.stringValue,
            metadata: envelope?.error.metadata,
            retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap { TimeInterval($0) },
            generationID: response.value(forHTTPHeaderField: "X-Generation-Id")
        )
    }

    /// Returns the error carried by a streamed event, if the event is an error.
    ///
    /// Once a stream has started the HTTP status is already 200, so OpenRouter reports
    /// failures as an event with a top-level `error` object.
    static func streamError(in data: Data, response: HTTPURLResponse) -> OpenRouterError? {
        guard let envelope = try? JSONCoding.makeDecoder().decode(ErrorEnvelope.self, from: data) else {
            return nil
        }
        return OpenRouterError(
            category: .streaming,
            message: envelope.error.message ?? "The stream failed.",
            httpStatus: response.statusCode,
            code: envelope.error.code?.intValue,
            errorType: envelope.error.metadata?["error_type"]?.stringValue,
            metadata: envelope.error.metadata,
            generationID: response.value(forHTTPHeaderField: "X-Generation-Id")
        )
    }

    static func category(forStatus status: Int) -> OpenRouterError.Category {
        switch status {
        case 401: return .authentication
        case 402: return .insufficientCredits
        case 403: return .forbidden
        case 408: return .timeout
        case 429: return .rateLimited
        case 400..<500: return .invalidRequest
        case 502: return .providerFailure
        case 503: return .noAvailableProvider
        case 500..<600: return .server
        default: return .unknown
        }
    }

    /// Maps an error thrown while sending a request.
    static func map(_ error: any Error) -> OpenRouterError {
        if let error = error as? OpenRouterError {
            return error
        }
        if error is CancellationError {
            return OpenRouterError(category: .cancelled, message: "The request was cancelled.", underlying: error)
        }
        if let urlError = error as? URLError {
            let category: OpenRouterError.Category
            switch urlError.code {
            case .cancelled: category = .cancelled
            case .timedOut: category = .timeout
            default: category = .network
            }
            return OpenRouterError(category: category, message: urlError.localizedDescription, underlying: urlError)
        }
        return OpenRouterError(category: .unknown, message: error.localizedDescription, underlying: error)
    }
}
