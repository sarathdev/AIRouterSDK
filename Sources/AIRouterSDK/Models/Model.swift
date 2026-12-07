import Foundation

/// A model in the OpenRouter catalogue, as returned by `GET /models`.
///
/// Most fields are optional because the catalogue evolves; unknown fields are ignored.
public struct Model: Decodable, Sendable, Hashable, Identifiable {
    public struct Architecture: Decodable, Sendable, Hashable {
        /// What the model accepts, for example `text`, `image`, `audio`, `file`.
        public let inputModalities: [String]?
        /// What the model produces, for example `text` or `image`.
        public let outputModalities: [String]?
        public let tokenizer: String?
        public let instructType: String?

        enum CodingKeys: String, CodingKey {
            case inputModalities = "input_modalities"
            case outputModalities = "output_modalities"
            case tokenizer
            case instructType = "instruct_type"
        }
    }

    /// Prices in US dollars per unit, as the decimal strings the API returns.
    ///
    /// `prompt` and `completion` are per token. Use the `Decimal` accessors for arithmetic.
    public struct Pricing: Decodable, Sendable, Hashable {
        public let prompt: String?
        public let completion: String?
        public let request: String?
        public let image: String?
        public let webSearch: String?
        public let internalReasoning: String?
        public let inputCacheRead: String?
        public let inputCacheWrite: String?

        enum CodingKeys: String, CodingKey {
            case prompt
            case completion
            case request
            case image
            case webSearch = "web_search"
            case internalReasoning = "internal_reasoning"
            case inputCacheRead = "input_cache_read"
            case inputCacheWrite = "input_cache_write"
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.prompt = Self.price(in: container, .prompt)
            self.completion = Self.price(in: container, .completion)
            self.request = Self.price(in: container, .request)
            self.image = Self.price(in: container, .image)
            self.webSearch = Self.price(in: container, .webSearch)
            self.internalReasoning = Self.price(in: container, .internalReasoning)
            self.inputCacheRead = Self.price(in: container, .inputCacheRead)
            self.inputCacheWrite = Self.price(in: container, .inputCacheWrite)
        }

        /// Prices are documented as strings; a bare number is accepted too.
        private static func price(in container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
            guard let value = try? container.decodeIfPresent(JSONValue.self, forKey: key) else { return nil }
            switch value {
            case .string(let string): return string
            case .integer(let integer): return String(integer)
            case .number(let number): return String(number)
            default: return nil
            }
        }

        /// The price of one prompt token in US dollars.
        public var promptPrice: Decimal? { prompt.flatMap { Decimal(string: $0) } }
        /// The price of one completion token in US dollars.
        public var completionPrice: Decimal? { completion.flatMap { Decimal(string: $0) } }
        /// Whether both prompt and completion tokens are free.
        public var isFree: Bool { promptPrice == 0 && completionPrice == 0 }
    }

    public struct TopProvider: Decodable, Sendable, Hashable {
        public let contextLength: Int?
        public let maxCompletionTokens: Int?
        public let isModerated: Bool?

        enum CodingKeys: String, CodingKey {
            case contextLength = "context_length"
            case maxCompletionTokens = "max_completion_tokens"
            case isModerated = "is_moderated"
        }
    }

    /// The identifier to pass as `model` in requests, for example `openai/gpt-4o`.
    public let id: String
    /// A permanent slug that does not change when ``id`` is re-pointed.
    public let canonicalSlug: String?
    public let name: String?
    /// When the model was added, as a Unix timestamp.
    public let created: Int?
    public let description: String?
    /// The maximum context window in tokens.
    public let contextLength: Int?
    public let architecture: Architecture?
    public let pricing: Pricing?
    public let topProvider: TopProvider?
    /// The request parameters this model supports, for example `tools` or `response_format`.
    public let supportedParameters: [String]?
    public let defaultParameters: JSONValue?
    public let perRequestLimits: JSONValue?
    /// When the model is scheduled for removal, if it is deprecated.
    public let expirationDate: String?

    enum CodingKeys: String, CodingKey {
        case id
        case canonicalSlug = "canonical_slug"
        case name
        case created
        case description
        case contextLength = "context_length"
        case architecture
        case pricing
        case topProvider = "top_provider"
        case supportedParameters = "supported_parameters"
        case defaultParameters = "default_parameters"
        case perRequestLimits = "per_request_limits"
        case expirationDate = "expiration_date"
    }

    /// The part of ``id`` before the slash, for example `openai`.
    public var author: String? {
        id.split(separator: "/", maxSplits: 1).first.map(String.init)
    }

    /// Whether the model lists `parameter` among its supported request parameters.
    public func supports(parameter: String) -> Bool {
        supportedParameters?.contains(parameter) ?? false
    }

    /// Whether the model accepts the given input modality, for example `image`.
    public func accepts(input modality: String) -> Bool {
        architecture?.inputModalities?.contains(modality) ?? false
    }

    /// Whether the model can produce the given output modality, for example `image`.
    public func produces(output modality: String) -> Bool {
        architecture?.outputModalities?.contains(modality) ?? false
    }
}

/// One page of the model catalogue.
public struct ModelList: Decodable, Sendable {
    public struct Links: Decodable, Sendable, Hashable {
        /// The URL of the next page, when pagination was requested and more models remain.
        public let next: String?
    }

    public let data: [Model]
    public let totalCount: Int?
    public let links: Links?

    enum CodingKeys: String, CodingKey {
        case data
        case totalCount = "total_count"
        case links
    }
}

/// Filters for `GET /models`. With no filters the API returns text-output models.
public struct ModelListQuery: Sendable, Hashable {
    /// Output modalities to include, for example `["text", "image"]`, or `["all"]`.
    public var outputModalities: [String]?
    /// Only models that support every one of these request parameters, for example `["tools"]`.
    public var supportedParameters: [String]?
    /// A sort order such as `newest`, `pricing-low-to-high` or `context-high-to-low`.
    public var sort: String?
    /// Pagination is opt-in: set ``limit`` (and ``offset``) to page through the catalogue.
    public var offset: Int?
    public var limit: Int?
    /// Any other query parameters, for filters the SDK does not model yet.
    public var additionalParameters: [String: String]

    public init(
        outputModalities: [String]? = nil,
        supportedParameters: [String]? = nil,
        sort: String? = nil,
        offset: Int? = nil,
        limit: Int? = nil,
        additionalParameters: [String: String] = [:]
    ) {
        self.outputModalities = outputModalities
        self.supportedParameters = supportedParameters
        self.sort = sort
        self.offset = offset
        self.limit = limit
        self.additionalParameters = additionalParameters
    }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let outputModalities, !outputModalities.isEmpty {
            items.append(URLQueryItem(name: "output_modalities", value: outputModalities.joined(separator: ",")))
        }
        if let supportedParameters, !supportedParameters.isEmpty {
            items.append(URLQueryItem(name: "supported_parameters", value: supportedParameters.joined(separator: ",")))
        }
        if let sort {
            items.append(URLQueryItem(name: "sort", value: sort))
        }
        if let offset {
            items.append(URLQueryItem(name: "offset", value: String(offset)))
        }
        if let limit {
            items.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        for name in additionalParameters.keys.sorted() {
            items.append(URLQueryItem(name: name, value: additionalParameters[name]))
        }
        return items
    }
}
