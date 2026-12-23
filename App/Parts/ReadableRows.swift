import SwiftUI

extension CGFloat {
    /// The widest that words are set.
    static let readable: CGFloat = 560
    /// The same for a page that has pictures or rows between them.
    static let readablePage: CGFloat = 700
}

extension View {
    /// Text that is read stays within a readable width.
    func readableColumn() -> some View {
        frame(maxWidth: .readable, alignment: .leading).frame(maxWidth: .infinity)
    }

    /// Keeps the rows of a list to a width that reads well, with a row's picture and its button in sight of
    /// each other. The list still fills a wide window, so it scrolls from anywhere.
    func readableRows() -> some View { modifier(ReadableRows()) }
}

private struct ReadableRows: ViewModifier {
    /// With the margins a list has by itself.
    private static let limit = 740.0
    @State private var width = 0.0

    func body(content: Content) -> some View {
        content
            // Not a content margin: a list measures that from under the sidebar.
            .safeAreaPadding(.horizontal, max(0, (width - Self.limit) / 2))
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }
}
