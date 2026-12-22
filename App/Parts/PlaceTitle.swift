import SwiftUI

extension View {
    /// The title of a place, large as on every first screen. The largest text would be cut short there.
    func title(of place: Place) -> some View { modifier(PlaceTitle(place: place)) }
}

private struct PlaceTitle: ViewModifier {
    let place: Place
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        content
            .navigationTitle(Text(place.name))
            .navigationBarTitleDisplayMode(textSize.isAccessibilitySize ? .inline : .large)
    }
}
