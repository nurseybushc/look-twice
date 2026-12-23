import LookTwiceCore
import SwiftUI

/// One item in a list, by its size, with the buttons that decide about it.
struct ItemRow: View {
    let row: AssetRow
    let source: DecisionSource

    var body: some View {
        Reflow(spacing: 12) {
            ItemLink(row: row, source: source) { ItemMarks(row: row) }
            VStack(alignment: .leading, spacing: 8) { DecisionButton(row: row, source: source) }
                .labelStyle(.titleOnly)
                .buttonStyle(.roomy)
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

/// The part of a row that says what an item is. A tap opens it.
struct ItemLink<Marks: View>: View {
    let row: AssetRow
    let source: DecisionSource
    @ViewBuilder let marks: Marks
    @Environment(Navigator.self) private var navigator

    var body: some View {
        // Not a NavigationLink. A list takes that for the whole row: it turns gray under a tap on Delete or Keep, and
        // where the row leaves with that tap, the item opens.
        Button(action: open) {
            Reflow(spacing: 12) {
                ItemPicture(item: row.id)
                    .frame(width: 72, height: 72)
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    SizeText(size: row.size)
                    FlowLayout(spacing: 6) {
                        Text(row.dayText)
                        if row.media == .video { Text(row.durationText) }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    marks
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .item(row, from: source, saying: row.size.spoken, open: open)
    }

    private func open() { navigator.open(.item(row.id, source)) }
}

/// A size and where the number comes from. The two never appear apart.
struct SizeText: View {
    let size: ItemSize

    var body: some View {
        FlowLayout(spacing: 6) {
            Text(size.text).font(.headline)
            Text(size.mark).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// Side by side, or one above the other when the text is large.
struct Reflow<Content: View>: View {
    var alignment = VerticalAlignment.center
    var spacing = 8.0
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: spacing) { content }
                // A list offers less height than large words need, and what stands in it would be squeezed.
                .fixedSize(horizontal: false, vertical: true)
        } else {
            HStack(alignment: alignment, spacing: spacing) { content }
        }
    }
}

/// A bordered button at least 44 points high. The system's own is lower than the target iOS asks for.
struct RoomyButtonStyle: PrimitiveButtonStyle {
    var isProminent = false
    /// Fills the width it is given, for two buttons that share a line.
    var isWide = false

    func makeBody(configuration: Configuration) -> some View {
        RoomyButton(configuration: configuration, isProminent: isProminent, isWide: isWide)
    }
}

/// A style can't read the environment itself.
private struct RoomyButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let isProminent: Bool
    let isWide: Bool

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        if contrast == .increased {
            // Apple asks for 4.5 to 1 between a label and what is behind it. The system's own reach about 3.4 on the
            // gray fill, and about 2 on a prominent one in the dark. So a plain button is an outline here, and a
            // prominent one has its label in the color of the screen.
            if isProminent {
                button(isEnabled ? Color(.systemBackground) : .secondary).buttonStyle(.borderedProminent)
            } else {
                button(!isEnabled ? .secondary : configuration.role == .destructive ? .red : .accentColor)
                    .buttonStyle(.borderedProminent)
                    .tint(Color(.systemBackground))
                    .overlay { ButtonBorderShape.automatic.strokeBorder(.secondary.opacity(isEnabled ? 1 : 0.5)) }
            }
        } else if isProminent {
            button().buttonStyle(.borderedProminent)
        } else {
            button().buttonStyle(.bordered)
        }
    }

    private func button(_ color: Color? = nil) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            let label = configuration.label.frame(maxWidth: isWide ? .infinity : nil, minHeight: 30)
            if let color { label.foregroundStyle(color) } else { label }
        }
    }
}

extension PrimitiveButtonStyle where Self == RoomyButtonStyle {
    static var roomy: Self { Self() }
    static func roomy(prominent: Bool = false, wide: Bool = false) -> Self {
        Self(isProminent: prominent, isWide: wide)
    }
}
