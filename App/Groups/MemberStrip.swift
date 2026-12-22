import LookTwiceCore
import SwiftUI

/// Every photo of a group in capture order, with a button to the next one on either side.
struct MemberStrip: View {
    let group: PhotoGroup
    let photos: [ItemID]
    @Binding var current: ItemID

    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            step("Previous photo", "chevron.backward", by: -1).keyboardShortcut(.previous)
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    // Not lazy: a lazy row takes its height from the first tiles, and cuts the words of a later one.
                    HStack(alignment: .top, spacing: 4) {
                        ForEach(photos, id: \.self) { item in
                            StripTile(item: item, group: group, isCurrent: item == current) { current = item }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: current, initial: true) {
                    withAnimation(reducesMotion ? nil : .snappy) { reader.scrollTo(current, anchor: .center) }
                }
            }
            step("Next photo", "chevron.forward", by: 1).keyboardShortcut(.next)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ name: LocalizedStringResource, _ symbol: String, by distance: Int) -> some View {
        let place = (photos.firstIndex(of: current) ?? 0) + distance
        return Button { current = photos[place] } label: {
            Image(systemName: symbol).frame(width: 44, height: 72).contentShape(.rect)
        }
        .accessibilityLabel(Text(name))
        .disabled(!photos.indices.contains(place))
    }
}

private struct StripTile: View {
    let item: ItemID
    let group: PhotoGroup
    let isCurrent: Bool
    let show: () -> Void

    @Environment(Session.self) private var session
    @ScaledMetric(relativeTo: .caption2) private var width = 72.0

    var body: some View {
        if let row = session.index.rows[item] {
            Button(action: show) {
                VStack(spacing: 4) {
                    ItemPicture(item: item)
                        .frame(width: 64, height: 64)
                        .clipShape(.rect(cornerRadius: 6))
                        // The gap keeps the ring clear of a picture of its own color.
                        .padding(4)
                        .overlay {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(isCurrent ? Color.accentColor : .clear, lineWidth: 3)
                        }
                    ForEach(marks(row), id: \.symbol) { mark in
                        HStack(spacing: 3) {
                            Image(systemName: mark.symbol).foregroundStyle(mark.tint)
                            Text(mark.name)
                        }
                        .font(.caption2)
                    }
                }
                .frame(width: max(72, width))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .member(row, of: group, from: .groups, MemberLine.all(for: row, in: group, session))
            .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { show() }
        }
    }

    private func marks(_ row: AssetRow) -> [Mark] {
        var marks: [Mark] = item == group.keeper ? [.keeper] : []
        if let decision = session.queue.decisions[item] { marks.append(decision.stale == nil ? .queued : .needsLook) }
        return marks
    }
}
