import Foundation

/// A JSON value. Scripts come in and traces go out as these.
public enum JSON: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])
}

/// A line that does not follow the protocol.
public struct Malformed: Error, Hashable {
    public let reason: String
    init(_ reason: String) { self.reason = reason }
}

// MARK: - Reading

extension JSON {
    public init(text: String) throws(Malformed) {
        do {
            self.init(try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed))
        } catch {
            throw Malformed("not JSON")
        }
    }

    private init(_ value: Any) {
        switch value {
        case let string as String: self = .string(string)
        // Foundation has one type for numbers and for truth values.
        case let number as NSNumber:
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        case let array as [Any]: self = .array(array.map { JSON($0) })
        case let object as [String: Any]: self = .object(object.mapValues { JSON($0) })
        default: self = .null
        }
    }

    func string() throws(Malformed) -> String {
        guard case .string(let string) = self else { throw Malformed("\(self) is not a text") }
        return string
    }
    func number() throws(Malformed) -> Double {
        guard case .number(let number) = self else { throw Malformed("\(self) is not a number") }
        return number
    }
    func bool() throws(Malformed) -> Bool {
        guard case .bool(let bool) = self else { throw Malformed("\(self) is neither true nor false") }
        return bool
    }
    func array() throws(Malformed) -> [JSON] {
        guard case .array(let array) = self else { throw Malformed("\(self) is not a list") }
        return array
    }
    func object() throws(Malformed) -> [String: JSON] {
        guard case .object(let object) = self else { throw Malformed("\(self) is not an object") }
        return object
    }

    /// One word out of a fixed set.
    func word<Value>(of words: [String: Value]) throws(Malformed) -> Value {
        guard case .string(let word) = self, let value = words[word] else {
            throw Malformed("\(self) is none of \(words.keys.sorted().joined(separator: ", "))")
        }
        return value
    }
}

// MARK: - Writing

extension JSON: CustomStringConvertible {
    /// The value on one line. The names in an object are in order, so equal values have equal texts.
    public var description: String {
        switch self {
        case .null: "null"
        case .bool(let bool): "\(bool)"
        case .number(let number): Int(exactly: number).map { "\($0)" } ?? "\(number)"
        case .string(let string): Self.quoted(string)
        case .array(let array): "[" + array.map(\.description).joined(separator: ", ") + "]"
        case .object(let object):
            "{" + object.sorted { $0.key < $1.key }.map { "\(Self.quoted($0)): \($1)" }.joined(separator: ", ") + "}"
        }
    }

    private static func quoted(_ text: String) -> String {
        var quoted = "\""
        for character in text.unicodeScalars {
            switch character {
            case "\"", "\\": quoted += "\\\(character)"
            case _ where character.value < 0x20: quoted += String(format: "\\u%04x", character.value)
            default: quoted.unicodeScalars.append(character)
            }
        }
        return quoted + "\""
    }
}
