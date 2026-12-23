import LookTwiceCore
import SwiftUI

/// One final review, from the frozen list to what came of it.
///
/// It decides nothing about what may be sent: the delete queue does that again when the user confirms. It
/// makes sure that what the user read is what is confirmed.
@Observable
final class FinalReview: Identifiable {
    enum Stage: Equatable {
        case reading
        /// Confirmed. Photos has been asked and has not answered yet.
        case sending
        /// Something in the list, or that it rests on, was touched.
        case void
        /// The list still stands, but these statements hold now and were not on screen when it opened.
        case restated([ReviewStatement])
        case notSent(SendRefusal)
        case answered(AttemptSummary, DeleteFailure?)
        /// The request was closed before Photos answered, because access was cut or the library replaced.
        case settledEarlier
    }

    let list: Snapshot
    /// What the user has queued and this list leaves out.
    let held: [ItemID: HoldReason]
    let statements: [ReviewStatement]
    private(set) var gaps: MemoryGaps
    private(set) var stage = Stage.reading
    /// The Shared Library statement.
    var isTicked = false
    /// Every statement has been on screen, down to its last line.
    var hasRead = false
    /// The queue has shown the request of this list as unresolved.
    @ObservationIgnored private var wasOpen = false
    private let session: Session

    /// - Parameter gaps: worked out before the list is shown, so nothing moves under the user's finger.
    init(_ list: Snapshot, held: [ItemID: HoldReason], gaps: MemoryGaps, in session: Session) {
        self.list = list
        self.held = held
        self.gaps = gaps
        self.session = session
        statements = Self.statements(for: list, in: session)
    }

    // MARK: Staying true

    /// Follows the library and the queue while the list is on screen.
    func follow() async {
        async let queue: Void = followQueue()
        for await index in session.engine.index.state.values() {
            check()
            gaps = await MemoryGaps.left(by: list.items, in: index.rows)
            // A scan publishes more often than anyone can read.
            try? await Task.sleep(for: .milliseconds(300))
        }
        await queue
    }

    private func followQueue() async {
        for await queue in session.engine.queue.updates.values() {
            check()
            let isOpen = queue.unresolved?.snapshot == list.id
            if wasOpen, !isOpen { await stopWaiting() }
            wasOpen = isOpen
        }
    }

    /// A cut in access or a new library closes the request while iOS may still be asking, and then Photos may
    /// never answer. An answer closes it as well, so that one is given time to arrive.
    private func stopWaiting() async {
        try? await Task.sleep(for: .seconds(1))
        if stage == .sending { stage = .settledEarlier }
    }

    /// Reads what the engine published last and not what the session shows, which can be a moment behind.
    private func check() {
        // A list that was left is closed. It does not call itself out of date while it slides away.
        guard stage == .reading, session.review === self else { return }
        guard session.engine.queue.updates.value.openReview == list.id else { return stage = .void }
        let now = Self.statements(for: list, in: session)
        if now != statements { stage = .restated(now.filter { !statements.contains($0) }) }
    }

    private static func statements(for list: Snapshot, in session: Session) -> [ReviewStatement] {
        ReviewStatement.all(
            for: list, rows: session.engine.index.state.value.rows, pairs: session.engine.queue.updates.value.pairs,
            records: session.engine.copies.records)
    }

    // MARK: Confirm

    /// What Confirm does. The samples are deleted in every version, and the user's own items once that is switched on.
    var aboutConfirm: LocalizedStringResource {
        session.isSample || session.engine.gates.realDeletes
            ? "Confirm sends this list to Photos once. iOS then asks you again."
            : "This version can’t delete from your library yet, so Confirm sends nothing."
    }

    /// Why Confirm has to wait, or nil.
    var obstacle: LocalizedStringResource? {
        if session.queue.unresolved != nil { return SendRefusal.attemptUnresolved.line }
        if !hasRead { return "Read the statements to the end first." }
        if list.needsSharedLibraryTick, !isTicked { return SendRefusal.needsSharedLibraryTick.line }
        return nil
    }

    /// Sends the list. The stage changes before anything is awaited, so a second tap finds nothing to confirm.
    func confirm() {
        check()
        guard stage == .reading, obstacle == nil else { return }
        stage = .sending
        Task {
            switch await session.engine.queue.confirm(list.id, sharedLibraryTicked: isTicked) {
            case .notSent(.attemptUnresolved), .notSent(.needsSharedLibraryTick):
                // The list was not touched and can still be confirmed later.
                stage = .reading
            case .notSent(let refusal):
                stage = .notSent(refusal)
            case .answered(let summary, let failure):
                stage = .answered(summary, failure)
            case .settledEarlier:
                stage = .settledEarlier
                // Photos may have deleted what was still there when the request was closed. Home says so then.
                return await session.engine.enterForeground()
            }
            // The user may have closed the wait. What came of Confirm is shown all the same, and the line about
            // something they did meanwhile does not come back after it.
            session.message = nil
            session.review = self
            check()
        }
    }

    /// Takes the review off the screen. A list that was not confirmed is given up.
    func leave() async {
        // Before anything is awaited. What comes of Confirm meanwhile brings the review back, and that has to stay.
        if session.review === self { session.review = nil }
        await session.engine.queue.closeReview(list.id)
    }

    // MARK: The items

    /// The present facts about an item of the list. The index can be a moment behind, and no item of the
    /// list is ever left out for that.
    func row(of entry: Snapshot.Entry) -> AssetRow {
        session.index.rows[entry.item.id] ?? AssetRow(entry.item, size: ItemSize(bytes: 0, source: .estimate))
    }

    var noun: ItemNoun { ItemNoun(list.entries.map(\.item.media)) }
}

nonisolated extension MemoryGaps {
    /// Away from the screen, because it goes through the whole library.
    @concurrent static func left(by items: [ItemID], in rows: [ItemID: AssetRow]) async -> MemoryGaps {
        MemoryGaps(removing: items, rows: rows, calendar: .current)
    }
}

/// Shows the final review over everything else. It sits outside the two layouts, so it stays when they swap.
struct ReviewCover: ViewModifier {
    @Bindable var session: Session
    @Environment(Navigator.self) private var navigator
    /// It is on the screen, also while it comes up and while it leaves.
    @State private var isUp = false

    func body(content: Content) -> some View {
        // Photos can answer while the app asks about a protected item. iOS drops a cover that is to come up over an
        // alert, so the answer to that goes first.
        let waits = session.override != nil && !navigator.isCovered
        let isWanted = session.review != nil && !waits
        content
            .fullScreenCover(item: Binding { waits ? nil : session.review } set: { session.review = $0 }) { review in
                ReviewScreen(review: review).modifier(Questions(session: session, isOnCover: true))
                    .environment(navigator)
                    .environment(session)
                    .onAppear { isUp = true }
                    .onDisappear { isUp = false }
            }
            .onChange(of: isWanted || isUp, initial: true) { navigator.isCovered = isWanted || isUp }
            // Another library took the place of this one. Its list is not brought back with it. Whether something covers
            // the screens is for that library to say, and it has said so already.
            .onDisappear { session.review = nil }
    }
}
