import Foundation

/// Optional app attribution sent with every request.
///
/// OpenRouter uses these headers to identify your app on openrouter.ai. They are sent only
/// for the fields you set; the SDK adds no attribution of its own.
public struct AppAttribution: Sendable, Hashable {
    /// Your app or site URL, sent as `HTTP-Referer`.
    public var siteURL: URL?
    /// Your app's display name, sent as `X-OpenRouter-Title`.
    public var title: String?
    /// Marketplace categories, sent comma-separated as `X-OpenRouter-Categories`.
    public var categories: [String]

    public init(siteURL: URL? = nil, title: String? = nil, categories: [String] = []) {
        self.siteURL = siteURL
        self.title = title
        self.categories = categories
    }
}

/// Settings for an ``OpenRouterClient``.
public struct OpenRouterConfiguration: Sendable {
    /// `https://openrouter.ai/api/v1`
    public static let defaultBaseURL = URL(string: "https://openrouter.ai/api/v1")!

    /// The OpenRouter API key. Load it from secure storage; never hardcode it.
    public var apiKey: String
    /// The API root that endpoint paths are appended to.
    public var baseURL: URL
    /// Optional app attribution headers.
    public var attribution: AppAttribution?
    /// Extra headers added to every request.
    ///
    /// `Authorization`, `Accept` and `Content-Type` are set by the SDK after these are
    /// applied, so they cannot be overridden here.
    public var additionalHeaders: [String: String]
    /// The per-request timeout in seconds. `nil` uses the `URLSession` default.
    public var requestTimeout: TimeInterval?

    public init(
        apiKey: String,
        baseURL: URL = OpenRouterConfiguration.defaultBaseURL,
        attribution: AppAttribution? = nil,
        additionalHeaders: [String: String] = [:],
        requestTimeout: TimeInterval? = nil
    ) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.attribution = attribution
        self.additionalHeaders = additionalHeaders
        self.requestTimeout = requestTimeout
    }
}

// The API key is redacted from every textual and reflective representation, so printing,
// interpolating or dumping a configuration cannot leak it.
extension OpenRouterConfiguration: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "OpenRouterConfiguration(apiKey: <redacted>, baseURL: \(baseURL.absoluteString))"
    }

    public var debugDescription: String { description }

    public var customMirror: Mirror {
        Mirror(
            self,
            children: [
                "apiKey": "<redacted>",
                "baseURL": baseURL,
                "attribution": attribution as Any,
                "additionalHeaders": Array(additionalHeaders.keys).sorted(),
                "requestTimeout": requestTimeout as Any
            ],
            displayStyle: .struct
        )
    }
}
