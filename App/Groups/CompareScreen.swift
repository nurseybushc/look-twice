import LookTwiceCore
import SwiftUI

/// Two photos of one group with one zoom, so both show the same part.
struct CompareScreen: View {
    let group: PhotoGroup.ID
    let left: ItemID
    let right: ItemID

    @Environment(Navigator.self) private var navigator

    var body: some View {
        FollowedGroup(id: group, photos: [left, right]) {
            CompareView(id: group, group: $0, start: navigator.photosInCompare[group] ?? [left, right])
        }
    }
}

private struct CompareView: View {
    /// The name the group was opened with. Grouped again, it has another one.
    let id: PhotoGroup.ID
    let group: PhotoGroup

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var first: ItemID
    @State private var second: ItemID
    @State private var originals = [Original(), Original()]
    @State private var zoom = Zoom()
    @State private var space = CGSize.zero
    /// About what the words and buttons under one picture need, in a wide space and in a narrow one. The buttons and
    /// arrows make it grow less than the words do.
    @ScaledMetric(relativeTo: .largeTitle) private var wordsHeight = 150.0
    @ScaledMetric(relativeTo: .largeTitle) private var narrowWordsHeight = 245.0
    /// About what Full quality and its note need.
    @ScaledMetric(relativeTo: .largeTitle) private var footHeight = 90.0

    init(id: PhotoGroup.ID, group: PhotoGroup, start: [ItemID]) {
        self.id = id
        self.group = group
        _first = State(initialValue: start[0])
        _second = State(initialValue: start[1])
    }

    var body: some View {
        let photos = session.present(in: group)
        // Either photo can go while the group stays, and all of them can go at once. The other one keeps its side.
        let one = ([first, group.keeper] + photos).first { photos.contains($0) && $0 != second }
        let two = ([second, group.keeper] + photos).first { photos.contains($0) && $0 != one }
        if let one, let two, let firstRow = session.index.rows[one], let secondRow = session.index.rows[two] {
            let isBeside = isBeside(photos.compactMap { session.index.rows[$0]?.ratio })
            let pictures = isBeside ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
            let isLarge = textSize.isAccessibilitySize
            let kinds = kinds(photos)
            let firstPane = Pane(
                side: .first, row: firstRow, group: group, photos: photos, kinds: kinds, other: two, item: $first)
            let secondPane = Pane(
                side: .second, row: secondRow, group: group, photos: photos, kinds: kinds, other: one, item: $second)
            ScrollView {
                VStack(spacing: 12) {
                    pictures {
                        picture(firstRow, originals[0], isBeside)
                            // The two are zoomed and moved together, so one of them is enough for the keys.
                            .environment(\.takesKeys, false)
                        if !isBeside && !isLarge { firstPane.frame(maxWidth: 560) }
                        picture(secondRow, originals[1], isBeside)
                    }
                    if isBeside || isLarge {
                        let panes = isLarge
                            ? AnyLayout(VStackLayout(spacing: 24))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                        panes {
                            firstPane
                            secondPane
                        }
                    } else {
                        secondPane.frame(maxWidth: 560)
                    }
                    FullQuality(rows: [firstRow, secondRow], originals: originals)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            .navigationTitle("Compare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem { ZoomButtons(zoom: $zoom) } }
            .onChange(of: [one, two], initial: true) {
                // A photo that came up for one that is gone stays, whatever comes up on the other side.
                (first, second) = (one, two)
                navigator.photosInCompare[id] = [one, two]
            }
            // What was read is of a photo that is no longer here, or of one as it was before. The other one goes with
            // it: at two qualities the better picture would look like the better photo.
            .onChange(of: [firstRow, secondRow].map(Original.Subject.init)) { closeOriginals() }
            .onDisappear { closeOriginals() }
        }
    }

    /// One photo for everything that the words below a picture can say. In a long burst most of them say the same.
    private func kinds(_ photos: [ItemID]) -> [AssetRow] {
        var seen: Set<String> = []
        return photos.compactMap { session.index.rows[$0] }.filter { row in
            let words = Mark.all(for: row, in: session).map(\.name)
                + MemberLine.all(for: row, in: group, session).map(\.text) + [row.size.mark]
            // Two sizes are about as wide when they are as long.
            let size = String(localized: row.size.text).count
            return seen.insert("\(size) \(words.map { String(localized: $0) })").inserted
        }
    }

    private func closeOriginals() { for original in originals { original.close() } }

    private func picture(_ row: AssetRow, _ original: Original, _ isBeside: Bool) -> some View {
        ItemViewer(row: row, original: original, zoom: $zoom)
            // By the space and not by the words below, or what stands there would move when another photo comes up.
            .frame(height: max(leastHeight, room(isBeside: isBeside).height))
            .member(row, of: group, from: .compare, MemberLine.all(for: row, in: group, session))
    }

    private var leastHeight: Double { min(160, space.height * 0.75) }

    /// The space for one picture, with the two side by side or one above the other.
    private func room(isBeside: Bool) -> CGSize {
        // Large words stand below both pictures, those of one side above those of the other.
        let words = isBeside && !textSize.isAccessibilitySize
            ? (space.width < 600 ? narrowWordsHeight : wordsHeight) : 2 * wordsHeight
        let height = space.height - footHeight - words
        return isBeside
            ? CGSize(width: space.width / 2, height: height) : CGSize(width: space.width, height: height / 2)
    }

    /// Whichever way shows the pictures larger. All photos of the group decide, so that nothing jumps from one to
    /// the next.
    private func isBeside(_ ratios: [Double]) -> Bool {
        // With large words both pictures are on screen at their least height.
        let least = textSize.isAccessibilitySize ? leastHeight : 0
        func area(_ room: CGSize) -> Double {
            ratios.reduce(0) { sum, ratio in
                let width = min(room.width, max(room.height, least) * ratio)
                return sum + width * width / ratio
            }
        }
        return area(room(isBeside: true)) >= area(room(isBeside: false))
    }
}

private enum Side: CaseIterable {
    case first, second

    var name: LocalizedStringResource {
        switch self {
        case .first: "First picture"
        case .second: "Second picture"
        }
    }
}

private struct Pane: View {
    let side: Side
    let row: AssetRow
    let group: PhotoGroup
    let photos: [ItemID]
    let kinds: [AssetRow]
    let other: ItemID
    @Binding var item: ItemID

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 12) {
                // Large words of both sides stand below both pictures. For VoiceOver the container has this name.
                if textSize.isAccessibilitySize {
                    Text(side.name).font(.headline).frame(minHeight: 44).accessibilityHidden(true)
                }
                HStack {
                    step(by: -1)
                    ZStack {
                        // As wide as the longest one, so that the arrows stay where they are.
                        Text("\(photos.count) of \(photos.count)").hidden()
                        Text("\((photos.firstIndex(of: row.id) ?? 0) + 1) of \(photos.count)")
                    }
                    .font(.subheadline.monospacedDigit())
                    step(by: 1)
                }
            }
            ZStack(alignment: .topLeading) {
                // As high as any photo of the group needs, so that nothing below moves when another one comes up.
                ForEach(kinds) { words($0, hasKeys: false).hidden() }
                words(row, hasKeys: side == .second)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        // The screen scrolls, and no words are cut.
        .fixedSize(horizontal: false, vertical: true)
        // Read to its end before the other side.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(side.name))
    }

    private func words(_ row: AssetRow, hasKeys: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 8) {
                // First, because every photo has it. Delete would come up in its place after one that is locked.
                KeeperButton(row: row, group: group, side: side.name, hasKeys: hasKeys)
                DecisionButton(row: row, source: .compare, side: side.name, hasKeys: hasKeys)
            }
            .labelStyle(.titleOnly)
            .buttonStyle(.roomy)
            MemberDetails(row: row, group: group)
        }
    }

    private func step(by distance: Int) -> some View {
        let next = next(by: distance)
        return Button { if let next { item = next } } label: {
            Image(systemName: distance < 0 ? "chevron.backward" : "chevron.forward").frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(Text(name(by: distance)))
        .disabled(next == nil)
        .key(side == .first ? nil : distance < 0 ? .previous : .next)
    }

    /// The photo beside this one in the group, passing over the one on the other side.
    private func next(by distance: Int) -> ItemID? {
        let choices = photos.filter { $0 != other }
        guard let place = choices.firstIndex(of: row.id), choices.indices.contains(place + distance) else { return nil }
        return choices[place + distance]
    }

    private func name(by distance: Int) -> LocalizedStringResource {
        switch side {
        case .first: distance < 0 ? "First picture: previous photo" : "First picture: next photo"
        case .second: distance < 0 ? "Second picture: previous photo" : "Second picture: next photo"
        }
    }
}

/// Reads both originals, because the two are only comparable at one quality.
private struct FullQuality: View {
    let rows: [AssetRow]
    let originals: [Original]
    @Environment(Session.self) private var session

    var body: some View {
        // The notes stand under the button in every layout, so it stays where it is when they come and go.
        VStack(spacing: 8) {
            Button("Full quality", systemImage: "photo.badge.arrow.down") {
                for (row, original) in zip(rows, originals) { original.showFullQuality(of: row, in: session) }
            }
            .key(.fullQuality)
            .buttonStyle(.roomy)
            if case .notAsked = originals[1].state { OriginalNote(original: originals[1]) }
            ForEach(Array(zip(Side.allCases, originals)), id: \.0) { side, original in
                if case .failed = original.state {
                    VStack(spacing: 2) {
                        Text(side.name).font(.footnote.weight(.semibold))
                        OriginalNote(original: original)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
    }
}
