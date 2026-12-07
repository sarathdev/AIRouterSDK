import Foundation
import XCTest
@testable import AIRouterSDK

/// Offline tests for the deprecated `AIRouterClient` shim. No real API key is used and no
/// request leaves the process.
@available(*, deprecated)
final class AIRouterSDKTests: XCTestCase {
    private static let completionJSON = Data("""
    {
      "id": "gen-123",
      "object": "chat.completion",
      "created": 1738700000,
      "model": "deepseek/deepseek-chat",
      "choices": [
        {
          "index": 0,
          "finish_reason": "stop",
          "native_finish_reason": "stop",
          "message": { "role": "assistant", "content": "Hello there." }
        }
      ],
      "usage": { "prompt_tokens": 5, "completion_tokens": 3, "total_tokens": 8 }
    }
    """.utf8)

    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    private func makeClient() -> AIRouterClient {
        AIRouterClient(
            apiKey: "test-key",
            networkManager: NetworkManager(session: StubURLProtocol.makeSession())
        )
    }

    // MARK: - Decoding

    func testProviderDecodesChatCompletion() throws {
        let response = try DeepSeekProvider().processResponse(Self.completionJSON)

        XCTAssertEqual(response.content, "Hello there.")
        XCTAssertEqual(response.model, "deepseek/deepseek-chat")
        XCTAssertEqual(response.usage.promptTokens, 5)
        XCTAssertEqual(response.usage.completionTokens, 3)
        XCTAssertEqual(response.usage.totalTokens, 8)
    }

    func testProviderRejectsMalformedBody() {
        XCTAssertThrowsError(try DeepSeekProvider().processResponse(Data("not json".utf8)))
    }

    // MARK: - Requests

    func testSendPromptBuildsRequestAndDecodesResponse() async throws {
        let body = Self.completionJSON
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertNil(request.value(forHTTPHeaderField: "HTTP-Referer"))
            return (StubURLProtocol.response(for: request, status: 200), body)
        }

        let response = try await makeClient().sendPrompt("Hello")

        XCTAssertEqual(response.content, "Hello there.")
        XCTAssertEqual(response.usage.totalTokens, 8)
    }

    // MARK: - Status mapping

    func testUnauthorizedMapsToInvalidAPIKey() async {
        StubURLProtocol.handler = { request in
            (StubURLProtocol.response(for: request, status: 401), Data())
        }

        do {
            _ = try await makeClient().sendPrompt("Hello")
            XCTFail("Expected AIError.invalidAPIKey")
        } catch AIError.invalidAPIKey {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTooManyRequestsMapsToRateLimitExceeded() async {
        StubURLProtocol.handler = { request in
            (StubURLProtocol.response(for: request, status: 429), Data())
        }

        do {
            _ = try await makeClient().sendPrompt("Hello")
            XCTFail("Expected AIError.rateLimitExceeded")
        } catch AIError.rateLimitExceeded {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
