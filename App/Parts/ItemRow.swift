import LookTwiceCore
import SwiftUI

/// One item in a list, by its size. A tap opens it, and the button queues it.
struct ItemRow: View {
    let row: AssetRow
    let source: DecisionSource
    /// Why it is listed here, when that is not plain.
    var note: LocalizedStringResource?

    var body: some View {
        Reflow(spacing: 12) {
            NavigationLink(value: Step.item(row.id, source)) {
                HStack(spacing: 12) {
                    ItemPicture(item: row.id)
                        .frame(width: 72, height: 72)
                        .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        SizeText(size: row.size)
                        Text(facts).font(.subheadline).foregroundStyle(.secondary)
                        ItemMarks(row: row)
                        if let note { Text(note).font(.footnote) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // The arrow would stand between the item and its button.
            .navigationLinkIndicatorVisibility(.hidden)
            .item(row, from: source, saying: spoken)
            DecisionButton(row: row, source: source)
                .labelStyle(.titleOnly)
                .buttonStyle(.roomy)
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    private var facts: String {
        row.media == .video ? "\(row.dayText) · \(row.durationText)" : row.dayText
    }

    private var spoken: String {
        [row.size.text, row.size.mark, note].compactMap { $0.map { String(localized: $0) } }.joined(separator: ", ")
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
    var spacing = 8.0
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: spacing) { content }
        } else {
            HStack(spacing: spacing) { content }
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
