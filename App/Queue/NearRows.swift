import SwiftUI

/// Rows of which only the first and those near the screen are there. The others leave their room.
///
/// It is for a scroll view with a lot below such rows, whose coordinate space has the name “sight”. In large text a
/// lazy stack or grid throws that one back to its rows again and again, or leaves the screen empty.
struct NearRows<Row: View>: View {
    /// At least one.
    let count: Int
    @ViewBuilder let row: (Int) -> Row
    @State private var near = 0..<0
    @State private var room = Room()

    var body: some View {
        let near = near.clamped(to: 1..<count)
        VStack(spacing: 0) {
            measured(0)
            Color.clear.frame(height: room.height(of: 1..<near.lowerBound))
            ForEach(near, id: \.self, content: measured)
            Color.clear.frame(height: room.height(of: near.upperBound..<count))
        }
        .padding(.bottom, -12)
        .onGeometryChange(for: Range<Int>.self) { [room, count] in
            room.rows(of: count, near: $0.bounds(of: .named("sight")) ?? .zero)
        } action: {
            self.near = $0
        }
    }

    private func measured(_ index: Int) -> some View {
        row(index)
            // Never wider than the list, which would keep its width with them when the phone is turned back.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { room.sizes[index] = $0 }
    }
}

/// How much room rows take, whether they are there or not.
nonisolated struct Room {
    /// Of the rows that have been there, with the space below them.
    var sizes: [Int: CGSize] = [:]

    /// A row counts as high as the first one until it has been there in the same width.
    func height(of rows: Range<Int>) -> Double {
        guard let first = sizes[0] else { return 0 }
        return rows.reduce(0) {
            let size = sizes[$1] ?? first
            return $0 + (size.width == first.width ? size.height : first.height)
        }
    }

    /// The rows from a screen above what is on screen to a screen below it.
    func rows(of count: Int, near sight: CGRect) -> Range<Int> {
        guard sizes[0] != nil else { return 0..<0 }
        var start = 0, end = 0, bottom = 0.0
        while end < count, bottom < sight.maxY + sight.height {
            bottom += height(of: end..<end + 1)
            end += 1
            if bottom <= sight.minY - sight.height { start = end }
        }
        return start..<end
    }
}
