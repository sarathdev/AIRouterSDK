import Foundation

extension OpenRouterClient {
    /// Chat endpoints.
    public var chat: ChatAPI {
        ChatAPI(client: self)
    }
}

/// The `chat` namespace of an ``OpenRouterClient``.
public struct ChatAPI: Sendable {
    let client: OpenRouterClient

    /// `POST /chat/completions`
    public var completions: ChatCompletionsAPI {
        ChatCompletionsAPI(client: client)
    }
}

/// The Chat Completions endpoint.
public struct ChatCompletionsAPI: Sendable {
    let client: OpenRouterClient

    /// Sends a chat completion request and waits for the whole response.
    ///
    /// - Throws: ``OpenRouterError`` for every failure, including errors OpenRouter
    ///   reports inside an HTTP 200.
    public func create(_ request: ChatCompletionRequest) async throws -> ChatCompletionResponse {
        let body = try client.encodeBody(request)
        return try await client.send(
            APIRequest(method: .post, path: "chat/completions", body: body),
            as: ChatCompletionResponse.self
        )
    }

    /// Sends a chat completion request with default parameters.
    public func create(model: String, messages: [ChatMessage]) async throws -> ChatCompletionResponse {
        try await create(ChatCompletionRequest(model: model, messages: messages))
    }
}
