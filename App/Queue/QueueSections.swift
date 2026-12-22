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
                SectionTitle(title: title, items: decisions.map(\.item))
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

/// The items of a request that Photos has not answered.
struct WaitingSection: View {
    let items: [ItemID]

    var body: some View {
        Section {
            ForEach(items, id: \.self) { WaitingRow(item: $0) }
        } header: {
            SectionTitle(title: "Waiting for Photos", items: items).textCase(nil)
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
            SectionTitle(title: "Needs another look", items: decisions.map(\.item)).textCase(nil)
        } footer: {
            Text("Nothing here is sent. Keep each one, or delete it again.")
        }
    }
}

private struct SectionTitle: View {
    let title: LocalizedStringResource
    let items: [ItemID]
    @Environment(Session.self) private var session

    var body: some View {
        let rows = items.compactMap { session.index.rows[$0] }
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.primary)
                // A list offers a header less height than large text needs, and the text would be cut.
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 6) {
                Text(ItemNoun(rows.map(\.media)).count(items.count))
                Text(SizeTotal(rows.map(\.size)).size.text)
            }
            .font(.subheadline)
            .foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
