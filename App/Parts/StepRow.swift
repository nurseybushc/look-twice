import SwiftUI

/// A row of a list that opens another screen, with the arrow that iOS gives such a row.
///
/// Not a `NavigationLink`. SwiftUI opens a screen for every press on one, and two quick ones, as from a keyboard or
/// VoiceOver, put the same screen on top of itself. It does so whatever becomes of the path, so nothing can take the
/// second one back. The navigator opens a step once.
struct StepRow<Content: View>: View {
    let step: Step
    @ViewBuilder let content: Content
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button { navigator.open(step) } label: {
            HStack(spacing: 12) {
                content.frame(maxWidth: .infinity, alignment: .leading)
                if !textSize.isAccessibilitySize {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        // Or the words would have the color of a button.
        .foregroundStyle(.primary)
    }
}
