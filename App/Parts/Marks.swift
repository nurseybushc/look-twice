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
    }
}

extension Mark {
    static var keeper: Mark { Mark(name: "Keeper", symbol: "checkmark.circle.fill", tint: .green) }
    static var queued: Mark { Mark(name: "In queue", symbol: "trash.fill", tint: .red) }
    static var needsLook: Mark { Mark(name: "Needs another look", symbol: "exclamationmark.triangle.fill", tint: .orange) }
    static var locked: Mark { Mark(name: "Locked", symbol: "lock.fill") }
    static func protected(_ protection: Protection) -> Mark { Mark(name: protection.name, symbol: protection.symbol) }
}

extension Mark {
    /// Where one item stands: queued, waiting for another look or locked first, then what protects it.
    static func all(for row: AssetRow, in session: Session) -> [Mark] {
        var marks: [Mark] = []
        if let decision = session.queue.decisions[row.id] { marks.append(decision.stale == nil ? .queued : .needsLook) }
        if !session.locks(on: row).isEmpty { marks.append(.locked) }
        return marks + row.state.protections.sorted().map(Mark.protected)
    }
}

struct ItemMarks: View {
    let row: AssetRow
    @Environment(Session.self) private var session

    var body: some View {
        let marks = Mark.all(for: row, in: session)
        if !marks.isEmpty {
            FlowLayout(spacing: 4) { ForEach(marks, id: \.symbol) { $0 } }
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
            height: lines.map(\.height).reduce(0, +) + spacing * Double(max(0, lines.count - 1)))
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
            y += line.height + spacing
        }
    }

    private struct Line {
        var views: [Int] = []
        var width = 0.0
        var height = 0.0
    }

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
