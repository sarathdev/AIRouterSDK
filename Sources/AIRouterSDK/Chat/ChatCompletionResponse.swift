import Foundation

/// The response to `POST /chat/completions`.
///
/// Fields the SDK does not know about are ignored, so new API fields do not break decoding.
public struct ChatCompletionResponse: Decodable, Sendable {
    public struct Choice: Decodable, Sendable {
        public let index: Int?
        public let message: ChatCompletionMessage
        /// OpenRouter's normalized finish reason.
        public let finishReason: FinishReason?
        /// The provider's own finish reason, unmodified.
        public let nativeFinishReason: String?

        enum CodingKeys: String, CodingKey {
            case index
            case message
            case finishReason = "finish_reason"
            case nativeFinishReason = "native_finish_reason"
        }
    }

    public let id: String
    /// The model that produced the response. With fallbacks or routers this can differ
    /// from the model you asked for.
    public let model: String
    public let created: Int?
    public let choices: [Choice]
    public let usage: Usage?
    public let systemFingerprint: String?

    enum CodingKeys: String, CodingKey {
        case id
        case model
        case created
        case choices
        case usage
        case systemFingerprint = "system_fingerprint"
    }

    /// The text of the first choice, if it has any.
    ///
    /// This is `nil` when the model answered with tool calls only, and can be empty when a
    /// reasoning model spent its whole token budget before producing output.
    public var firstContent: String? {
        choices.first?.message.content
    }
}

/// A message produced by the model.
public struct ChatCompletionMessage: Decodable, Sendable, Hashable {
    public let role: String?
    /// The text content. `nil` when the model only requested tool calls.
    public let content: String?
    /// Set when the model declined to answer.
    public let refusal: String?
    /// Reasoning text, for models and providers that return it.
    public let reasoning: String?
    public let toolCalls: [ToolCall]?

    enum CodingKeys: String, CodingKey {
        case role
        case content
        case refusal
        case reasoning
        case toolCalls = "tool_calls"
    }
}

/// Why generation stopped. Unknown values from the API are preserved in ``rawValue``.
public struct FinishReason: RawRepresentable, Codable, Sendable, Hashable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let stop = FinishReason(rawValue: "stop")
    public static let length = FinishReason(rawValue: "length")
    public static let toolCalls = FinishReason(rawValue: "tool_calls")
    public static let contentFilter = FinishReason(rawValue: "content_filter")
    public static let error = FinishReason(rawValue: "error")
}

/// Token counts and cost for a request. Counts use the model's native tokenizer.
public struct Usage: Decodable, Sendable, Hashable {
    public struct PromptTokensDetails: Decodable, Sendable, Hashable {
        public let cachedTokens: Int?
        public let cacheWriteTokens: Int?
        public let audioTokens: Int?

        enum CodingKeys: String, CodingKey {
            case cachedTokens = "cached_tokens"
            case cacheWriteTokens = "cache_write_tokens"
            case audioTokens = "audio_tokens"
        }
    }

    public struct CompletionTokensDetails: Decodable, Sendable, Hashable {
        public let reasoningTokens: Int?
        public let audioTokens: Int?
        public let imageTokens: Int?

        enum CodingKeys: String, CodingKey {
            case reasoningTokens = "reasoning_tokens"
            case audioTokens = "audio_tokens"
            case imageTokens = "image_tokens"
        }
    }

    public let promptTokens: Int?
    public let completionTokens: Int?
    public let totalTokens: Int?
    /// The cost of the request in credits.
    public let cost: Double?
    /// Whether the request was served with your own provider key.
    public let isBYOK: Bool?
    public let promptTokensDetails: PromptTokensDetails?
    public let completionTokensDetails: CompletionTokensDetails?

    enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
        case cost
        case isBYOK = "is_byok"
        case promptTokensDetails = "prompt_tokens_details"
        case completionTokensDetails = "completion_tokens_details"
    }
}
