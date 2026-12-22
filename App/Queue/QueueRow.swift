import LookTwiceCore
import SwiftUI

/// A queued item: in or out of the next batch, what it is, what its delete rests on, and Keep.
struct QueueRow: View {
    let decision: Decision
    let isOffered: Bool
    @Environment(Session.self) private var session

    var body: some View {
        if let row = session.index.rows[decision.item] {
            VStack(alignment: .leading, spacing: 8) {
                Reflow(spacing: 8) {
                    if isOffered { InBatch(decision: decision, name: row.spokenName) }
                    ItemLink(row: row, decision: decision)
                    if session.locks(on: row).isEmpty { KeepButton(item: row.id) }
                }
                SupportOf(decision: decision)
            }
        } else {
            UnreadRow(item: decision.item)
        }
    }
}

/// An item that needs another look: why, and what the user can do about it.
struct StaleRow: View {
    let decision: Decision
    @Environment(Session.self) private var session

    var body: some View {
        if let row = session.index.rows[decision.item], let reason = decision.stale {
            VStack(alignment: .leading, spacing: 10) {
                ItemLink(row: row, decision: decision)
                Text(reason.line)
                if let lock = session.locks(on: row).line, lock.key != reason.line.key { Text(lock) }
                if reason == .lastOfGroup { Text("Delete the others first. Then this one can be queued again.") }
                FlowLayout(spacing: 8) {
                    // An item in an open request may be gone already, so it can't be kept.
                    if !session.locks(on: row).contains(.unresolvedAttempt) { KeepButton(item: row.id) }
                    // Queued again now, the last one of a group would be held back again.
                    if reason != .lastOfGroup {
                        DecisionButton(row: row, source: decision.source).labelStyle(.titleOnly)
                    }
                    if let group = session.queue.groups.first(where: { $0.members.contains(row.id) }) {
                        NavigationLink("Open its group", value: Step.group(group.id))
                            .navigationLinkIndicatorVisibility(.hidden)
                    }
                }
                .buttonStyle(.roomy)
            }
        } else {
            UnreadRow(item: decision.item)
        }
    }
}

private struct KeepButton: View {
    let item: ItemID
    @Environment(Session.self) private var session

    var body: some View {
        Button("Keep") { Task { await session.keep(item) } }.buttonStyle(.roomy)
    }
}

private struct InBatch: View {
    let decision: Decision
    let name: String
    @Environment(Session.self) private var session

    var body: some View {
        Tick(
            isOn: Binding { session.isIncluded(decision) } set: { session.include($0, [decision]) }, shape: "circle"
        ) {
            EmptyView()
        }
        .accessibilityLabel("Include \(name)")
        .accessibilityInputLabels(["Include"])
    }
}

/// The item itself. A tap opens it.
private struct ItemLink: View {
    let row: AssetRow
    let decision: Decision
    @Environment(Session.self) private var session

    var body: some View {
        NavigationLink(value: Step.item(row.id, decision.source)) {
            HStack(spacing: 12) {
                ItemPicture(item: row.id).frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    SizeText(size: row.size)
                    Text(row.media == .video ? "\(row.dayText) · \(row.durationText)" : row.dayText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    marks
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .item(row, from: decision.source, saying: "\(String(localized: row.size.text)), \(String(localized: row.size.mark))")
        .task(id: row.id) { await session.readFiles(inRAW: row) }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    @ViewBuilder private var marks: some View {
        let marks = Mark.besidesQueued(for: row, in: session)
        if !marks.isEmpty { FlowLayout(spacing: 4) { ForEach(marks, id: \.symbol) { $0 } } }
    }
}

/// What the delete rests on, if anything: the photo that is kept instead, or the smaller copy.
struct SupportOf: View {
    let decision: Decision
    @Environment(Session.self) private var session

    var body: some View {
        if let support = decision.restsOn, let row = session.index.rows[support.item] {
            HStack(spacing: 10) {
                ItemPicture(item: row.id).frame(width: 36, height: 36).clipShape(.rect(cornerRadius: 6))
                Text(decision.replacedBy == nil ? "Its keeper stays: \(row.dateText)" : "Replaced by its smaller copy: \(String(localized: row.size.text))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The index can be a moment behind the queue. The item is still queued, so it is not left out in silence.
private struct UnreadRow: View {
    let item: ItemID

    var body: some View {
        Reflow(spacing: 12) {
            Text("This one can’t be shown right now.").frame(maxWidth: .infinity, alignment: .leading)
            KeepButton(item: item)
        }
    }
}
