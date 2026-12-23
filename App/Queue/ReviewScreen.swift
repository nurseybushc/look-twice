import LookTwiceCore
import SwiftUI

/// What opens on top of the list.
enum ReviewStep: Hashable {
    case item(ItemID)
    case gaps
}

/// The final review: the list, the wait for Photos, and what came of it.
///
/// It shows no `messages`. A line about something that ended elsewhere, such as a copy job, would lie over the last
/// statements, and they would count as read under it.
struct ReviewScreen: View {
    let review: FinalReview
    @Environment(Session.self) private var session
    @State private var path: [ReviewStep] = []

    var body: some View {
        NavigationStack(path: $path) {
            stage
                .environment(\.takesKeys, path.isEmpty)
                .navigationDestination(for: ReviewStep.self) { step in
                    screen(for: step).environment(\.takesKeys, path.last == step)
                }
        }
        .background {
            // Without a button for it, Escape takes the whole cover down, and the list stays open behind it.
            if !path.isEmpty {
                Button("Back") { path = path.dropLast() }.key(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
        .onChange(of: review.stage, initial: true) {
            // A list that is no longer open must not hide behind one of its photos.
            path = []
            // Each stage has its button where the last one had its own, and Photos answers when it likes.
            session.taps.hold()
        }
        .task { await review.follow() }
    }

    @ViewBuilder private func screen(for step: ReviewStep) -> some View {
        switch step {
        case .item(let id):
            if let entry = review.list.entries.first(where: { $0.item.id == id }) {
                ReviewItemScreen(review: review, entry: entry)
            }
        case .gaps: GapsScreen(review: review, open: open)
        }
    }

    /// Once, however often it is asked for, as the navigator does it with the other screens.
    private func open(_ step: ReviewStep) { if path.last != step { path.append(step) } }

    @ViewBuilder private var stage: some View {
        switch review.stage {
        case .reading:
            ReviewList(review: review, open: open)
        case .sending:
            Outcome(
                title: "Waiting for Photos", symbol: "hourglass",
                lines: ["""
                    iOS asks once more before anything is deleted. Until Photos answers, nothing else is sent. \
                    Closing this does not take the request back.
                    """]
            ) {
                LeaveButton(name: "Close", review: review)
            }
        case .void:
            Outcome(
                title: "This list is out of date", symbol: "arrow.trianglehead.2.clockwise",
                lines: ["""
                    Something changed, here or in Photos, so this list can’t be confirmed any more. Nothing was \
                    sent. Go back to the queue and review it again.
                    """]
            ) {
                LeaveButton(name: "Back to the queue", review: review)
            }
        case .restated(let statements):
            Outcome(
                title: "Something about this list changed", symbol: "arrow.trianglehead.2.clockwise",
                lines: [
                    statements.isEmpty
                        ? """
                            One of the statements you were shown no longer holds. Nothing was sent. Go back to \
                            the queue and review the list again.
                            """
                        : """
                            This was not on the list when you opened it. Nothing was sent. Go back to the queue \
                            and review the list again.
                            """
                ]
            ) {
                LeaveButton(name: "Back to the queue", review: review)
            } details: {
                ForEach(statements, id: \.self) { StatementView(statement: $0, review: review) }
            }
        case .notSent(let refusal):
            Outcome(title: "Nothing was sent", symbol: "hand.raised", lines: [refusal.line]) {
                LeaveButton(name: "Back to the queue", review: review)
            }
        case .answered(let summary, let failure):
            ResultScreen(review: review, summary: summary, failure: failure)
        case .settledEarlier:
            Outcome(
                title: "This request ended without an answer", symbol: "questionmark.circle",
                lines: ["""
                    Your library, or this app’s access to it, changed before Photos answered. Look in Photos, \
                    under Recently Deleted and Hidden, to see what became of these items.
                    """]
            ) {
                LeaveButton(name: "Done", review: review)
            }
        }
    }
}

/// Leaves the final review, whatever came of it. Escape does the same on every one of its screens.
struct LeaveButton: View {
    let name: LocalizedStringResource
    let review: FinalReview
    @Environment(Session.self) private var session

    var body: some View {
        Button(name) { session.taps.take { await review.leave() } }
            .key(.cancelAction)
    }
}

/// One thing that came of the review, with the one thing to do next. VoiceOver moves to its title, which
/// is how it is read out once.
struct Outcome<Buttons: View, Details: View>: View {
    let title: LocalizedStringResource
    let symbol: String
    let lines: [LocalizedStringResource]
    @ViewBuilder let buttons: Buttons
    @ViewBuilder let details: Details

    @AccessibilityFocusState private var isOnTitle: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: symbol).font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(title)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isOnTitle)
                ForEach(lines, id: \.key) { Text($0) }
                details
            }
            .frame(maxWidth: .readablePage, alignment: .leading)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .actionBar { buttons }
        .task { isOnTitle = true }
    }
}

extension Outcome where Details == EmptyView {
    init(
        title: LocalizedStringResource, symbol: String, lines: [LocalizedStringResource],
        @ViewBuilder buttons: () -> Buttons
    ) {
        self.init(title: title, symbol: symbol, lines: lines, buttons: buttons) { EmptyView() }
    }
}
