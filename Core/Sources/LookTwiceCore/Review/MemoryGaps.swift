import Foundation

/// The days and months that a list would leave without a photo or a video, as far as this app can see.
///
/// It is a reason to look again and has no effect on the list or on Confirm. When it names nothing, that says
/// no more than that nothing was found. Work it out again when the rows change while the list is shown.
public struct MemoryGaps: Hashable, Sendable {
    public struct Entry: Identifiable, Hashable, Sendable {
        public enum Span: Sendable { case day, month }

        public let span: Span
        /// When the day or month began.
        public let start: Date
        /// Everything the list takes from it, in capture order.
        public let items: [ItemID]

        /// A month and its first day begin at the same moment, and are never both listed.
        public var id: Date { start }
    }

    /// Months first, because they lose the most, and the newest first in each part.
    public let entries: [Entry]

    /// What the notice names before it is opened. It counts the rest.
    public var named: ArraySlice<Entry> { entries.prefix(StartingValues.memoryGapsShown) }
    public var unnamed: Int { entries.count - named.count }

    /// A day with nothing left but screenshots and screen recordings is empty, and a day that never held
    /// anything else has nothing to lose. An item without a capture date has no day at all.
    /// - Parameter items: the frozen list.
    public init(removing items: [ItemID], rows: [ItemID: AssetRow], calendar: Calendar) {
        let removed = Set(items)
        let counted = rows.values.lazy.filter { $0.traits.isDisjoint(with: [.screenshot, .screenRecording]) }
        var months: [Entry] = []
        var days: [Entry] = []
        for (start, dated) in DatedItems(counted).split(by: .month, in: calendar).reversed() {
            let gone = dated.items.count { removed.contains($0.id) }
            if gone == dated.items.count {
                months.append(Entry(span: .month, start: start, items: dated.items.map(\.id)))
            } else if gone > 0 {
                for (start, dated) in dated.split(by: .day, in: calendar).reversed()
                where dated.items.allSatisfy({ removed.contains($0.id) }) {
                    days.append(Entry(span: .day, start: start, items: dated.items.map(\.id)))
                }
            }
        }
        entries = months + days
    }
}
