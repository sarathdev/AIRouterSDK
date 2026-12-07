import Foundation
import XCTest
@testable import AIRouterSDK

final class ChatStreamingTests: XCTestCase {
    private static let textStream = """
    : OPENROUTER PROCESSING

    data: {"id":"gen-1","model":"openai/gpt-4o","choices":[{"index":0,"delta":{"role":"assistant","content":"Hel"},"finish_reason":null}]}

    data: {"id":"gen-1","model":"openai/gpt-4o","choices":[{"index":0,"delta":{"content":"lo"},"finish_reason":null}]}

    data: {"id":"gen-1","model":"openai/gpt-4o","choices":[{"index":0,"delta":{"content":"!"},"finish_reason":"stop","native_finish_reason":"end_turn"}]}

    data: {"id":"gen-1","model":"openai/gpt-4o","choices":[{"index":0,"delta":{"content":""},"finish_reason":"stop","native_finish_reason":"end_turn"}],"usage":{"prompt_tokens":4,"completion_tokens":3,"total_tokens":7}}

    data: [DONE]

    data: {"id":"after-done","choices":[{"index":0,"delta":{"content":"ignored"}}]}


    """

    private static let toolCallStream = """
    data: {"id":"gen-2","choices":[{"index":0,"delta":{"role":"assistant","content":null,"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"get_weather","arguments":""}}]}}]}

    data: {"id":"gen-2","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\\"ci"}}]}}]}

    data: {"id":"gen-2","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"ty\\":\\"Doha\\"}"}},{"index":1,"id":"call_2","type":"function","function":{"name":"get_time","arguments":"{}"}}]}}]}

    data: {"id":"gen-2","choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}

    data: [DONE]


    """

    private static let midStreamErrorStream = """
    data: {"id":"gen-3","choices":[{"index":0,"delta":{"content":"Partial"}}]}

    data: {"id":"gen-3","object":"chat.completion.chunk","error":{"code":502,"message":"Provider disconnected","metadata":{"error_type":"provider_overloaded"}},"choices":[{"index":0,"delta":{"content":""},"finish_reason":"error"}]}


    """

    private let request = ChatCompletionRequest(model: "openai/gpt-4o", messages: [.user("Hi")])

    private func client(_ transport: any Transport) -> OpenRouterClient {
        OpenRouterClient(apiKey: "test-key", transport: transport)
    }

    private func collect(_ transport: any Transport) async throws -> [ChatCompletionChunk] {
        var chunks: [ChatCompletionChunk] = []
        for try await chunk in client(transport).chat.completions.stream(request) {
            chunks.append(chunk)
        }
        return chunks
    }

    // MARK: - Happy path

    func testStreamsContentUsageAndStopsAtDone() async throws {
        let chunks = try await collect(StreamingMockTransport(body: Self.textStream))

        XCTAssertEqual(chunks.count, 4)
        XCTAssertEqual(chunks.compactMap(\.firstContent).joined(), "Hello!")
        XCTAssertEqual(chunks[2].choices.first?.finishReason, .stop)
        XCTAssertEqual(chunks[2].choices.first?.nativeFinishReason, "end_turn")
        XCTAssertNil(chunks[0].usage)
        XCTAssertEqual(chunks[3].usage?.totalTokens, 7)
        XCTAssertFalse(chunks.contains { $0.id == "after-done" })
    }

    func testResultIsIndependentOfNetworkChunkBoundaries() async throws {
        let bytes = Array(Self.textStream.utf8).map { Data([$0]) }
        let chunks = try await collect(StreamingMockTransport(chunks: bytes))

        XCTAssertEqual(chunks.count, 4)
        XCTAssertEqual(chunks.compactMap(\.firstContent).joined(), "Hello!")
    }

    func testRequestAsksForAnEventStream() async throws {
        let transport = StreamingMockTransport(body: Self.textStream)
        _ = try await collect(transport)

        let sent = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(sent.httpMethod, "POST")
        XCTAssertEqual(sent.url?.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Accept"), "text/event-stream")

        let body = try JSONCoding.makeDecoder().decode(JSONValue.self, from: XCTUnwrap(sent.httpBody))
        XCTAssertEqual(body["stream"]?.boolValue, true)
        XCTAssertEqual(body["model"]?.stringValue, "openai/gpt-4o")
    }

    func testNonStreamingRequestDoesNotSendStreamFlag() throws {
        let body = try JSONCoding.makeDecoder().decode(JSONValue.self, from: JSONCoding.makeEncoder().encode(request))

        XCTAssertNil(body["stream"])
    }

    // MARK: - Accumulation

    func testAccumulatorAssemblesText() async throws {
        var accumulator = ChatCompletionAccumulator()
        for chunk in try await collect(StreamingMockTransport(body: Self.textStream)) {
            accumulator.add(chunk)
        }

        XCTAssertEqual(accumulator.id, "gen-1")
        XCTAssertEqual(accumulator.model, "openai/gpt-4o")
        XCTAssertEqual(accumulator.content, "Hello!")
        XCTAssertEqual(accumulator.finishReason, .stop)
        XCTAssertEqual(accumulator.nativeFinishReason, "end_turn")
        XCTAssertEqual(accumulator.usage?.promptTokens, 4)
        XCTAssertTrue(accumulator.toolCalls.isEmpty)
    }

    func testAccumulatorAssemblesToolCallFragments() async throws {
        var accumulator = ChatCompletionAccumulator()
        for chunk in try await collect(StreamingMockTransport(body: Self.toolCallStream)) {
            accumulator.add(chunk)
        }

        XCTAssertEqual(accumulator.content, "")
        XCTAssertEqual(accumulator.finishReason, .toolCalls)
        XCTAssertEqual(accumulator.toolCalls.count, 2)
        XCTAssertEqual(accumulator.toolCalls[0].id, "call_1")
        XCTAssertEqual(accumulator.toolCalls[0].function.name, "get_weather")
        XCTAssertEqual(accumulator.toolCalls[0].function.arguments, #"{"city":"Doha"}"#)
        XCTAssertEqual(try accumulator.toolCalls[0].decodedArguments()["city"]?.stringValue, "Doha")
        XCTAssertEqual(accumulator.toolCalls[1].id, "call_2")
        XCTAssertEqual(accumulator.toolCalls[1].function.name, "get_time")
    }

    // MARK: - Errors

    func testMidStreamErrorIsThrownAfterEarlierChunks() async {
        var received: [ChatCompletionChunk] = []
        do {
            let stream = client(StreamingMockTransport(body: Self.midStreamErrorStream)).chat.completions.stream(request)
            for try await chunk in stream {
                received.append(chunk)
            }
            XCTFail("Expected the stream to throw")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .streaming)
            XCTAssertEqual(error.code, 502)
            XCTAssertEqual(error.message, "Provider disconnected")
            XCTAssertEqual(error.errorType, "provider_overloaded")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(received.compactMap(\.firstContent), ["Partial"])
    }

    func testErrorBeforeStreamingIsThrownAsAnOrdinaryAPIError() async {
        let transport = StreamingMockTransport(
            status: 401,
            headers: ["Content-Type": "application/json"],
            body: #"{"error":{"code":401,"message":"No auth credentials found"}}"#
        )

        do {
            _ = try await collect(transport)
            XCTFail("Expected the stream to throw")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .authentication)
            XCTAssertEqual(error.httpStatus, 401)
            XCTAssertEqual(error.message, "No auth credentials found")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testJSONErrorBodyWithHTTP200IsThrown() async {
        let transport = StreamingMockTransport(
            headers: ["Content-Type": "application/json"],
            body: #"{"error":{"code":503,"message":"No provider available"}}"#
        )

        do {
            _ = try await collect(transport)
            XCTFail("Expected the stream to throw")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .noAvailableProvider)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testConnectionFailureMidStreamIsMapped() async {
        let transport = StreamingMockTransport(
            chunks: [Data("data: {\"id\":\"gen-4\",\"choices\":[{\"index\":0,\"delta\":{\"content\":\"A\"}}]}\n\n".utf8)],
            failure: URLError(.networkConnectionLost)
        )
        var received = 0

        do {
            for try await _ in client(transport).chat.completions.stream(request) {
                received += 1
            }
            XCTFail("Expected the stream to throw")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .network)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(received, 1)
    }

    func testUndecodableChunkIsReportedAsDecodingError() async {
        do {
            _ = try await collect(StreamingMockTransport(body: "data: not json\n\n"))
            XCTFail("Expected the stream to throw")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .decoding)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Transports

    func testTransportWithoutStreamingSupportStillWorks() async throws {
        // MockTransport only implements data(for:), so the protocol's default stream(for:)
        // delivers the whole body in one chunk.
        let chunks = try await collect(MockTransport(body: Data(Self.textStream.utf8)))

        XCTAssertEqual(chunks.compactMap(\.firstContent).joined(), "Hello!")
    }

    func testCancellingTheConsumerCancelsTheTransportStream() async {
        let firstChunk = expectation(description: "first chunk received")
        firstChunk.assertForOverFulfill = false
        let terminated = expectation(description: "transport stream terminated")
        terminated.assertForOverFulfill = false

        let transport = StreamingMockTransport(
            chunks: [Data("data: {\"id\":\"gen-5\",\"choices\":[{\"index\":0,\"delta\":{\"content\":\"A\"}}]}\n\n".utf8)],
            keepOpen: true,
            onTermination: { terminated.fulfill() }
        )
        let stream = client(transport).chat.completions.stream(request)

        let consumer = Task {
            for try await _ in stream {
                firstChunk.fulfill()
            }
        }

        await fulfillment(of: [firstChunk], timeout: 5)
        consumer.cancel()
        await fulfillment(of: [terminated], timeout: 5)
    }

    func testURLSessionTransportStreamsBodyAndResponseHead() async throws {
        defer { StubURLProtocol.handler = nil }
        StubURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/event-stream"]
            )!
            return (response, Data(ChatStreamingTests.textStream.utf8))
        }
        let transport = URLSessionTransport(session: StubURLProtocol.makeSession())

        let chunks = try await collect(transport)

        XCTAssertEqual(chunks.count, 4)
        XCTAssertEqual(chunks.compactMap(\.firstContent).joined(), "Hello!")
    }
}
