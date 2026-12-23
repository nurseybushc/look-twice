import Foundation

/// The items of one kind, largest first. A lock or a protection does not keep an item off its list, because
/// whether it can be queued is for the queue to say.
public struct TriageList: Identifiable, Hashable, Sendable {
    public enum Kind: Sendable, CaseIterable {
        case videos, screenRecordings, screenshots, livePhotos, utility

        /// Where a decision made on this list comes from.
        public var source: DecisionSource {
            switch self {
            case .videos: .videos
            case .screenRecordings: .screenRecordings
            case .screenshots: .screenshots
            case .livePhotos: .livePhotos
            case .utility: .utility
            }
        }

        fileprivate init?(_ category: ItemCategory) {
            switch category {
            case .photos: return nil
            case .livePhotos: self = .livePhotos
            case .screenshots: self = .screenshots
            case .videos: self = .videos
            case .screenRecordings: self = .screenRecordings
            }
        }
    }

    public let kind: Kind
    /// Items of one size go by the later capture, then by identifier.
    public let items: [ItemID]
    public let total: SizeTotal

    public var id: Kind { kind }
    /// At least one of the sizes is an estimate, so the title must not promise an exact order.
    public var isRankedByEstimate: Bool { total.hasEstimates }

    /// Every list the app offers. With its gate closed there is no utility list.
    public static func all(rows: [ItemID: AssetRow], gates: Gates) -> [TriageList] {
        var found: [Kind: [Entry]] = [:]
        for row in rows.values {
            if let kind = Kind(row.category) { found[kind, default: []].append(Entry(row)) }
            if gates.utilityList, row.isUtility == true { found[.utility, default: []].append(Entry(row)) }
        }
        return Kind.allCases.filter { $0 != .utility || gates.utilityList }.map { TriageList($0, found[$0] ?? []) }
    }

    /// What a list is sorted by. Sorting the rows themselves takes more than twice as long.
    private struct Entry {
        let id: ItemID
        let size: ItemSize
        let capturedAt: Date

        init(_ row: AssetRow) {
            id = row.id
            size = row.size
            capturedAt = row.capturedAt ?? .distantPast
        }
    }

    private init(_ kind: Kind, _ entries: [Entry]) {
        self.kind = kind
        items = entries.sorted { a, b in
            if a.size.bytes != b.size.bytes { return a.size.bytes > b.size.bytes }
            return a.capturedAt == b.capturedAt ? a.id < b.id : a.capturedAt > b.capturedAt
        }.map(\.id)
        total = SizeTotal(entries.map(\.size))
    }
}
