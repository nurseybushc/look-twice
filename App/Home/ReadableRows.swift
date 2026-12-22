import SwiftUI

extension View {
    /// Keeps the rows of a list to a width that reads well in a wide window. The list still fills the window,
    /// so it scrolls from anywhere.
    func readableRows() -> some View { modifier(ReadableRows()) }
}

private struct ReadableRows: ViewModifier {
    private static let limit = 700.0
    @State private var width = 0.0

    func body(content: Content) -> some View {
        content
            // Not a content margin: a list measures that from under the sidebar.
            .safeAreaPadding(.horizontal, max(0, (width - Self.limit) / 2))
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }
}
