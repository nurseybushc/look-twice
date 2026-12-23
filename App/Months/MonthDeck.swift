import LookTwiceCore
import SwiftUI

/// The item on screen, large, with the next one ready behind it, and the buttons that answer.
struct MonthDeck: View {
    let month: MonthReview.Month
    let run: MonthRun
    let row: AssetRow
    let next: ItemID?

    @Environment(Session.self) private var session
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.layoutDirection) private var direction
    @State private var original = Original()
    @State private var zoom = Zoom()
    /// The item these two are about. When another comes up they are still those of the last for a moment, and its card
    /// would begin with that one’s picture and size.
    @State private var viewed: ItemID?
    @State private var space = 0.0
    @State private var scroll = ScrollPosition(edge: .top)
    @AccessibilityFocusState private var isRead: ItemID?

    var body: some View {
        Group {
            if height == .compact {
                HStack(spacing: 0) {
                    cards
                    ScrollView {
                        VStack(spacing: 12) {
                            place
                            facts
                        }
                        .padding()
                    }
                    .scrollPosition($scroll)
                    .frame(maxWidth: 340)
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        place
                        cards.frame(minHeight: space * 0.45, maxHeight: .infinity)
                        facts
                    }
                    .padding(.vertical, 12)
                    .frame(minHeight: space)
                }
                .scrollPosition($scroll)
                .scrollBounceBehavior(.basedOnSize)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { space = $0 }
            }
        }
        .toolbar { if !original.isPlaying { ToolbarItem { ZoomButtons(zoom: $zoom) } } }
        .actionBar {
            HStack(spacing: 12) {
                // Large, it would leave the other two no room. So it is like the buttons in the bars of iOS.
                MonthUndo(run: run)
                    .labelStyle(.iconOnly)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityShowsLargeContentViewer()
                // Each item has buttons of its own. A press that began on those of the last one does nothing.
                answers {
                    Button("Delete", systemImage: MonthAnswer.delete.symbol, role: .destructive) { answer(.delete) }
                        .key(.delete)
                        .id(row.id)
                    Button("Keep", systemImage: MonthAnswer.keep.symbol) { answer(.keep) }
                        .key(.keep)
                        .id(row.id)
                }
                // One word can't go on two lines. Where the largest text leaves too little room for it, it gets smaller.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
        }
        .onChange(of: row.id, initial: true) { _, now in
            original.close()
            zoom = Zoom()
            viewed = now
            // The buttons are in reach wherever the page is, and nobody should answer for a picture out of view.
            scroll.scrollTo(edge: .top)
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

    /// On a phone on its side always side by side. One above the other they would take the height from the picture.
    private var answers: AnyLayout {
        height == .compact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(BesideOrBelow(room: .shared))
    }

    private var place: some View {
        // The card says it too.
        Text("\(position) of \(total)").font(.headline).monospacedDigit().accessibilityHidden(true)
    }

    private var cards: some View {
        ZStack {
            ForEach([row.id, next].compactMap(\.self), id: \.self) { item in
                if let shown = session.index.rows[item] {
                    let isOnTop = item == row.id
                    let isViewed = isOnTop && item == viewed
                    // The card behind shows what this device holds, and nobody zooms it.
                    MonthCard(
                        row: shown, original: isViewed ? original : nil,
                        zoom: isViewed ? $zoom : .constant(Zoom()), isOnTop: isOnTop, direction: direction,
                        answer: answer
                    )
                    .modifier(CardAccess(row: shown, position: position, total: total, answer: answer))
                    .accessibilityFocused($isRead, equals: item)
                    // A plain false would show again what is hidden further in.
                    .accessibilityHidden(true, isEnabled: !isOnTop)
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
            OriginalButtons(row: row, original: original)
            LockedNote(month: month)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .readable)
        .padding(.horizontal)
    }
}
