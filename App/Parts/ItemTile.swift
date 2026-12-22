import LookTwiceCore
import SwiftUI

/// One item in a strip or a grid: its picture, with its marks on top. Large text moves them underneath,
/// where they have room. The place that uses it says what a tap does.
struct ItemTile: View {
    let row: AssetRow
    /// Stands before what the item’s own state says, as Keeper does.
    var first: Mark?

    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ItemPicture(item: row.id)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 10))
                .overlay(alignment: .bottomLeading) { if !textSize.isAccessibilitySize { marks.padding(6) } }
            if textSize.isAccessibilitySize { marks }
        }
    }

    private var marks: some View {
        FlowLayout(spacing: 4) {
            if let first { first }
            if row.media == .video { Mark(name: "\(row.durationText)", symbol: "video.fill") }
            ItemMarks(row: row)
        }
    }
}

/// Items as tiles, in as many columns as fit.
struct ItemGrid<Tile: View>: View {
    let items: [ItemID]
    @ViewBuilder let tile: (AssetRow) -> Tile

    @Environment(Session.self) private var session
    @ScaledMetric private var width = 104.0

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 8, alignment: .top)], spacing: 8) {
            ForEach(items, id: \.self) { item in
                if let row = session.index.rows[item] { tile(row) }
            }
        }
    }
}
