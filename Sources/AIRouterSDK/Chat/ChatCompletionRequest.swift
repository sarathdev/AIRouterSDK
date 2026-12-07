import Foundation

/// The body of `POST /chat/completions`.
///
/// Only the properties you set are sent. Which sampling parameters take effect depends on
/// the model and provider; OpenRouter ignores parameters a model does not support.
///
/// ```swift
/// var request = ChatCompletionRequest(model: "openai/gpt-4o", messages: [.user("Hello")])
/// request.temperature = 0.2
/// request.maxCompletionTokens = 500
/// ```
public struct ChatCompletionRequest: Encodable, Sendable {
    /// The model slug, for example `openai/gpt-4o`. Discover slugs on openrouter.ai/models.
    public var model: String
    public var messages: [ChatMessage]

    /// Fallback models, tried in order if ``model`` fails. This switches *model*; it is
    /// separate from provider routing, which chooses who serves a given model.
    public var models: [String]?

    public var temperature: Double?
    public var topP: Double?
    public var topK: Int?
    public var topA: Double?
    public var minP: Double?
    /// The preferred output token limit.
    public var maxCompletionTokens: Int?
    /// The older output token limit. Prefer ``maxCompletionTokens``.
    public var maxTokens: Int?
    public var stop: [String]?
    public var frequencyPenalty: Double?
    public var presencePenalty: Double?
    public var repetitionPenalty: Double?
    public var seed: Int?
    public var logprobs: Bool?
    public var topLogprobs: Int?

    public var responseFormat: ResponseFormat?
    public var tools: [ToolDefinition]?
    public var toolChoice: ToolChoice?
    public var parallelToolCalls: Bool?

    /// Which providers may serve the request, and in what order.
    public var provider: ProviderPreferences?
    /// Keeps follow-up requests on the same provider (sticky routing).
    public var sessionID: String?
    /// A stable identifier for your end user.
    public var user: String?

    /// Extra top-level body fields, for parameters the SDK does not model yet, such as
    /// `reasoning` or `plugins`. A typed property wins if both set the same key.
    ///
    /// ```swift
    /// request.extraBody = ["reasoning": ["effort": "high"]]
    /// ```
    public var extraBody: [String: JSONValue]

    /// Set by ``ChatCompletionsAPI/stream(_:)``; not part of the public surface.
    var stream: Bool?

    public init(model: String, messages: [ChatMessage], extraBody: [String: JSONValue] = [:]) {
        self.model = model
        self.messages = messages
        self.extraBody = extraBody
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        var written = Set<String>()

        func put<Value: Encodable>(_ key: String, _ value: Value?) throws {
            guard let value else { return }
            try container.encode(value, forKey: DynamicCodingKey(key))
            written.insert(key)
        }

        try put("model", model)
        try put("messages", messages)
        try put("models", models)
        try put("temperature", temperature)
        try put("top_p", topP)
        try put("top_k", topK)
        try put("top_a", topA)
        try put("min_p", minP)
        try put("max_completion_tokens", maxCompletionTokens)
        try put("max_tokens", maxTokens)
        try put("stop", stop)
        try put("frequency_penalty", frequencyPenalty)
        try put("presence_penalty", presencePenalty)
        try put("repetition_penalty", repetitionPenalty)
        try put("seed", seed)
        try put("logprobs", logprobs)
        try put("top_logprobs", topLogprobs)
        try put("response_format", responseFormat)
        try put("tools", tools)
        try put("tool_choice", toolChoice)
        try put("parallel_tool_calls", parallelToolCalls)
        try put("provider", provider)
        try put("session_id", sessionID)
        try put("user", user)
        try put("stream", stream)

        for (key, value) in extraBody where !written.contains(key) {
            try container.encode(value, forKey: DynamicCodingKey(key))
        }
    }
}

/// A coding key whose name is decided at run time.
struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }

    init(_ stringValue: String) {
        self.stringValue = stringValue
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        return nil
    }
}
