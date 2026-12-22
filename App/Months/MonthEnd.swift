import LookTwiceCore
import SwiftUI

/// Nothing is left in this month: what came of it, and where to go from here.
struct MonthEnd: View {
    let month: MonthReview.Month
    let undo: MonthUndo
    let startOver: () async -> Void

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        let result = result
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
                    if result.queued > 0 { Text("\(result.queued) items in the delete queue") }
                    if result.stale > 0 { Text("\(result.stale) items need another look in the queue") }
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
                        .keyboardShortcut(.next)
                    }
                    if result.queued + result.stale > 0 {
                        Button("Open the delete queue") { navigator.go(to: .queue) }
                            .keyboardShortcut(.review)
                    }
                    if result.kept > 0 {
                        Button("Review again") { Task { await startOver() } }.keyboardShortcut(.checkAgain)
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

    private var result: Result {
        let passed = session.status.app.months[month.month]?.reviewed ?? []
        return passed.union(session.queue.decisions.keys).reduce(into: Result()) { result, item in
            guard let row = session.index.rows[item], month.contains(row) else { return }
            switch session.queue.decisions[item] {
            case nil: result.kept += 1
            case let decision?: if decision.stale == nil { result.queued += 1 } else { result.stale += 1 }
            }
        }
    }

    private struct Result {
        var kept = 0
        var queued = 0
        var stale = 0
        var isEmpty: Bool { kept + queued + stale == 0 }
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
        .task(id: Question(count: month.locked, locks: session.queue.locks)) {
            reasons = month.locked == 0 ? [] : await Self.reasons(in: month, session.index.rows, session.queue.locks)
        }
    }

    private struct Question: Equatable {
        let count: Int
        let locks: Locks
    }

    /// Looks through the whole index, so it does that away from the screen.
    @concurrent private nonisolated static func reasons(
        in month: MonthReview.Month, _ rows: [ItemID: AssetRow], _ locks: Locks
    ) async -> [Lock] {
        rows.values.reduce(into: Set<Lock>()) { found, row in
            if month.contains(row) { found.formUnion(locks.on(row)) }
        }.sorted()
    }
}
