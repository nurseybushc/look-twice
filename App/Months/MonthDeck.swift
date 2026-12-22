import LookTwiceCore
import SwiftUI

/// The item on screen, large, with the next one ready behind it, and the buttons that answer.
struct MonthDeck: View {
    let month: MonthReview.Month
    let run: MonthRun
    let row: AssetRow
    let next: ItemID?
    let undo: MonthUndo

    @Environment(Session.self) private var session
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.layoutDirection) private var direction
    @State private var original = Original()
    @State private var zoom = Zoom()
    /// The item these two are about. When another comes up they are still those of the last for a moment, and its card
    /// would begin with that one’s picture and size.
    @State private var viewed: ItemID?
    /// The card behind shows what this device holds, and nobody zooms it.
    @State private var untouched = Original()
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
            // SwiftUI hands a key to the button as it was first drawn. A new item makes it a new button.
            Button("Delete", systemImage: MonthAnswer.delete.symbol, role: .destructive) { answer(.delete) }
                .key(.delete)
                .id(row.id)
            Button("Keep", systemImage: MonthAnswer.keep.symbol) { answer(.keep) }
                .key(.keep)
                .id(row.id)
        }
        .onChange(of: row.id, initial: true) { _, now in
            original.close()
            zoom = Zoom()
            viewed = now
            // At first too: Undo and Review again bring this back in the place of the last screen.
            isRead = now
        }
        // What was read is of the item as it was before.
        .onChange(of: row.state.contentChangedAt) { original.close() }
        .onDisappear { original.close() }
    }

    private var position: Int { run.position(of: row.id) }
    private var total: Int { run.order?.count ?? 0 }

    private func answer(_ answer: MonthAnswer) { Task { await run.take(answer, on: row.id, in: session) } }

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
                    let isViewed = isOnTop && item == viewed
                    MonthCard(
                        row: shown, original: isViewed ? original : untouched,
                        zoom: isViewed ? $zoom : .constant(Zoom()), isOnTop: isOnTop, direction: direction,
                        answer: answer
                    )
                    .modifier(
                        CardAccess(row: shown, position: position, total: total, original: original, answer: answer))
                    .accessibilityFocused($isRead, equals: item)
                    .accessibilityHidden(!isOnTop)
                    .opacity(isOnTop ? 1 : 0)
                    .zIndex(isOnTop ? 1 : 0)
                    .transition(CardTransition(item: item, run: run, direction: direction))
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
            // Its keys, too, would go on opening the first item.
            OriginalButtons(row: row, original: original).id(row.id)
            LockedNote(month: month)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 560)
        .padding(.horizontal)
    }
}
