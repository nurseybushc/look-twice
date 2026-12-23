import LookTwiceCore
import SwiftUI

/// A short label on a solid plate, so it can be read on top of any picture. It always has a symbol and a
/// word: color alone never says anything.
struct Mark: View {
    let name: LocalizedStringResource
    let symbol: String
    var tint = Color.primary

    var body: some View {
        // Not a Label: a list would give its symbol a column of its own.
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(name)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color(.systemBackground), in: .capsule)
        .overlay { Capsule().strokeBorder(Color(.separator)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}

extension Mark {
    static var keeper: Mark { Mark(name: "Keeper", symbol: "checkmark.circle.fill", tint: .green) }
    static var queued: Mark { Mark(name: "In queue", symbol: "trash.fill", tint: .red) }
    static var needsLook: Mark { Mark(name: "Needs another look", symbol: "exclamationmark.triangle.fill", tint: .orange) }
    static var locked: Mark { Mark(name: "Locked", symbol: "lock.fill") }
    /// The still and its video are one item, so they go together.
    static var live: Mark { Mark(name: "With its video", symbol: "livephoto") }
    /// This app made it. In a list it can stand beside its original, which has the same date and length.
    static var copy: Mark { Mark(name: "Smaller copy", symbol: Place.copies.symbol) }
    static func protected(_ protection: Protection) -> Mark { Mark(name: protection.name, symbol: protection.symbol) }
    /// Deleting a RAW photo removes every file in it, so its mark names them.
    static func raw(_ files: [String]) -> Mark {
        files.isEmpty ? protected(.raw) : Mark(name: "RAW: \(files.formatted())", symbol: Protection.raw.symbol)
    }
}

extension Decision {
    var mark: Mark { stale == nil ? .queued : .needsLook }
}

extension Mark {
    /// Where one item stands: queued, waiting for another look or locked first, then what protects it and
    /// what a delete takes along.
    static func all(for row: AssetRow, in session: Session) -> [Mark] {
        (session.queue.decisions[row.id].map { [$0.mark] } ?? [])
            + besidesQueued(for: row, in: session, files: session.filesInRAW[row.id] ?? [])
    }

    /// For a screen where every item is queued, so that no mark has to say it.
    /// - Parameter files: those of a RAW photo, where they have no line of their own.
    static func besidesQueued(for row: AssetRow, in session: Session, files: [String] = []) -> [Mark] {
        var marks: [Mark] = session.locks(on: row).isEmpty ? [] : [.locked]
        marks += row.state.protections.sorted().map { $0 == .raw ? .raw(files) : .protected($0) }
        if row.traits.contains(.live) { marks.append(.live) }
        if row.markedName != nil { marks.append(.copy) }
        return marks
    }
}

extension AssetRow {
    /// What VoiceOver says of an item after its name: its marks, how long it is, and more where there is more to say.
    func spokenValue(_ marks: [Mark], first: String? = nil, more: [String] = []) -> String {
        let length = media == .video ? spokenDuration : nil
        return ([first].compactMap(\.self) + marks.map { String(localized: $0.name) } + [length].compactMap(\.self) + more)
            .formatted(.list(type: .and, width: .narrow))
    }
}

struct ItemMarks: View {
    let row: AssetRow
    @Environment(Session.self) private var session

    var body: some View {
        let marks = Mark.all(for: row, in: session)
        if !marks.isEmpty {
            FlowLayout(spacing: 4) { ForEach(marks, id: \.symbol) { $0 } }
                .task(id: row.id) { await session.readFiles(inRAW: row) }
        }
    }
}

/// Lays its views out like words, starting a new line when one is full.
struct FlowLayout: Layout {
    var spacing = 8.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(in: proposal.width ?? .infinity, subviews)
        return CGSize(
            width: lines.map(\.width).max() ?? 0,
            height: lines.map(\.height).reduce(0, +) + lines.dropLast().map(gap).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(in: bounds.width, subviews) {
            var x = bounds.minX
            for index in line.views {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + gap(below: line)
        }
    }

    private struct Line {
        var views: [Int] = []
        var width = 0.0
        var height = 0.0
    }

    /// Large text needs more room between its lines.
    private func gap(below line: Line) -> Double { max(spacing, line.height / 6) }

    private func lines(in width: Double, _ subviews: Subviews) -> [Line] {
        var lines: [Line] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            if lines.isEmpty || lines[lines.count - 1].width + spacing + size.width > width { lines.append(Line()) }
            var line = lines[lines.count - 1]
            line.width += size.width + (line.views.isEmpty ? 0 : spacing)
            line.height = max(line.height, size.height)
            line.views.append(index)
            lines[lines.count - 1] = line
        }
        return lines
    }
}
