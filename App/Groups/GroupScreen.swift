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
    /// The least height of a picture above its words. Where they need more room than that leaves, the screen scrolls.
    private static let leastPicture = 160.0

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
                MemberDetails(row: row, group: group, source: .groups)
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
                            viewer.frame(minHeight: Self.leastPicture)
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
                // A photo that came up for one that is gone stays, whichever becomes the keeper.
                item = current
                navigator.photoInGroup[id] = current
            }
            // By itself. SwiftUI runs an initial action again when the user comes back from Compare or another tab.
            .onChange(of: current) { zoom = Zoom() }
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
        let stacked = min(space.width, max(Self.leastPicture, space.height - wordsHeight) * keeper.ratio)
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

/// Every action on one photo of a group, and what there is to know about it. It is as high as any photo of the group
/// needs, so no button moves when another photo comes up, and none comes up where another one was.
struct MemberDetails: View {
    let row: AssetRow
    let group: PhotoGroup
    let source: DecisionSource
    /// Which of two pictures on the screen it belongs to.
    var side: LocalizedStringResource?

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(kinds) { details(of: $0).environment(\.takesKeys, false).hidden() }
            details(of: row)
        }
    }

    private func details(of row: AssetRow) -> some View {
        let lines = MemberLine.all(for: row, in: group, session)
        return VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 8) {
                Button("Make keeper") { Task { await session.changeKeeper(to: row.id, in: group) } }
                    .disabled(row.id == group.keeper)
                    .key(.makeKeeper)
                    .inputLabel("Make keeper", on: side)
                if source != .compare, let step = Step.compare(row.id, in: group) {
                    Button("Compare") { navigator.open(step) }.key(.compare)
                }
                // Last, because a locked photo has none.
                DecisionButton(row: row, source: source, side: side, hasKeys: true)
            }
            .labelStyle(.titleOnly)
            .buttonStyle(.roomy)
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

    /// One photo for everything that can be said here. In a long burst most of them say the same.
    private var kinds: [AssetRow] {
        var seen: Set<String> = []
        return session.present(in: group).compactMap { session.index.rows[$0] }.filter { row in
            let words = Mark.all(for: row, in: session).map(\.name)
                + MemberLine.all(for: row, in: group, session).map(\.text) + [row.size.mark]
            // Two sizes are about as wide when they are as long.
            let size = String(localized: row.size.text).count
            return seen.insert("\(size) \(words.map { String(localized: $0) })").inserted
        }
    }
}
