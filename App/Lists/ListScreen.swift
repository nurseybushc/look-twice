import LookTwiceCore
import SwiftUI

/// The items of one kind, largest first.
struct ListScreen: View {
    let place: Place

    @Environment(Session.self) private var session
    @State private var rows = ListRows()
    @State private var measuring = Measuring()
    @State private var visible = VisibleRows()

    var body: some View {
        content
            .navigationTitle(Text(place.name))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: session.hasWholeLibrary ? list?.items : nil, initial: true) { _, items in
                if let items { rows.takeIn(items) }
            }
            .onChange(of: measuring.progress == nil) { _, hasEnded in
                if hasEnded, let kind { Task { await rows.sortAnew(kind, in: session) } }
            }
    }

    @ViewBuilder private var content: some View {
        let items = items
        if let list, !items.isEmpty {
            table(of: items, in: list)
        } else if rows.order == nil || !session.hasWholeLibrary {
            GatheringView()
        } else {
            ContentUnavailableView {
                Label {
                    Text(kind?.emptyName ?? place.name)
                } icon: {
                    Image(systemName: place.symbol)
                }
            } description: {
                if place == .utility, session.status.isAnalyzing {
                    Text("Your photos are still being looked at.")
                } else if session.status.access == .limited {
                    Text("This app sees only the photos you choose.")
                }
            }
        }
    }

    private var kind: TriageList.Kind? { TriageList.Kind(place) }
    private var list: TriageList? { kind.flatMap { session.overview.lists[$0] } }
    private var items: [ItemID] { (rows.order?.ids ?? []).filter { session.index.rows[$0] != nil } }

    private func table(of items: [ItemID], in list: TriageList) -> some View {
        ScrollViewReader { scroller in
            List {
                ListSummary(list: list, items: items, outcome: measuring.outcome)
                    .listRowSeparator(.hidden)
                    .onScrollVisibilityChange(threshold: 0.1) { visible.showsTop = $0 }
                    .onDisappear { visible.showsTop = false }
                ForEach(items, id: \.self) { item in
                    ListRow(item: item, source: list.kind.source)
                        .onScrollVisibilityChange(threshold: 0.5) { visible.note(item, isVisible: $0) }
                        // A row that is taken away goes without that word.
                        .onDisappear { visible.note(item, isVisible: false) }
                }
            }
            .readableRows()
            // A layer that catches the tap. Switching the list off would take the focus of a keyboard away as well.
            .overlay { if rows.isMoving { Color.clear.contentShape(.rect) } }
            .onChange(of: items) { before, now in
                if let row = visible.anchor(from: before, to: now) { scroller.scrollTo(row, anchor: .top) }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let progress = measuring.progress { MeasuringBar(progress: progress) }
        }
        .toolbar {
            if list.isRankedByEstimate {
                ToolbarItem(placement: .principal) { EstimatedTitle(name: place.name) }
            }
            ToolbarItem(placement: .primaryAction) { measureButton(list) }
        }
    }

    @ViewBuilder private func measureButton(_ list: TriageList) -> some View {
        if measuring.progress != nil {
            Button("Stop") { session.taps.take { measuring.stop() } }.key(.measure)
        } else if list.isRankedByEstimate {
            // The rows are looked up when it is pressed: its key goes on using the button as it was first drawn.
            Button("Measure") {
                session.taps.take {
                    let rows = session.index.rows
                    measuring.start(items.filter { rows[$0]?.size.isEstimate == true }, in: session)
                }
            }
            .key(.measure)
        }
    }
}

private struct ListRow: View {
    let item: ItemID
    let source: DecisionSource
    @Environment(Session.self) private var session

    var body: some View {
        // One container, whatever is in it. A list that can't count its rows ahead builds them all at once.
        VStack {
            if let row = session.index.rows[item] { ItemRow(row: row, source: source) }
        }
    }
}

/// The title of a list that is sorted by a guess.
private struct EstimatedTitle: View {
    let name: LocalizedStringResource

    var body: some View {
        VStack(spacing: 0) {
            Text(name).font(.headline)
            Text("Sorted by estimated size").font(.caption).foregroundStyle(.secondary)
        }
        .minimumScaleFactor(0.7)
        // Like every title in a bar. The list says the same at its top, at any text size.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// What the list holds in all, and how far its sizes can be trusted.
private struct ListSummary: View {
    let list: TriageList
    /// The rows below it. The list itself can be a moment ahead of them.
    let items: [ItemID]
    let outcome: Measuring.Outcome?

    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 8) {
                Text(list.kind.countName(items.count)).font(.title3.bold())
                Text("\(String(localized: total.text)) in all").font(.title3).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if list.kind == .utility {
                Text("iOS flags these as utility images, such as receipts and signs. It can be wrong.")
                    .foregroundStyle(.secondary)
            }
            if list.isRankedByEstimate {
                Text("Sorted by estimated size. Measure reads the files on this device and never downloads.")
                    .foregroundStyle(.secondary)
            }
            ForEach((outcome?.lines ?? []).map { String(localized: $0) }, id: \.self) { Text($0) }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var total: ItemSize { SizeTotal(items.compactMap { session.index.rows[$0]?.size }).size }
}

private struct MeasuringBar: View {
    let progress: Measuring.Progress

    var body: some View {
        ProgressView(value: Double(progress.done), total: Double(progress.total)) {
            // Some of them are not on this device, so not every one that is done was measured.
            Text("Measuring, \(progress.done) of \(progress.total) done").font(.subheadline).monospacedDigit()
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .background(Color(.systemBackground))
        .overlay(alignment: .bottom) { Divider() }
    }
}
