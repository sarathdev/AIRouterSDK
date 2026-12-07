# AIRouterSDK

A lightweight Swift client for the [OpenRouter](https://openrouter.ai/) API. One API key gives your app access to models from many providers through a single, strongly typed, async/await interface.

- No third-party dependencies
- Swift 6 language mode, `Sendable` throughout
- Typed requests and responses, with an escape hatch for parameters added to the API later
- Errors that keep OpenRouter's original message, code and metadata
- Injectable transport, so your own tests never touch the network

## Status

The SDK is being rebuilt and is not yet tagged. This table lists what you can rely on today.

| Capability | Status |
| --- | --- |
| Chat Completions | Available |
| Streaming, with usage, tool-call fragments and mid-stream errors | Available |
| Multi-turn conversations, system/user/assistant/tool messages | Available |
| Sampling parameters, token limits, stop sequences, seed | Available |
| Tool calling and structured outputs | Available |
| Image input (URL or base64) | Available; model dependent |
| Model discovery (`GET /models`) | Available |
| Provider routing, model fallbacks (`models`), sticky routing (`sessionID`) | Available |
| Reasoning, plugins and other newer parameters | Through `extraBody` |
| Typed errors, including errors returned inside HTTP 200 | Available |
| Responses API, embeddings, account endpoints | Planned |
| Image generation, audio, video | Planned |

## Requirements

- iOS 13.0+ / macOS 10.15+
- Xcode 16.0+
- Swift 6.0+

## Installation

In Xcode, choose **File > Add Package Dependencies**, enter the repository URL and select the `main` branch:

```
https://github.com/sarathdev/AIRouterSDK
```

Or add it to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/sarathdev/AIRouterSDK", branch: "main")
],
targets: [
    .target(name: "MyApp", dependencies: ["AIRouterSDK"])
]
```

There are no version tags yet, so depend on a branch for now.

## Getting started

### 1. Get an API key

Create a key at [openrouter.ai](https://openrouter.ai/) under **Keys**.

### 2. Create a client

```swift
import AIRouterSDK

let client = OpenRouterClient(apiKey: apiKey)
```

Load `apiKey` from the Keychain, from your own backend, or from an environment variable. See [Security](#security).

### 3. Send a chat completion

```swift
let response = try await client.chat.completions.create(
    model: "openai/gpt-4o",
    messages: [
        .system("You are a helpful assistant."),
        .user("Explain Swift concurrency in two sentences.")
    ]
)

print(response.firstContent ?? "")
```

Model names are plain strings in `author/model` form. Browse them at [openrouter.ai/models](https://openrouter.ai/models) or fetch them with [`client.models.list()`](#model-discovery). The SDK does not ship a model list, because the catalogue changes constantly.

## Configuration

```swift
let configuration = OpenRouterConfiguration(
    apiKey: apiKey,
    attribution: AppAttribution(
        siteURL: URL(string: "https://example.com"),
        title: "My App"
    ),
    additionalHeaders: ["X-Request-Source": "ios"],
    requestTimeout: 120
)

let client = OpenRouterClient(configuration: configuration)
```

| Option | Purpose |
| --- | --- |
| `apiKey` | Your OpenRouter key |
| `baseURL` | Defaults to `https://openrouter.ai/api/v1`; change it to route through your own proxy |
| `attribution` | Optional. Sent as `HTTP-Referer`, `X-OpenRouter-Title` and `X-OpenRouter-Categories` so your app is identified on openrouter.ai. Nothing is sent unless you set it |
| `additionalHeaders` | Extra headers on every request. They cannot override `Authorization` |
| `requestTimeout` | Seconds. `nil` uses the `URLSession` default. Long generations can need more than the default |

## Chat completions

### Request parameters

Build a `ChatCompletionRequest` when you need more than a model and messages. Only the properties you set are sent.

```swift
var request = ChatCompletionRequest(
    model: "openai/gpt-4o",
    messages: [.user("Write a haiku about the sea.")]
)
request.temperature = 0.7
request.maxCompletionTokens = 200
request.stop = ["\n\n"]
request.seed = 42

let response = try await client.chat.completions.create(request)
```

Available properties: `temperature`, `topP`, `topK`, `topA`, `minP`, `maxCompletionTokens`, `maxTokens`, `stop`, `frequencyPenalty`, `presencePenalty`, `repetitionPenalty`, `seed`, `logprobs`, `topLogprobs`, `responseFormat`, `tools`, `toolChoice`, `parallelToolCalls`, `models`, `sessionID`, `user`.

Not every model supports every parameter. OpenRouter ignores the ones a model does not support.

### Reading the response

```swift
let response = try await client.chat.completions.create(request)

for choice in response.choices {
    print(choice.message.content ?? "")
    print(choice.finishReason?.rawValue ?? "")        // "stop", "length", "tool_calls", ...
    print(choice.nativeFinishReason ?? "")            // the provider's own value
}

if let usage = response.usage {
    print(usage.promptTokens ?? 0, usage.completionTokens ?? 0, usage.totalTokens ?? 0)
    print(usage.cost ?? 0)                            // credits
}

print(response.model)                                 // the model that actually answered
```

`content` is `nil` when the model replies with tool calls only. A reasoning model that uses its whole token budget on reasoning returns `finishReason == .length` with empty content; raise `maxCompletionTokens` in that case.

### Multi-turn conversations

The API is stateless. Keep the history yourself and send it each time.

```swift
var messages: [ChatMessage] = [
    .system("You are a concise travel guide."),
    .user("Suggest one thing to do in Doha.")
]

let first = try await client.chat.completions.create(model: "openai/gpt-4o", messages: messages)

if let reply = first.choices.first?.message {
    messages.append(ChatMessage(reply))
}
messages.append(.user("And somewhere to eat nearby?"))

let second = try await client.chat.completions.create(model: "openai/gpt-4o", messages: messages)
```

### Image input

Send text and images together as content parts. The model must accept image input.

```swift
let message = ChatMessage.user([
    .text("What is in this picture?"),
    .imageURL("https://example.com/photo.jpg"),
    .imageData(pngData, mimeType: "image/png")
])

let response = try await client.chat.completions.create(model: "openai/gpt-4o", messages: [message])
```

For part types the SDK does not model yet, use `.raw(...)` with the JSON the API expects.

## Streaming

`stream` returns an `AsyncThrowingStream` of chunks. Each chunk carries the new text since the previous one.

```swift
let request = ChatCompletionRequest(
    model: "openai/gpt-4o",
    messages: [.user("Write a short story about a lighthouse.")]
)

for try await chunk in client.chat.completions.stream(request) {
    print(chunk.firstContent ?? "", terminator: "")
}
```

Use `ChatCompletionAccumulator` when you also want the finished message, token usage or tool calls:

```swift
var accumulator = ChatCompletionAccumulator()

for try await chunk in client.chat.completions.stream(request) {
    print(chunk.firstContent ?? "", terminator: "")
    accumulator.add(chunk)
}

print(accumulator.content)                           // the full text
print(accumulator.finishReason?.rawValue ?? "")
print(accumulator.usage?.totalTokens ?? 0)           // arrives in the last chunk
print(accumulator.toolCalls)                         // assembled from fragments, never executed
```

Things worth knowing:

- **Usage** arrives in the final chunk. That chunk repeats the finish reason with an empty delta, so treat it as accounting, not as a second end of the response.
- **Tool calls** are streamed as fragments of a JSON string. The accumulator joins them; with tools in play, wait for the stream to end before reading `toolCalls`.
- **Errors before streaming starts** (bad key, no credits, invalid request) are thrown before any chunk, with the usual categories.
- **Errors after streaming starts** are thrown part-way through with category `.streaming`. Chunks you already received are still valid, so decide whether to keep or discard the partial text.
- **Reasoning text**, where a model and provider stream it, is in `chunk.choices.first?.delta.reasoning` and `accumulator.reasoning`.

To stop a stream early, cancel the task that is reading it:

```swift
let task = Task {
    for try await chunk in client.chat.completions.stream(request) {
        print(chunk.firstContent ?? "", terminator: "")
    }
}

task.cancel()
```

Cancelling closes the connection. Some providers stop generating and billing at that point and some carry on; OpenRouter's [streaming docs](https://openrouter.ai/docs/api/reference/streaming) list which.

## Model discovery

```swift
let catalogue = try await client.models.list()

for model in catalogue.data {
    print(model.id, model.contextLength ?? 0)
}

let model = catalogue.data.first { $0.id == "openai/gpt-4o" }
```

Filter on the server, or inspect what each model can do:

```swift
let toolModels = try await client.models.list(
    ModelListQuery(supportedParameters: ["tools"], sort: "newest")
)

let visionModels = toolModels.data.filter { $0.accepts(input: "image") }
let freeModels = toolModels.data.filter { $0.pricing?.isFree == true }

let gpt4o = try await client.models.get("openai/gpt-4o")
print(gpt4o.supports(parameter: "response_format"))
print(gpt4o.pricing?.promptPrice ?? 0)               // US dollars per prompt token
```

With no filter the API returns text-output models. Pass `outputModalities: ["image"]`, or `["all"]`, for others. Pagination is opt-in through `limit` and `offset`. A model with a non-nil `expirationDate` is scheduled for removal.

## Tool calling

The SDK reports the tool calls a model asks for. It never runs them; your code decides what to execute.

```swift
let weatherTool = ToolDefinition.function(
    name: "get_weather",
    description: "Returns the current weather for a city.",
    parameters: [
        "type": "object",
        "properties": ["city": ["type": "string"]],
        "required": ["city"]
    ]
)

var messages: [ChatMessage] = [.user("What's the weather in Doha?")]
var request = ChatCompletionRequest(model: "openai/gpt-4o", messages: messages)
request.tools = [weatherTool]
request.toolChoice = .auto

let response = try await client.chat.completions.create(request)

if let reply = response.choices.first?.message, let calls = reply.toolCalls {
    messages.append(ChatMessage(reply))

    for call in calls {
        let arguments = try call.decodedArguments()          // JSONValue
        let city = arguments["city"]?.stringValue ?? ""
        let result = lookUpWeather(city)                     // your code
        messages.append(.tool(result, toolCallID: call.id))
    }

    request.messages = messages                              // keep `tools` on the follow-up
    let final = try await client.chat.completions.create(request)
    print(final.firstContent ?? "")
}
```

`toolChoice` accepts `.auto`, `.required`, `.disabled` (sent as `"none"`) and `.function("name")`. Models can produce arguments that are not valid JSON, so `decodedArguments()` throws; validate before acting on them.

## Structured outputs

```swift
var request = ChatCompletionRequest(
    model: "openai/gpt-4o",
    messages: [.user("Give me the capital of Qatar.")]
)
request.responseFormat = .jsonSchema(
    name: "capital",
    schema: [
        "type": "object",
        "properties": ["city": ["type": "string"]],
        "required": ["city"],
        "additionalProperties": false
    ],
    strict: true
)

let response = try await client.chat.completions.create(request)
let json = response.firstContent ?? "{}"
```

Use `.jsonObject` for any valid JSON without a schema. Support for structured outputs is decided per provider, so the same model can behave differently depending on who serves it. To route only to providers that honour the format, set `request.provider = ProviderPreferences(requireParameters: true)`.

## Routing

OpenRouter has two separate fallback layers, and the SDK keeps them separate.

**Model fallbacks** switch to a different model when the first one fails:

```swift
request.models = ["anthropic/claude-sonnet-4", "google/gemini-2.5-flash"]
```

**Provider routing** chooses which provider serves a given model:

```swift
request.provider = ProviderPreferences(
    order: ["openai", "azure"],
    allowFallbacks: false,
    requireParameters: true,
    dataCollection: .deny
)
```

Or let OpenRouter pick by price, speed or latency, within limits you set:

```swift
request.provider = ProviderPreferences(
    ignore: ["some-provider"],
    sort: .throughput,
    maxPrice: .init(prompt: 1, completion: 2),          // US dollars per million tokens
    preferredMaxLatency: .value(3)                      // seconds
)
```

| Option | Effect |
| --- | --- |
| `order` | Providers to try, in order |
| `allowFallbacks` | `false` stops OpenRouter using providers outside `order` |
| `requireParameters` | Only providers that support every parameter you sent |
| `dataCollection` | `.deny` excludes providers that may store or train on your data |
| `zdr` | Only Zero Data Retention endpoints |
| `only` / `ignore` | Allow or skip specific providers |
| `quantizations` | Allowed quantization levels |
| `sort` | `.price`, `.throughput` or `.latency`; bypasses default routing |
| `maxPrice` | A hard ceiling. The request fails if no provider meets it |
| `preferredMinThroughput` / `preferredMaxLatency` | Preferences that reorder providers but never block a request |

Provider slugs and option details are in OpenRouter's [provider selection docs](https://openrouter.ai/docs/guides/routing/provider-selection). Options the SDK does not model yet go in `additionalOptions`.

**Sticky routing** keeps a conversation on one provider:

```swift
request.sessionID = "conversation-42"
```

**Anything else.** `extraBody` sends top-level parameters the SDK does not model yet, such as `reasoning` or `plugins`. If a typed property and `extraBody` set the same key, the typed property wins.

```swift
request.extraBody = ["reasoning": ["effort": "high"]]
```

## Error handling

Every failure is thrown as an `OpenRouterError`.

```swift
do {
    let response = try await client.chat.completions.create(request)
    print(response.firstContent ?? "")
} catch let error as OpenRouterError {
    switch error.category {
    case .authentication:
        print("Check the API key.")
    case .insufficientCredits:
        print("Add credits to the OpenRouter account.")
    case .rateLimited, .noAvailableProvider:
        print("Retry after \(error.retryAfter ?? 1) seconds.")
    case .network, .timeout:
        print("Connection problem: \(error.message)")
    default:
        print(error.message)
    }
}
```

| Category | When |
| --- | --- |
| `invalidConfiguration` | Empty API key or unusable base URL |
| `invalidRequest` | HTTP 400 and other 4xx |
| `authentication` | HTTP 401 |
| `insufficientCredits` | HTTP 402 |
| `forbidden` | HTTP 403: permissions, guardrail or moderation |
| `timeout` | HTTP 408 or a local timeout |
| `rateLimited` | HTTP 429 |
| `providerFailure` | HTTP 502, or an error returned inside an HTTP 200 |
| `noAvailableProvider` | HTTP 503 |
| `server` | Other 5xx |
| `network` | The request did not reach OpenRouter |
| `decoding` | The response body was not what the SDK expected |
| `cancelled` | The task was cancelled |

Each error also carries `httpStatus`, `code`, `message`, `errorType` and `metadata` from OpenRouter's error body, plus `retryAfter` (the `Retry-After` header), `generationID` (the `X-Generation-Id` header) and the `underlying` error.

OpenRouter can report a failure inside an HTTP 200 once generation has started. The SDK checks for that and throws, so a successful return always means a real completion.

The SDK does not retry automatically. Chat requests cost credits and are not idempotent, so retry decisions are left to your app.

## Cancellation

Requests follow Swift task cancellation. Cancelling the task cancels the network request and throws an `OpenRouterError` with category `.cancelled`.

```swift
let task = Task {
    try await client.chat.completions.create(model: "openai/gpt-4o", messages: [.user("Hi")])
}

task.cancel()
```

Cancelling a non-streaming request stops your app waiting, but the model may finish the generation on OpenRouter's side and you can still be billed for it. See [Streaming](#streaming) for cancelling a stream.

## Custom transport and testing

`OpenRouterClient` sends requests through a `Transport`. The default wraps `URLSession`:

```swift
let session = URLSession(configuration: .ephemeral)
let client = OpenRouterClient(apiKey: apiKey, transport: URLSessionTransport(session: session))
```

Provide your own to add logging, use another networking stack, or return canned responses in tests:

```swift
struct CannedTransport: Transport {
    let body: Data

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (body, response)
    }
}

let client = OpenRouterClient(apiKey: "test", transport: CannedTransport(body: fixture))
```

A transport that only implements `data(for:)` also works with `stream`: the whole body is delivered as one chunk. Implement `stream(for:)` as well if your transport should deliver data incrementally.

The SDK's own tests run entirely offline this way. Run them with `swift test`.

## Security

- Never hardcode an API key or commit one to source control. A key shipped inside an app binary can be extracted.
- For production apps, keep the key on your own server and proxy requests to OpenRouter. Point the SDK at the proxy with `baseURL`.
- If the key must live on the device, store it in the Keychain and give it a credit limit in the OpenRouter dashboard.
- `OpenRouterConfiguration` redacts the key from `print`, string interpolation and `dump`, and `OpenRouterError` never contains request headers.
- If a key leaks, revoke it in the OpenRouter dashboard immediately.

## Migrating from `AIRouterClient`

`AIRouterClient` still compiles but is deprecated and will be removed in 1.0.

Before:

```swift
let client = AIRouterClient(apiKey: apiKey)
let response = try await client.sendPrompt("Tell me a joke", model: .deepseek, temperature: 0.7, maxTokens: 1000)
print(response.content)
```

After:

```swift
let client = OpenRouterClient(apiKey: apiKey)

var request = ChatCompletionRequest(model: "deepseek/deepseek-chat", messages: [.user("Tell me a joke")])
request.temperature = 0.7
request.maxCompletionTokens = 1000

let response = try await client.chat.completions.create(request)
print(response.firstContent ?? "")
```

| Old | New |
| --- | --- |
| `AIRouterClient` | `OpenRouterClient` |
| `sendPrompt(_:model:temperature:maxTokens:)` | `chat.completions.create(_:)` |
| `AIModel` enum | Any model string |
| `AIResponse.content` | `response.firstContent` or `response.choices` |
| `AIResponse.usage` | `response.usage` (optional, with more detail) |
| `AIError` | `OpenRouterError` and its `category` |
| `NetworkManager(session:)` | `URLSessionTransport(session:)` |

Behaviour changes to be aware of:

- `temperature` and the token limit are no longer sent unless you set them. The old client always sent `0.7` and `1000`.
- The SDK no longer sends `HTTP-Referer: AIRouterSDK/1.0.0`. Set `attribution` if you want your app identified.

## Contributing

1. Fork the repository
2. Create a branch (`git checkout -b feature/my-change`)
3. Make sure `swift build` and `swift test` pass
4. Open a pull request

Please report bugs and requests on [GitHub Issues](https://github.com/sarathdev/AIRouterSDK/issues).

## License

AIRouterSDK is available under the MIT license. See [LICENSE](LICENSE).

## Contact

- Sarath Sasi, sskumbalath@gmail.com
- Project: https://github.com/sarathdev/AIRouterSDK
- OpenRouter API documentation: https://openrouter.ai/docs
