import Foundation
import XCTest
@testable import AIRouterSDK

final class SSEParserTests: XCTestCase {
    private func parse(_ chunks: [Data]) -> [ServerSentEvent] {
        var parser = SSEParser()
        var events: [ServerSentEvent] = []
        for chunk in chunks {
            events += parser.feed(chunk)
        }
        events += parser.finish()
        return events
    }

    private func parse(_ text: String) -> [ServerSentEvent] {
        parse([Data(text.utf8)])
    }

    func testSingleEvent() {
        XCTAssertEqual(parse("data: hello\n\n"), [ServerSentEvent(data: "hello")])
    }

    func testMultipleEventsInOneChunk() {
        let events = parse("data: one\n\ndata: two\n\ndata: [DONE]\n\n")

        XCTAssertEqual(events.map(\.data), ["one", "two", "[DONE]"])
    }

    func testEventSplitAcrossChunksAtEveryByte() {
        let text = "data: {\"a\":1}\n\ndata: {\"b\":2}\n\n"
        let bytes = Array(text.utf8).map { Data([$0]) }

        XCTAssertEqual(parse(bytes), parse(text))
        XCTAssertEqual(parse(bytes).map(\.data), ["{\"a\":1}", "{\"b\":2}"])
    }

    func testMultiByteCharactersSplitAcrossChunks() {
        let text = "data: héllo 👋 مرحبا\n\n"
        let bytes = Array(text.utf8).map { Data([$0]) }

        XCTAssertEqual(parse(bytes).map(\.data), ["héllo 👋 مرحبا"])
    }

    func testCRLFAndCRLineEndings() {
        XCTAssertEqual(parse("data: one\r\n\r\ndata: two\r\n\r\n").map(\.data), ["one", "two"])
        XCTAssertEqual(parse("data: one\r\rdata: two\r\r").map(\.data), ["one", "two"])
    }

    func testCRLFSplitBetweenChunks() {
        let events = parse([Data("data: one\r".utf8), Data("\n\r".utf8), Data("\ndata: two\r\n\r\n".utf8)])

        XCTAssertEqual(events.map(\.data), ["one", "two"])
    }

    func testCommentsAreIgnored() {
        let events = parse(": OPENROUTER PROCESSING\n\n: OPENROUTER PROCESSING\n\ndata: hello\n\n")

        XCTAssertEqual(events.map(\.data), ["hello"])
    }

    func testMultipleDataLinesAreJoinedWithNewlines() {
        XCTAssertEqual(parse("data: line one\ndata: line two\n\n").map(\.data), ["line one\nline two"])
    }

    func testEventsWithoutDataAreNotDispatched() {
        XCTAssertEqual(parse("event: ping\n\n\n\ndata: real\n\n").map(\.data), ["real"])
    }

    func testFieldParsing() {
        let events = parse("event: update\nid: 42\ndata:no-space\nunknown: ignored\n\ndata:  two spaces\n\n")

        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events[0], ServerSentEvent(event: "update", data: "no-space", id: "42"))
        XCTAssertEqual(events[1], ServerSentEvent(event: nil, data: " two spaces", id: nil))
    }

    func testFinishFlushesEventMissingItsBlankLine() {
        XCTAssertEqual(parse("data: one\n\ndata: unterminated").map(\.data), ["one", "unterminated"])
    }

    func testParserHoldsNoStateBetweenEvents() {
        var parser = SSEParser()

        XCTAssertEqual(parser.feed(Data("event: a\ndata: one\n\n".utf8)), [ServerSentEvent(event: "a", data: "one")])
        XCTAssertEqual(parser.feed(Data("data: two\n\n".utf8)), [ServerSentEvent(data: "two")])
        XCTAssertEqual(parser.finish(), [])
    }
}
