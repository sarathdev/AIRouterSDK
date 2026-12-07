import Foundation

/// An endpoint call before it is turned into a `URLRequest`.
struct APIRequest: Sendable {
    enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
        case patch = "PATCH"
        case delete = "DELETE"
    }

    var method: Method
    /// The path relative to the configured base URL, for example `chat/completions`.
    var path: String
    var queryItems: [URLQueryItem] = []
    /// A JSON body. `Content-Type: application/json` is set when this is non-nil.
    var body: Data? = nil
    var accept: String = "application/json"
    /// Overrides ``OpenRouterConfiguration/requestTimeout`` for this request.
    var timeout: TimeInterval? = nil
}

/// Builds `URLRequest`s from an ``OpenRouterConfiguration``.
struct RequestBuilder: Sendable {
    let configuration: OpenRouterConfiguration

    func makeURLRequest(_ request: APIRequest) throws -> URLRequest {
        let apiKey = configuration.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            throw OpenRouterError(
                category: .invalidConfiguration,
                message: "The OpenRouter API key is empty."
            )
        }

        var url = configuration.baseURL
        let path = request.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !path.isEmpty {
            url.appendPathComponent(path)
        }

        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw Self.invalidURL(url)
        }
        if !request.queryItems.isEmpty {
            components.queryItems = request.queryItems
        }
        guard let finalURL = components.url else {
            throw Self.invalidURL(url)
        }

        var urlRequest = URLRequest(url: finalURL)
        urlRequest.httpMethod = request.method.rawValue
        if let timeout = request.timeout ?? configuration.requestTimeout {
            urlRequest.timeoutInterval = timeout
        }

        // Caller-supplied headers go first so the SDK-owned headers below always win.
        for (name, value) in configuration.additionalHeaders {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        if let attribution = configuration.attribution {
            if let siteURL = attribution.siteURL {
                urlRequest.setValue(siteURL.absoluteString, forHTTPHeaderField: "HTTP-Referer")
            }
            if let title = attribution.title, !title.isEmpty {
                urlRequest.setValue(title, forHTTPHeaderField: "X-OpenRouter-Title")
            }
            if !attribution.categories.isEmpty {
                urlRequest.setValue(
                    attribution.categories.joined(separator: ","),
                    forHTTPHeaderField: "X-OpenRouter-Categories"
                )
            }
        }

        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue(request.accept, forHTTPHeaderField: "Accept")
        if let body = request.body {
            urlRequest.httpBody = body
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        return urlRequest
    }

    private static func invalidURL(_ url: URL) -> OpenRouterError {
        OpenRouterError(
            category: .invalidConfiguration,
            message: "Could not build a request URL from base URL \(url.absoluteString)."
        )
    }
}
