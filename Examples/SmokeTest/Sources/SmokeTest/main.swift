// A live check of AIRouterSDK against the real OpenRouter API.
//
// It makes three calls: list models, one chat completion, one streamed completion.
// The two completions are capped at 50 output tokens each, so the cost is tiny.
//
//   export OPENROUTER_API_KEY=sk-or-...
//   swift run --package-path Examples/SmokeTest
//
// Optional: export OPENROUTER_MODEL=author/model to choose the model.

import AIRouterSDK
import Foundation

let environment = ProcessInfo.processInfo.environment

guard let apiKey = environment["OPENROUTER_API_KEY"], !apiKey.isEmpty else {
    print("Set OPENROUTER_API_KEY first. The key is read from the environment and never stored.")
    exit(2)
}

let modelID = environment["OPENROUTER_MODEL"] ?? "openai/gpt-4o-mini"
let client = OpenRouterClient(
    configuration: OpenRouterConfiguration(apiKey: apiKey, requestTimeout: 60)
)

do {
    // 1. Model discovery
    print("1/3 Listing models...")
    let catalogue = try await client.models.list()
    print("    \(catalogue.data.count) models returned")

    guard let model = catalogue.data.first(where: { $0.id == modelID }) else {
        print("    '\(modelID)' is not in the catalogue.")
        print("    Pick one from the list and re-run with OPENROUTER_MODEL set. A few examples:")
        for candidate in catalogue.data.prefix(5) {
            print("      \(candidate.id)")
        }
        exit(1)
    }
    print("    Using \(model.id) (context \(model.contextLength ?? 0) tokens)")

    // 2. Chat completion
    print("2/3 Chat completion...")
    var request = ChatCompletionRequest(
        model: model.id,
        messages: [.user("Reply with exactly: hello from OpenRouter")]
    )
    request.maxCompletionTokens = 50

    let response = try await client.chat.completions.create(request)
    print("    Reply: \(response.firstContent ?? "<no text>")")
    print("    Served by model: \(response.model)")
    print("    Finish reason: \(response.choices.first?.finishReason?.rawValue ?? "<none>")")
    print("    Tokens: \(response.usage?.totalTokens ?? 0), cost: \(response.usage?.cost ?? 0) credits")

    // 3. Streaming
    print("3/3 Streaming...")
    var streamRequest = ChatCompletionRequest(
        model: model.id,
        messages: [.user("Count from 1 to 10, separated by spaces.")]
    )
    streamRequest.maxCompletionTokens = 50

    var accumulator = ChatCompletionAccumulator()
    var chunkCount = 0
    print("    ", terminator: "")
    for try await chunk in client.chat.completions.stream(streamRequest) {
        print(chunk.firstContent ?? "", terminator: "")
        accumulator.add(chunk)
        chunkCount += 1
    }
    print("")
    print("    \(chunkCount) chunks, finish reason: \(accumulator.finishReason?.rawValue ?? "<none>")")
    print("    Tokens: \(accumulator.usage?.totalTokens ?? 0)")

    print("All three live checks passed.")
} catch let error as OpenRouterError {
    print("")
    print("FAILED: \(error.category) - \(error.message)")
    if let status = error.httpStatus { print("  HTTP status: \(status)") }
    if let type = error.errorType { print("  Error type: \(type)") }
    if let underlying = error.underlying { print("  Underlying: \(underlying)") }
    exit(1)
} catch {
    print("")
    print("FAILED: \(error)")
    exit(1)
}
