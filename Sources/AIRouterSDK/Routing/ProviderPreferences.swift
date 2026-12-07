import Foundation

/// Controls which providers may serve a request and in what order.
///
/// Provider routing decides *who serves a model*. It is separate from model fallbacks
/// (``ChatCompletionRequest/models``), which switch to a *different model*.
///
/// ```swift
/// request.provider = ProviderPreferences(
///     order: ["openai", "azure"],
///     allowFallbacks: false,
///     dataCollection: .deny
/// )
/// ```
public struct ProviderPreferences: Encodable, Sendable, Hashable {
    /// Whether providers that may store or train on your data are allowed.
    public struct DataCollection: RawRepresentable, Codable, Sendable, Hashable {
        public var rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let allow = DataCollection(rawValue: "allow")
        public static let deny = DataCollection(rawValue: "deny")
    }

    /// How to rank eligible providers. Setting a sort bypasses OpenRouter's default routing.
    public struct Sort: Encodable, Sendable, Hashable {
        public struct Criterion: RawRepresentable, Codable, Sendable, Hashable {
            public var rawValue: String

            public init(rawValue: String) {
                self.rawValue = rawValue
            }

            public static let price = Criterion(rawValue: "price")
            public static let throughput = Criterion(rawValue: "throughput")
            public static let latency = Criterion(rawValue: "latency")
        }

        /// How endpoints are grouped before sorting when several models are listed.
        public struct Partition: RawRepresentable, Codable, Sendable, Hashable {
            public var rawValue: String

            public init(rawValue: String) {
                self.rawValue = rawValue
            }

            /// Try the primary model's endpoints first. This is the API default.
            public static let model = Partition(rawValue: "model")
            /// Sort across every model in ``ChatCompletionRequest/models`` together.
            /// Sent as `"none"`; not named `none` because that would read as `nil` on an
            /// optional.
            public static let acrossModels = Partition(rawValue: "none")
        }

        public var by: Criterion
        public var partition: Partition?

        public init(by: Criterion, partition: Partition? = nil) {
            self.by = by
            self.partition = partition
        }

        public static let price = Sort(by: .price)
        public static let throughput = Sort(by: .throughput)
        public static let latency = Sort(by: .latency)

        private enum CodingKeys: String, CodingKey {
            case by
            case partition
        }

        public func encode(to encoder: any Encoder) throws {
            guard let partition else {
                // The short form: a bare string.
                var container = encoder.singleValueContainer()
                try container.encode(by)
                return
            }
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(by, forKey: .by)
            try container.encode(partition, forKey: .partition)
        }
    }

    /// A price ceiling in US dollars. Requests fail if no provider is at or under it.
    public struct MaxPrice: Encodable, Sendable, Hashable {
        /// Per million prompt tokens.
        public var prompt: Double?
        /// Per million completion tokens.
        public var completion: Double?
        public var request: Double?
        public var image: Double?

        public init(prompt: Double? = nil, completion: Double? = nil, request: Double? = nil, image: Double? = nil) {
            self.prompt = prompt
            self.completion = completion
            self.request = request
            self.image = image
        }
    }

    /// A throughput or latency preference. These reorder providers; they never block a request.
    public enum PerformanceThreshold: Encodable, Sendable, Hashable {
        /// A single cutoff, applied to the median (p50).
        case value(Double)
        /// Separate cutoffs per percentile.
        case percentiles(p50: Double? = nil, p75: Double? = nil, p90: Double? = nil, p99: Double? = nil)

        private enum CodingKeys: String, CodingKey {
            case p50, p75, p90, p99
        }

        public func encode(to encoder: any Encoder) throws {
            switch self {
            case .value(let value):
                var container = encoder.singleValueContainer()
                try container.encode(value)
            case .percentiles(let p50, let p75, let p90, let p99):
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encodeIfPresent(p50, forKey: .p50)
                try container.encodeIfPresent(p75, forKey: .p75)
                try container.encodeIfPresent(p90, forKey: .p90)
                try container.encodeIfPresent(p99, forKey: .p99)
            }
        }
    }

    /// Provider slugs to try, in order.
    public var order: [String]?
    /// Whether other providers may be used when the preferred ones are unavailable.
    /// The API default is `true`.
    public var allowFallbacks: Bool?
    /// Only use providers that support every parameter in the request.
    public var requireParameters: Bool?
    public var dataCollection: DataCollection?
    /// Only use Zero Data Retention endpoints.
    public var zdr: Bool?
    /// Only use models whose authors allow text distillation.
    public var enforceDistillableText: Bool?
    /// The only provider slugs allowed for this request.
    public var only: [String]?
    /// Provider slugs to skip for this request.
    public var ignore: [String]?
    /// Quantization levels to allow, for example `fp8` or `bf16`.
    public var quantizations: [String]?
    public var sort: Sort?
    public var maxPrice: MaxPrice?
    /// Preferred minimum tokens per second.
    public var preferredMinThroughput: PerformanceThreshold?
    /// Preferred maximum latency in seconds.
    public var preferredMaxLatency: PerformanceThreshold?
    /// Any other provider options, for keys the SDK does not model yet. A typed property
    /// wins if both set the same key.
    public var additionalOptions: [String: JSONValue]

    public init(
        order: [String]? = nil,
        allowFallbacks: Bool? = nil,
        requireParameters: Bool? = nil,
        dataCollection: DataCollection? = nil,
        zdr: Bool? = nil,
        enforceDistillableText: Bool? = nil,
        only: [String]? = nil,
        ignore: [String]? = nil,
        quantizations: [String]? = nil,
        sort: Sort? = nil,
        maxPrice: MaxPrice? = nil,
        preferredMinThroughput: PerformanceThreshold? = nil,
        preferredMaxLatency: PerformanceThreshold? = nil,
        additionalOptions: [String: JSONValue] = [:]
    ) {
        self.order = order
        self.allowFallbacks = allowFallbacks
        self.requireParameters = requireParameters
        self.dataCollection = dataCollection
        self.zdr = zdr
        self.enforceDistillableText = enforceDistillableText
        self.only = only
        self.ignore = ignore
        self.quantizations = quantizations
        self.sort = sort
        self.maxPrice = maxPrice
        self.preferredMinThroughput = preferredMinThroughput
        self.preferredMaxLatency = preferredMaxLatency
        self.additionalOptions = additionalOptions
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        var written = Set<String>()

        func put<Value: Encodable>(_ key: String, _ value: Value?) throws {
            guard let value else { return }
            try container.encode(value, forKey: DynamicCodingKey(key))
            written.insert(key)
        }

        try put("order", order)
        try put("allow_fallbacks", allowFallbacks)
        try put("require_parameters", requireParameters)
        try put("data_collection", dataCollection)
        try put("zdr", zdr)
        try put("enforce_distillable_text", enforceDistillableText)
        try put("only", only)
        try put("ignore", ignore)
        try put("quantizations", quantizations)
        try put("sort", sort)
        try put("max_price", maxPrice)
        try put("preferred_min_throughput", preferredMinThroughput)
        try put("preferred_max_latency", preferredMaxLatency)

        for (key, value) in additionalOptions where !written.contains(key) {
            try container.encode(value, forKey: DynamicCodingKey(key))
        }
    }
}
