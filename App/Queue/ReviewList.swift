import LookTwiceCore
import SwiftUI

/// Where Read on leads in the final review.
enum ReviewPart { case gaps, statements, confirm }

/// The frozen list: how much it is, what it would empty, every item, what was held back, and what deleting
/// means. Confirm waits until the last part has been on screen.
struct ReviewList: View {
    @Bindable var review: FinalReview
    /// Opens the photos of the days and months that the list would empty.
    let showGaps: () -> Void
    /// Confirm waits for this one.
    @State private var statements = Reading()
    /// And not for this one, but Read on does not go past it unseen.
    @State private var gaps = Reading()
    /// Where VoiceOver is: at the heading of a part, or at Confirm.
    @AccessibilityFocusState private var heard: ReviewPart?
    /// Where it has been. From a heading it reads on by itself and scrolls along.
    @State private var led: Set<ReviewPart> = []
    /// The height of the screen, with what the bar takes of it.
    @State private var space = 0.0
    /// The width of the list.
    @State private var width = 0.0
    /// The least height that leaves room for a bar.
    @ScaledMetric private var leastHeight = 320.0
    @ScaledMetric private var tileWidth = 104.0
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isListening
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var height

    var body: some View { ScrollViewReader { content(of: $0) } }

    private func content(of list: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ReviewSummary(review: review)
                if !review.gaps.entries.isEmpty {
                    GapsNotice(gaps: review.gaps, heard: $heard, show: showGaps)
                        .modifier(Follow(reading: $gaps))
                        .id(ReviewPart.gaps)
                }
                // Past the pictures, which can be hundreds. It stays, or what is on screen would move up as it goes.
                if isCramped { readOnButton(in: list).buttonStyle(.roomy(wide: true)) }
                // Before its width is known, every row would be near.
                if width > 0 { pictures }
                if !review.held.isEmpty { HeldBack(held: review.held) }
                StatementList(review: review, heard: $heard)
                    .modifier(Follow(reading: $statements))
                    .id(ReviewPart.statements)
                if isCramped {
                    obstacle
                    confirmButton.buttonStyle(.roomy(prominent: true, wide: true))
                        .accessibilityFocused($heard, equals: .confirm)
                        .id(ReviewPart.confirm)
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .frame(maxWidth: 700)
            .padding()
            .frame(maxWidth: .infinity)
        }
        // The part of the screen between the title and the actions. Text under either has not been seen.
        .coordinateSpace(.named("sight"))
        .onChange(of: isRead(.statements)) { if isRead(.statements) { review.hasRead = true } }
        .onChange(of: heard) { if let heard { led.insert(heard) } }
        .navigationTitle("Final review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { LeaveButton(name: "Cancel", review: review) } }
        .actionBar(isShown: !isCramped) { actions(in: list) }
        // Outside the bar. Measured inside, it would change with the bar that it decides about.
        .onGeometryChange(for: Double.self) { $0.size.height } action: { space = $0 }
    }

    /// With large text and little height a bar would leave no room to read above it, so Confirm follows the statements
    /// instead.
    private var isCramped: Bool {
        textSize.isAccessibilitySize && (height == .compact || (space > 0 && space < leastHeight))
    }

    /// As many beside each other as fit.
    private var pictures: some View {
        let entries = review.list.entries
        let columns = max(1, Int((width + 8) / (tileWidth + 8)))
        let side = (width + 8) / Double(columns) - 8
        return NearRows(count: (entries.count + columns - 1) / columns) { row in
            HStack(alignment: .top, spacing: 8) {
                ForEach(entries[row * columns..<min((row + 1) * columns, entries.count)], id: \.item.id) {
                    ReviewTile(review: review, entry: $0).frame(width: side)
                }
            }
        }
    }

    @ViewBuilder private func actions(in list: ScrollViewProxy) -> some View {
        // Confirm keeps its place when Read on goes, so a second tap on Read on never lands on it.
        if height == .compact {
            HStack(spacing: 12) {
                obstacle
                Spacer(minLength: 0)
                if !review.hasRead { readOnButton(in: list).buttonStyle(.roomy) }
                confirmButton.buttonStyle(.roomy(prominent: true))
            }
        } else {
            VStack(spacing: 8) {
                obstacle
                if !review.hasRead { readOnButton(in: list) }
                confirmButton.buttonStyle(.roomy(prominent: true, wide: true))
            }
        }
    }

    @ViewBuilder private var obstacle: some View {
        if let obstacle = review.obstacle { Text(obstacle).font(.footnote) }
    }

    private func readOnButton(in list: ScrollViewProxy) -> some View {
        Button("Read on", systemImage: "arrow.down") { readOn(in: list) }.key(.review)
    }

    private var confirmButton: some View {
        // What comes next has its one button in this place, and a double tap must not take that away unread.
        Button("Confirm", role: .destructive) { session.taps.take(review.confirm) }
            .key(.confirm)
            .disabled(review.obstacle != nil)
    }

    /// Whether a part has been on screen, down to its last line. A large screen can show all of it at once, so who
    /// listens has to have been at its heading as well.
    private func isRead(_ part: ReviewPart) -> Bool {
        (part == .gaps ? gaps : statements).isDone && (!isListening || led.contains(part))
    }

    private func readOn(in list: ScrollViewProxy) {
        let part: ReviewPart =
            if !review.gaps.entries.isEmpty, !isRead(.gaps) { .gaps }
            else if !isRead(.statements) { .statements }
            else { .confirm }
        // It can come up under the finger, and the rest of a double tap was not meant for it.
        if part == .confirm { session.taps.take {} }
        withAnimation(reducesMotion ? nil : .smooth) {
            list.scrollTo(part, anchor: part == .gaps ? gaps.next : part == .statements ? statements.next : .bottom)
        }
        // Scrolling says nothing to who listens. They are led to each part once, and not back with every tap.
        if led.insert(part).inserted { heard = part }
    }
}

/// Keeps a part of the list measured while it scrolls.
private struct Follow: ViewModifier {
    @Binding var reading: Reading
    /// Until the part has stood still for a moment.
    @State private var settling: Task<Void, Never>?

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Reading.Place.self) {
            Reading.Place(height: $0.size.height, sight: $0.bounds(of: .named("sight")) ?? .zero)
        } action: {
            reading.place = $0
            guard !reading.isInPlace else { return }
            // Not in a `task`. SwiftUI leaves out the third start within one frame, and Confirm might never come on.
            settling?.cancel()
            settling = Task {
                if (try? await Task.sleep(for: .milliseconds(100))) != nil { reading.isInPlace = true }
            }
        }
    }
}

/// How far down a part of the list has been on screen, with nothing skipped. Text can be larger than the
/// screen, so what counts is its lines and not a whole paragraph.
nonisolated private struct Reading {
    struct Place: Equatable {
        /// How high the part is.
        var height = 0.0
        /// What the screen shows of it, from the top of the part.
        var sight = CGRect.zero
    }

    var place = Place() {
        didSet {
            // Another width or text size sets the lines anew.
            if place.height != oldValue.height {
                seen = 0
                isInPlace = false
            }
            look()
        }
    }
    /// The part has stood still for a moment. The list is laid out in steps, and until the pictures have their room
    /// this part can lie where they will be. Nobody has read it there.
    var isInPlace = false { didSet { look() } }
    private var seen = 0.0

    var isDone: Bool { place.height > 0 && seen >= place.height - 1 }
    /// The point of the part to bring to the same point of the screen to go on. The last line seen stays in sight.
    var next: UnitPoint {
        let rest = place.height - place.sight.height
        return UnitPoint(x: 0.5, y: rest > 0 ? min(max(0, seen - 40) / rest, 1) : 0)
    }

    private mutating func look() {
        guard isInPlace, place.sight.minY <= seen, place.sight.maxY > seen else { return }
        seen = min(place.sight.maxY, place.height)
    }
}

private struct ReviewSummary: View {
    let review: FinalReview

    var body: some View {
        let rows = review.list.entries.map(review.row)
        VStack(alignment: .leading, spacing: 6) {
            Text(review.noun.count(rows.count)).font(.title.bold()).accessibilityAddTraits(.isHeader)
            SizeText(size: SizeTotal(rows.map(\.size)).size)
            if let kinds = kinds(of: rows) { Text(kinds).foregroundStyle(.secondary) }
            if !review.held.isEmpty {
                Text("\(review.held.count) more are held back. The reasons are below the pictures.").font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// nil when the heading has said it already.
    private func kinds(of rows: [AssetRow]) -> String? {
        var counts: [Kind: Int] = [:]
        for row in rows { counts[Kind(row), default: 0] += 1 }
        if counts.count == 1, counts[.photo] ?? counts[.video] != nil { return nil }
        return counts.sorted { $0.key < $1.key }
            .map { String(localized: $0.key.count($0.value)) }
            .formatted(.list(type: .and))
    }
}

/// The kinds the final review counts apart, because deleting them takes something else along or because
/// the user thinks of them as something else.
private enum Kind: Int, Comparable {
    case photo, livePhoto, raw, screenshot, video, screenRecording

    init(_ row: AssetRow) {
        self =
            if row.traits.contains(.screenRecording) { .screenRecording }
            else if row.media == .video { .video }
            else if row.traits.contains(.screenshot) { .screenshot }
            else if row.traits.contains(.live) { .livePhoto }
            else if row.state.isRAW { .raw }
            else { .photo }
    }

    func count(_ count: Int) -> LocalizedStringResource {
        switch self {
        case .photo: "\(count) photos"
        case .livePhoto: "\(count) Live Photos"
        case .raw: "\(count) RAW photos"
        case .screenshot: "\(count) screenshots"
        case .video: "\(count) videos"
        case .screenRecording: "\(count) screen recordings"
        }
    }

    static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
}

/// One item of the list. A tap opens it large.
private struct ReviewTile: View {
    let review: FinalReview
    let entry: Snapshot.Entry
    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let row = review.row(of: entry)
        NavigationLink(value: ReviewStep.item(row.id)) {
            VStack(alignment: .leading, spacing: 4) {
                ItemPicture(item: row.id)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay(alignment: .bottomLeading) {
                        if !textSize.isAccessibilitySize { marks(of: row).padding(6) }
                    }
                if textSize.isAccessibilitySize { marks(of: row) }
                ForEach(notes, id: \.self) { Text($0).font(.caption) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(session.spokenName(of: row))
        .accessibilityValue(spoken(row))
        .accessibilityInputLabels([Text(row.spokenName), Text(row.typeName)])
    }

    /// What the item is and what goes with it. That it is queued goes without saying here.
    private func marks(of row: AssetRow) -> some View {
        FlowLayout(spacing: 4) {
            if row.media == .video { Mark(name: "\(row.durationText)", symbol: "video.fill") }
            ForEach(Mark.besidesQueued(for: row, in: session), id: \.symbol) { $0 }
        }
    }

    /// What VoiceOver and the eye both get below the picture.
    private var notes: [String] {
        var notes: [String] = []
        if entry.item.isRAW { notes += entry.item.files.compactMap(\.name) }
        if let only = OnlyHere(entry, rows: session.index.rows, gates: session.engine.gates) {
            notes.append(String(localized: only.note))
        }
        return notes
    }

    private func spoken(_ row: AssetRow) -> String {
        let length = row.media == .video ? [row.spokenDuration] : []
        return (length + Mark.besidesQueued(for: row, in: session).map { String(localized: $0.name) } + notes)
            .formatted(.list(type: .and, width: .narrow))
    }
}

private struct HeldBack: View {
    let held: [ItemID: HoldReason]
    @Environment(Session.self) private var session

    var body: some View {
        let items = held.keys.sorted()
        VStack(alignment: .leading, spacing: 12) {
            Text("Held back").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("Everything here is queued too, but not in this list. It waits in the queue.")
            NearRows(count: items.count) { index in
                if let row = session.index.rows[items[index]], let reason = held[items[index]] {
                    NamedItem(row: row, line: reason.line(now: session.locks(on: row)))
                } else {
                    Text(UnreadRow.line)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An item by its picture, type and date, so that a person can find it again.
struct NamedItem: View {
    let row: AssetRow
    /// What is said about it.
    var line: LocalizedStringResource?
    @Environment(Session.self) private var session

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ItemPicture(item: row.id).frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.spokenName)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityLabel(session.spokenName(of: row))
                if let line { Text(line).font(.subheadline) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
