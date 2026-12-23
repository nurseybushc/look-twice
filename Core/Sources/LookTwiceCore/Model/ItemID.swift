import Foundation

/// A photo or video, named by the identifier Photos gave it. It means nothing on another device.
public struct ItemID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
}

extension ItemID: CodingKeyRepresentable {}

extension ItemID: Comparable {
    public static func < (a: ItemID, b: ItemID) -> Bool { a.rawValue < b.rawValue }
}

extension ItemID: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { rawValue = value }
}

extension ItemID: CustomStringConvertible {
    public var description: String { rawValue }
}
