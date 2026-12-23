import LookTwiceCore
import SwiftUI

/// One group: its keeper large, every other photo with what the keeper has over it, and what can be done with
/// the group.
struct GroupCard: View {
    let id: PhotoGroup.ID
    /// There is room for the others beside the keeper.
    let isWide: Bool

    /// Every look-alike group fits. Only a burst can be longer.
    private static let limit = 10
    private static let shownOfLong = 8

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    /// The list hears a moment later than the queue that a group has gone. Until then its card stays, or the one below
    /// would come up under a finger and go down again.
    @State private var latest: PhotoGroup?

    var body: some View {
        let now = session.group(id)
        if let group = now ?? latest {
            let others = session.present(in: group).filter { $0 != group.keeper }
            let shown = others.count > Self.limit ? Array(others.prefix(Self.shownOfLong)) : others
            let layout = isWide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
            VStack(alignment: .leading, spacing: 12) {
                GroupHeader(group: group)
                layout {
                    if let keeper = session.index.rows[group.keeper] {
                        MemberButton(row: keeper, group: group) { KeeperPicture(row: keeper) }
                    }
                    ItemGrid(items: shown) { row in
                        MemberButton(row: row, group: group) { ItemTile(row: row) { ItemMarks(row: row) } }
                    }
                }
                // Or the keeper would give way to the others beside it, and shrink with every line below.
                .fixedSize(horizontal: false, vertical: true)
                if others.count > shown.count {
                    Button("\(others.count - shown.count) more photos") { navigator.open(.group(id)) }
                        .buttonStyle(.roomy)
                }
                if let line = session.others(of: group).line { Text(line).font(.subheadline) }
                FlowLayout(spacing: 8) {
                    GroupButtons(group: group, showsAll: shown.count == others.count)
                    MoveBackButton(group: group)
                }
                .buttonStyle(.roomy)
            }
            .padding(.vertical, 6)
            .onChange(of: now, initial: true) { if let now { latest = now } }
        }
    }
}

/// When its photos were taken and how many there are.
struct GroupHeader: View {
    let group: PhotoGroup
    @Environment(Session.self) private var session

    var body: some View {
        let photos = session.present(in: group)
        VStack(alignment: .leading, spacing: 3) {
            Text(photos.first.flatMap { session.index.rows[$0]?.dateText } ?? "").font(.headline)
            Text(group.isBurst ? "Burst of \(photos.count) photos" : "\(photos.count) photos")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A photo on a card, with its lines. A tap opens the group at it.
private struct MemberButton<Picture: View>: View {
    let row: AssetRow
    let group: PhotoGroup
    @ViewBuilder let picture: Picture

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let lines = MemberLine.all(for: row, in: group, session)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                picture
                // The card says once why its photos are locked.
                MemberLines(lines: lines.filter { $0.id != .lock })
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .member(row, of: group, from: .groups, lines, open: open)
    }

    private func open() { navigator.open(.group(group.id, at: row.id)) }
}

private struct KeeperPicture: View {
    let row: AssetRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ItemPicture(item: row.id)
                // An upright photo is cut to a square here, so that the others stay on screen with it.
                .aspectRatio(max(row.ratio, 1), contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
            FlowLayout(spacing: 4) {
                Mark.keeper
                ItemMarks(row: row)
            }
        }
    }
}
