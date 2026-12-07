import Foundation

extension OpenRouterClient {
    /// Model discovery endpoints.
    public var models: ModelsAPI {
        ModelsAPI(client: self)
    }
}

/// The `models` namespace of an ``OpenRouterClient``.
///
/// The catalogue changes often, so the SDK ships no model list. Fetch it when you need it
/// and cache it for as long as suits your app.
public struct ModelsAPI: Sendable {
    let client: OpenRouterClient

    private struct SingleModelResponse: Decodable, Sendable {
        let data: Model
    }

    /// `GET /models`. Returns one page; see ``ModelList/links`` when paginating.
    public func list(_ query: ModelListQuery = ModelListQuery()) async throws -> ModelList {
        try await client.send(
            APIRequest(method: .get, path: "models", queryItems: query.queryItems),
            as: ModelList.self
        )
    }

    /// `GET /model/{author}/{slug}`. Fetches one model by its identifier, for example
    /// `openai/gpt-4o`.
    ///
    /// - Throws: ``OpenRouterError`` with category `invalidRequest` (HTTP 404) when the
    ///   model does not exist.
    public func get(_ id: String) async throws -> Model {
        try await client.send(
            APIRequest(method: .get, path: "model/\(id)"),
            as: SingleModelResponse.self
        ).data
    }
}
