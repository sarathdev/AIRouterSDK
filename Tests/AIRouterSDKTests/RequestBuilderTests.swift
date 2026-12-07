import Foundation
import XCTest
@testable import AIRouterSDK

final class RequestBuilderTests: XCTestCase {
    private func builder(_ configuration: OpenRouterConfiguration) -> RequestBuilder {
        RequestBuilder(configuration: configuration)
    }

    func testBuildsDefaultURLMethodAndHeaders() throws {
        let body = Data(#"{"model":"m"}"#.utf8)
        let request = try builder(OpenRouterConfiguration(apiKey: "test-key"))
            .makeURLRequest(APIRequest(method: .post, path: "chat/completions", body: body))

        XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.httpBody, body)
    }

    func testOmitsContentTypeWithoutBody() throws {
        let request = try builder(OpenRouterConfiguration(apiKey: "test-key"))
            .makeURLRequest(APIRequest(method: .get, path: "models"))

        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertNil(request.httpBody)
    }

    func testSendsNoAttributionHeadersByDefault() throws {
        let request = try builder(OpenRouterConfiguration(apiKey: "test-key"))
            .makeURLRequest(APIRequest(method: .get, path: "models"))

        XCTAssertNil(request.value(forHTTPHeaderField: "HTTP-Referer"))
        XCTAssertNil(request.value(forHTTPHeaderField: "X-OpenRouter-Title"))
        XCTAssertNil(request.value(forHTTPHeaderField: "X-OpenRouter-Categories"))
    }

    func testSendsConfiguredAttributionHeaders() throws {
        let configuration = OpenRouterConfiguration(
            apiKey: "test-key",
            attribution: AppAttribution(
                siteURL: URL(string: "https://example.com"),
                title: "Example App",
                categories: ["productivity", "writing"]
            )
        )
        let request = try builder(configuration).makeURLRequest(APIRequest(method: .get, path: "models"))

        XCTAssertEqual(request.value(forHTTPHeaderField: "HTTP-Referer"), "https://example.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-OpenRouter-Title"), "Example App")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-OpenRouter-Categories"), "productivity,writing")
    }

    func testAdditionalHeadersAreSentButCannotOverrideAuthorization() throws {
        let configuration = OpenRouterConfiguration(
            apiKey: "test-key",
            additionalHeaders: ["X-Custom": "1", "Authorization": "Bearer other"]
        )
        let request = try builder(configuration).makeURLRequest(APIRequest(method: .get, path: "models"))

        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Custom"), "1")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
    }

    func testCustomBaseURLAndSlashHandling() throws {
        let configuration = OpenRouterConfiguration(
            apiKey: "test-key",
            baseURL: URL(string: "https://proxy.example.com/openrouter/v1/")!
        )
        let request = try builder(configuration).makeURLRequest(APIRequest(method: .get, path: "/models"))

        XCTAssertEqual(request.url?.absoluteString, "https://proxy.example.com/openrouter/v1/models")
    }

    func testQueryItems() throws {
        let request = try builder(OpenRouterConfiguration(apiKey: "test-key")).makeURLRequest(
            APIRequest(
                method: .get,
                path: "models",
                queryItems: [URLQueryItem(name: "supported_parameters", value: "tools")]
            )
        )

        XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/models?supported_parameters=tools")
    }

    func testTimeoutComesFromConfigurationUnlessOverridden() throws {
        let configured = builder(OpenRouterConfiguration(apiKey: "test-key", requestTimeout: 30))

        let inherited = try configured.makeURLRequest(APIRequest(method: .get, path: "models"))
        XCTAssertEqual(inherited.timeoutInterval, 30)

        let overridden = try configured.makeURLRequest(APIRequest(method: .get, path: "models", timeout: 5))
        XCTAssertEqual(overridden.timeoutInterval, 5)
    }

    func testEmptyAPIKeyIsRejected() {
        XCTAssertThrowsError(
            try builder(OpenRouterConfiguration(apiKey: "  "))
                .makeURLRequest(APIRequest(method: .get, path: "models"))
        ) { error in
            XCTAssertEqual((error as? OpenRouterError)?.category, .invalidConfiguration)
        }
    }
}
