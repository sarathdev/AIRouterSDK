import Foundation
import XCTest
import AIRouterSDK

/// Compiles and runs the README examples against the public API only (no `@testable`),
/// so the documentation cannot drift from the code.
final class ReadmeExamplesTests: XCTestCase {
    private struct CannedTransport: Transport {
        let body: Data

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (body, response)
        }
    }

    private static func completion(content: String) -> Data {
        Data(#"{"id":"gen-1","model":"openai/gpt-4o","choices":[{"finish_reason":"stop","message":{"role":"assistant","content":"\#(content)"}}],"usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}"#.utf8)
    }

    private static let toolCallCompletion = Data(#"{"id":"gen-2","model":"openai/gpt-4o","choices":[{"finish_reason":"tool_calls","message":{"role":"assistant","content":null,"tool_calls":[{"id":"call_1","type":"function","function":{"name":"get_weather","arguments":"{\"city\":\"Doha\"}"}}]}}]}"#.utf8)

    private func makeClient(_ body: Data) -> OpenRouterClient {
        OpenRouterClient(apiKey: "test", transport: CannedTransport(body: body))
    }

    func testGettingStarted() async throws {
        let client = makeClient(Self.completion(content: "Hello"))

        let response = try await client.chat.completions.create(
            model: "openai/gpt-4o",
            messages: [
                .system("You are a helpful assistant."),
                .user("Explain Swift concurrency in two sentences.")
            ]
        )

        XCTAssertEqual(response.firstContent, "Hello")
    }

    func testConfiguration() {
        let configuration = OpenRouterConfiguration(
            apiKey: "test",
            attribution: AppAttribution(
                siteURL: URL(string: "https://example.com"),
                title: "My App"
            ),
            additionalHeaders: ["X-Request-Source": "ios"],
            requestTimeout: 120
        )
        let client = OpenRouterClient(configuration: configuration)

        XCTAssertEqual(client.configuration.requestTimeout, 120)
    }

    func testRequestParametersAndReadingTheResponse() async throws {
        let client = makeClient(Self.completion(content: "Waves"))

        var request = ChatCompletionRequest(
            model: "openai/gpt-4o",
            messages: [.user("Write a haiku about the sea.")]
        )
        request.temperature = 0.7
        request.maxCompletionTokens = 200
        request.stop = ["\n\n"]
        request.seed = 42

        let response = try await client.chat.completions.create(request)

        for choice in response.choices {
            XCTAssertEqual(choice.message.content ?? "", "Waves")
            XCTAssertEqual(choice.finishReason?.rawValue ?? "", "stop")
            XCTAssertEqual(choice.nativeFinishReason ?? "", "")
        }
        if let usage = response.usage {
            XCTAssertEqual(usage.totalTokens ?? 0, 2)
            XCTAssertEqual(usage.cost ?? 0, 0)
        }
        XCTAssertEqual(response.model, "openai/gpt-4o")
    }

    func testMultiTurnConversation() async throws {
        let client = makeClient(Self.completion(content: "Visit the souq."))

        var messages: [ChatMessage] = [
            .system("You are a concise travel guide."),
            .user("Suggest one thing to do in Doha.")
        ]

        let first = try await client.chat.completions.create(model: "openai/gpt-4o", messages: messages)

        if let reply = first.choices.first?.message {
            messages.append(ChatMessage(reply))
        }
        messages.append(.user("And somewhere to eat nearby?"))

        let second = try await client.chat.completions.create(model: "openai/gpt-4o", messages: messages)

        XCTAssertEqual(messages.count, 4)
        XCTAssertEqual(second.firstContent, "Visit the souq.")
    }

    func testImageInput() async throws {
        let client = makeClient(Self.completion(content: "A cat."))
        let pngData = Data([0x89, 0x50, 0x4E, 0x47])

        let message = ChatMessage.user([
            .text("What is in this picture?"),
            .imageURL("https://example.com/photo.jpg"),
            .imageData(pngData, mimeType: "image/png")
        ])

        let response = try await client.chat.completions.create(model: "openai/gpt-4o", messages: [message])

        XCTAssertEqual(response.firstContent, "A cat.")
    }

    func testToolCalling() async throws {
        let client = makeClient(Self.toolCallCompletion)
        func lookUpWeather(_ city: String) -> String { #"{"city":"\#(city)","temp_c":31}"# }

        let weatherTool = ToolDefinition.function(
            name: "get_weather",
            description: "Returns the current weather for a city.",
            parameters: [
                "type": "object",
                "properties": ["city": ["type": "string"]],
                "required": ["city"]
            ]
        )

        var messages: [ChatMessage] = [.user("What's the weather in Doha?")]
        var request = ChatCompletionRequest(model: "openai/gpt-4o", messages: messages)
        request.tools = [weatherTool]
        request.toolChoice = .auto

        let response = try await client.chat.completions.create(request)

        let reply = try XCTUnwrap(response.choices.first?.message)
        let calls = try XCTUnwrap(reply.toolCalls)
        messages.append(ChatMessage(reply))

        for call in calls {
            let arguments = try call.decodedArguments()
            let city = arguments["city"]?.stringValue ?? ""
            let result = lookUpWeather(city)
            messages.append(.tool(result, toolCallID: call.id))
        }
        request.messages = messages

        XCTAssertEqual(messages.count, 3)
        XCTAssertEqual(messages.last?.toolCallID, "call_1")
    }

    func testStructuredOutputsAndRouting() async throws {
        let client = makeClient(Self.completion(content: "{}"))

        var request = ChatCompletionRequest(
            model: "openai/gpt-4o",
            messages: [.user("Give me the capital of Qatar.")]
        )
        request.responseFormat = .jsonSchema(
            name: "capital",
            schema: [
                "type": "object",
                "properties": ["city": ["type": "string"]],
                "required": ["city"],
                "additionalProperties": false
            ],
            strict: true
        )
        request.models = ["anthropic/claude-sonnet-4", "google/gemini-2.5-flash"]
        request.provider = ProviderPreferences(
            order: ["openai", "azure"],
            allowFallbacks: false,
            requireParameters: true,
            dataCollection: .deny
        )
        request.provider = ProviderPreferences(
            ignore: ["some-provider"],
            sort: .throughput,
            maxPrice: .init(prompt: 1, completion: 2),
            preferredMaxLatency: .value(3)
        )
        request.provider = ProviderPreferences(requireParameters: true)
        request.sessionID = "conversation-42"
        request.extraBody = ["reasoning": ["effort": "high"]]

        let response = try await client.chat.completions.create(request)
        let json = response.firstContent ?? "{}"

        XCTAssertEqual(json, "{}")
    }

    func testModelDiscovery() async throws {
        let body = Data(#"{"data":[{"id":"openai/gpt-4o","context_length":128000,"architecture":{"input_modalities":["text","image"],"output_modalities":["text"]},"pricing":{"prompt":"0.0000025","completion":"0.00001"},"supported_parameters":["tools","response_format"]}]}"#.utf8)
        let client = makeClient(body)

        let catalogue = try await client.models.list()
        var printed: [String] = []
        for model in catalogue.data {
            printed.append("\(model.id) \(model.contextLength ?? 0)")
        }
        let model = catalogue.data.first { $0.id == "openai/gpt-4o" }

        let toolModels = try await client.models.list(
            ModelListQuery(supportedParameters: ["tools"], sort: "newest")
        )
        let visionModels = toolModels.data.filter { $0.accepts(input: "image") }
        let freeModels = toolModels.data.filter { $0.pricing?.isFree == true }

        XCTAssertEqual(printed, ["openai/gpt-4o 128000"])
        XCTAssertEqual(model?.supports(parameter: "response_format"), true)
        XCTAssertEqual(model?.pricing?.promptPrice ?? 0, Decimal(string: "0.0000025"))
        XCTAssertEqual(visionModels.count, 1)
        XCTAssertTrue(freeModels.isEmpty)
    }

    func testModelLookup() async throws {
        let client = makeClient(Data(#"{"data":{"id":"openai/gpt-4o","supported_parameters":["response_format"]}}"#.utf8))

        let gpt4o = try await client.models.get("openai/gpt-4o")

        XCTAssertTrue(gpt4o.supports(parameter: "response_format"))
        XCTAssertNil(gpt4o.pricing?.promptPrice)
    }

    func testStreaming() async throws {
        let events = [
            #"data: {"id":"gen-1","choices":[{"index":0,"delta":{"content":"Once "}}]}"#,
            #"data: {"id":"gen-1","choices":[{"index":0,"delta":{"content":"upon a time"},"finish_reason":"stop"}]}"#,
            #"data: {"id":"gen-1","choices":[{"index":0,"delta":{"content":""},"finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":4,"total_tokens":7}}"#,
            "data: [DONE]"
        ]
        let client = makeClient(Data((events.joined(separator: "\n\n") + "\n\n").utf8))

        let request = ChatCompletionRequest(
            model: "openai/gpt-4o",
            messages: [.user("Write a short story about a lighthouse.")]
        )
        var printed = ""
        var accumulator = ChatCompletionAccumulator()

        for try await chunk in client.chat.completions.stream(request) {
            printed += chunk.firstContent ?? ""
            accumulator.add(chunk)
        }

        XCTAssertEqual(printed, "Once upon a time")
        XCTAssertEqual(accumulator.content, "Once upon a time")
        XCTAssertEqual(accumulator.finishReason?.rawValue ?? "", "stop")
        XCTAssertEqual(accumulator.usage?.totalTokens ?? 0, 7)
        XCTAssertTrue(accumulator.toolCalls.isEmpty)
    }

    func testErrorHandling() async {
        struct FailingTransport: Transport {
            func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 429,
                    httpVersion: nil,
                    headerFields: ["Retry-After": "3"]
                )!
                return (Data(#"{"error":{"code":429,"message":"Slow down"}}"#.utf8), response)
            }
        }
        let client = OpenRouterClient(apiKey: "test", transport: FailingTransport())
        let request = ChatCompletionRequest(model: "openai/gpt-4o", messages: [.user("Hi")])
        var handled = ""

        do {
            let response = try await client.chat.completions.create(request)
            handled = response.firstContent ?? ""
        } catch let error as OpenRouterError {
            switch error.category {
            case .authentication:
                handled = "Check the API key."
            case .insufficientCredits:
                handled = "Add credits to the OpenRouter account."
            case .rateLimited, .noAvailableProvider:
                handled = "Retry after \(error.retryAfter ?? 1) seconds."
            case .network, .timeout:
                handled = "Connection problem: \(error.message)"
            default:
                handled = error.message
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(handled, "Retry after 3.0 seconds.")
    }
}
