import Foundation

/// The items that have a capture date, in capture order. The month review and the memory gaps go by this.
struct DatedItems {
    struct Item {
        let id: ItemID
        let capturedAt: Date
    }

    private(set) var items: [Item] = []

    private init() {}

    /// Items taken at the same moment go by identifier.
    init(_ rows: some Sequence<AssetRow>) {
        // Comparing tuples would copy both identifiers each time, which takes half as long again.
        items = rows.compactMap { row in row.capturedAt.map { Item(id: row.id, capturedAt: $0) } }
            .sorted { $0.capturedAt == $1.capturedAt ? $0.id < $1.id : $0.capturedAt < $1.capturedAt }
    }

    /// The same items by the day or month they were taken in, oldest first.
    ///
    /// Asking the calendar is the slow part, so an item goes with the one before it while it lies in the same
    /// day or month and the clocks have not changed in between. Where they go back over midnight, an hour of
    /// the old day comes after the new one has begun.
    func split(by unit: Calendar.Component, in calendar: Calendar) -> [(start: Date, dated: DatedItems)] {
        let zone = calendar.timeZone
        var parts: [Date: DatedItems] = [:]
        var span = DateInterval(start: .distantPast, duration: 0)
        var spanOffset = 0
        for item in items {
            let offset = zone.secondsFromGMT(for: item.capturedAt)
            if item.capturedAt < span.start || item.capturedAt >= span.end || offset != spanOffset {
                span = calendar.dateInterval(of: unit, for: item.capturedAt)
                    ?? DateInterval(start: item.capturedAt, duration: 0)
                spanOffset = offset
            }
            parts[span.start, default: DatedItems()].items.append(item)
        }
        return parts.sorted { $0.key < $1.key }.map { (start: $0.key, dated: $0.value) }
    }
}
