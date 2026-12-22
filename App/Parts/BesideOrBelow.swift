import SwiftUI

/// Its views side by side while each fits there on one line, and one below the other when not.
///
/// `ViewThatFits` would switch to a second set of the same views. That takes the focus from what had it, and iOS's
/// accessibility audit says of the texts in such a set that they stop growing.
struct BesideOrBelow: Layout {
    /// What becomes of the width that is left over while they are side by side.
    enum Room {
        /// Each gets the same share of the whole width.
        case shared
        /// It goes between them.
        case between
    }

    var room = Room.between
    var spacing = 12.0
    /// Between one and the next below it.
    var lineSpacing = 8.0
    /// Of those one below the other.
    var alignment = HorizontalAlignment.leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? natural(subviews)
        let heights = sizes(in: width, subviews).map(\.height)
        let height = fits(width, subviews)
            ? heights.max() ?? 0 : heights.reduce(0, +) + lineSpacing * Double(max(0, subviews.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(in: bounds.width, subviews)
        guard fits(bounds.width, subviews) else {
            var y = bounds.minY
            for (view, size) in zip(subviews, sizes) {
                let left = bounds.width - size.width
                let x = alignment == .center ? left / 2 : alignment == .trailing ? left : 0
                view.place(at: CGPoint(x: bounds.minX + x, y: y), proposal: ProposedViewSize(size))
                y += size.height + lineSpacing
            }
            return
        }
        let left = bounds.width - sizes.map(\.width).reduce(0, +)
        let gap = subviews.count > 1 ? left / Double(subviews.count - 1) : 0
        var x = bounds.minX
        for (view, size) in zip(subviews, sizes) {
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(size))
            x += size.width + gap
        }
    }

    /// The width they need side by side, without a line break in any of them.
    private func natural(_ subviews: Subviews) -> Double {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let gaps = spacing * Double(max(0, subviews.count - 1))
        return switch room {
        case .shared: (widths.max() ?? 0) * Double(subviews.count) + gaps
        case .between: widths.reduce(0, +) + gaps
        }
    }

    private func fits(_ width: Double, _ subviews: Subviews) -> Bool { natural(subviews) <= width }

    private func sizes(in width: Double, _ subviews: Subviews) -> [CGSize] {
        guard fits(width, subviews) else {
            return subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        }
        switch room {
        case .shared:
            let count = Double(max(1, subviews.count)), each = (width - spacing * (count - 1)) / count
            return subviews.map { $0.sizeThatFits(ProposedViewSize(width: each, height: nil)) }
        case .between:
            return subviews.map { $0.sizeThatFits(.unspecified) }
        }
    }
}
