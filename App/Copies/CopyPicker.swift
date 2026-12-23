import LookTwiceCore
import SwiftUI

/// Picks the videos and Live Photos to make copies of, largest first.
struct CopyPicker: View {
    let offers: Offers
    let finish: () -> Void

    @Environment(Session.self) private var session
    @State private var list = PickList()
    /// The user has gone on with what is picked.
    @State private var goesOn = false

    var body: some View {
        let chosen = list.chosen(offers, in: session), source = PickList.Source(session)
        content
            .navigationTitle("Choose items")
            .navigationBarTitleDisplayMode(.inline)
            .actionBar {
                Button { goesOn = true } label: {
                    if chosen.isEmpty { Text("Continue") } else { Text("Continue with \(chosen.count) items") }
                }
                .disabled(chosen.isEmpty)
                .buttonStyle(.roomy(prominent: true, wide: true))
                .accessibilityIdentifier("continue")
            }
            .navigationDestination(isPresented: $goesOn) {
                CopyChoices(items: chosen, offers: offers, finish: finish)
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
                ForEach(Array(zip(PickList.kinds, list.order ?? [])), id: \.0) { kind, items in
                    if !items.isEmpty {
                        Section {
                            ForEach(items, id: \.self) { item in
                                PickRow(item: item, isPicked: list.picked.contains(item), offers: offers) {
                                    list.tap(item, offers)
                                }
                            }
                        } header: {
                            Text(kind.place.name)
                        }
                    }
                }
            }
            .settles(after: list.order)
        }
    }
}

/// What can be picked, largest first. What comes in while the sheet is open is listed when it opens again. It would
/// move the rows below it, and a tap that was meant for one of them would pick another.
struct PickList {
    static let kinds: [TriageList.Kind] = [.videos, .screenRecordings, .livePhotos]

    /// What it is made of. Comparing that is quick, and filtering a large library is not.
    struct Source: Equatable {
        fileprivate let items: [[ItemID]]
        /// What has a copy already, or gets one.
        fileprivate let done: Set<ItemID>

        /// nil until the whole library was read.
        init?(_ session: Session) {
            guard session.hasWholeLibrary else { return nil }
            items = PickList.kinds.map { session.overview.lists[$0]?.items ?? [] }
            let withCopy = session.overview.copies.filter(\.hasPassed).flatMap(\.originals)
            done = Set(withCopy).union(session.copyRunner.items)
        }
    }

    /// The items of each kind. nil until there is a source.
    private(set) var order: [[ItemID]]?
    private(set) var picked: Set<ItemID> = []
    var all: [ItemID] { (order ?? []).flatMap(\.self) }

    /// What the user goes on with, as it is listed. A quick tap can come before the file of an item was looked at, and
    /// then there may turn out to be a reason against it.
    func chosen(_ offers: Offers, in session: Session) -> [ItemID] {
        all.filter { item in
            guard picked.contains(item), let row = session.index.rows[item] else { return false }
            return offers.reason(for: row, in: session) == nil
        }
    }

    /// Picks an item, or picks it no more.
    mutating func tap(_ item: ItemID, _ offers: Offers) {
        // The tap was meant for the row that was here before a reason came in above.
        if let moved = offers.lastMove, .now - moved < Taps.pause { return }
        picked.formSymmetricDifference([item])
    }

    mutating func take(_ source: Source, in session: Session) {
        let now = source.items.map { items in
            items.filter { !source.done.contains($0) && session.index.rows[$0]?.markedName == nil }
        }
        if all.isEmpty {
            order = now
        } else {
            let left = Set(now.joined())
            order = order?.map { $0.filter(left.contains) }
        }
        picked.formIntersection(all)
    }
}

/// One item to pick, or why no copy of it is offered. Its file is looked at only once the row is on screen.
private struct PickRow: View {
    let item: ItemID
    let isPicked: Bool
    let offers: Offers
    let tap: () -> Void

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
                Button(action: tap) { subject(row) }
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .asks(offers, about: [row].compactMap(\.self))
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
