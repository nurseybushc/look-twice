import SwiftUI

/// One of a few answers, of which one holds. It is a row of a list, which answers up to its edges.
struct Choice: View {
    let title: LocalizedStringResource
    var line: LocalizedStringResource?
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                    if let line { Text(line).font(.subheadline).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityInputLabels([Text(title)])
    }
}
