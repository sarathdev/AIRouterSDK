import Foundation

/// One increment of a streamed chat completion.
///
/// The last chunk before the stream ends carries ``usage``. It repeats the finish reason
/// with an empty delta, so treat it as accounting, not as a second end of the response.
public struct ChatCompletionChunk: Decodable, Sendable {
    public struct Choice: Decodable, Sendable {
        public let index: Int?
        public let delta: Delta
        public let finishReason: FinishReason?
        public let nativeFinishReason: String?

        enum CodingKeys: String, CodingKey {
            case index
            case delta
            case finishReason = "finish_reason"
            case nativeFinishReason = "native_finish_reason"
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.index = try container.decodeIfPresent(Int.self, forKey: .index)
            self.delta = try container.decodeIfPresent(Delta.self, forKey: .delta) ?? Delta()
            self.finishReason = try container.decodeIfPresent(FinishReason.self, forKey: .finishReason)
            self.nativeFinishReason = try container.decodeIfPresent(String.self, forKey: .nativeFinishReason)
        }
    }

    /// The new text, reasoning or tool-call fragments in this chunk.
    public struct Delta: Decodable, Sendable, Hashable {
        public let role: String?
        public let content: String?
        public let refusal: String?
        /// Reasoning text, for models and providers that stream it.
        public let reasoning: String?
        public let toolCalls: [ToolCallDelta]?

        enum CodingKeys: String, CodingKey {
            case role
            case content
            case refusal
            case reasoning
            case toolCalls = "tool_calls"
        }

        init(
            role: String? = nil,
            content: String? = nil,
            refusal: String? = nil,
            reasoning: String? = nil,
            toolCalls: [ToolCallDelta]? = nil
        ) {
            self.role = role
            self.content = content
            self.refusal = refusal
            self.reasoning = reasoning
            self.toolCalls = toolCalls
        }
    }

    /// A fragment of a tool call. The id and name arrive first; the arguments arrive as
    /// pieces of a JSON string that must be joined in order.
    public struct ToolCallDelta: Decodable, Sendable, Hashable {
        public struct Function: Decodable, Sendable, Hashable {
            public let name: String?
            public let arguments: String?
        }

        /// Which tool call this fragment belongs to.
        public let index: Int?
        public let id: String?
        public let type: String?
        public let function: Function?
    }

    public let id: String?
    public let model: String?
    public let created: Int?
    public let choices: [Choice]
    public let usage: Usage?

    enum CodingKeys: String, CodingKey {
        case id
        case model
        case created
        case choices
        case usage
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id)
        self.model = try container.decodeIfPresent(String.self, forKey: .model)
        self.created = try container.decodeIfPresent(Int.self, forKey: .created)
        self.choices = try container.decodeIfPresent([Choice].self, forKey: .choices) ?? []
        self.usage = try container.decodeIfPresent(Usage.self, forKey: .usage)
    }

    /// The new text for the first choice, if this chunk has any.
    public var firstContent: String? {
        choices.first?.delta.content
    }
}

/// Assembles streamed chunks into a complete message.
///
/// Tracks the first choice only. Tool calls are assembled but never executed.
///
/// ```swift
/// var accumulator = ChatCompletionAccumulator()
/// for try await chunk in client.chat.completions.stream(request) {
///     accumulator.add(chunk)
/// }
/// print(accumulator.content, accumulator.toolCalls)
/// ```
public struct ChatCompletionAccumulator: Sendable {
    private struct PartialToolCall: Sendable {
        var id: String?
        var type: String?
        var name = ""
        var arguments = ""
    }

    public private(set) var id: String?
    public private(set) var model: String?
    public private(set) var content = ""
    public private(set) var reasoning = ""
    public private(set) var finishReason: FinishReason?
    public private(set) var nativeFinishReason: String?
    public private(set) var usage: Usage?
    private var partialToolCalls: [Int: PartialToolCall] = [:]

    public init() {}

    public mutating func add(_ chunk: ChatCompletionChunk) {
        id = id ?? chunk.id
        model = chunk.model ?? model
        usage = chunk.usage ?? usage

        guard let choice = chunk.choices.first(where: { ($0.index ?? 0) == 0 }) else { return }

        content += choice.delta.content ?? ""
        reasoning += choice.delta.reasoning ?? ""
        finishReason = choice.finishReason ?? finishReason
        nativeFinishReason = choice.nativeFinishReason ?? nativeFinishReason

        for (position, fragment) in (choice.delta.toolCalls ?? []).enumerated() {
            let index = fragment.index ?? position
            var partial = partialToolCalls[index] ?? PartialToolCall()
            partial.id = fragment.id ?? partial.id
            partial.type = fragment.type ?? partial.type
            partial.name += fragment.function?.name ?? ""
            partial.arguments += fragment.function?.arguments ?? ""
            partialToolCalls[index] = partial
        }
    }

    /// The tool calls assembled so far, in the order the model listed them.
    public var toolCalls: [ToolCall] {
        partialToolCalls.keys.sorted().compactMap { index in
            guard let partial = partialToolCalls[index], let id = partial.id else { return nil }
            return ToolCall(
                id: id,
                type: partial.type ?? "function",
                function: ToolCall.Function(name: partial.name, arguments: partial.arguments)
            )
        }
    }
}
