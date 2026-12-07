import Foundation
import XCTest
@testable import AIRouterSDK

final class ProviderPreferencesTests: XCTestCase {
    private func json(_ value: some Encodable) throws -> JSONValue {
        let data = try JSONCoding.makeEncoder().encode(value)
        return try JSONCoding.makeDecoder().decode(JSONValue.self, from: data)
    }

    func testEmptyPreferencesEncodeAsEmptyObject() throws {
        let empty: JSONValue = [:]
        XCTAssertEqual(try json(ProviderPreferences()), empty)
    }

    func testOptionsUseAPIKeyNames() throws {
        let preferences = ProviderPreferences(
            order: ["openai", "azure"],
            allowFallbacks: false,
            requireParameters: true,
            dataCollection: .deny,
            zdr: true,
            enforceDistillableText: true,
            only: ["openai"],
            ignore: ["other"],
            quantizations: ["fp8", "bf16"]
        )
        let body = try json(preferences)

        XCTAssertEqual(body["order"], ["openai", "azure"])
        XCTAssertEqual(body["allow_fallbacks"]?.boolValue, false)
        XCTAssertEqual(body["require_parameters"]?.boolValue, true)
        XCTAssertEqual(body["data_collection"]?.stringValue, "deny")
        XCTAssertEqual(body["zdr"]?.boolValue, true)
        XCTAssertEqual(body["enforce_distillable_text"]?.boolValue, true)
        XCTAssertEqual(body["only"], ["openai"])
        XCTAssertEqual(body["ignore"], ["other"])
        XCTAssertEqual(body["quantizations"], ["fp8", "bf16"])
        XCTAssertNil(body["sort"])
        XCTAssertNil(body["max_price"])
    }

    func testSortEncodesAsStringOrObject() throws {
        XCTAssertEqual(try json(ProviderPreferences.Sort.price), "price")
        XCTAssertEqual(try json(ProviderPreferences.Sort.throughput), "throughput")
        XCTAssertEqual(try json(ProviderPreferences.Sort.latency), "latency")

        let partitioned: JSONValue = ["by": "throughput", "partition": "none"]
        XCTAssertEqual(try json(ProviderPreferences.Sort(by: .throughput, partition: .acrossModels)), partitioned)
    }

    func testMaxPriceAndPerformanceThresholds() throws {
        let preferences = ProviderPreferences(
            sort: .price,
            maxPrice: .init(prompt: 1.5, completion: 2.5),
            preferredMinThroughput: .value(50.5),
            preferredMaxLatency: .percentiles(p50: 1.5, p90: 4.5)
        )
        let body = try json(preferences)

        XCTAssertEqual(body["sort"]?.stringValue, "price")
        XCTAssertEqual(body["max_price"]?["prompt"]?.doubleValue, 1.5)
        XCTAssertEqual(body["max_price"]?["completion"]?.doubleValue, 2.5)
        XCTAssertNil(body["max_price"]?["request"])
        XCTAssertEqual(body["preferred_min_throughput"]?.doubleValue, 50.5)
        XCTAssertEqual(body["preferred_max_latency"]?["p50"]?.doubleValue, 1.5)
        XCTAssertEqual(body["preferred_max_latency"]?["p90"]?.doubleValue, 4.5)
        XCTAssertNil(body["preferred_max_latency"]?["p75"])
    }

    func testAdditionalOptionsAreMergedAndTypedPropertiesWin() throws {
        let preferences = ProviderPreferences(
            allowFallbacks: false,
            additionalOptions: ["a_new_option": true, "allow_fallbacks": true]
        )
        let body = try json(preferences)

        XCTAssertEqual(body["a_new_option"]?.boolValue, true)
        XCTAssertEqual(body["allow_fallbacks"]?.boolValue, false)
    }

    func testRequestKeepsModelFallbackAndProviderRoutingSeparate() throws {
        var request = ChatCompletionRequest(model: "openai/gpt-4o", messages: [.user("Hi")])
        request.models = ["anthropic/claude-sonnet-4"]
        request.provider = ProviderPreferences(order: ["openai"], allowFallbacks: false)

        let body = try json(request)

        XCTAssertEqual(body["models"], ["anthropic/claude-sonnet-4"])
        XCTAssertEqual(body["provider"]?["order"], ["openai"])
        XCTAssertEqual(body["provider"]?["allow_fallbacks"]?.boolValue, false)
        XCTAssertNil(body["provider"]?["models"])
    }

    func testTypedProviderWinsOverExtraBody() throws {
        var request = ChatCompletionRequest(
            model: "openai/gpt-4o",
            messages: [.user("Hi")],
            extraBody: ["provider": ["sort": "latency"]]
        )
        request.provider = ProviderPreferences(sort: .price)

        XCTAssertEqual(try json(request)["provider"]?["sort"]?.stringValue, "price")
    }
}
