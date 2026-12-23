import SwiftUI

extension View {
    /// The main actions of a screen, always in reach at its foot. Side by side, or one above the other
    /// when their words need the room.
    /// - Parameters:
    ///   - isShown: false while there is nothing to do. The bar comes and goes, and what it belongs to stays the same
    ///     view, which keeps its place in a list.
    ///   - isSolid: false in a sheet that lets what is behind it shine through. A solid bar would be a block of
    ///     another color there.
    @ViewBuilder
    func actionBar(
        isShown: Bool = true, isSolid: Bool = true, @ViewBuilder _ buttons: () -> some View
    ) -> some View {
        if #available(iOS 26, *), !isSolid {
            // The system fades what scrolls under this one, and draws nothing where nothing does.
            safeAreaBar(edge: .bottom, spacing: 0) {
                if isShown { ActionBar(isSolid: false, buttons: buttons()) }
            }
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) {
                if isShown { ActionBar(isSolid: true, buttons: buttons()) }
            }
        }
    }
}

private struct ActionBar<Buttons: View>: View {
    let isSolid: Bool
    let buttons: Buttons
    @State private var height = 0.0

    var body: some View {
        VStack(spacing: 0) {
            if isSolid { Divider() }
            BesideOrBelow(room: .shared) { buttons }
            .buttonStyle(.roomy(wide: true))
            .frame(maxWidth: .readable)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
        }
        // Solid, because pictures scroll under it.
        .background(isSolid ? Color(.systemBackground) : .clear)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        .preference(key: ActionBarHeight.self, value: height)
    }
}

/// How high the bar of a screen is, for what has to stay clear of it.
struct ActionBarHeight: PreferenceKey {
    static let defaultValue = 0.0
    static func reduce(value: inout Double, nextValue: () -> Double) { value = max(value, nextValue()) }
}
