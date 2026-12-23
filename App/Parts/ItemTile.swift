import LookTwiceCore
import SwiftUI

/// One item in a strip or a grid: its picture, with its marks on top. Large text moves them underneath,
/// where they have room. The place that uses it says what a tap does.
struct ItemTile<Marks: View>: View {
    let row: AssetRow
    @ViewBuilder let marks: Marks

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
}

/// An item by a small picture, beside what is said about it.
struct PictureRow<Words: View>: View {
    let item: ItemID
    var side = 56.0
    var alignment = VerticalAlignment.top
    @ViewBuilder let words: Words

    var body: some View {
        Reflow(alignment: alignment, spacing: 12) {
            ItemPicture(item: item).frame(width: side, height: side).clipShape(.rect(cornerRadius: side / 7))
            VStack(alignment: .leading, spacing: 3) { words }
                // A list would rather cut a line off than give its row more height.
                .fixedSize(horizontal: false, vertical: true)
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
