import LookTwiceCore
import SwiftUI

/// Everything marked for deletion, by the screen it was marked on. The user picks what goes into the next
/// batch, and the final review shows exactly that.
struct QueueScreen: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var phase
    @State private var isOpening = false
    @State private var width = 0.0

    var body: some View {
        let batch = Batch(session)
        List {
            QueueNotices()
            if session.queue.decisions.isEmpty {
                EmptyQueue()
            } else {
                if !batch.waiting.isEmpty { WaitingSection(decisions: batch.waiting) }
                ForEach(batch.sections, id: \.source) {
                    BatchSection(title: $0.source.name, decisions: $0.decisions, isOffered: true)
                }
                if !batch.raw.isEmpty {
                    BatchSection(title: "RAW photos", decisions: batch.raw, isOffered: batch.offersRAW)
                }
                if !session.queue.stale.isEmpty { StaleSection(decisions: session.queue.stale) }
            }
        }
        // On a wide window a row's picture and its button stay in sight of each other.
        .safeAreaPadding(.horizontal, max(0, (width - 740) / 2))
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Delete queue")
        .modifier(ReviewBar(batch: batch, isOpening: isOpening) { open(batch) })
        .task { await session.engine.queue.validate() }
        .onChange(of: phase) {
            guard phase == .active else { return }
            // What Photos says about the changes made meanwhile goes first. Without it a favorite mark that
            // was taken off counts as an edit.
            Task {
                await session.engine.finishWork()
                await session.engine.queue.validate()
            }
        }
    }

    /// Freezes the chosen items. The stale ones are named too, so the review says that they are held back.
    private func open(_ batch: Batch) {
        guard !isOpening else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            switch await session.engine.openReview(of: batch.chosen + session.queue.stale.map(\.item)) {
            case .opened(let list, let held):
                let gaps = await MemoryGaps.left(by: list.items, in: session.engine.index.state.value.rows)
                session.message = nil
                session.review = FinalReview(list, held: held, gaps: gaps, in: session)
            case .refused(let refusal, let held):
                let chosen = Set(held.filter { batch.chosen.contains($0.key) }.values)
                session.say([refusal.line] + chosen.map(\.line))
            }
        }
    }
}

/// The queue, split into what can go into the next batch and what cannot.
struct Batch {
    /// In a request that Photos has not answered.
    let waiting: [Decision]
    let sections: [(source: DecisionSource, decisions: [Decision])]
    let raw: [Decision]
    /// RAW photos go last and by themselves.
    let offersRAW: Bool
    /// What the final review is asked to show.
    let chosen: [ItemID]
    let noun: ItemNoun

    init(_ session: Session) {
        let unresolved = session.queue.locks.unresolved
        let active = session.queue.active
        waiting = active.filter { unresolved.contains($0.item) }
        let sendable = active.filter { !unresolved.contains($0.item) }
        raw = sendable.filter(\.state.isRAW)
        let others = Dictionary(grouping: sendable.filter { !$0.state.isRAW }, by: \.source)
        sections = DecisionSource.allCases.compactMap { source in others[source].map { (source, $0) } }
        offersRAW = sections.isEmpty
        chosen = (offersRAW ? raw : sections.flatMap(\.decisions)).filter(session.isIncluded).map(\.item)
        noun = ItemNoun(chosen.compactMap { session.index.rows[$0]?.media })
    }

    var isEmpty: Bool { sections.isEmpty && raw.isEmpty }
}

extension Session {
    func isIncluded(_ decision: Decision) -> Bool { leftOut[decision.item] != decision.decidedAt }

    func include(_ isIncluded: Bool, _ decisions: [Decision]) {
        for decision in decisions { leftOut[decision.item] = isIncluded ? nil : decision.decidedAt }
    }
}

private struct ReviewBar: ViewModifier {
    let batch: Batch
    let isOpening: Bool
    let open: () -> Void

    func body(content: Content) -> some View {
        if batch.isEmpty {
            content
        } else {
            content.actionBar {
                Button(action: open) {
                    Text(batch.chosen.isEmpty ? "Everything is left out" : batch.noun.review(batch.chosen.count))
                }
                .buttonStyle(.roomy(prominent: true, wide: true))
                .keyboardShortcut(.review)
                .disabled(batch.chosen.isEmpty || isOpening)
            }
        }
    }
}

/// What the user has to know about the queue as a whole, in the order of its weight.
private struct QueueNotices: View {
    @Environment(Session.self) private var session

    var body: some View {
        if let request = session.queue.unresolved {
            Section {
                Banner(
                    title: "Photos has not answered yet",
                    line: """
                        A request to delete \(request.items.count) items is open. Until Photos answers, nothing \
                        else is sent, and these items can’t be kept or changed. If no answer comes, they are \
                        checked when the app next starts.
                        """,
                    symbol: "hourglass", tint: .orange)
            }
        }
        if session.queue.vanished > 0 {
            Section {
                Banner(
                    title: "\(session.queue.vanished) items left the queue",
                    line: """
                        They can’t be found in your library any more. They may be deleted, hidden or out of this \
                        app’s reach.
                        """,
                    symbol: "questionmark.folder", tint: .orange
                ) {
                    Button("OK") { Task { await session.engine.queue.acknowledgeVanished() } }
                }
            }
        }
        if session.queue.isUnsaved {
            Section {
                Banner(
                    title: "The last change is not saved yet",
                    line: "The app tries again with the next one. Check that this device has some space left.",
                    symbol: "externaldrive.badge.exclamationmark", tint: .orange)
            }
        }
    }
}

private struct EmptyQueue: View {
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        ContentUnavailableView {
            Label("Nothing is queued", systemImage: "tray")
        } description: {
            Text("What you mark for deletion waits here until you have looked at it once more.")
        } actions: {
            FlowLayout(spacing: 8) {
                if !session.overview.groupsToReview.isEmpty {
                    Button("Similar photos") { navigator.go(to: .similar) }
                }
                Button("Months") { navigator.go(to: .months) }
                Button("Videos") { navigator.go(to: .videos) }
            }
            .buttonStyle(.roomy)
        }
        .listRowBackground(Color.clear)
    }
}
