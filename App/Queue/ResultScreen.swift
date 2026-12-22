import LookTwiceCore
import SwiftUI

/// What came of the request, from what Photos answered and what the library shows now.
struct ResultScreen: View {
    let review: FinalReview
    let summary: AttemptSummary
    let failure: DeleteFailure?

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let result = BatchResult(
            summary: summary, failure: failure, noun: review.noun, isSample: session.isSample,
            queued: review.list.items.count { session.queue.decisions[$0] != nil })
        Outcome(title: result.title, symbol: result.symbol, lines: result.lines) {
            Button("Done") { session.taps.take(leave) }.key(.cancelAction)
        } details: {
            if !result.named.isEmpty { NamedItems(review: review, items: result.named) }
            if summary.removed > 0 {
                if summary.missingSupports > 0 {
                    Label { Text(SafetyWords.missingSupports(summary.missingSupports)) } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
                // Whoever followed the steps after the tour would erase photos of their own.
                if session.isSample { Text(review.noun.samples(summary.removed)) } else { EmptyingSteps() }
            }
        }
    }

    /// Back to where the review came up. An empty queue has nothing more to offer, so from there it goes Home.
    private func leave() {
        if navigator.place == .queue, navigator.path.isEmpty, session.queue.decisions.isEmpty {
            navigator.go(to: .home)
        }
        Task { await review.leave() }
    }
}

/// The words for what came of a request.
nonisolated struct BatchResult {
    let summary: AttemptSummary
    let failure: DeleteFailure?
    let noun: ItemNoun
    let isSample: Bool
    /// How many items of the list have a decision now. Another keeper or another level can take one away while the
    /// request is open, and the item is not in the queue any more then.
    let queued: Int

    var title: LocalizedStringResource {
        switch (summary.outcome, failure) {
        case (.removed, _) where summary.removed > 0: noun.removed(summary.removed, inTheTour: isSample)
        case (.failed, .noAccess), (.failed, .notDeletable): "This list could not be sent"
        case (.failed, _): "Photos could not do this"
        // With an item out of sight, that nothing was deleted is more than the app can say.
        case _ where summary.notCheckable > 0: "Not everything could be checked"
        default: "Nothing was deleted"
        }
    }

    var symbol: String {
        switch summary.outcome {
        case .removed where summary.removed > 0: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        default: "hand.raised"
        }
    }

    /// What became of the items comes first. The reason of a failure is last, because the items it names follow it.
    var lines: [LocalizedStringResource] {
        var lines: [LocalizedStringResource] = []
        // Without access nothing can be checked, and nothing was sent.
        if summary.notCheckable > 0, failure != .noAccess {
            lines.append("""
                \(summary.notCheckable) items could not be checked. They may be deleted, hidden or out of this \
                app’s reach. Look in Photos, under Recently Deleted and Hidden.
                """)
        }
        if summary.present > 0 { lines.append(present) }
        if let reason { lines.append(reason) }
        return lines
    }

    /// The items the failure is about.
    var named: Set<ItemID> {
        switch failure {
        case .notDeletable(let items), .error(let items): items
        case .noAccess, nil: []
        }
    }

    private var isInQueue: Bool { queued >= summary.present }

    private var reason: LocalizedStringResource? {
        guard summary.outcome == .failed else { return nil }
        return switch failure {
        case .noAccess:
            """
            This app has no access to your photos any more, so nothing was sent. You can allow access again in the \
            Settings app.
            """
        case .notDeletable: "The list holds \(named.count) items that this app can’t delete, so nothing was sent."
        case _ where !named.isEmpty: "Photos answered with an error about \(named.count) items on the list."
        default: "Photos answered with an error. It may work when you try again."
        }
    }

    private var present: LocalizedStringResource {
        // "Others" than those in the title, when some were removed, or in the line above.
        switch (summary.present == summary.count, isInQueue) {
        case (true, true): "Everything on the list is still in the library, and in the queue."
        case (true, false): "Everything on the list is still in the library."
        case (false, true): "\(summary.present) others on the list are still in the library, and in the queue."
        case (false, false): "\(summary.present) others on the list are still in the library."
        }
    }
}

/// The items a failed request is about, and the way to go on without them.
private struct NamedItems: View {
    let review: FinalReview
    let items: Set<ItemID>
    @Environment(Session.self) private var session

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(review.list.entries.filter { items.contains($0.item.id) }, id: \.item.id) {
                NamedItem(row: review.row(of: $0))
            }
        }
        if !decisions.isEmpty {
            let isDone = decisions.allSatisfy(\.isLeftOut)
            Button(isDone ? "Left out of the next batch" : "Leave out of the next batch") {
                session.taps.take { Task { await session.leaveOut(true, decisions) } }
            }
            .buttonStyle(.roomy)
            .key(.leaveAllOut)
            .disabled(isDone)
        }
    }

    private var decisions: [Decision] { items.compactMap { session.queue.decisions[$0] } }
}

/// How to empty Recently Deleted. The place of its button has moved with nearly every iOS version, so the
/// steps name what to look for.
private struct EmptyingSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What you removed may still take up space").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("Photos usually moves what you delete to Recently Deleted first. To delete it for good now:")
            step(1, "Open Photos and find Recently Deleted. It is listed with the utilities.")
            step(2, "Unlock it if Photos asks, and look through it. It also holds what you deleted elsewhere.")
            step(3, "Select what should go, or everything, and delete it there.")
            Text("Emptying Recently Deleted is final.").font(.headline)
        }
        .padding(.top, 8)
    }

    private func step(_ number: Int, _ words: LocalizedStringResource) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number, format: .number).font(.headline).monospacedDigit()
            Text(words)
        }
        .accessibilityElement(children: .combine)
    }
}
