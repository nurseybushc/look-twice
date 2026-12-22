import SwiftUI

/// Something to tick: in or out of the next batch, or a statement that was read. A switch would say that
/// something is turned on.
struct Tick<Label: View>: View {
    @Binding var isOn: Bool
    /// The symbol without its fill, `circle` or `square`.
    let shape: String
    @ViewBuilder let label: Label

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: isOn ? "checkmark.\(shape).fill" : shape)
                    .imageScale(.large)
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                label
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? Text("Ticked") : Text("Not ticked"))
    }
}
