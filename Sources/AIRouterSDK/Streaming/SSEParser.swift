import Foundation

/// One dispatched Server-Sent Event.
struct ServerSentEvent: Sendable, Equatable {
    /// The `event:` field, if the event had one.
    var event: String?
    /// The `data:` lines of the event, joined with newlines.
    var data: String
    /// The `id:` field, if the event had one.
    var id: String?
}

/// An incremental Server-Sent Events parser.
///
/// Network chunks do not line up with events, lines or even characters, so the parser works
/// on bytes: it splits lines on LF, CR or CRLF, decodes each *complete* line as UTF-8, and
/// dispatches an event at every blank line. Only the current line is buffered, so memory use
/// does not grow with the length of the stream.
struct SSEParser: Sendable {
    private var line: [UInt8] = []
    private var previousByteWasCR = false
    private var dataLines: [String] = []
    private var eventName: String?
    private var eventID: String?

    private static let lineFeed: UInt8 = 0x0A
    private static let carriageReturn: UInt8 = 0x0D

    /// Feeds the next bytes from the network and returns any events they completed.
    mutating func feed(_ data: Data) -> [ServerSentEvent] {
        var events: [ServerSentEvent] = []
        for byte in data {
            if byte == Self.lineFeed {
                if previousByteWasCR {
                    // The LF of a CRLF pair; the CR already ended the line.
                    previousByteWasCR = false
                    continue
                }
                endLine(into: &events)
            } else if byte == Self.carriageReturn {
                previousByteWasCR = true
                endLine(into: &events)
            } else {
                previousByteWasCR = false
                line.append(byte)
            }
        }
        return events
    }

    /// Call when the connection closes. Returns an event that was complete except for its
    /// terminating blank line.
    mutating func finish() -> [ServerSentEvent] {
        var events: [ServerSentEvent] = []
        if !line.isEmpty {
            endLine(into: &events)
        }
        dispatch(into: &events)
        return events
    }

    private mutating func endLine(into events: inout [ServerSentEvent]) {
        let text = String(decoding: line, as: UTF8.self)
        line.removeAll(keepingCapacity: true)

        if text.isEmpty {
            dispatch(into: &events)
            return
        }
        if text.hasPrefix(":") {
            // A comment, such as OpenRouter's ": OPENROUTER PROCESSING" keep-alive.
            return
        }

        let field: Substring
        var value: Substring
        if let colon = text.firstIndex(of: ":") {
            field = text[..<colon]
            value = text[text.index(after: colon)...]
            if value.hasPrefix(" ") {
                value = value.dropFirst()
            }
        } else {
            field = Substring(text)
            value = ""
        }

        switch field {
        case "data": dataLines.append(String(value))
        case "event": eventName = String(value)
        case "id": eventID = String(value)
        default: break
        }
    }

    private mutating func dispatch(into events: inout [ServerSentEvent]) {
        defer {
            dataLines.removeAll(keepingCapacity: true)
            eventName = nil
            eventID = nil
        }
        guard !dataLines.isEmpty else { return }
        events.append(ServerSentEvent(event: eventName, data: dataLines.joined(separator: "\n"), id: eventID))
    }
}
