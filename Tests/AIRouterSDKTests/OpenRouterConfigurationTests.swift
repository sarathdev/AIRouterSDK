import Foundation
import XCTest
@testable import AIRouterSDK

final class OpenRouterConfigurationTests: XCTestCase {
    private let secret = "sk-or-v1-secret-value"

    func testDefaults() {
        let configuration = OpenRouterConfiguration(apiKey: secret)

        XCTAssertEqual(configuration.baseURL.absoluteString, "https://openrouter.ai/api/v1")
        XCTAssertNil(configuration.attribution)
        XCTAssertTrue(configuration.additionalHeaders.isEmpty)
        XCTAssertNil(configuration.requestTimeout)
    }

    func testAPIKeyIsRedactedFromTextualRepresentations() {
        let configuration = OpenRouterConfiguration(apiKey: secret)
        var dumped = ""
        dump(configuration, to: &dumped)

        XCTAssertFalse(String(describing: configuration).contains(secret))
        XCTAssertFalse(String(reflecting: configuration).contains(secret))
        XCTAssertFalse("\(configuration)".contains(secret))
        XCTAssertFalse(dumped.contains(secret))
    }

    func testClientDescriptionDoesNotLeakAPIKey() {
        let client = OpenRouterClient(apiKey: secret, transport: MockTransport())
        var dumped = ""
        dump(client, to: &dumped)

        XCTAssertFalse(String(describing: client).contains(secret))
        XCTAssertFalse(dumped.contains(secret))
    }

    func testInvalidConfigurationErrorDoesNotContainAPIKey() {
        let error = OpenRouterError(category: .invalidConfiguration, message: "The OpenRouter API key is empty.")

        XCTAssertEqual(error.localizedDescription, "The OpenRouter API key is empty.")
        XCTAssertFalse(String(describing: error).contains(secret))
    }
}
