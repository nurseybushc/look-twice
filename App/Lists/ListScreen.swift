import LookTwiceCore
import SwiftUI

/// The items of one kind, largest first.
struct ListScreen: View {
    let place: Place

    @Environment(Session.self) private var session
    @State private var measuring = Measuring()
    /// The order from before Measure began. Rows that moved with every new size would slip away under a finger.
    @State private var heldOrder: [ItemID]?
    @State private var visible = VisibleRows()

    var body: some View {
        content
            .navigationTitle(Text(place.name))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: measuring.progress == nil) { if measuring.progress == nil { heldOrder = nil } }
    }

    @ViewBuilder private var content: some View {
        if let list, !list.items.isEmpty {
            rows(of: list)
        } else if session.isGathering {
            ProgressView()
        } else {
            ContentUnavailableView {
                Label {
                    Text(TriageList.Kind(place)?.emptyName ?? place.name)
                } icon: {
                    Image(systemName: place.symbol)
                }
            } description: {
                if place == .utility, session.status.isAnalyzing {
                    Text("Your photos are still being looked at.")
                } else if session.status.access == .limited {
                    Text("This app sees only the photos you selected.")
                }
            }
        }
    }

    private var list: TriageList? { TriageList.Kind(place).flatMap { session.overview.lists[$0] } }

    private func rows(of list: TriageList) -> some View {
        let items = heldOrder?.filter { session.index.rows[$0] != nil } ?? list.items
        return ScrollViewReader { scroller in
            List {
                ListSummary(list: list, outcome: measuring.outcome)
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
            .readableWidth()
            .onChange(of: items) { before, _ in
                if let first = visible.first(in: before) { scroller.scrollTo(first, anchor: .top) }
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
            Button("Stop") { measuring.stop() }.keyboardShortcut(.measure)
        } else if list.isRankedByEstimate {
            Button("Measure") {
                heldOrder = list.items
                measuring.start(list.items.filter { session.index.rows[$0]?.size.isEstimate == true }, in: session)
            }
            .keyboardShortcut(.measure)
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

/// Which rows are on screen, so that a new order can leave the user where they are.
private final class VisibleRows {
    var showsTop = true
    private var items: Set<ItemID> = []

    func note(_ item: ItemID, isVisible: Bool) {
        if isVisible { items.insert(item) } else { items.remove(item) }
    }

    /// The uppermost row on screen. nil at the start of the list, which stays its start.
    func first(in order: [ItemID]) -> ItemID? { showsTop ? nil : order.first(where: items.contains) }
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
    let outcome: Measuring.Outcome?

    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 8) {
                Text(list.kind.countName(list.items.count)).font(.title3.bold())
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

    private var total: ItemSize {
        let bytes = list.items.reduce(0) { $0 + (session.index.rows[$1]?.size.bytes ?? 0) }
        return ItemSize(bytes: bytes, source: list.isRankedByEstimate ? .estimate : .exact)
    }
}

private struct MeasuringBar: View {
    let progress: Measuring.Progress

    var body: some View {
        ProgressView(value: Double(progress.done), total: Double(progress.total)) {
            Text("\(progress.done) of \(progress.total) measured").font(.subheadline).monospacedDigit()
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .background(Color(.systemBackground))
        .overlay(alignment: .bottom) { Divider() }
    }
}
