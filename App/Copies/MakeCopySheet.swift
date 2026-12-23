import LookTwiceCore
import SwiftUI

/// What the sheet is about: these items, or none when the user picks them there.
struct CopyQuestion: Identifiable {
    let items: [ItemID]
    let id = UUID()
}

/// Everything the user should know before a copy is made. Nothing starts until they agree to it here.
struct MakeCopySheet: View {
    /// Empty when the user has yet to pick.
    var items: [ItemID] = []
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var offers = Offers()

    var body: some View {
        NavigationStack {
            Group {
                if session.status.access != .full {
                    NeedsFullAccess()
                } else if items.isEmpty {
                    CopyPicker(offers: offers) { dismiss() }
                } else {
                    CopyChoices(items: items, offers: offers) { dismiss() }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .takesKeysFromBelow()
    }
}

/// What can be made of each chosen item, and what its copy would leave behind.
struct CopyChoices: View {
    let offers: Offers
    let finish: () -> Void

    @Environment(Session.self) private var session
    /// Those the user came with. The picker lists an item no more once its copy is being made, and by then this screen
    /// is still on its way out.
    @State private var items: [ItemID]
    /// What the user has chosen where there is a choice.
    @State private var kinds: [ItemID: CopyKind] = [:]
    /// The edited videos whose edits may become permanent in the copy.
    @State private var overridden: Set<ItemID> = []
    /// The sheet is on its way out. A small copy can be done by then, and one more tap would make another one.
    @State private var hasStarted = false

    init(items: [ItemID], offers: Offers, finish: @escaping () -> Void) {
        _items = State(initialValue: items)
        self.offers = offers
        self.finish = finish
    }

    var body: some View {
        let rows = items.compactMap { session.index.rows[$0] }
        let isLooking = rows.contains { offers.isOpen($0, in: session) }
        List {
            Section { ForEach(CopyFact.all(in: session), id: \.symbol) { $0 } }
            ForEach(items, id: \.self) { item in
                Section {
                    if let row = session.index.rows[item] {
                        CopySubject(row: row)
                        if let answer = offers[item] {
                            if let reason = offers.reason(for: row, in: session) {
                                Label {
                                    Text(reason)
                                } icon: {
                                    Image(systemName: "minus.circle")
                                }
                            }
                            if case .success(let offer) = answer { choices(for: item, offer) }
                        } else {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    } else {
                        Text("This can’t be found in your library any more.")
                    }
                }
            }
        }
        .navigationTitle("Before you start")
        .navigationBarTitleDisplayMode(.inline)
        .actionBar {
            Button {
                session.copyRunner.add(jobs, in: session)
                hasStarted = true
                finish()
            } label: {
                if isLooking {
                    Text("Looking at what you chose")
                } else if !jobs.isEmpty {
                    Text("Make \(jobs.count) copies")
                } else if waitsForOverride {
                    Text("Allow the edits first")
                } else {
                    Text("Make copies")
                }
            }
            // An item without an answer would be left out without a word.
            .disabled(isLooking || jobs.isEmpty || hasStarted)
            .key(.defaultAction)
            .buttonStyle(.roomy(prominent: true, wide: true))
            .accessibilityIdentifier("make")
        }
        // The button of the picker was where the one of this screen is.
        .settles()
        .asks(offers, about: rows)
    }

    @ViewBuilder private func choices(for item: ItemID, _ offer: CopyOffer) -> some View {
        ForEach(offer.kinds, id: \.self) { kind in
            KindRow(kind: kind, isChosen: self.kind(of: item, offer) == kind, isOnly: offer.kinds.count == 1) {
                kinds[item] = kind
            }
        }
        if !offer.kinds.isEmpty, session.isQueued(item) {
            CopyFact(
                "It is in the delete queue. Making a copy sends it to Needs another look there.", symbol: "tray.full")
        }
        ForEach(offer.losses, id: \.self) { CopyFact($0.line, symbol: $0.symbol) }
        if offer.needsOverride {
            Toggle(
                isOn: Binding {
                    overridden.contains(item)
                } set: { isOn in
                    if isOn { overridden.insert(item) } else { overridden.remove(item) }
                }
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Make its edits permanent in the copy")
                    Text(
                        "You edited this video. The original can still go back to how it was. The copy can’t, so it is made only if you allow it here."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// What the user has chosen, while it is still offered.
    private func kind(of item: ItemID, _ offer: CopyOffer) -> CopyKind? {
        kinds[item].flatMap { offer.kinds.contains($0) ? $0 : nil } ?? offer.kinds.first
    }

    /// Everything that can start now.
    private var jobs: [CopyRunner.Job] {
        items.compactMap { item in
            guard session.index.rows[item] != nil, case .success(let offer)? = offers[item],
                let kind = kind(of: item, offer), !offer.needsOverride || overridden.contains(item)
            else { return nil }
            return CopyRunner.Job(item: item, kind: kind, isOverriding: offer.needsOverride)
        }
    }

    /// An edited video is all that is left to start.
    private var waitsForOverride: Bool {
        items.contains {
            if case .success(let offer)? = offers[$0] { offer.needsOverride && !offer.kinds.isEmpty } else { false }
        }
    }
}

/// The item a copy is about: its picture, what it is and how large.
struct CopySubject: View {
    let row: AssetRow

    var body: some View {
        Reflow(spacing: 12) {
            ItemPicture(item: row.id)
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(row.typeName).font(.headline)
                Text(row.dayText).font(.subheadline).foregroundStyle(.secondary)
                SizeText(size: row.size)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct KindRow: View {
    let kind: CopyKind
    let isChosen: Bool
    /// With one kind there is nothing to choose.
    let isOnly: Bool
    let choose: () -> Void

    var body: some View {
        if isOnly {
            words.accessibilityElement(children: .combine)
        } else {
            Button(action: choose) {
                HStack(spacing: 12) {
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(.tint)
                    words
                }
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(kind.name)
            Text(kind.line).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// One thing to know, with a symbol that helps to find it again.
struct CopyFact: View {
    let line: LocalizedStringResource
    let symbol: String

    init(_ line: LocalizedStringResource, symbol: String) {
        self.line = line
        self.symbol = symbol
    }

    /// What holds for every copy.
    static func all(in session: Session) -> [CopyFact] {
        var facts = [
            CopyFact(
                "The original stays as it is. Deleting it is a separate decision, once you have compared the two.",
                symbol: "checkmark.shield"),
            CopyFact("iOS may first download the original from iCloud.", symbol: "icloud.and.arrow.down"),
            CopyFact("Copies are made one at a time, while the app is open.", symbol: "hourglass"),
        ]
        // Whoever deletes a shared original later takes it away from the others, and they do not have the copy.
        if session.status.app.sharesLibrary == true {
            facts.append(
                CopyFact(
                    "The copy goes to your Personal Library only, even when the original is in a Shared Library.",
                    symbol: "person"))
        }
        return facts
    }

    var body: some View {
        Label {
            Text(line)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Color.secondary)
        }
        .font(.subheadline)
    }
}

nonisolated extension CopyLoss {
    fileprivate var symbol: String {
        switch self {
        case .motionAndSound: "speaker.slash"
        case .albums: "rectangle.stack.badge.minus"
        case .captionAndKeywords: "text.below.photo"
        }
    }
}
