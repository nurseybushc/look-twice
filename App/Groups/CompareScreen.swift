import LookTwiceCore
import SwiftUI

/// Two photos of one group with one zoom, so both show the same part.
struct CompareScreen: View {
    let group: PhotoGroup.ID
    let left: ItemID
    let right: ItemID

    var body: some View {
        FollowedGroup(id: group) { CompareView(group: $0, first: left, second: right) }
    }
}

private struct CompareView: View {
    let group: PhotoGroup

    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var first: ItemID
    @State private var second: ItemID
    @State private var firstOriginal = Original()
    @State private var secondOriginal = Original()
    @State private var zoom = Zoom()
    @State private var space = CGSize.zero
    /// About what the words and buttons under one picture need, in a wide space and in a narrow one.
    @ScaledMetric private var wordsHeight = 130.0
    @ScaledMetric private var narrowWordsHeight = 230.0
    /// About what Full quality and its note need.
    @ScaledMetric private var footHeight = 60.0

    init(group: PhotoGroup, first: ItemID, second: ItemID) {
        self.group = group
        _first = State(initialValue: first)
        _second = State(initialValue: second)
    }

    var body: some View {
        let photos = session.present(in: group)
        // Either photo can go while the group stays.
        let one = photos.contains(first) ? first : photos.first { $0 == group.keeper } ?? photos[0]
        let two = photos.contains(second) && second != one ? second : photos.first { $0 != one } ?? one
        if let firstRow = session.index.rows[one], let secondRow = session.index.rows[two] {
            let isBeside = isBeside(firstRow, secondRow)
            let pictures = isBeside ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
            let isLarge = textSize.isAccessibilitySize
            let firstPane = Pane(
                side: .first, row: firstRow, group: group, photos: photos, other: two, original: firstOriginal,
                item: $first)
            let secondPane = Pane(
                side: .second, row: secondRow, group: group, photos: photos, other: one, original: secondOriginal,
                item: $second)
            ScrollView {
                VStack(spacing: 12) {
                    pictures {
                        picture(firstRow, firstOriginal)
                        if !isBeside && !isLarge { firstPane.frame(maxWidth: 560) }
                        picture(secondRow, secondOriginal)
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
                    FullQuality(rows: [firstRow, secondRow], originals: [firstOriginal, secondOriginal])
                }
                .frame(minHeight: space.height)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            .navigationTitle("Compare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem { ZoomButtons(zoom: $zoom) } }
            .onChange(of: one) { firstOriginal.close() }
            .onChange(of: two) { secondOriginal.close() }
            .onDisappear {
                firstOriginal.close()
                secondOriginal.close()
            }
        }
    }

    private func picture(_ row: AssetRow, _ original: Original) -> some View {
        ItemViewer(row: row, original: original, zoom: $zoom)
            .frame(minHeight: min(160, space.height * 0.75))
            .member(row, of: group, from: .compare, MemberLine.all(for: row, in: group, session))
            .accessibilityAddTraits(.isImage)
    }

    /// Whichever way shows the two pictures larger.
    private func isBeside(_ first: AssetRow, _ second: AssetRow) -> Bool {
        // Large words stand below both pictures.
        let hasWords = !textSize.isAccessibilitySize
        let height = space.height - footHeight
        func area(_ row: AssetRow, _ width: Double, _ height: Double) -> Double {
            let fitted = min(width, max(height, 0) * row.ratio)
            return fitted * fitted / row.ratio
        }
        let words = !hasWords ? 0 : space.width < 600 ? narrowWordsHeight : wordsHeight
        let beside = CGSize(width: space.width / 2, height: height - words)
        let stacked = CGSize(width: space.width, height: height / 2 - (hasWords ? wordsHeight : 0))
        return area(first, beside.width, beside.height) + area(second, beside.width, beside.height)
            >= area(first, stacked.width, stacked.height) + area(second, stacked.width, stacked.height)
    }
}

private struct Pane: View {
    enum Side { case first, second }

    let side: Side
    let row: AssetRow
    let group: PhotoGroup
    let photos: [ItemID]
    let other: ItemID
    let original: Original
    @Binding var item: ItemID

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                step(by: -1)
                Text("\((photos.firstIndex(of: row.id) ?? 0) + 1) of \(photos.count)").font(.subheadline)
                step(by: 1)
            }
            MemberDetails(row: row, group: group)
            if case .failed = original.state { OriginalNote(original: original) }
            FlowLayout(spacing: 8) {
                MemberButtons(row: row, group: group, source: .compare, hasKeys: side == .second)
            }
            .labelStyle(.titleOnly)
            .buttonStyle(.roomy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        // The pictures give way, not the words.
        .fixedSize(horizontal: false, vertical: true)
        // Read to its end before the other side.
        .accessibilityElement(children: .contain)
    }

    private func step(by distance: Int) -> some View {
        let next = next(by: distance)
        return Button { if let next { item = next } } label: {
            Image(systemName: distance < 0 ? "chevron.backward" : "chevron.forward").frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(Text(name(by: distance)))
        .disabled(next == nil)
        .keyboardShortcut(side == .first ? nil : distance < 0 ? .previous : .next)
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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { parts }
            VStack(spacing: 8) { parts }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var parts: some View {
        Button("Full quality", systemImage: "photo.badge.arrow.down") {
            for (row, original) in zip(rows, originals) { original.showFullQuality(of: row, in: session) }
        }
        .keyboardShortcut(.fullQuality)
        .buttonStyle(.roomy)
        if case .notAsked = originals[1].state { OriginalNote(original: originals[1]) }
    }
}
