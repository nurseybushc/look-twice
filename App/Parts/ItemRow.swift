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
        NavigationLink(value: Step.item(row.id, source)) {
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
        // The arrow would stand between the item and its button.
        .navigationLinkIndicatorVisibility(.hidden)
        .item(row, from: source, saying: row.size.spoken) { navigator.open(.item(row.id, source)) }
    }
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
        let button = Button(role: configuration.role, action: configuration.trigger) {
            configuration.label.frame(maxWidth: isWide ? .infinity : nil, minHeight: 30)
        }
        if isProminent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

extension PrimitiveButtonStyle where Self == RoomyButtonStyle {
    static var roomy: Self { Self() }
    static func roomy(prominent: Bool = false, wide: Bool = false) -> Self {
        Self(isProminent: prominent, isWide: wide)
    }
}
