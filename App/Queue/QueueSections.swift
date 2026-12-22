import LookTwiceCore
import SwiftUI

/// Queued items that could go into the next batch, with a way to take each one or all of them out.
struct BatchSection: View {
    let title: LocalizedStringResource
    let decisions: [Decision]
    /// RAW photos wait while anything else could be sent.
    let isOffered: Bool
    @Environment(Session.self) private var session

    var body: some View {
        Section {
            ForEach(decisions) { QueueRow(decision: $0, isOffered: isOffered) }
        } header: {
            Reflow(spacing: 12) {
                SectionTitle(title: title, decisions: decisions)
                if isOffered {
                    let isAnyIn = decisions.contains { !$0.isLeftOut }
                    Button(isAnyIn ? "Leave all out" : "Include all") {
                        Task { await session.leaveOut(isAnyIn, decisions) }
                    }
                    .buttonStyle(.roomy)
                }
            }
            .textCase(nil)
        } footer: {
            if !isOffered { Text(ReviewRefusal.rawGoesLast.line) }
        }
    }
}

/// The items of a request that Photos has not answered. Nothing can be done with them.
struct WaitingSection: View {
    let decisions: [Decision]

    var body: some View {
        Section {
            ForEach(decisions) { QueueRow(decision: $0, isOffered: false) }
        } header: {
            SectionTitle(title: "Waiting for Photos", decisions: decisions).textCase(nil)
        }
    }
}

/// What can't be sent until the user has decided again.
struct StaleSection: View {
    let decisions: [Decision]

    var body: some View {
        Section {
            ForEach(decisions) { StaleRow(decision: $0) }
        } header: {
            SectionTitle(title: "Needs another look", decisions: decisions).textCase(nil)
        } footer: {
            Text("These are not sent. Keep each one, or delete it again.")
        }
    }
}

private struct SectionTitle: View {
    let title: LocalizedStringResource
    let decisions: [Decision]
    @Environment(Session.self) private var session

    var body: some View {
        let rows = decisions.compactMap { session.index.rows[$0.item] }
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline).foregroundStyle(Color.primary)
            FlowLayout(spacing: 6) {
                Text(ItemNoun(rows.map(\.media)).count(decisions.count))
                Text(ItemSize.total(of: rows.map(\.size)).text)
            }
            .font(.subheadline)
            .foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
