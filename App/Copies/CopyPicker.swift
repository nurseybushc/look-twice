import LookTwiceCore
import SwiftUI

/// Picks the videos and Live Photos to make copies of, largest first.
struct CopyPicker: View {
    let finish: () -> Void

    @Environment(Session.self) private var session
    @State private var picked: Set<ItemID> = []

    var body: some View {
        List {
            ForEach(lists, id: \.title.key) { list in
                Section {
                    ForEach(list.items, id: \.self) { item in
                        if let row = session.index.rows[item] {
                            PickRow(row: row, isPicked: picked.contains(item)) {
                                picked.formSymmetricDifference([item])
                            }
                        }
                    }
                } header: {
                    Text(list.title)
                }
            }
        }
        .overlay {
            if lists.isEmpty {
                Explanation(
                    title: "No videos or Live Photos", symbol: "video.slash",
                    lines: [
                        "Smaller copies are for videos and Live Photos. The ones that have a copy are not listed again."
                    ])
            }
        }
        .navigationTitle("Choose items")
        .navigationBarTitleDisplayMode(.inline)
        .actionBar {
            NavigationLink {
                // In the order they were listed, largest first.
                CopyChoices(items: lists.flatMap(\.items).filter(picked.contains), finish: finish)
            } label: {
                if chosen == 0 { Text("Continue") } else { Text("Continue with \(chosen) items") }
            }
            .disabled(chosen == 0)
            .buttonStyle(.roomy(prominent: true, wide: true))
            .accessibilityIdentifier("continue")
        }
    }

    private var chosen: Int { lists.flatMap(\.items).count(where: picked.contains) }

    private var lists: [(title: LocalizedStringResource, items: [ItemID])] {
        let withCopy = Set(session.overview.copies.filter(\.isReplacement).flatMap(\.originals))
        let kinds: [(Place, TriageList.Kind)] = [
            (.videos, .videos), (.screenRecordings, .screenRecordings), (.livePhotos, .livePhotos),
        ]
        return kinds.compactMap { place, kind in
            let items = (session.overview.lists[kind]?.items ?? []).filter {
                !withCopy.contains($0) && !session.copyRunner.holds($0) && session.index.rows[$0]?.markedName == nil
            }
            return items.isEmpty ? nil : (place.name, items)
        }
    }
}

/// One item to pick, or why no copy of it is offered. Its file is looked at only once the row is on screen.
private struct PickRow: View {
    let row: AssetRow
    let isPicked: Bool
    let toggle: () -> Void

    @Environment(Session.self) private var session
    /// Why this can't be picked.
    @State private var exclusion: LocalizedStringResource?

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(.tint)
                    .opacity(exclusion == nil ? 1 : 0)
                VStack(alignment: .leading, spacing: 4) {
                    CopySubject(row: row)
                    if let exclusion { Text(exclusion).font(.footnote) }
                }
            }
        }
        .foregroundStyle(.primary)
        .disabled(exclusion != nil && !isPicked)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .task(id: row.state) { exclusion = try? await session.engine.copies.offer(for: row.id).exclusionLine }
    }
}
