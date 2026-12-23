import LookTwiceCore
import SwiftUI

/// Nothing is left in this month: what came of it, and where to go from here.
struct MonthEnd: View {
    let month: MonthReview.Month
    let run: MonthRun

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        let result = run.result(in: session)
        ScrollView {
            VStack(spacing: 20) {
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
        .actionBar { MonthUndo(run: run).frame(maxWidth: .infinity, alignment: .leading) }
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

    var body: some View {
        if month.locked > 0 {
            VStack(spacing: 2) {
                Text("\(month.locked) locked items are left out.")
                ForEach(month.locks.sorted(), id: \.self) { Text($0.line) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }
}
