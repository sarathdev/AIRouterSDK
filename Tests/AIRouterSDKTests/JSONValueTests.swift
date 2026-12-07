import Foundation
import XCTest
@testable import AIRouterSDK

final class JSONValueTests: XCTestCase {
    private let json = Data(#"{"a":1,"b":1.5,"c":"x","d":[true,null],"e":{"f":2}}"#.utf8)
    private let expected: JSONValue = [
        "a": 1,
        "b": 1.5,
        "c": "x",
        "d": [true, nil],
        "e": ["f": 2]
    ]

    func testDecodesEveryJSONType() throws {
        let value = try JSONCoding.makeDecoder().decode(JSONValue.self, from: json)

        XCTAssertEqual(value, expected)
        XCTAssertEqual(value["a"]?.intValue, 1)
        XCTAssertEqual(value["a"]?.doubleValue, 1)
        XCTAssertEqual(value["b"]?.doubleValue, 1.5)
        XCTAssertNil(value["b"]?.intValue)
        XCTAssertEqual(value["c"]?.stringValue, "x")
        XCTAssertEqual(value["d"]?.arrayValue?.first?.boolValue, true)
        XCTAssertEqual(value["d"]?.arrayValue?.last?.isNull, true)
        XCTAssertEqual(value["e"]?["f"]?.intValue, 2)
        XCTAssertNil(value["missing"])
    }

    func testEncodingIsDeterministicAndRoundTrips() throws {
        let data = try JSONCoding.makeEncoder().encode(expected)

        XCTAssertEqual(String(decoding: data, as: UTF8.self), String(decoding: json, as: UTF8.self))
        XCTAssertEqual(try JSONCoding.makeDecoder().decode(JSONValue.self, from: data), expected)
    }

    func testEncoderDoesNotEscapeSlashes() throws {
        let data = try JSONCoding.makeEncoder().encode(JSONValue.string("openai/gpt-4o"))

        XCTAssertEqual(String(decoding: data, as: UTF8.self), #""openai/gpt-4o""#)
    }
}
