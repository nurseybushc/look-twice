import Foundation

/// The library month by month, as the swipe review goes through it.
public struct MonthReview: Hashable, Sendable {
    public struct Month: Identifiable, Hashable, Sendable {
        /// Where the progress of this month is kept.
        public let month: YearMonth
        /// When the month began. This tells two months apart, and `month` does not: in the Japanese calendar the
        /// years start over with each era, so year 8 names both 1996 and 2026.
        public let start: Date
        /// What is left to go through, in capture order.
        public let left: [ItemID]
        /// Items already passed, or queued with a decision that still stands.
        public let reviewed: Int
        /// Items left out because they cannot be queued now.
        public let locked: Int
        /// Why, for all of them together.
        public let locks: Set<Lock>

        public var id: Date { start }
    }

    /// Every month that holds an item, newest first.
    public let months: [Month]
    /// How many items have no capture date, and so no month.
    public let undated: Int

    /// How many months have something left to review.
    public var monthsLeft: Int { months.count { !$0.left.isEmpty } }

    /// - Parameter progress: what the review has passed so far, from `AppState.months`.
    public init(
        rows: [ItemID: AssetRow], queue: QueueState, progress: [YearMonth: MonthProgress], calendar: Calendar
    ) {
        let dated = DatedItems(rows.values)
        undated = rows.count - dated.items.count
        months = dated.split(by: .month, in: calendar).reversed().map { start, inMonth in
            let month = YearMonth(start, calendar: calendar)
            let passed = Set(progress[month]?.reviewed ?? [])
            var left: [ItemID] = []
            var reviewed = 0
            var locked = 0
            var locks: Set<Lock> = []
            for item in inMonth.items {
                if passed.contains(item.id) || queue.decisions[item.id].map({ $0.stale == nil }) == true {
                    reviewed += 1
                } else if let row = rows[item.id], case let itsLocks = queue.locks.on(row), !itsLocks.isEmpty {
                    locked += 1
                    locks.formUnion(itsLocks)
                } else {
                    left.append(item.id)
                }
            }
            return Month(month: month, start: start, left: left, reviewed: reviewed, locked: locked, locks: locks)
        }
    }
}
