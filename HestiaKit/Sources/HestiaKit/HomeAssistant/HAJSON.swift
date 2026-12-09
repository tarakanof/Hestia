import Foundation

/// Any JSON value, as Home Assistant sends it. Decoding never guesses: callers
/// check the shape they need and fail closed when it isn't there.
public enum HAJSON: Equatable, Sendable, Decodable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([HAJSON])
    case object([String: HAJSON])

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let bool = try? value.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let string = try? value.decode(String.self) {
            self = .string(string)
        } else if let array = try? value.decode([HAJSON].self) {
            self = .array(array)
        } else {
            self = .object(try value.decode([String: HAJSON].self))
        }
    }

    /// Parses one message; anything that isn't JSON is malformed.
    static func parse(_ text: String) throws -> HAJSON {
        do {
            return try JSONDecoder().decode(HAJSON.self, from: Data(text.utf8))
        } catch {
            throw HALinkError.malformed
        }
    }

    public subscript(key: String) -> HAJSON? {
        if case .object(let object) = self { return object[key] }
        return nil
    }

    public var string: String? {
        if case .string(let string) = self { return string }
        return nil
    }

    public var object: [String: HAJSON]? {
        if case .object(let object) = self { return object }
        return nil
    }

    public var array: [HAJSON]? {
        if case .array(let array) = self { return array }
        return nil
    }

    /// A whole number, as message IDs are.
    var integer: Int? {
        guard case .number(let number) = self, number.rounded() == number,
              abs(number) < 1e15
        else { return nil }
        return Int(number)
    }
}
