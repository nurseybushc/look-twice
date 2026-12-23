import LookTwiceCore
import SwiftUI

/// One group: the current photo large, all of them in a strip, and every action on the photo and the group.
struct GroupScreen: View {
    let id: PhotoGroup.ID
    var at: ItemID?

    @Environment(Navigator.self) private var navigator

    var body: some View {
        FollowedGroup(id: id, photos: at.map { [$0] } ?? []) {
            GroupView(id: id, group: $0, start: navigator.photoInGroup[id] ?? at)
        }
    }
}

private struct GroupView: View {
    /// The name the group was opened with. Grouped again, it has another one.
    let id: PhotoGroup.ID
    let group: PhotoGroup

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var item: ItemID
    @State private var zoom = Zoom()
    @State private var original = Original()
    @State private var space = CGSize.zero
    @State private var height = 0.0
    /// About what stands under the picture, with the bar.
    @ScaledMetric private var wordsHeight = 280.0
    /// The least height that leaves room for a bar.
    @ScaledMetric private var leastHeight = 320.0

    private static let panel = 380.0

    init(id: PhotoGroup.ID, group: PhotoGroup, start: ItemID?) {
        self.id = id
        self.group = group
        _item = State(initialValue: start ?? group.keeper)
    }

    var body: some View {
        let photos = session.present(in: group)
        // The photo on screen can go while the group stays, and all of them can go at once.
        if let current = [item, group.keeper].first(where: photos.contains) ?? photos.first,
            let row = session.index.rows[current]
        {
            let viewer = ItemViewer(row: row, original: original, zoom: $zoom)
            let details = VStack(alignment: .leading, spacing: 12) {
                MemberStrip(group: group, photos: photos, current: Binding { current } set: { item = $0 })
                MemberDetails(row: row, group: group)
                FlowLayout(spacing: 8) {
                    DecisionButton(row: row, source: .groups, hasKeys: true)
                    KeeperButton(row: row, group: group, hasKeys: true)
                    if let step = Step.compare(row.id, in: group) {
                        Button("Compare") { navigator.open(step) }.key(.compare)
                    }
                }
                .labelStyle(.titleOnly)
                .buttonStyle(.roomy)
                // A locked burst has one reason for the photo and the group. It is said once.
                if let line = session.others(of: group).line, line != session.locks(on: row).line {
                    Text(line).font(.footnote)
                }
                if isShort { FlowLayout(spacing: 8) { GroupButtons(group: group, hasKeys: true) }.buttonStyle(.roomy) }
                if group.isReviewed {
                    FlowLayout(spacing: 12) {
                        Text("This group is under Reviewed.").font(.footnote).frame(minHeight: 44)
                        MoveBackButton(group: group, hasKeys: true).buttonStyle(.roomy)
                    }
                }
                if group.isBurst {
                    Text("Photos shows a burst as one stack.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding()
            // The picture gives way, not the words.
            .fixedSize(horizontal: false, vertical: true)
            Group {
                if isBeside(session.index.rows[group.keeper] ?? row) {
                    HStack(spacing: 0) {
                        viewer
                        // A stack of its own, or the line above the bar would stand upright.
                        VStack { ScrollView { details }.modifier(GroupBar(group: group, isShown: !isShort)) }
                            .frame(width: min(Self.panel, space.width / 2))
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            viewer.frame(minHeight: 160)
                            details
                        }
                        // Fills the screen, and grows past it when the words need the room.
                        .frame(minHeight: height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
                    .modifier(GroupBar(group: group, isShown: !isShort))
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            .navigationTitle("\((photos.firstIndex(of: current) ?? 0) + 1) of \(photos.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem { ZoomButtons(zoom: $zoom) } }
            .onChange(of: current, initial: true) {
                zoom = Zoom()
                // A photo that came up for one that is gone stays, whichever becomes the keeper.
                item = current
                navigator.photoInGroup[id] = current
            }
        }
    }

    /// A bar would take too much of the screen, as on a phone on its side or with very large text. The buttons
    /// for the group then follow those for the photo.
    private var isShort: Bool { space.height < leastHeight }

    /// The words stand beside the picture where that leaves it larger. The keeper decides for the whole group,
    /// so that nothing jumps from one photo to the next.
    private func isBeside(_ keeper: AssetRow) -> Bool {
        guard !textSize.isAccessibilitySize else { return false }
        let beside = min(space.width - min(Self.panel, space.width / 2), space.height * keeper.ratio)
        let stacked = min(space.width, max(0, space.height - wordsHeight) * keeper.ratio)
        return beside > stacked
    }
}

private struct GroupBar: ViewModifier {
    let group: PhotoGroup
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown { content.actionBar { GroupButtons(group: group, hasKeys: true) } } else { content }
    }
}

/// What a photo is, where it stands and how it compares with its keeper.
struct MemberDetails: View {
    let row: AssetRow
    let group: PhotoGroup

    @Environment(Session.self) private var session

    var body: some View {
        let lines = MemberLine.all(for: row, in: group, session)
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 6) {
                if row.id == group.keeper { Mark.keeper }
                ItemMarks(row: row)
                SizeText(size: row.size)
                // Beside the size of the file, and not among the reasons.
                ForEach(lines.filter { $0.id == .pixels }) { line in
                    Text(line.text).font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityLabel(Text(line.spoken))
                }
            }
            MemberLines(lines: lines.filter { $0.id != .pixels })
        }
    }
}

/// Makes one photo of a group its keeper.
struct KeeperButton: View {
    let row: AssetRow
    let group: PhotoGroup
    /// Which of two pictures on the screen it belongs to.
    var side: LocalizedStringResource?
    /// Only for one photo on the screen, so that the keys say which one they mean.
    var hasKeys = false

    @Environment(Session.self) private var session

    var body: some View {
        Button("Make keeper") { Task { await session.changeKeeper(to: row.id, in: group) } }
            .disabled(row.id == group.keeper)
            .key(hasKeys ? .makeKeeper : nil)
            .inputLabel("Make keeper", on: side)
    }
}
