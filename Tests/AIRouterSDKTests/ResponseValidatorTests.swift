import Foundation
import XCTest
@testable import AIRouterSDK

final class ResponseValidatorTests: XCTestCase {
    private struct Payload: Decodable, Sendable, Equatable {
        let value: Int
    }

    private let url = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    private func response(_ status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    private func validationError(
        status: Int,
        body: String,
        headers: [String: String] = [:]
    ) -> OpenRouterError? {
        do {
            try ResponseValidator.validate(data: Data(body.utf8), response: response(status, headers: headers))
            return nil
        } catch {
            return error as? OpenRouterError
        }
    }

    // MARK: - Status mapping

    func testStatusCodesMapToCategories() {
        let expected: [(Int, OpenRouterError.Category)] = [
            (400, .invalidRequest),
            (401, .authentication),
            (402, .insufficientCredits),
            (403, .forbidden),
            (404, .invalidRequest),
            (408, .timeout),
            (429, .rateLimited),
            (500, .server),
            (502, .providerFailure),
            (503, .noAvailableProvider),
            (504, .server)
        ]

        for (status, category) in expected {
            let error = validationError(status: status, body: "")
            XCTAssertEqual(error?.category, category, "HTTP \(status)")
            XCTAssertEqual(error?.httpStatus, status)
        }
    }

    func testSuccessfulResponsePasses() {
        XCTAssertNil(validationError(status: 200, body: #"{"id":"gen-1","choices":[]}"#))
    }

    // MARK: - Error body

    func testErrorBodyIsPreserved() {
        let body = #"{"error":{"code":429,"message":"Rate limited upstream","metadata":{"error_type":"rate_limit_exceeded","provider_code":"rate_limited"}}}"#
        let error = validationError(
            status: 429,
            body: body,
            headers: ["Retry-After": "12", "X-Generation-Id": "gen-abc"]
        )

        XCTAssertEqual(error?.category, .rateLimited)
        XCTAssertEqual(error?.code, 429)
        XCTAssertEqual(error?.message, "Rate limited upstream")
        XCTAssertEqual(error?.errorType, "rate_limit_exceeded")
        XCTAssertEqual(error?.metadata?["provider_code"]?.stringValue, "rate_limited")
        XCTAssertEqual(error?.retryAfter, 12)
        XCTAssertEqual(error?.generationID, "gen-abc")
        XCTAssertEqual(error?.localizedDescription, "Rate limited upstream")
    }

    func testNonJSONErrorBodyFallsBackToStatusMessage() {
        let error = validationError(status: 502, body: "<html>Bad Gateway</html>")

        XCTAssertEqual(error?.category, .providerFailure)
        XCTAssertEqual(error?.message, "OpenRouter returned HTTP 502.")
        XCTAssertNil(error?.code)
    }

    func testErrorInsideHTTP200IsAFailure() {
        let error = validationError(status: 200, body: #"{"error":{"code":502,"message":"Provider disconnected"}}"#)

        XCTAssertEqual(error?.category, .providerFailure)
        XCTAssertEqual(error?.httpStatus, 200)
        XCTAssertEqual(error?.code, 502)
        XCTAssertEqual(error?.message, "Provider disconnected")
    }

    func testErrorInsideHTTP200WithoutCodeIsAProviderFailure() {
        let error = validationError(status: 200, body: #"{"error":{"message":"Something failed"}}"#)

        XCTAssertEqual(error?.category, .providerFailure)
        XCTAssertNil(error?.code)
    }

    // MARK: - Transport errors

    func testTransportErrorsAreMapped() {
        XCTAssertEqual(ResponseValidator.map(URLError(.notConnectedToInternet)).category, .network)
        XCTAssertEqual(ResponseValidator.map(URLError(.timedOut)).category, .timeout)
        XCTAssertEqual(ResponseValidator.map(URLError(.cancelled)).category, .cancelled)
        XCTAssertEqual(ResponseValidator.map(CancellationError()).category, .cancelled)

        let original = OpenRouterError(category: .forbidden, message: "No")
        XCTAssertEqual(ResponseValidator.map(original).category, .forbidden)
    }

    // MARK: - Client.send

    func testSendDecodesSuccessfulResponse() async throws {
        let client = OpenRouterClient(apiKey: "test-key", transport: MockTransport(body: Data(#"{"value":7}"#.utf8)))

        let payload = try await client.send(APIRequest(method: .get, path: "models"), as: Payload.self)

        XCTAssertEqual(payload, Payload(value: 7))
    }

    func testSendThrowsOpenRouterErrorForFailureStatus() async {
        let body = Data(#"{"error":{"code":402,"message":"Insufficient credits"}}"#.utf8)
        let client = OpenRouterClient(apiKey: "test-key", transport: MockTransport(status: 402, body: body))

        do {
            _ = try await client.send(APIRequest(method: .get, path: "models"), as: Payload.self)
            XCTFail("Expected an error")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .insufficientCredits)
            XCTAssertEqual(error.message, "Insufficient credits")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSendReportsDecodingFailures() async {
        let client = OpenRouterClient(apiKey: "test-key", transport: MockTransport(body: Data(#"{"other":1}"#.utf8)))

        do {
            _ = try await client.send(APIRequest(method: .get, path: "models"), as: Payload.self)
            XCTFail("Expected an error")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .decoding)
            XCTAssertTrue(error.underlying is DecodingError)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSendMapsTransportFailures() async {
        let transport = MockTransport { _ in throw URLError(.notConnectedToInternet) }
        let client = OpenRouterClient(apiKey: "test-key", transport: transport)

        do {
            _ = try await client.send(APIRequest(method: .get, path: "models"), as: Payload.self)
            XCTFail("Expected an error")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .network)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
