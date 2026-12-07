import Foundation
import XCTest
@testable import AIRouterSDK

final class ModelsAPITests: XCTestCase {
    private static let listResponse = Data("""
    {
      "data": [
        {
          "id": "openai/gpt-4o",
          "canonical_slug": "openai/gpt-4o-2024-08-06",
          "name": "OpenAI: GPT-4o",
          "created": 1715558400,
          "description": "A multimodal model.",
          "context_length": 128000,
          "architecture": {
            "input_modalities": ["text", "image", "file"],
            "output_modalities": ["text"],
            "tokenizer": "GPT",
            "instruct_type": null
          },
          "pricing": {
            "prompt": "0.0000025",
            "completion": "0.00001",
            "request": "0",
            "image": "0.003613",
            "a_new_price": "0.1"
          },
          "top_provider": { "context_length": 128000, "max_completion_tokens": 16384, "is_moderated": true },
          "per_request_limits": null,
          "supported_parameters": ["tools", "response_format", "seed"],
          "default_parameters": { "temperature": null },
          "expiration_date": null,
          "a_field_added_later": [1, 2, 3]
        },
        {
          "id": "example/free-model:free",
          "pricing": { "prompt": 0, "completion": "0" }
        },
        { "id": "example/minimal" }
      ],
      "total_count": 3,
      "links": { "next": null }
    }
    """.utf8)

    private func decodeList() throws -> ModelList {
        try JSONCoding.makeDecoder().decode(ModelList.self, from: Self.listResponse)
    }

    func testDecodesFullModel() throws {
        let list = try decodeList()
        let model = try XCTUnwrap(list.data.first)

        XCTAssertEqual(list.totalCount, 3)
        XCTAssertNil(list.links?.next)
        XCTAssertEqual(model.id, "openai/gpt-4o")
        XCTAssertEqual(model.author, "openai")
        XCTAssertEqual(model.canonicalSlug, "openai/gpt-4o-2024-08-06")
        XCTAssertEqual(model.name, "OpenAI: GPT-4o")
        XCTAssertEqual(model.contextLength, 128_000)
        XCTAssertEqual(model.architecture?.inputModalities, ["text", "image", "file"])
        XCTAssertNil(model.architecture?.instructType)
        XCTAssertEqual(model.topProvider?.maxCompletionTokens, 16_384)
        XCTAssertEqual(model.topProvider?.isModerated, true)
        XCTAssertNil(model.expirationDate)
        XCTAssertTrue(model.supports(parameter: "tools"))
        XCTAssertFalse(model.supports(parameter: "logprobs"))
        XCTAssertTrue(model.accepts(input: "image"))
        XCTAssertFalse(model.accepts(input: "audio"))
        XCTAssertTrue(model.produces(output: "text"))
        XCTAssertFalse(model.produces(output: "image"))
    }

    func testDecodesPricing() throws {
        let models = try decodeList().data

        XCTAssertEqual(models[0].pricing?.prompt, "0.0000025")
        XCTAssertEqual(models[0].pricing?.promptPrice, Decimal(string: "0.0000025"))
        XCTAssertEqual(models[0].pricing?.completionPrice, Decimal(string: "0.00001"))
        XCTAssertEqual(models[0].pricing?.isFree, false)
        XCTAssertNil(models[0].pricing?.webSearch)

        // A numeric price is accepted as well as the documented string form.
        XCTAssertEqual(models[1].pricing?.prompt, "0")
        XCTAssertEqual(models[1].pricing?.isFree, true)
    }

    func testDecodesModelWithOnlyAnID() throws {
        let model = try XCTUnwrap(decodeList().data.last)

        XCTAssertEqual(model.id, "example/minimal")
        XCTAssertNil(model.name)
        XCTAssertNil(model.pricing)
        XCTAssertNil(model.architecture)
        XCTAssertFalse(model.supports(parameter: "tools"))
        XCTAssertFalse(model.accepts(input: "image"))
    }

    func testListSendsGetWithoutQueryByDefault() async throws {
        let transport = MockTransport(body: Self.listResponse)
        let client = OpenRouterClient(apiKey: "test-key", transport: transport)

        let list = try await client.models.list()

        XCTAssertEqual(list.data.count, 3)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/models")
        XCTAssertNil(request.httpBody)
    }

    func testListEncodesFiltersAsQueryItems() async throws {
        let transport = MockTransport(body: Self.listResponse)
        let client = OpenRouterClient(apiKey: "test-key", transport: transport)

        _ = try await client.models.list(
            ModelListQuery(
                outputModalities: ["text", "image"],
                supportedParameters: ["tools"],
                sort: "newest",
                offset: 100,
                limit: 50,
                additionalParameters: ["endpoints": "/api/v1/chat/completions"]
            )
        )

        let url = try XCTUnwrap(transport.requests.first?.url)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        XCTAssertEqual(components.path, "/api/v1/models")
        XCTAssertEqual(items["output_modalities"], "text,image")
        XCTAssertEqual(items["supported_parameters"], "tools")
        XCTAssertEqual(items["sort"], "newest")
        XCTAssertEqual(items["offset"], "100")
        XCTAssertEqual(items["limit"], "50")
        XCTAssertEqual(items["endpoints"], "/api/v1/chat/completions")
    }

    func testGetFetchesOneModel() async throws {
        let body = Data(#"{"data":{"id":"openai/gpt-4o","name":"OpenAI: GPT-4o","context_length":128000}}"#.utf8)
        let transport = MockTransport(body: body)
        let client = OpenRouterClient(apiKey: "test-key", transport: transport)

        let model = try await client.models.get("openai/gpt-4o")

        XCTAssertEqual(model.id, "openai/gpt-4o")
        XCTAssertEqual(model.contextLength, 128_000)
        XCTAssertEqual(transport.requests.first?.url?.absoluteString, "https://openrouter.ai/api/v1/model/openai/gpt-4o")
    }

    func testGetThrowsForUnknownModel() async {
        let body = Data(#"{"error":{"code":404,"message":"Model not found"}}"#.utf8)
        let client = OpenRouterClient(apiKey: "test-key", transport: MockTransport(status: 404, body: body))

        do {
            _ = try await client.models.get("nobody/nothing")
            XCTFail("Expected an error")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .invalidRequest)
            XCTAssertEqual(error.httpStatus, 404)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
