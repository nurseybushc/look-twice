import LookTwiceCore
import SwiftUI

/// The marks of an item, and the reason behind each one that keeps it from being queued like any other.
struct ItemStanding: View {
    let row: AssetRow
    @Environment(Session.self) private var session

    var body: some View {
        let reason = session.queue.decisions[row.id]?.stale
        // Whatever there is a reason for has a mark.
        if !Mark.all(for: row, in: session).isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ItemMarks(row: row)
                if let reason { Text(reason.line) }
                ForEach(session.locks(on: row).sorted(), id: \.self) { Text($0.line) }
                ForEach(row.state.protections.sorted(), id: \.self) { Text($0.line) }
            }
            .font(.subheadline)
        }
    }
}

/// What the index knows about an item, in words.
struct ItemFacts: View {
    let row: AssetRow
    let measuring: Measuring

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Fact(name: "Date", value: row.dateText)
            Fact(name: "Size", value: "\(String(localized: row.size.text)) (\(String(localized: row.size.mark)))")
            if row.size.isEstimate {
                MeasureButton(item: row.id, measuring: measuring, alignment: .trailing)
            }
            if row.media == .video { Fact(name: "Length", value: row.durationText, spoken: row.spokenDuration) }
            if row.pixelWidth > 0 {
                Fact(name: "Pixels", value: row.pixels, spoken: String(localized: row.spokenPixels))
            }
        }
    }
}

/// Reads the size of one item, and says what came of it.
struct MeasureButton: View {
    let item: ItemID
    let measuring: Measuring
    /// Of the button alone. The lines below it stay where they are.
    var alignment = Alignment.leading
    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if measuring.progress != nil {
                    ProgressView("Reading the file")
                } else {
                    Button("Measure", systemImage: "ruler") { measuring.start([item], in: session) }
                        .buttonStyle(.roomy)
                        .key(.measure)
                }
            }
            .frame(maxWidth: .infinity, alignment: alignment)
            ForEach(measuring.outcome?.lines ?? [], id: \.key) { Text($0).font(.footnote) }
        }
    }
}

/// A name and its value: on one line, or on two when they need the room.
private struct Fact: View {
    let name: LocalizedStringResource
    let value: String
    /// What VoiceOver says instead of the value, where that would be read as digits.
    var spoken: String?

    var body: some View {
        BesideOrBelow(lineSpacing: 2) {
            Text(name)
            Text(value).foregroundStyle(.secondary).accessibilityLabel(spoken ?? value)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The other half of a copy pair, and the group an item is in.
struct ItemRelations: View {
    let row: AssetRow
    let source: DecisionSource
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        if let line = session.pairLine(of: row) { Text(line).font(.subheadline) }
        ForEach(session.originals(of: row), id: \.self) {
            link("Show the original", symbol: "photo", to: .item($0, source))
        }
        ForEach(session.copies(of: row), id: \.self) {
            link("Show the smaller copy", symbol: "photo", to: .item($0, source))
        }
        // One alone is no group on any screen.
        if let group = session.group(of: row.id), case let count = session.inView(group).count, count > 1 {
            link(
                group.isBurst ? "One of \(count) photos in a burst" : "One of \(count) similar photos",
                symbol: "square.on.square", to: .group(group.id, at: row.id))
        }
    }

    private func link(_ name: LocalizedStringResource, symbol: String, to step: Step) -> some View {
        Button(name, systemImage: symbol) { navigator.open(step) }.buttonStyle(.roomy)
    }
}

extension Session {
    /// The items in view that this one was made from. There is one at most, unless two have the same name and date.
    func originals(of copy: AssetRow) -> [ItemID] { inView(queue.pairs.originals(of: copy.id)) }
    fileprivate func copies(of original: AssetRow) -> [ItemID] { inView(queue.pairs.copies(of: original.id)) }
    private func inView(_ items: Set<ItemID>) -> [ItemID] { items.filter { index.rows[$0] != nil }.sorted() }

    /// Says that an item is half of a pair, because the two look alike and only one of them can be queued.
    func pairLine(of row: AssetRow) -> LocalizedStringResource? {
        if !originals(of: row).isEmpty {
            return "This is a smaller copy made by Look Twice. It and its original are never deleted together."
        }
        if row.markedName != nil { return "This is a smaller copy made by Look Twice. Its original can’t be found." }
        if !copies(of: row).isEmpty {
            return "Look Twice made a smaller copy of this. The two are never deleted together."
        }
        return nil
    }
}
