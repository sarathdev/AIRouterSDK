import Foundation
import XCTest
@testable import AIRouterSDK

final class ChatCompletionsTests: XCTestCase {
    private static let textResponse = Data("""
    {
      "id": "gen-123",
      "object": "chat.completion",
      "created": 1765000000,
      "model": "openai/gpt-4o",
      "provider": "OpenAI",
      "system_fingerprint": "fp_1",
      "a_field_added_later": { "anything": [1, 2, 3] },
      "choices": [
        {
          "index": 0,
          "finish_reason": "stop",
          "native_finish_reason": "end_turn",
          "message": { "role": "assistant", "content": "Hello there.", "refusal": null }
        },
        {
          "index": 1,
          "finish_reason": "a_new_reason",
          "native_finish_reason": null,
          "message": { "role": "assistant", "content": "Hi." }
        }
      ],
      "usage": {
        "prompt_tokens": 5,
        "completion_tokens": 3,
        "total_tokens": 8,
        "cost": 0.00025,
        "is_byok": false,
        "prompt_tokens_details": { "cached_tokens": 2 },
        "completion_tokens_details": { "reasoning_tokens": 1 }
      }
    }
    """.utf8)

    private static let toolCallResponse = Data("""
    {
      "id": "gen-456",
      "model": "openai/gpt-4o",
      "choices": [
        {
          "finish_reason": "tool_calls",
          "message": {
            "role": "assistant",
            "content": null,
            "tool_calls": [
              {
                "id": "call_1",
                "type": "function",
                "function": { "name": "get_weather", "arguments": "{\\"city\\":\\"Doha\\"}" }
              }
            ]
          }
        }
      ]
    }
    """.utf8)

    private func decode(_ data: Data) throws -> ChatCompletionResponse {
        try JSONCoding.makeDecoder().decode(ChatCompletionResponse.self, from: data)
    }

    // MARK: - Decoding

    func testDecodesTextResponseAndIgnoresUnknownFields() throws {
        let response = try decode(Self.textResponse)

        XCTAssertEqual(response.id, "gen-123")
        XCTAssertEqual(response.model, "openai/gpt-4o")
        XCTAssertEqual(response.created, 1_765_000_000)
        XCTAssertEqual(response.systemFingerprint, "fp_1")
        XCTAssertEqual(response.firstContent, "Hello there.")
        XCTAssertEqual(response.choices.count, 2)
        XCTAssertEqual(response.choices[0].finishReason, .stop)
        XCTAssertEqual(response.choices[0].nativeFinishReason, "end_turn")
        XCTAssertEqual(response.choices[1].finishReason?.rawValue, "a_new_reason")
        XCTAssertNil(response.choices[1].nativeFinishReason)
        XCTAssertEqual(response.choices[1].message.content, "Hi.")
    }

    func testDecodesUsageDetails() throws {
        let usage = try XCTUnwrap(decode(Self.textResponse).usage)

        XCTAssertEqual(usage.promptTokens, 5)
        XCTAssertEqual(usage.completionTokens, 3)
        XCTAssertEqual(usage.totalTokens, 8)
        XCTAssertEqual(usage.cost, 0.00025)
        XCTAssertEqual(usage.isBYOK, false)
        XCTAssertEqual(usage.promptTokensDetails?.cachedTokens, 2)
        XCTAssertEqual(usage.completionTokensDetails?.reasoningTokens, 1)
    }

    func testDecodesToolCallsWithNullContentAndNoUsage() throws {
        let response = try decode(Self.toolCallResponse)
        let message = try XCTUnwrap(response.choices.first?.message)
        let call = try XCTUnwrap(message.toolCalls?.first)

        XCTAssertNil(response.usage)
        XCTAssertNil(response.firstContent)
        XCTAssertEqual(response.choices.first?.finishReason, .toolCalls)
        XCTAssertEqual(call.id, "call_1")
        XCTAssertEqual(call.function.name, "get_weather")
        XCTAssertEqual(try call.decodedArguments()["city"]?.stringValue, "Doha")

        let replay = ChatMessage(message)
        XCTAssertEqual(replay.role, .assistant)
        XCTAssertNil(replay.content)
        XCTAssertEqual(replay.toolCalls, [call])
    }

    // MARK: - Endpoint

    func testCreateSendsPostToChatCompletions() async throws {
        let transport = MockTransport(body: Self.textResponse)
        let client = OpenRouterClient(apiKey: "test-key", transport: transport)

        let response = try await client.chat.completions.create(
            model: "openai/gpt-4o",
            messages: [.system("You are a helpful assistant."), .user("Explain Swift concurrency.")]
        )

        XCTAssertEqual(response.firstContent, "Hello there.")

        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

        let body = try JSONCoding.makeDecoder().decode(JSONValue.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body["model"]?.stringValue, "openai/gpt-4o")
        XCTAssertEqual(body["messages"]?.arrayValue?.count, 2)
        XCTAssertNil(body["temperature"])
        XCTAssertNil(body["max_tokens"])
    }

    func testCreateThrowsForErrorInsideHTTP200() async {
        let body = Data(#"{"error":{"code":502,"message":"Provider returned error"}}"#.utf8)
        let client = OpenRouterClient(apiKey: "test-key", transport: MockTransport(status: 200, body: body))

        do {
            _ = try await client.chat.completions.create(model: "openai/gpt-4o", messages: [.user("Hi")])
            XCTFail("Expected an error")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .providerFailure)
            XCTAssertEqual(error.message, "Provider returned error")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testCreateThrowsAuthenticationErrorFor401() async {
        let body = Data(#"{"error":{"code":401,"message":"No auth credentials found"}}"#.utf8)
        let client = OpenRouterClient(apiKey: "bad-key", transport: MockTransport(status: 401, body: body))

        do {
            _ = try await client.chat.completions.create(model: "openai/gpt-4o", messages: [.user("Hi")])
            XCTFail("Expected an error")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .authentication)
            XCTAssertFalse(String(describing: error).contains("bad-key"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
