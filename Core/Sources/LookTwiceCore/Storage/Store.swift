import Foundation

/// Everything the app keeps besides the two journals. It holds no images, thumbnails or feature prints.
///
/// Calls are synchronous and are made from one actor at a time per kind of record. A SQLite store can
/// replace the SwiftData one if batch writes prove slow.
public protocol Store: Sendable {
    func rows() throws -> [AssetRow]
    func save(rows: [AssetRow]) throws
    func remove(rows: Set<ItemID>) throws

    func distances() throws -> [PairDistance]
    func save(distances: [PairDistance]) throws
    func remove(distances: Set<ItemPair>) throws

    func groups() throws -> [PhotoGroup]
    func save(groups: [PhotoGroup]) throws
    func remove(groups: Set<PhotoGroup.ID>) throws

    func decisions() throws -> [Decision]
    func save(decisions: [Decision]) throws
    func remove(decisions: Set<ItemID>) throws

    func appState() throws -> AppState?
    func save(appState: AppState) throws

    /// Erases every record above, the app state included.
    func erase() throws
}

/// Two photos the similarity pass compared, in identifier order.
public struct ItemPair: Hashable, Codable, Sendable {
    public let first: ItemID
    public let second: ItemID

    public init(_ a: ItemID, _ b: ItemID) {
        (first, second) = a < b ? (a, b) : (b, a)
    }

    public func contains(_ item: ItemID) -> Bool { first == item || second == item }
}

public struct PairDistance: Hashable, Codable, Sendable {
    public let pair: ItemPair
    public let distance: Double
    public let revision: Int

    public init(pair: ItemPair, distance: Double, revision: Int) {
        self.pair = pair
        self.distance = distance
        self.revision = revision
    }
}

/// Settings and progress. Losing Photos access erases them with everything else.
public struct AppState: Hashable, Codable, Sendable {
    public var historyToken: HistoryToken?
    public var accessLastSeen: PhotosAccess?
    /// The answer to the Shared Library question. nil means it has not been asked, or has to be asked again.
    public var sharesLibrary: Bool?
    public var level: GroupingLevel = .standard
    public var months: [YearMonth: MonthProgress] = [:]
    /// Shown once each, and dropped when the user has seen them.
    public var notices: [Notice] = []

    public init() {}
}

public struct YearMonth: Hashable, Codable, Sendable, Comparable, CodingKeyRepresentable {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month], from: date)
        year = parts.year ?? 0
        month = parts.month ?? 0
    }

    public static func < (a: YearMonth, b: YearMonth) -> Bool { (a.year, a.month) < (b.year, b.month) }

    public var codingKey: any CodingKey { Key(stringValue: "\(year)-\(month)") }
    public init?(codingKey: some CodingKey) {
        let parts = codingKey.stringValue.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        self.init(year: parts[0], month: parts[1])
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

/// The items of one month the user has already swiped, the latest last. Undo goes back through them.
public struct MonthProgress: Hashable, Codable, Sendable {
    public var reviewed: [ItemID]
    public init(reviewed: [ItemID] = []) { self.reviewed = reviewed }
}
