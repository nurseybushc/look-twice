import LookTwiceCore
import SwiftUI

/// Everything the user should know before a copy is made. Nothing starts until they agree to it here.
struct MakeCopySheet: View {
    /// Empty when the user has yet to pick.
    var items: [ItemID] = []
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if session.status.access != .full {
                    NeedsFullAccess()
                } else if items.isEmpty {
                    CopyPicker { dismiss() }
                } else {
                    CopyChoices(items: items) { dismiss() }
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
    let items: [ItemID]
    let finish: () -> Void

    @Environment(Session.self) private var session
    @State private var offers: [ItemID: Result<CopyOffer, CopyRefusal>] = [:]
    @State private var kinds: [ItemID: CopyKind] = [:]
    /// The edited videos whose edits may become permanent in the copy.
    @State private var overridden: Set<ItemID> = []

    var body: some View {
        List {
            Section { ForEach(CopyFact.all(in: session), id: \.symbol) { $0 } }
            ForEach(items, id: \.self) { item in
                Section {
                    if let row = session.index.rows[item] {
                        CopySubject(row: row)
                        switch offers[item] {
                        case nil: ProgressView().frame(maxWidth: .infinity)
                        case .failure(let refusal): Text(refusal.line)
                        case .success(let offer): choices(for: item, offer)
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
                finish()
            } label: {
                if !jobs.isEmpty {
                    Text("Make \(jobs.count) copies")
                } else if waitsForOverride {
                    Text("Allow the edits first")
                } else {
                    Text("Make copies")
                }
            }
            .disabled(jobs.isEmpty)
            .buttonStyle(.roomy(prominent: true, wide: true))
            .accessibilityIdentifier("make")
        }
        // An item can change, and access can, while the sheet is open.
        .task(id: Situation(states: items.map { session.index.rows[$0]?.state }, access: session.status.access)) {
            for item in items { await ask(about: item) }
        }
    }

    @ViewBuilder private func choices(for item: ItemID, _ offer: CopyOffer) -> some View {
        if let line = offer.exclusionLine {
            Label {
                Text(line)
            } icon: {
                Image(systemName: "minus.circle")
            }
        }
        ForEach(offer.kinds, id: \.self) { kind in
            KindRow(kind: kind, isChosen: kinds[item] == kind, isOnly: offer.kinds.count == 1) { kinds[item] = kind }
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

    private func ask(about item: ItemID) async {
        do {
            let offer = try await session.engine.copies.offer(for: item)
            offers[item] = .success(offer)
            if !offer.kinds.contains(where: { $0 == kinds[item] }) { kinds[item] = offer.kinds.first }
        } catch {
            offers[item] = .failure(error)
        }
    }

    /// Everything that can start now.
    private var jobs: [CopyRunner.Job] {
        items.compactMap { item in
            guard session.index.rows[item] != nil, case .success(let offer)? = offers[item], let kind = kinds[item],
                offer.kinds.contains(kind), !offer.needsOverride || overridden.contains(item)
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

    private struct Situation: Equatable {
        let states: [ItemState?]
        let access: PhotosAccess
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
            words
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
