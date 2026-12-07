import Foundation

/// A message sent to the Chat Completions endpoint.
///
/// ```swift
/// let messages: [ChatMessage] = [
///     .system("You are a helpful assistant."),
///     .user("Explain Swift concurrency.")
/// ]
/// ```
public struct ChatMessage: Encodable, Sendable, Hashable {
    /// Who a message is from. New roles can be expressed with ``init(rawValue:)``.
    public struct Role: RawRepresentable, Codable, Sendable, Hashable {
        public var rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let system = Role(rawValue: "system")
        public static let user = Role(rawValue: "user")
        public static let assistant = Role(rawValue: "assistant")
        public static let tool = Role(rawValue: "tool")
    }

    public var role: Role
    public var content: ChatContent?
    /// An optional participant name.
    public var name: String?
    /// Tool calls requested by the model, when replaying an assistant message.
    public var toolCalls: [ToolCall]?
    /// The ``ToolCall/id`` this message answers. Required for ``Role/tool`` messages.
    public var toolCallID: String?

    public init(
        role: Role,
        content: ChatContent? = nil,
        name: String? = nil,
        toolCalls: [ToolCall]? = nil,
        toolCallID: String? = nil
    ) {
        self.role = role
        self.content = content
        self.name = name
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
    }

    /// Converts a message returned by the API into one that can be sent back, so a
    /// conversation can continue.
    public init(_ message: ChatCompletionMessage) {
        self.init(
            role: .assistant,
            content: message.content.map(ChatContent.text),
            toolCalls: message.toolCalls
        )
    }

    enum CodingKeys: String, CodingKey {
        case role
        case content
        case name
        case toolCalls = "tool_calls"
        case toolCallID = "tool_call_id"
    }
}

extension ChatMessage {
    public static func system(_ text: String) -> ChatMessage {
        ChatMessage(role: .system, content: .text(text))
    }

    public static func user(_ text: String) -> ChatMessage {
        ChatMessage(role: .user, content: .text(text))
    }

    /// A user message made of several parts, such as text plus images.
    public static func user(_ parts: [ChatContentPart]) -> ChatMessage {
        ChatMessage(role: .user, content: .parts(parts))
    }

    public static func assistant(_ text: String) -> ChatMessage {
        ChatMessage(role: .assistant, content: .text(text))
    }

    /// The result of running a tool the model asked for.
    public static func tool(_ content: String, toolCallID: String) -> ChatMessage {
        ChatMessage(role: .tool, content: .text(content), toolCallID: toolCallID)
    }
}

/// The content of a ``ChatMessage``: plain text or a list of parts.
public enum ChatContent: Encodable, Sendable, Hashable {
    case text(String)
    case parts([ChatContentPart])

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let text): try container.encode(text)
        case .parts(let parts): try container.encode(parts)
        }
    }
}

extension ChatContent: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self = .text(value)
    }
}

/// One part of a multi-part message.
///
/// Whether a model accepts images or other non-text parts depends on the model. Check the
/// model's input modalities before sending them.
public enum ChatContentPart: Encodable, Sendable, Hashable {
    case text(String)
    /// An image given as an `https` URL or a base64 `data:` URL.
    case imageURL(String, detail: String? = nil)
    /// Any other part, encoded exactly as given. Use this for part types the SDK does not
    /// model yet, for example `["type": "input_audio", "input_audio": [...]]`.
    case raw(JSONValue)

    /// An image part built from raw image bytes.
    public static func imageData(_ data: Data, mimeType: String, detail: String? = nil) -> ChatContentPart {
        .imageURL("data:\(mimeType);base64,\(data.base64EncodedString())", detail: detail)
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case text
        case imageURL = "image_url"
    }

    private enum ImageKeys: String, CodingKey {
        case url
        case detail
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .text(let text):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
        case .imageURL(let url, let detail):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("image_url", forKey: .type)
            var image = container.nestedContainer(keyedBy: ImageKeys.self, forKey: .imageURL)
            try image.encode(url, forKey: .url)
            try image.encodeIfPresent(detail, forKey: .detail)
        case .raw(let value):
            try value.encode(to: encoder)
        }
    }
}
