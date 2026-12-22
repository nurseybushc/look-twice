import SwiftUI

extension View {
    /// The main actions of a screen, always in reach at its foot. Side by side, or one above the other
    /// when their words need the room.
    func actionBar(@ViewBuilder _ buttons: () -> some View) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { ActionBar(buttons: buttons()) }
    }
}

private struct ActionBar<Buttons: View>: View {
    let buttons: Buttons
    @Environment(Navigator.self) private var navigator
    @State private var id = UUID()

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttons }
            VStack(spacing: 8) { buttons }
        }
        .buttonStyle(.roomy(wide: true))
        .frame(maxWidth: 560)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        // Solid, because pictures scroll under it.
        .background(Color(.systemBackground))
        .overlay(alignment: .top) { Divider() }
        // The line about what a tap did stays clear of the bar.
        .onGeometryChange(for: Double.self) { $0.size.height } action: { navigator.bars[id] = $0 }
        .onDisappear { navigator.bars[id] = nil }
    }
}
