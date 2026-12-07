import Foundation

/// A function the model may ask your app to call.
///
/// The SDK never runs tools. It reports the model's ``ToolCall``s and you decide whether
/// and how to execute them.
public struct ToolDefinition: Encodable, Sendable, Hashable {
    public struct Function: Encodable, Sendable, Hashable {
        public var name: String
        public var description: String?
        /// A JSON Schema object describing the function's arguments.
        public var parameters: JSONValue?
        /// Asks for arguments that conform exactly to ``parameters``. Support varies by provider.
        public var strict: Bool?

        public init(name: String, description: String? = nil, parameters: JSONValue? = nil, strict: Bool? = nil) {
            self.name = name
            self.description = description
            self.parameters = parameters
            self.strict = strict
        }
    }

    public var type: String
    public var function: Function

    public init(function: Function) {
        self.type = "function"
        self.function = function
    }

    public static func function(
        name: String,
        description: String? = nil,
        parameters: JSONValue? = nil,
        strict: Bool? = nil
    ) -> ToolDefinition {
        ToolDefinition(function: Function(name: name, description: description, parameters: parameters, strict: strict))
    }
}

/// How the model may use the supplied tools.
public enum ToolChoice: Encodable, Sendable, Hashable {
    /// The model must not call a tool. Encoded as `"none"`.
    ///
    /// Named `disabled` because `.none` on an optional `ToolChoice` would mean `nil`.
    case disabled
    /// The model decides whether to call a tool.
    case auto
    /// The model must call at least one tool.
    case required
    /// The model must call the named function.
    case function(String)

    private enum CodingKeys: String, CodingKey {
        case type
        case function
    }

    private enum FunctionKeys: String, CodingKey {
        case name
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .disabled:
            var container = encoder.singleValueContainer()
            try container.encode("none")
        case .auto:
            var container = encoder.singleValueContainer()
            try container.encode("auto")
        case .required:
            var container = encoder.singleValueContainer()
            try container.encode("required")
        case .function(let name):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("function", forKey: .type)
            var function = container.nestedContainer(keyedBy: FunctionKeys.self, forKey: .function)
            try function.encode(name, forKey: .name)
        }
    }
}

/// A tool call requested by the model.
public struct ToolCall: Codable, Sendable, Hashable {
    public struct Function: Codable, Sendable, Hashable {
        public var name: String
        /// The arguments as a JSON-encoded string, exactly as the model produced them.
        /// Models can produce invalid JSON, so validate before use.
        public var arguments: String

        public init(name: String, arguments: String) {
            self.name = name
            self.arguments = arguments
        }
    }

    /// Identifies this call. Send it back as ``ChatMessage/toolCallID`` with the result.
    public var id: String
    public var type: String
    public var function: Function

    public init(id: String, type: String = "function", function: Function) {
        self.id = id
        self.type = type
        self.function = function
    }

    enum CodingKeys: String, CodingKey {
        case id
        case type
        case function
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.type = try container.decodeIfPresent(String.self, forKey: .type) ?? "function"
        self.function = try container.decode(Function.self, forKey: .function)
    }

    /// Parses ``Function/arguments`` as JSON.
    public func decodedArguments() throws -> JSONValue {
        try JSONCoding.makeDecoder().decode(JSONValue.self, from: Data(function.arguments.utf8))
    }
}

/// The output format the model should produce.
///
/// Structured output support is decided per provider, not per model.
public enum ResponseFormat: Encodable, Sendable, Hashable {
    case text
    /// Any valid JSON object.
    case jsonObject
    /// JSON that follows `schema`, a JSON Schema document.
    case jsonSchema(name: String, schema: JSONValue, strict: Bool? = nil)

    private enum CodingKeys: String, CodingKey {
        case type
        case jsonSchema = "json_schema"
    }

    private enum SchemaKeys: String, CodingKey {
        case name
        case strict
        case schema
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text:
            try container.encode("text", forKey: .type)
        case .jsonObject:
            try container.encode("json_object", forKey: .type)
        case .jsonSchema(let name, let schema, let strict):
            try container.encode("json_schema", forKey: .type)
            var nested = container.nestedContainer(keyedBy: SchemaKeys.self, forKey: .jsonSchema)
            try nested.encode(name, forKey: .name)
            try nested.encodeIfPresent(strict, forKey: .strict)
            try nested.encode(schema, forKey: .schema)
        }
    }
}
