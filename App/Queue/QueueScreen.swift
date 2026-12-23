import LookTwiceCore
import SwiftUI

/// Everything marked for deletion, by the screen it was marked on. The user picks what goes into the next
/// batch, and the final review shows exactly that.
struct QueueScreen: View {
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let batch = Batch(session)
        List {
            QueueNotices()
            if session.queue.decisions.isEmpty, batch.waiting.isEmpty {
                EmptyQueue()
            } else {
                if !batch.waiting.isEmpty { WaitingSection(items: batch.waiting) }
                ForEach(batch.sections, id: \.source) {
                    BatchSection(
                        source: $0.source, decisions: $0.decisions, isOffered: true, hasKey: batch.sections.count == 1)
                }
                if !batch.raw.isEmpty {
                    BatchSection(source: nil, decisions: batch.raw, isOffered: batch.offersRAW, hasKey: true)
                }
                if !batch.stale.isEmpty { StaleSection(decisions: batch.stale) }
            }
        }
        .readableRows()
        // Keep takes its row away, and the next item comes up in its place. OK does that with a notice.
        .settles(after: batch.items)
        .settles(after: session.queue.vanished)
        .title(of: .queue)
        // On a large screen Confirm comes up in its place, and can be pressed at once. A double tap must not do that.
        .modifier(ReviewBar(batch: batch) { session.taps.take { await session.openReview(over: navigator) } })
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
}

/// The queue, split into what can go into the next batch and what cannot.
struct Batch {
    /// What a request that Photos has not answered holds, whatever has become of the decisions since. An item that
    /// went out of view with its decision is only in the number of the request.
    let waiting: [ItemID]
    let sections: [(source: DecisionSource, decisions: [Decision])]
    let raw: [Decision]
    /// RAW photos go last and by themselves.
    let offersRAW: Bool
    /// What the user has to decide again before it can be sent.
    let stale: [Decision]
    /// What the final review is asked to show.
    let chosen: [ItemID]
    let noun: ItemNoun

    init(_ session: Session) {
        let queue = session.queue, rows = session.index.rows
        waiting = (queue.unresolved?.items ?? []).filter { rows[$0] != nil || queue.decisions[$0] != nil }
        let unresolved = queue.locks.unresolved
        stale = queue.needingAnotherLook
        let sendable = queue.active.filter { !unresolved.contains($0.item) }
        raw = sendable.filter(\.state.isRAW)
        let others = Dictionary(grouping: sendable.filter { !$0.state.isRAW }, by: \.source)
        sections = DecisionSource.allCases.compactMap { source in others[source].map { (source, $0) } }
        offersRAW = sections.isEmpty
        chosen = (offersRAW ? raw : sections.flatMap(\.decisions)).filter { !$0.isLeftOut }.map(\.item)
        noun = ItemNoun(chosen.compactMap { rows[$0]?.media })
    }

    var isEmpty: Bool { sections.isEmpty && raw.isEmpty }
    /// All of them, in the order on screen.
    var items: [ItemID] { waiting + (sections.flatMap(\.decisions) + raw + stale).map(\.item) }
}

extension Session {
    /// Freezes the items chosen by now and shows them. The stale ones are named too, so the review says that they are
    /// held back.
    func openReview(over navigator: Navigator) async {
        guard !isOpeningReview else { return }
        isOpeningReview = true
        defer { isOpeningReview = false }
        // By the time a large batch is frozen the user can be on another screen, a question can be up, or an earlier
        // request has its answer. Nothing comes up over any of them.
        var isInPlace: Bool { review == nil && !isAsking && navigator.isInFront(nil, onTab: .queue) }
        var batch = Batch(self)
        var opening = await engine.openReview(of: batch.chosen + batch.stale.map(\.item))
        // The queue does one thing after the other. While it was busy, the user can have left an item out that still
        // looked chosen here.
        while case .opened(let list, _) = opening, list.entries.contains(where: \.decision.isLeftOut) {
            catchUp()
            batch = Batch(self)
            opening = await engine.openReview(of: batch.chosen + batch.stale.map(\.item))
        }
        switch opening {
        case .opened(let list, let held):
            let gaps = await MemoryGaps.left(by: list.items, in: engine.index.state.value.rows)
            guard isInPlace else { return await engine.queue.closeReview(list.id) }
            message = nil
            review = FinalReview(list, held: held, gaps: gaps, in: self)
        case .refused(let refusal, let held):
            guard isInPlace else { return }
            let chosen = Set(held.filter { batch.chosen.contains($0.key) }.values)
            say([refusal.line] + chosen.map(\.line))
        }
    }
}

private struct ReviewBar: ViewModifier {
    let batch: Batch
    let open: () -> Void
    @Environment(Session.self) private var session

    func body(content: Content) -> some View {
        let isOpening = session.isOpeningReview
        content.actionBar(isShown: !batch.isEmpty) {
            Button(action: open) {
                Text(batch.chosen.isEmpty ? "Everything is left out" : batch.noun.review(batch.chosen.count))
                    // The words keep their room, so the bar keeps its height.
                    .opacity(isOpening ? 0 : 1)
                    .overlay { if isOpening { ProgressView().accessibilityHidden(true) } }
            }
            .buttonStyle(.roomy(prominent: true, wide: true))
            .accessibilityIdentifier("review")
            .accessibilityLabel("Opening the final review", isEnabled: isOpening)
            .key(.review)
            .disabled(batch.chosen.isEmpty || isOpening)
        }
    }
}

/// What the user has to know about the queue as a whole, in the order of its weight.
private struct QueueNotices: View {
    @Environment(Session.self) private var session

    var body: some View {
        if let request = session.queue.unresolved {
            Section {
                Banner(title: "Photos has not answered yet", line: request.line, symbol: "hourglass", tint: .orange)
            }
        }
        let vanished = session.queue.vanished
        if vanished > 0 {
            Section {
                Banner(
                    title: "\(vanished) items left the queue",
                    line: """
                        What left could no longer be found in your library. It may be deleted, hidden or out of \
                        this app’s reach.
                        """,
                    symbol: "questionmark.folder", tint: .orange
                ) {
                    Button("OK") { session.taps.take { await session.engine.queue.acknowledgeVanished(vanished) } }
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
            // This view makes its buttons smaller by itself.
            .controlSize(.regular)
        }
        .listRowBackground(Color.clear)
    }
}
