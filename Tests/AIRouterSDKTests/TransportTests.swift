import Foundation
import XCTest
@testable import AIRouterSDK

final class TransportTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    func testClientSendsBuiltRequestThroughTransport() async throws {
        let transport = MockTransport(status: 200, body: Data("{}".utf8))
        let client = OpenRouterClient(apiKey: "test-key", transport: transport)

        let (data, response) = try await client.perform(APIRequest(method: .get, path: "models"))

        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(data, Data("{}".utf8))
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(transport.requests.first?.url?.absoluteString, "https://openrouter.ai/api/v1/models")
        XCTAssertEqual(transport.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
    }

    func testClientDoesNotCallTransportWhenConfigurationIsInvalid() async {
        let transport = MockTransport()
        let client = OpenRouterClient(apiKey: "", transport: transport)

        do {
            _ = try await client.perform(APIRequest(method: .get, path: "models"))
            XCTFail("Expected an invalid configuration error")
        } catch let error as OpenRouterError {
            XCTAssertEqual(error.category, .invalidConfiguration)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testURLSessionTransportReturnsNon2xxResponsesWithoutThrowing() async throws {
        StubURLProtocol.handler = { request in
            (StubURLProtocol.response(for: request, status: 503), Data("unavailable".utf8))
        }
        let transport = URLSessionTransport(session: StubURLProtocol.makeSession())

        let (data, response) = try await transport.data(for: URLRequest(url: URL(string: "https://openrouter.ai/api/v1/models")!))

        XCTAssertEqual(response.statusCode, 503)
        XCTAssertEqual(data, Data("unavailable".utf8))
    }

    func testURLSessionTransportThrowsWhenNoResponseArrives() async {
        StubURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        let transport = URLSessionTransport(session: StubURLProtocol.makeSession())

        do {
            _ = try await transport.data(for: URLRequest(url: URL(string: "https://openrouter.ai/api/v1/models")!))
            XCTFail("Expected a URLError")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .notConnectedToInternet)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
