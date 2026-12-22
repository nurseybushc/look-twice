import LookTwiceCore
import SwiftUI

/// What came of the request, from what Photos answered and what the library shows now.
struct ResultScreen: View {
    let review: FinalReview
    let summary: AttemptSummary
    let error: String?

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Outcome(title: title, symbol: symbol, lines: lines) {
            Button("Done", action: leave).keyboardShortcut(.cancelAction)
        } details: {
            if let error { Text("Photos gave this reason: \(error)").font(.subheadline) }
            if summary.missingSupports > 0 {
                Label { Text(SafetyWords.missingSupports(summary.missingSupports)) } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            if summary.removed > 0 { EmptyingSteps() }
        }
    }

    private var title: LocalizedStringResource {
        switch summary.outcome {
        case .removed where summary.removed > 0: review.noun.removed(summary.removed)
        case .failed: "Photos could not do this"
        // With an item out of sight, that nothing was deleted is more than the app can say.
        case _ where summary.notCheckable > 0: "Not everything could be checked"
        default: "Nothing was deleted"
        }
    }

    private var symbol: String {
        switch summary.outcome {
        case .removed where summary.removed > 0: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        default: "hand.raised"
        }
    }

    private var lines: [LocalizedStringResource] {
        var lines: [LocalizedStringResource] = []
        if summary.present > 0 {
            lines.append(
                summary.present == summary.count
                    ? "Everything on the list is still in your library, and in the queue."
                    : "\(summary.present) more on the list are still in your library, and in the queue.")
        }
        if summary.notCheckable > 0 {
            lines.append("""
                \(summary.notCheckable) items could not be checked. They may be deleted, hidden or out of this \
                app’s reach. Look in Photos, under Recently Deleted and Hidden.
                """)
        }
        return lines
    }

    /// Back to the queue while it holds something, else Home.
    private func leave() {
        if session.queue.decisions.isEmpty { navigator.go(to: .home) }
        Task { await review.leave() }
    }
}

/// How to empty Recently Deleted. The place of its button has moved with nearly every iOS version, so the
/// steps name what to look for.
private struct EmptyingSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("They may still take up space").font(.title2.bold()).accessibilityAddTraits(.isHeader)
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
