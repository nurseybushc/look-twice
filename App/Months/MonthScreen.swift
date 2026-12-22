import LookTwiceCore
import SwiftUI

/// One month, one item at a time.
struct MonthScreen: View {
    let month: YearMonth
    /// When the month began. Without it, the newest month of that name is meant.
    var start: Date?

    @Environment(Session.self) private var session

    var body: some View {
        let named = session.overview.months.months.filter { $0.month == month }
        if let found = named.first(where: { $0.start == start }) ?? named.first {
            // What the screen holds belongs to one month.
            MonthPage(month: found).id(found.id)
        } else if session.isGathering {
            ProgressView()
        } else {
            Missing(title: "Nothing from this month can be found in your library any more.")
        }
    }
}

/// What the user can say about the item on screen.
enum MonthAnswer {
    case delete, keep
}

private struct MonthPage: View {
    let month: MonthReview.Month

    @Environment(Session.self) private var session
    /// The items to go through. An answer never moves one, and an item that comes in later goes to the end.
    @State private var order: [ItemID]?
    /// Where the item on screen is in that order.
    @State private var place = 0
    @State private var answers: [(item: ItemID, answer: MonthAnswer)] = []
    @State private var isActing = false
    /// When the item on screen came up. Until it had a moment to be seen, a tap was meant for the one before.
    @State private var cameUp = ContinuousClock.now
    @State private var way = CardWay()

    var body: some View {
        let upcoming = upcoming
        Group {
            if order == nil {
                ProgressView()
            } else if let row = upcoming.first.flatMap({ session.index.rows[$0] }) {
                MonthDeck(
                    month: month, row: row, next: upcoming.dropFirst().first, position: place + 1,
                    total: order?.count ?? 0, way: way, undo: undoButton
                ) { answer in Task { await take(answer, on: row.id) } }
            } else {
                MonthEnd(month: month, undo: undoButton, startOver: startOver)
            }
        }
        .navigationTitle(month.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: month.left, initial: true) { takeIn(month.left) }
        .onChange(of: upcoming.first) { before, now in
            if let before { settle(before) }
            if let now { place = order?.firstIndex(of: now) ?? 0 }
            cameUp = .now
        }
    }

    private var passed: Set<ItemID> { session.status.app.months[month.month]?.reviewed ?? [] }

    /// The item on screen and the one after it. Neither has an answer yet, and both can be queued.
    private var upcoming: [ItemID] {
        guard let order else { return [] }
        let passed = passed
        let from = min(place, order.count)
        return Array((order[from...] + order[..<from]).lazy.filter { item in
            guard let row = session.index.rows[item], !passed.contains(item) else { return false }
            return !session.isQueued(item) && session.locks(on: row).isEmpty
        }.prefix(2))
    }

    private func takeIn(_ left: [ItemID]) {
        let known = Set(order ?? [])
        order = (order ?? []) + left.filter { !known.contains($0) }
    }

    // MARK: Answers

    /// Asks the queue. The review moves on once the queue says that the item is really queued or kept, so a
    /// protected item waits for the second tap, and a refusal changes nothing.
    private func take(_ answer: MonthAnswer, on item: ItemID) async {
        guard !isActing, ContinuousClock.now - cameUp > .milliseconds(300) else { return }
        isActing = true
        defer { isActing = false }
        way.last = answer
        switch answer {
        case .delete:
            await session.delete(item, from: .months)
        case .keep:
            await session.keep(item)
            guard decision(on: item) == nil else { return }
            await session.engine.setReviewed(true, item, in: month.month)
        }
    }

    /// The review has moved past an item: with an answer, or because it is gone or locked.
    private func settle(_ item: ItemID) {
        if session.isQueued(item) {
            answers.append((item, .delete))
            Task { await session.engine.setReviewed(true, item, in: month.month) }
        } else if passed.contains(item) {
            answers.append((item, .keep))
        }
    }

    /// The queue's own word. What the session shows is a moment behind it.
    private func decision(on item: ItemID) -> Decision? { session.engine.queue.updates.value.decisions[item] }

    // MARK: Undo

    private var undoButton: MonthUndo {
        MonthUndo(isPossible: answers.contains { session.index.rows[$0.item] != nil }) { Task { await undo() } }
    }

    private func undo() async {
        guard !isActing else { return }
        isActing = true
        defer { isActing = false }
        answers.removeAll { session.index.rows[$0.item] == nil }
        guard let (item, answer) = answers.last else { return }
        if answer == .delete {
            await session.keep(item)
            guard decision(on: item) == nil else { return }
        }
        answers.removeLast()
        place = order?.firstIndex(of: item) ?? 0
        await session.engine.setReviewed(false, item, in: month.month)
    }

    /// Goes through the kept items once more. The queued ones have their answer in the queue.
    private func startOver() async {
        let rows = session.index.rows
        let again = passed.compactMap { rows[$0] }
            .filter { month.contains($0) && !session.isQueued($0.id) }
            .sorted { ($0.capturedAt ?? .distantPast, $0.id) < ($1.capturedAt ?? .distantPast, $1.id) }
            .map(\.id)
        order = again
        place = 0
        answers = []
        // In this order, so the first one is there at once.
        for item in again { await session.engine.setReviewed(false, item, in: month.month) }
    }
}

struct MonthUndo: View {
    let isPossible: Bool
    let action: () -> Void

    var body: some View {
        Button("Undo", systemImage: "arrow.uturn.backward", action: action)
            .buttonStyle(.roomy)
            .disabled(!isPossible)
            .keyboardShortcut(.undo)
    }
}

nonisolated extension MonthReview.Month {
    func contains(_ row: AssetRow) -> Bool {
        guard let taken = row.capturedAt, let span = Calendar.current.dateInterval(of: .month, for: start)
        else { return false }
        return taken >= span.start && taken < span.end
    }
}
