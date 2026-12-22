import LookTwiceCore
import SwiftUI

/// One thing to know about a photo in its group.
struct MemberLine: Identifiable {
    enum Kind { case pixels, reason, onlyHere, needsLook, lock }

    let id: Kind
    let text: LocalizedStringResource
    let spoken: LocalizedStringResource

    private init(id: Kind, text: LocalizedStringResource, spoken: LocalizedStringResource? = nil) {
        self.id = id
        self.text = text
        self.spoken = spoken ?? text
    }

    /// Its size in pixels where that differs in the group, what the keeper has over this photo or why it is the
    /// keeper, then what speaks for keeping it, then what stands in the way.
    static func all(for row: AssetRow, in group: PhotoGroup, _ session: Session) -> [MemberLine] {
        var lines: [MemberLine] = []
        // The keeper can be a small version of a photo beside it. The two look the same on a screen.
        if session.differInPixels(group) {
            lines.append(MemberLine(id: .pixels, text: "\(row.pixels)", spoken: row.spokenPixels))
        }
        let reason = group.reason(for: row.id)?.otherLine ?? group.reason.keeperLine
        lines.append(MemberLine(id: .reason, text: reason))
        if let more = OnlyHere(row.id, in: group, rows: session.index.rows, gates: session.engine.gates) {
            lines.append(MemberLine(id: .onlyHere, text: more.note))
        }
        if let stale = session.queue.decisions[row.id]?.stale {
            lines.append(MemberLine(id: .needsLook, text: stale.line))
        }
        if let lock = session.locks(on: row).line { lines.append(MemberLine(id: .lock, text: lock)) }
        return lines
    }
}

struct MemberLines: View {
    let lines: [MemberLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(lines) { line in
                if line.id == .onlyHere {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "person.2.fill").accessibilityHidden(true)
                        Text(line.text)
                    }
                    .fontWeight(.semibold)
                } else {
                    Text(line.text).foregroundStyle(.secondary)
                }
            }
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// A photo of a group: what it is, where it stands and every action on it, for VoiceOver and Voice Control.
    /// - Parameter open: what a tap does.
    func member(
        _ row: AssetRow, of group: PhotoGroup, from source: DecisionSource, _ lines: [MemberLine],
        open: (() -> Void)? = nil
    ) -> some View {
        modifier(MemberAccess(row: row, group: group, source: source, lines: lines, open: open))
    }
}

private struct MemberAccess: ViewModifier {
    let row: AssetRow
    let group: PhotoGroup
    let source: DecisionSource
    let lines: [MemberLine]
    let open: (() -> Void)?

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    func body(content: Content) -> some View {
        let isKeeper = row.id == group.keeper
        let photos = session.present(in: group)
        let place = (photos.firstIndex(of: row.id) ?? 0) + 1
        // Its place comes first: the photos of a group often share their type and date.
        let words = ["\(place) of \(photos.count)"] + (isKeeper ? [Mark.keeper.name] : []) + lines.map(\.spoken)
        content
            .item(row, from: source, saying: words.map { String(localized: $0) }.joined(separator: ", "), open: open)
            .accessibilityActions {
                if !isKeeper {
                    Button("Make keeper") { Task { await session.changeKeeper(to: row.id, in: group) } }
                }
                if source != .compare, let step = Step.compare(row.id, in: group) {
                    Button("Compare") { navigator.open(step) }
                }
            }
    }
}

extension Step {
    /// The keeper beside this photo, or beside another one when this is the keeper.
    static func compare(_ item: ItemID, in group: PhotoGroup) -> Step? {
        let other = item == group.keeper ? group.members.first { $0 != item } : item
        return other.map { .compare(group.id, group.keeper, $0) }
    }
}
