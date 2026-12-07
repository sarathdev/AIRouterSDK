//
//  AIRouterClient.swift
//  AIRouterSDK
//
//  Created by Sarath Sasi on 05/02/25.
//

import Foundation

/// The original single-prompt client, kept so existing code keeps compiling.
///
/// It now forwards to ``OpenRouterClient``. It will be removed in 1.0.
@available(*, deprecated, message: "Use OpenRouterClient and client.chat.completions.create(model:messages:).")
public final class AIRouterClient: Sendable {
    private let client: OpenRouterClient

    public init(apiKey: String, networkManager: NetworkManager = .default) {
        self.client = OpenRouterClient(apiKey: apiKey, transport: networkManager.transport)
    }

    public func sendPrompt(_ prompt: String,
                           model: AIModel = .deepseek,
                           temperature: Double = 0.7,
                           maxTokens: Int = 1000) async throws -> AIResponse {
        var request = ChatCompletionRequest(model: model.rawValue, messages: [.user(prompt)])
        request.temperature = temperature
        request.maxTokens = maxTokens

        let response: ChatCompletionResponse
        do {
            response = try await client.chat.completions.create(request)
        } catch let error as OpenRouterError {
            switch error.category {
            case .authentication: throw AIError.invalidAPIKey
            case .rateLimited: throw AIError.rateLimitExceeded
            case .decoding: throw AIError.invalidResponse
            default: throw AIError.networkError(error)
            }
        }

        guard let content = response.firstContent,
              let usage = response.usage,
              let promptTokens = usage.promptTokens,
              let completionTokens = usage.completionTokens,
              let totalTokens = usage.totalTokens else {
            throw AIError.invalidResponse
        }

        return AIResponse(
            content: content,
            model: response.model,
            usage: AIResponse.TokenUsage(
                promptTokens: promptTokens,
                completionTokens: completionTokens,
                totalTokens: totalTokens
            )
        )
    }
}
