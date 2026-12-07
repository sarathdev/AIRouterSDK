import Foundation

extension ChatCompletionsAPI {
    /// Sends a chat completion request and returns the response as it is generated.
    ///
    /// ```swift
    /// for try await chunk in client.chat.completions.stream(request) {
    ///     print(chunk.firstContent ?? "", terminator: "")
    /// }
    /// ```
    ///
    /// The request starts when this method is called. The stream throws ``OpenRouterError``:
    /// before any chunk if OpenRouter rejects the request, or part-way through with category
    /// ``OpenRouterError/Category/streaming`` if the provider fails after output has begun.
    ///
    /// To stop early, cancel the task that is iterating the stream. That closes the
    /// connection; whether the provider also stops generating (and billing) depends on the
    /// provider.
    public func stream(_ request: ChatCompletionRequest) -> AsyncThrowingStream<ChatCompletionChunk, any Error> {
        let client = self.client
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await Self.run(request, client: client) { chunk in
                        _ = continuation.yield(chunk)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: ResponseValidator.map(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Streams a chat completion with default parameters.
    public func stream(model: String, messages: [ChatMessage]) -> AsyncThrowingStream<ChatCompletionChunk, any Error> {
        stream(ChatCompletionRequest(model: model, messages: messages))
    }

    private static func run(
        _ request: ChatCompletionRequest,
        client: OpenRouterClient,
        emit: (ChatCompletionChunk) -> Void
    ) async throws {
        var streamingRequest = request
        streamingRequest.stream = true
        let body = try client.encodeBody(streamingRequest)

        let (response, bytes) = try await client.openStream(
            APIRequest(method: .post, path: "chat/completions", body: body, accept: "text/event-stream")
        )

        var parser = SSEParser()
        let decoder = JSONCoding.makeDecoder()
        let isSuccess = (200..<300).contains(response.statusCode)
        let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""

        // Errors raised before streaming starts arrive as an ordinary JSON body, not as
        // events. Read such a body whole and validate it like any other response.
        guard isSuccess, contentType.contains("text/event-stream") else {
            var collected = Data()
            for try await data in bytes {
                collected.append(data)
            }
            try ResponseValidator.validate(data: collected, response: response)

            let events = parser.feed(collected) + parser.finish()
            _ = try process(events, response: response, decoder: decoder, emit: emit)
            return
        }

        for try await data in bytes {
            if try process(parser.feed(data), response: response, decoder: decoder, emit: emit) {
                return
            }
        }
        _ = try process(parser.finish(), response: response, decoder: decoder, emit: emit)
    }

    /// Decodes and yields events. Returns `true` once the `[DONE]` marker has been seen.
    private static func process(
        _ events: [ServerSentEvent],
        response: HTTPURLResponse,
        decoder: JSONDecoder,
        emit: (ChatCompletionChunk) -> Void
    ) throws -> Bool {
        for event in events {
            if event.data == "[DONE]" {
                return true
            }
            let data = Data(event.data.utf8)

            if let error = ResponseValidator.streamError(in: data, response: response) {
                throw error
            }
            do {
                emit(try decoder.decode(ChatCompletionChunk.self, from: data))
            } catch {
                throw OpenRouterError(
                    category: .decoding,
                    message: "A streamed chunk from OpenRouter could not be decoded.",
                    httpStatus: response.statusCode,
                    generationID: response.value(forHTTPHeaderField: "X-Generation-Id"),
                    underlying: error
                )
            }
        }
        return false
    }
}
