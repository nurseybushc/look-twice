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
            let run = session.run(of: found)
            // What the screen holds belongs to one month.
            MonthPage(month: found, run: run).id(ObjectIdentifier(run))
        } else if !session.hasWholeLibrary {
            GatheringView()
        } else {
            Missing(title: "Nothing from this month can be found in your library any more.")
        }
    }
}

private struct MonthPage: View {
    let month: MonthReview.Month
    let run: MonthRun

    @Environment(Session.self) private var session

    var body: some View {
        let upcoming = run.upcoming(in: session)
        Group {
            if run.order == nil {
                GatheringView()
            } else if let row = upcoming.first.flatMap({ session.index.rows[$0] }) {
                MonthDeck(month: month, run: run, row: row, next: upcoming.dropFirst().first, undo: undoButton)
            } else {
                MonthEnd(month: month, run: run, undo: undoButton)
            }
        }
        .navigationTitle(month.name)
        .navigationBarTitleDisplayMode(.inline)
        // The items of half a library would be in the wrong order for good.
        .onChange(of: session.hasWholeLibrary ? month : nil, initial: true) { _, whole in
            if let whole { run.takeIn(whole.left, in: session) }
        }
        .onChange(of: upcoming.first, initial: true) { _, item in run.show(item, in: session) }
    }

    private var undoButton: MonthUndo {
        MonthUndo(isPossible: run.canUndo(in: session)) { Task { await run.undo(in: session) } }
    }
}

struct MonthUndo: View {
    let isPossible: Bool
    let action: () -> Void

    var body: some View {
        Button("Undo", systemImage: "arrow.uturn.backward", action: action)
            .buttonStyle(.roomy)
            // One word can't go on two lines. Where the largest text leaves too little room for it, it gets smaller.
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .disabled(!isPossible)
            .key(.undo)
    }
}
