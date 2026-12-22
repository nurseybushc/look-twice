import LookTwiceCore
import SwiftUI

/// Picks the videos and Live Photos to make copies of, largest first.
struct CopyPicker: View {
    let offers: Offers
    let finish: () -> Void

    @Environment(Session.self) private var session
    @State private var list = PickList()

    var body: some View {
        let picked = list.picked, source = PickList.Source(session)
        content
            .navigationTitle("Choose items")
            .navigationBarTitleDisplayMode(.inline)
            .actionBar {
                NavigationLink {
                    // In the order they were listed, largest first.
                    CopyChoices(items: list.all.filter(picked.contains), offers: offers, finish: finish)
                } label: {
                    if picked.isEmpty { Text("Continue") } else { Text("Continue with \(picked.count) items") }
                }
                .disabled(picked.isEmpty)
                .buttonStyle(.roomy(prominent: true, wide: true))
                .accessibilityIdentifier("continue")
            }
            .onChange(of: source, initial: true) { if let source { list.take(source, in: session) } }
    }

    @ViewBuilder private var content: some View {
        if list.order == nil {
            GatheringView().frame(maxHeight: .infinity)
        } else if list.all.isEmpty {
            Explanation(
                title: "Nothing to choose from", symbol: "video.slash",
                lines: [
                    "Smaller copies are for videos and Live Photos. The ones that have a copy, or get one now, are not listed again."
                ])
        } else {
            List {
                ForEach(Array(zip(PickList.kinds, list.order ?? [])), id: \.0.place) { kind, items in
                    if !items.ids.isEmpty {
                        Section {
                            ForEach(items.ids, id: \.self) { item in
                                PickRow(item: item, isPicked: list.picked.contains(item), offers: offers) {
                                    list.picked.formSymmetricDifference([item])
                                }
                            }
                        } header: {
                            Text(kind.place.name)
                        }
                    }
                }
            }
        }
    }
}

/// What can be picked, largest first. A row stays where it was when the sheet opened: a job can end meanwhile, and other
/// items come in.
struct PickList {
    static let kinds: [(place: Place, kind: TriageList.Kind)] = [
        (.videos, .videos), (.screenRecordings, .screenRecordings), (.livePhotos, .livePhotos),
    ]

    /// What it is made of. Comparing that is quick, and filtering a large library is not.
    struct Source: Equatable {
        fileprivate let items: [[ItemID]]
        /// What has a copy already, or gets one.
        fileprivate let done: Set<ItemID>

        /// nil until the whole library was read.
        init?(_ session: Session) {
            guard session.hasWholeLibrary else { return nil }
            items = PickList.kinds.map { session.overview.lists[$0.kind]?.items ?? [] }
            let withCopy = session.overview.copies.filter(\.isReplacement).flatMap(\.originals)
            done = Set(withCopy).union(session.copyRunner.items)
        }
    }

    /// The items of each kind. nil until there is a source.
    private(set) var order: [HeldOrder<ItemID>]?
    var picked: Set<ItemID> = []
    var all: [ItemID] { (order ?? []).flatMap(\.ids) }

    mutating func take(_ source: Source, in session: Session) {
        var order = order ?? source.items.map { _ in HeldOrder() }
        for (place, items) in source.items.enumerated() {
            order[place].take(
                items.filter { !source.done.contains($0) && session.index.rows[$0]?.markedName == nil })
        }
        self.order = order
        picked.formIntersection(all)
    }
}

/// One item to pick, or why no copy of it is offered. Its file is looked at only once the row is on screen.
private struct PickRow: View {
    let item: ItemID
    let isPicked: Bool
    let offers: Offers
    let toggle: () -> Void

    @Environment(Session.self) private var session

    var body: some View {
        let row = session.index.rows[item]
        /// Why this can't be picked.
        let reason = row.flatMap { offers.reason(for: $0, in: session) }
        // One container, whatever is in it. A list that can't count its rows ahead builds them all at once.
        VStack {
            if let row, let reason {
                // Not a button that is switched off. It would be pale, and this is there to be read.
                subject(row, reason).accessibilityElement(children: .combine)
            } else if let row {
                Button(action: toggle) { subject(row) }
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .asks(offers, about: [row].compactMap(\.self))
        // A quick tap can come before the file was looked at.
        .onChange(of: reason == nil) { if reason != nil, isPicked { toggle() } }
    }

    private func subject(_ row: AssetRow, _ reason: LocalizedStringResource? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(.tint)
                .opacity(reason == nil ? 1 : 0)
            VStack(alignment: .leading, spacing: 4) {
                CopySubject(row: row)
                if let reason { Text(reason).font(.footnote) }
            }
        }
    }
}
