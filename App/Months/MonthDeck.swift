import LookTwiceCore
import SwiftUI

/// The item on screen, large, with the next one ready behind it, and the buttons that answer.
struct MonthDeck: View {
    let month: MonthReview.Month
    let row: AssetRow
    let next: ItemID?
    let position: Int
    let total: Int
    let way: CardWay
    let undo: MonthUndo
    let answer: (MonthAnswer) -> Void

    @Environment(Session.self) private var session
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.layoutDirection) private var direction
    @State private var original = Original()
    /// The card behind shows what this device holds, and nobody zooms it.
    @State private var untouched = Original()
    @State private var zoom = Zoom()
    @State private var space = 0.0
    @AccessibilityFocusState private var isRead: ItemID?

    var body: some View {
        Group {
            if height == .compact {
                HStack(spacing: 0) {
                    cards
                    ScrollView {
                        VStack(spacing: 12) {
                            header
                            facts
                        }
                        .padding()
                    }
                    .frame(maxWidth: 340)
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        header
                        cards.frame(minHeight: space * 0.45, maxHeight: .infinity)
                        facts
                    }
                    .padding(.vertical, 12)
                    .frame(minHeight: space)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { space = $0 }
            }
        }
        .toolbar { if !original.isPlaying { ToolbarItem { ZoomButtons(zoom: $zoom) } } }
        .actionBar {
            Button("Delete", systemImage: MonthAnswer.delete.symbol, role: .destructive) { answer(.delete) }
                .keyboardShortcut(.delete)
            Button("Keep", systemImage: MonthAnswer.keep.symbol) { answer(.keep) }
                .keyboardShortcut(.keep)
        }
        .onChange(of: row.id) {
            reset()
            isRead = row.id
        }
        // What was read is of the item as it was before.
        .onChange(of: row.state.contentChangedAt) { original.close() }
        .onDisappear { original.close() }
    }

    private func reset() {
        original.close()
        zoom = Zoom()
    }

    private var header: some View {
        // The card says it too.
        let place = Text("\(position) of \(total)").font(.headline).monospacedDigit().accessibilityHidden(true)
        return ViewThatFits(in: .horizontal) {
            HStack {
                place
                Spacer()
                // Or the row offers the button half its width, and large words break although there is room.
                undo.layoutPriority(1)
            }
            VStack {
                place
                undo
            }
        }
        .frame(maxWidth: 560)
        .padding(.horizontal)
    }

    private var cards: some View {
        ZStack {
            ForEach([row.id, next].compactMap(\.self), id: \.self) { item in
                if let shown = session.index.rows[item] {
                    let isOnTop = item == row.id
                    MonthCard(
                        row: shown, original: isOnTop ? original : untouched,
                        zoom: isOnTop ? $zoom : .constant(Zoom()), isOnTop: isOnTop, direction: direction,
                        answer: answer
                    )
                    .modifier(
                        CardAccess(row: shown, position: position, total: total, original: original, answer: answer))
                    .accessibilityFocused($isRead, equals: item)
                    .accessibilityHidden(!isOnTop)
                    .opacity(isOnTop ? 1 : 0)
                    .zIndex(isOnTop ? 1 : 0)
                    .transition(CardTransition(way: way, direction: direction))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.snappy, value: row.id)
        .clipped()
        // An offset is mirrored where people read from right to left, and a finger is not.
        .environment(\.layoutDirection, .leftToRight)
    }

    private var facts: some View {
        VStack(spacing: 10) {
            VStack(spacing: 4) {
                Text(row.spokenName).font(.subheadline)
                SizeText(size: row.size)
            }
            // The card says these too.
            .accessibilityHidden(true)
            ItemMarks(row: row).accessibilityHidden(true)
            if let reason = session.queue.decisions[row.id]?.stale { Text(reason.line).font(.footnote) }
            if let line = session.pairLine(of: row) { Text(line).font(.footnote) }
            OriginalButtons(row: row, original: original)
            LockedNote(month: month)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 560)
        .padding(.horizontal)
    }
}
