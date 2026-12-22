import LookTwiceCore
import SwiftUI

/// What the user can say about the item on screen.
enum MonthAnswer {
    case delete, keep
}

/// How far the user has come in one month. The session keeps it, because the screen can go at any moment, also while an
/// answer is on its way: the user leaves the month, or a window that is resized gets the other layout.
@Observable
final class MonthRun {
    private let month: YearMonth
    private let span: Range<Date>
    /// The items to go through, and nil until the whole month is known. An answer never moves one, and an item that
    /// comes in later goes to the end.
    private(set) var order: [ItemID]?
    /// Where the item on screen is in that order.
    private var place = 0
    /// What has its answer from here, the latest last. Undo goes back through it.
    private var answered: [ItemID]
    /// The answer that came last. The card it was about reads it as it leaves, when it is no longer updated.
    @ObservationIgnored private(set) var last: (item: ItemID, answer: MonthAnswer, at: ContinuousClock.Instant)?
    private var isActing = false
    /// When the item on screen came up, or when a tap came too early for it. Until it had a moment to be seen, a tap
    /// was meant for the one before.
    private var cameUp = ContinuousClock.now

    /// - Parameter answered: what the store knows from before the app was started.
    init(_ month: MonthReview.Month, answered: [ItemID]) {
        self.month = month.month
        span = month.span
        self.answered = answered
    }

    /// The item on screen and the one after it. Neither has an answer yet, and both can be queued.
    func upcoming(in session: Session) -> [ItemID] {
        guard let order else { return [] }
        let passed = passed(in: session)
        return Array((order[place...] + order[..<place]).lazy.filter { item in
            guard let row = session.index.rows[item], !passed.contains(item) else { return false }
            return !session.isQueued(item) && session.locks(on: row).isEmpty
        }.prefix(2))
    }

    func position(of item: ItemID) -> Int { (order?.firstIndex(of: item) ?? 0) + 1 }

    /// Takes in what is left of the month. What has left the month or the library leaves the order too, and the place
    /// moves with what was before it.
    func takeIn(_ left: [ItemID], in session: Session) {
        let rows = session.index.rows
        func isHere(_ item: ItemID) -> Bool { rows[item]?.isTaken(in: span) ?? false }
        let before = order ?? [], known = Set(before)
        place = before[..<place].count(where: isHere)
        order = (before + left.filter { !known.contains($0) }).filter(isHere)
        answered.removeAll { !isHere($0) }
    }

    /// Another item comes up: the one before has its answer, or it is gone or locked. For a protected item the answer
    /// comes from the question, so this is where it is noted, also when the month is opened again.
    func show(_ item: ItemID?, in session: Session, at now: ContinuousClock.Instant = .now) {
        cameUp = now
        guard let order else { return }
        if order.indices.contains(place), order[place] != item { settle(order[place], in: session) }
        if let item, let index = order.firstIndex(of: item) { place = index }
    }

    // MARK: Answers

    /// Asks the queue. The review moves on once the queue says that the item is really queued or kept, so a
    /// protected item waits for the second tap, and a refusal changes nothing.
    /// - Parameter item: the one the user saw. If that is no longer the one on screen, nothing happens.
    func take(
        _ answer: MonthAnswer, on item: ItemID, in session: Session, at now: ContinuousClock.Instant = .now
    ) async {
        let seen = now - cameUp
        // Also when this one comes too early, or a key that is held down would answer one item after the other.
        cameUp = now
        guard !isActing, item == upcoming(in: session).first, seen > Taps.pause else { return }
        // iOS waits 0.4 seconds before it repeats a key, and by then the next item has been on screen for long enough.
        if let last, last.answer == answer, now - last.at < Taps.pause * 2 { return }
        isActing = true
        defer { isActing = false }
        last = (item, answer, now)
        switch answer {
        case .delete:
            await session.delete(item, from: .months)
            session.catchUp()
            guard session.isQueued(item) else { return }
        case .keep:
            await session.keep(item)
            session.catchUp()
            guard session.queue.decisions[item] == nil else { return }
        }
        // It stays reviewed when the user takes it out of the queue later.
        await session.engine.setReviewed(true, [item], in: month)
        session.catchUp()
        settle(item, in: session)
    }

    /// Notes that an item has its answer. What another screen decided is no answer here.
    private func settle(_ item: ItemID, in session: Session) {
        let decision = session.queue.decisions[item], isPassed = passed(in: session).contains(item)
        let isAnswered = decision.map { $0.source == .months && $0.stale == nil } ?? isPassed
        guard isAnswered, !answered.contains(item) else { return }
        answered.append(item)
        // It was queued by the answer to a question.
        if !isPassed { Task { await session.engine.setReviewed(true, [item], in: month) } }
    }

    private func passed(in session: Session) -> Set<ItemID> { Set(session.status.app.months[month]?.reviewed ?? []) }

    // MARK: Undo

    func canUndo(in session: Session) -> Bool { answered.contains { canTakeBack($0, in: session) } }

    /// The answer to an item that is gone went with it, and what another screen has decided since stands.
    private func canTakeBack(_ item: ItemID, in session: Session) -> Bool {
        guard session.index.rows[item] != nil else { return false }
        return session.queue.decisions[item].map { $0.source == .months } ?? true
    }

    func undo(in session: Session) async {
        guard !isActing, let item = answered.last(where: { canTakeBack($0, in: session) }) else { return }
        isActing = true
        defer { isActing = false }
        await session.keep(item)
        session.catchUp()
        guard session.queue.decisions[item] == nil else { return }
        await session.engine.setReviewed(false, [item], in: month)
        session.catchUp()
        answered.removeAll { $0 == item }
        // An answer from before the app was started is in no order yet.
        if let index = order?.firstIndex(of: item) { place = index } else { order?.insert(item, at: place) }
    }

    /// Goes through the kept items once more. The queued ones have their answer in the queue.
    func startOver(in session: Session, at now: ContinuousClock.Instant = .now) async {
        // On a small screen this button comes up where the last answer was tapped.
        guard !isActing, now - cameUp > Taps.pause else { return }
        isActing = true
        defer { isActing = false }
        let rows = session.index.rows
        let again = passed(in: session).compactMap { rows[$0] }
            .filter { $0.isTaken(in: span) && !session.isQueued($0.id) }
            .sorted { ($0.capturedAt ?? .distantPast, $0.id) < ($1.capturedAt ?? .distantPast, $1.id) }
            .map(\.id)
        // A second press finds none, and must not empty the order of the first.
        guard !again.isEmpty else { return }
        (order, place, answered) = (again, 0, [])
        await session.engine.setReviewed(false, again, in: month)
    }

    // MARK: The end

    /// What came of the month, on whatever screen its items were decided.
    struct Result: Equatable {
        var kept = 0
        var queued = 0
        var stale = 0
        var isEmpty: Bool { kept + queued + stale == 0 }
    }

    func result(in session: Session) -> Result {
        let decisions = session.queue.decisions
        return passed(in: session).union(decisions.keys).reduce(into: Result()) { result, item in
            guard session.index.rows[item]?.isTaken(in: span) == true else { return }
            guard let decision = decisions[item] else { return result.kept += 1 }
            // One that Photos was asked about waits for the answer, whatever has changed about it since.
            if decision.stale == nil || session.queue.locks.unresolved.contains(item) {
                result.queued += 1
            } else {
                result.stale += 1
            }
        }
    }
}

nonisolated extension MonthReview.Month {
    /// From its first moment to that of the next month. It is worked out once for any number of items.
    var span: Range<Date> {
        Calendar.current.dateInterval(of: .month, for: start).map { $0.start..<$0.end } ?? start..<start
    }
}

nonisolated extension AssetRow {
    func isTaken(in span: Range<Date>) -> Bool { capturedAt.map(span.contains) ?? false }
}
