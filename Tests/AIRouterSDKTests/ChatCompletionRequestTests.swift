import Foundation
import XCTest
@testable import AIRouterSDK

final class ChatCompletionRequestTests: XCTestCase {
    /// Encodes a value with the SDK encoder and reads it back as generic JSON.
    private func json(_ value: some Encodable) throws -> JSONValue {
        let data = try JSONCoding.makeEncoder().encode(value)
        return try JSONCoding.makeDecoder().decode(JSONValue.self, from: data)
    }

    func testMinimalRequestEncodesOnlyModelAndMessages() throws {
        let request = ChatCompletionRequest(
            model: "openai/gpt-4o",
            messages: [.system("Be brief."), .user("Hi")]
        )
        let expected: JSONValue = [
            "model": "openai/gpt-4o",
            "messages": [
                ["role": "system", "content": "Be brief."],
                ["role": "user", "content": "Hi"]
            ]
        ]

        XCTAssertEqual(try json(request), expected)
    }

    func testTypedParametersUseAPIKeyNames() throws {
        var request = ChatCompletionRequest(model: "openai/gpt-4o", messages: [.user("Hi")])
        request.models = ["anthropic/claude-sonnet-4"]
        request.temperature = 0.5
        request.topP = 0.25
        request.topK = 40
        request.topA = 0.75
        request.minP = 0.125
        request.maxCompletionTokens = 256
        request.maxTokens = 128
        request.stop = ["END"]
        request.frequencyPenalty = 0.5
        request.presencePenalty = -0.5
        request.repetitionPenalty = 1.5
        request.seed = 7
        request.logprobs = true
        request.topLogprobs = 3
        request.parallelToolCalls = false
        request.sessionID = "session-1"
        request.user = "user-1"

        let body = try json(request)

        XCTAssertEqual(body["models"], ["anthropic/claude-sonnet-4"])
        XCTAssertEqual(body["temperature"]?.doubleValue, 0.5)
        XCTAssertEqual(body["top_p"]?.doubleValue, 0.25)
        XCTAssertEqual(body["top_k"]?.intValue, 40)
        XCTAssertEqual(body["top_a"]?.doubleValue, 0.75)
        XCTAssertEqual(body["min_p"]?.doubleValue, 0.125)
        XCTAssertEqual(body["max_completion_tokens"]?.intValue, 256)
        XCTAssertEqual(body["max_tokens"]?.intValue, 128)
        XCTAssertEqual(body["stop"], ["END"])
        XCTAssertEqual(body["frequency_penalty"]?.doubleValue, 0.5)
        XCTAssertEqual(body["presence_penalty"]?.doubleValue, -0.5)
        XCTAssertEqual(body["repetition_penalty"]?.doubleValue, 1.5)
        XCTAssertEqual(body["seed"]?.intValue, 7)
        XCTAssertEqual(body["logprobs"]?.boolValue, true)
        XCTAssertEqual(body["top_logprobs"]?.intValue, 3)
        XCTAssertEqual(body["parallel_tool_calls"]?.boolValue, false)
        XCTAssertEqual(body["session_id"]?.stringValue, "session-1")
        XCTAssertEqual(body["user"]?.stringValue, "user-1")
    }

    func testExtraBodyIsMergedAndTypedPropertiesWin() throws {
        var request = ChatCompletionRequest(
            model: "openai/gpt-4o",
            messages: [.user("Hi")],
            extraBody: [
                "provider": ["sort": "price", "allow_fallbacks": false],
                "temperature": 0.9
            ]
        )
        request.temperature = 0.5

        let body = try json(request)

        XCTAssertEqual(body["provider"]?["sort"]?.stringValue, "price")
        XCTAssertEqual(body["provider"]?["allow_fallbacks"]?.boolValue, false)
        XCTAssertEqual(body["temperature"]?.doubleValue, 0.5)
    }

    func testToolDefinitionEncoding() throws {
        let tool = ToolDefinition.function(
            name: "get_weather",
            description: "Returns the weather for a city.",
            parameters: [
                "type": "object",
                "properties": ["city": ["type": "string"]],
                "required": ["city"]
            ]
        )
        let expected: JSONValue = [
            "type": "function",
            "function": [
                "name": "get_weather",
                "description": "Returns the weather for a city.",
                "parameters": [
                    "type": "object",
                    "properties": ["city": ["type": "string"]],
                    "required": ["city"]
                ]
            ]
        ]

        XCTAssertEqual(try json(tool), expected)
    }

    func testToolChoiceEncoding() throws {
        XCTAssertEqual(try json(ToolChoice.auto), "auto")
        XCTAssertEqual(try json(ToolChoice.required), "required")
        XCTAssertEqual(try json(ToolChoice.disabled), "none")

        let named: JSONValue = ["type": "function", "function": ["name": "get_weather"]]
        XCTAssertEqual(try json(ToolChoice.function("get_weather")), named)
    }

    func testResponseFormatEncoding() throws {
        let object: JSONValue = ["type": "json_object"]
        XCTAssertEqual(try json(ResponseFormat.jsonObject), object)

        let schema: JSONValue = [
            "type": "json_schema",
            "json_schema": [
                "name": "answer",
                "strict": true,
                "schema": ["type": "object"]
            ]
        ]
        XCTAssertEqual(
            try json(ResponseFormat.jsonSchema(name: "answer", schema: ["type": "object"], strict: true)),
            schema
        )
    }

    func testContentPartsEncoding() throws {
        let message = ChatMessage.user([
            .text("What is in this image?"),
            .imageURL("https://example.com/cat.png", detail: "low"),
            .imageData(Data([0x01, 0x02]), mimeType: "image/png"),
            .raw(["type": "custom_part"])
        ])
        let parts = try json(message)["content"]?.arrayValue ?? []

        XCTAssertEqual(parts.count, 4)
        let text: JSONValue = ["type": "text", "text": "What is in this image?"]
        XCTAssertEqual(parts.first, text)
        XCTAssertEqual(parts[1]["type"]?.stringValue, "image_url")
        XCTAssertEqual(parts[1]["image_url"]?["url"]?.stringValue, "https://example.com/cat.png")
        XCTAssertEqual(parts[1]["image_url"]?["detail"]?.stringValue, "low")
        XCTAssertEqual(parts[2]["image_url"]?["url"]?.stringValue, "data:image/png;base64,AQI=")
        XCTAssertNil(parts[2]["image_url"]?["detail"])
        XCTAssertEqual(parts[3]["type"]?.stringValue, "custom_part")
    }

    func testToolConversationMessagesEncoding() throws {
        let call = ToolCall(id: "call_1", function: .init(name: "get_weather", arguments: #"{"city":"Doha"}"#))
        let assistant = try json(ChatMessage(role: .assistant, toolCalls: [call]))
        let result = try json(ChatMessage.tool(#"{"temp_c":31}"#, toolCallID: "call_1"))

        XCTAssertNil(assistant["content"])
        XCTAssertEqual(assistant["tool_calls"]?.arrayValue?.first?["id"]?.stringValue, "call_1")
        XCTAssertEqual(assistant["tool_calls"]?.arrayValue?.first?["type"]?.stringValue, "function")
        XCTAssertEqual(
            assistant["tool_calls"]?.arrayValue?.first?["function"]?["arguments"]?.stringValue,
            #"{"city":"Doha"}"#
        )
        XCTAssertEqual(result["role"]?.stringValue, "tool")
        XCTAssertEqual(result["tool_call_id"]?.stringValue, "call_1")
        XCTAssertEqual(result["content"]?.stringValue, #"{"temp_c":31}"#)
    }
}
