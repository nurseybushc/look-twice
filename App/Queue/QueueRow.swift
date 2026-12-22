import LookTwiceCore
import SwiftUI

/// A queued item: in or out of the next batch, what it is, what its delete rests on, and Keep.
struct QueueRow: View {
    let decision: Decision
    let isOffered: Bool
    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if let row = session.index.rows[decision.item] {
            VStack(alignment: .leading, spacing: 8) {
                Reflow(spacing: 8) {
                    if isOffered { InBatch(decision: decision, name: session.spokenName(of: row)) }
                    QueuedItem(row: row, source: decision.source)
                    KeepButton(item: row.id)
                }
                // Below the picture, and not below the tick.
                SupportOf(decision: decision).padding(.leading, isOffered && !textSize.isAccessibilitySize ? 52 : 0)
            }
        } else {
            UnreadRow(item: decision.item)
        }
    }
}

/// An item of a request that Photos has not answered. It may be gone already, so nothing can be done with it.
struct WaitingRow: View {
    let item: ItemID
    @Environment(Session.self) private var session

    var body: some View {
        if let row = session.index.rows[item] {
            // Another keeper or another level can take the decision away. The request is open all the same.
            let decision = session.queue.decisions[item]
            VStack(alignment: .leading, spacing: 8) {
                QueuedItem(row: row, source: decision?.source ?? .groups)
                if let reason = decision?.stale {
                    Text(reason.line)
                } else if let decision {
                    SupportOf(decision: decision)
                }
            }
        } else {
            Text(UnreadRow.line)
        }
    }
}

/// An item that needs another look: why, and what the user can do about it.
struct StaleRow: View {
    let decision: Decision
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        if let row = session.index.rows[decision.item], let reason = decision.stale {
            let group = session.queue.groups.first { $0.members.contains(row.id) }
            // Queued again now, it would only be held back again.
            let isLast = reason == .lastOfGroup && group.flatMap(session.heldBack) == row.id
            let locks = session.locks(on: row)
            VStack(alignment: .leading, spacing: 10) {
                QueuedItem(row: row, source: decision.source)
                if isLast {
                    Text("Every photo of its group is queued, so this one is held back.")
                    Text("Delete the others first. Then this one can be queued again.")
                } else {
                    Text(reason.line)
                }
                if let lock = locks.line { Text(lock) }
                FlowLayout(spacing: 8) {
                    // Not a `DecisionButton`: like Keep, it takes its row away, and the next photo has its buttons in
                    // the same place.
                    if !isLast, locks.isEmpty {
                        Button("Delete", role: .destructive) {
                            session.taps.take { Task { await session.delete(row.id, from: decision.source) } }
                        }
                    }
                    KeepButton(item: row.id)
                    if let group { Button("Open its group") { navigator.open(.group(group.id, at: row.id)) } }
                }
                .buttonStyle(.roomy)
            }
        } else {
            UnreadRow(item: decision.item)
        }
    }
}

extension Session {
    /// The photo that is held back while every photo of a group in view holds a decision: its keeper, or without it the
    /// best one left. The reason can still stand with an earlier keeper, which nothing holds back any more.
    func heldBack(in group: PhotoGroup) -> ItemID? {
        let inView = group.ranking.filter { index.rows[$0] != nil }
        guard inView.count > 1, inView.allSatisfy({ queue.decisions[$0] != nil }) else { return nil }
        return inView.contains(group.keeper) ? group.keeper : inView[0]
    }
}

private struct KeepButton: View {
    let item: ItemID
    @Environment(Session.self) private var session

    var body: some View {
        Button("Keep") { session.taps.take { Task { await session.keep(item) } } }.buttonStyle(.roomy)
    }
}

private struct InBatch: View {
    let decision: Decision
    let name: String
    @Environment(Session.self) private var session

    var body: some View {
        let isIncluded = Binding {
            !decision.isLeftOut
        } set: { isIncluded in
            // It can come up where Keep was, or the OK of a notice.
            session.taps.pass { Task { await session.leaveOut(!isIncluded, [decision]) } }
        }
        Tick(isOn: isIncluded, shape: "circle") { EmptyView() }
        .accessibilityLabel("Include \(name)")
        .accessibilityInputLabels(["Include"])
    }
}

/// The item itself, with the files a delete of a RAW photo takes along.
private struct QueuedItem: View {
    let row: AssetRow
    let source: DecisionSource
    @Environment(Session.self) private var session

    var body: some View {
        let marks = Mark.besidesQueued(for: row, in: session)
        ItemLink(row: row, source: source) {
            if !marks.isEmpty { FlowLayout(spacing: 4) { ForEach(marks, id: \.symbol) { $0 } } }
            if row.state.isRAW, let files = session.filesInRAW[row.id] { Text(files.formatted()).font(.footnote) }
        }
        .accessibilityLabel(session.spokenName(of: row))
        .task(id: row.id) { await session.readFiles(inRAW: row) }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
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
                Text(line(row, named: row.dateText)).font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(line(row, named: session.spokenName(of: row))))
        }
    }

    private func line(_ row: AssetRow, named name: String) -> LocalizedStringResource {
        decision.replacedBy == nil
            ? "Its keeper stays: \(name)"
            : "Replaced by its smaller copy: \(String(localized: row.size.text))"
    }
}

/// The index can be a moment behind the queue. The item is still queued, so it is not left out in silence.
private struct UnreadRow: View {
    static let line: LocalizedStringResource = "This one can’t be shown right now."
    let item: ItemID

    var body: some View {
        Reflow(spacing: 12) {
            Text(Self.line).frame(maxWidth: .infinity, alignment: .leading)
            KeepButton(item: item)
        }
    }
}
