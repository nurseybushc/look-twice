import LookTwiceCore
import SwiftUI

/// Nothing is left in this month: what came of it, and where to go from here.
struct MonthEnd: View {
    let month: MonthReview.Month
    let run: MonthRun
    let undo: MonthUndo

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        let result = run.result(in: session)
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Spacer()
                    undo
                }
                VStack(spacing: 8) {
                    Image(systemName: result.isEmpty ? "lock.fill" : "checkmark.circle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(result.isEmpty ? "Nothing to go through in \(month.name)" : "You went through \(month.name)")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($isRead)
                    if result.kept > 0 { Text("\(result.kept) items kept") }
                    // Of this month alone. The queue can hold more.
                    if result.queued > 0 { Text("\(result.queued) items queued for deletion") }
                    if result.stale > 0 { Text("\(result.stale) items need another look") }
                    LockedNote(month: month)
                }
                .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    if let following {
                        Button("Go on with \(following.name)") {
                            navigator.back()
                            navigator.open(.month(following.month, start: following.start))
                        }
                        .buttonStyle(.roomy(prominent: true, wide: true))
                        .key(.next)
                        // Or the key would go on to the month that was the next one first.
                        .id(following.id)
                    }
                    if result.queued + result.stale > 0 {
                        Button("Open the delete queue") { navigator.go(to: .queue) }
                            .key(.review)
                    }
                    if result.kept > 0 {
                        Button("Review again") { Task { await run.startOver(in: session) } }.key(.checkAgain)
                    }
                }
                .buttonStyle(.roomy(wide: true))
            }
            .frame(maxWidth: 420)
            .padding(.horizontal)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .onAppear { isRead = true }
    }

    /// The nearest earlier month with something left, else the newest one.
    private var following: MonthReview.Month? {
        let open = session.overview.months.months.filter { !$0.left.isEmpty && $0.id != month.id }
        return open.first { $0.start < month.start } ?? open.first
    }
}

/// How many items of the month were left out, and why.
struct LockedNote: View {
    let month: MonthReview.Month
    @Environment(Session.self) private var session
    @State private var reasons: [Lock] = []

    var body: some View {
        // A clear view when there is nothing to say, so that the question below is still asked.
        ZStack {
            if month.locked > 0 {
                VStack(spacing: 2) {
                    Text("\(month.locked) locked items are left out.")
                    ForEach(reasons, id: \.self) { Text($0.line) }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .task(id: Question(month: month, locks: session.queue.locks)) {
            guard month.locked > 0 else { return reasons = [] }
            let passed = session.status.app.months[month.month]?.reviewed ?? []
            reasons = await Self.reasons(in: month.span, session.index.rows, session.queue, passed: passed)
        }
    }

    private struct Question: Equatable {
        let month: MonthReview.Month
        let locks: Locks
    }

    /// Looks through the whole index, so it does that away from the screen. A queued item is not left out, although it
    /// is locked while Photos is asked about it.
    @concurrent private nonisolated static func reasons(
        in span: Range<Date>, _ rows: [ItemID: AssetRow], _ queue: QueueState, passed: Set<ItemID>
    ) async -> [Lock] {
        rows.values.reduce(into: Set<Lock>()) { found, row in
            let isQueued = queue.decisions[row.id].map { $0.stale == nil } ?? false
            if row.isTaken(in: span), !isQueued, !passed.contains(row.id) { found.formUnion(queue.locks.on(row)) }
        }.sorted()
    }
}
