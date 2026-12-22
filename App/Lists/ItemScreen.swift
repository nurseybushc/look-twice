import LookTwiceCore
import SwiftUI

/// One item by itself: as large as it fits, what is known about it, and what can be done with it.
struct ItemScreen: View {
    let item: ItemID
    let source: DecisionSource

    @Environment(Session.self) private var session
    @State private var original = Original()
    @State private var zoom = Zoom()
    @State private var height = 0.0

    var body: some View {
        if let row = session.index.rows[item] {
            ScrollView {
                VStack(spacing: 16) {
                    ItemViewer(row: row, original: original, zoom: $zoom)
                        .frame(height: height * 0.55)
                    Group {
                        OriginalButtons(row: row, original: original)
                        ItemMarks(row: row)
                        ItemFacts(row: row)
                        MakeCopyButton(row: row).buttonStyle(.roomy)
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom)
            }
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            .navigationTitle(Text(row.typeName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem { ZoomButtons(zoom: $zoom) } }
            .actionBar { DecisionButton(row: row, source: source, hasKeys: true) }
            .onDisappear { original.close() }
        } else {
            ContentUnavailableView("This can’t be found in your library any more.", systemImage: "photo.badge.exclamationmark")
        }
    }
}

/// What the index knows about an item, in words.
struct ItemFacts: View {
    let row: AssetRow
    @Environment(Session.self) private var session

    var body: some View {
        VStack(spacing: 10) {
            fact("Date", row.dateText)
            fact("Size", "\(String(localized: row.size.text)) (\(String(localized: row.size.mark)))")
            if row.media == .video { fact("Length", row.durationText) }
            fact("Pixels", "\(row.pixelWidth.formatted(.number.grouping(.never))) × \(row.pixelHeight.formatted(.number.grouping(.never)))")
            if let lock = session.locks(on: row).line { Text(lock).font(.footnote).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(maxWidth: 560)
    }

    private func fact(_ name: LocalizedStringResource, _ value: String) -> some View {
        LabeledContent { Text(value).multilineTextAlignment(.trailing) } label: { Text(name) }
    }
}
