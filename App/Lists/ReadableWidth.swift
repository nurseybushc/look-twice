import SwiftUI

extension View {
    /// Keeps the rows of a list within a width that is easy to read, while all of the window scrolls.
    func readableWidth() -> some View { modifier(ReadableWidth()) }
}

private struct ReadableWidth: ViewModifier {
    @State private var margin = 0.0

    func body(content: Content) -> some View {
        content
            // Content margins would count from the window's edge, which lies under the sidebar.
            .safeAreaPadding(.horizontal, margin)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { margin = max(0, ($0 - 740) / 2) }
    }
}

extension Session {
    /// Nothing can be said about the library yet: it is being read, or what was read is being worked out.
    var isGathering: Bool { !status.isReady || index.reading != nil || overview.lists.isEmpty }
}
