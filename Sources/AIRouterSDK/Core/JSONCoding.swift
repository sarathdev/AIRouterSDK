import Foundation

/// The JSON encoder and decoder settings shared by every endpoint.
///
/// Models declare explicit `CodingKeys`, so no key conversion strategy is applied.
enum JSONCoding {
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        // Sorted keys keep request bodies deterministic, which makes them testable.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        JSONDecoder()
    }
}
