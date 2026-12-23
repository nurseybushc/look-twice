import LookTwiceCore
import SwiftUI

/// The parts of the final review that have to be read.
enum ReviewPart { case gaps, statements }

/// The frozen list: how much it is, what it would empty, every item, what was held back, and what deleting
/// means. Confirm waits until the last part has been on screen.
struct ReviewList: View {
    @Bindable var review: FinalReview
    /// Opens the photos of the days and months that the list would empty.
    let showGaps: () -> Void
    @State private var position = ScrollPosition()
    /// Confirm waits for this one.
    @State private var statements = Reading()
    /// And not for this one, but Read on does not go past it unseen.
    @State private var gaps = Reading()
    /// Whose heading VoiceOver is at.
    @AccessibilityFocusState private var heard: ReviewPart?
    /// Whose heading it has been at. From there it reads on by itself and scrolls along.
    @State private var led: Set<ReviewPart> = []
    /// How far down the list is.
    @State private var offset = 0.0
    /// The height of the screen, with what the bar takes of it.
    @State private var space = 0.0
    /// The least height that leaves room for a bar.
    @ScaledMetric private var leastHeight = 320.0
    @ScaledMetric private var tileWidth = 104.0
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isListening
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ReviewSummary(review: review)
                if !review.gaps.entries.isEmpty {
                    GapsNotice(gaps: review.gaps, heard: $heard, show: showGaps).modifier(Follow(reading: $gaps))
                }
                // Past the pictures, which can be hundreds. It stays, or what is on screen would move up as it goes.
                if isCramped { readOnButton.buttonStyle(.roomy(wide: true)) }
                let columns = [GridItem(.adaptive(minimum: tileWidth), spacing: 8, alignment: .top)]
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(review.list.entries, id: \.item.id) { ReviewTile(review: review, entry: $0) }
                }
                if !review.held.isEmpty { HeldBack(held: review.held) }
                StatementList(review: review, heard: $heard).modifier(Follow(reading: $statements))
                if isCramped {
                    obstacle
                    confirmButton.buttonStyle(.roomy(prominent: true, wide: true))
                }
            }
            .frame(maxWidth: 700)
            .padding()
            .frame(maxWidth: .infinity)
            .coordinateSpace(.named("list"))
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: Double.self) { $0.contentOffset.y + $0.contentInsets.top } action: { offset = $1 }
        // The part of the screen between the title and the actions. Text under either has not been seen.
        .coordinateSpace(.named("sight"))
        .onGeometryChange(for: Double.self) { $0.size.height } action: {
            gaps.sight = $0
            statements.sight = $0
        }
        .onChange(of: isRead(.statements)) { if isRead(.statements) { review.hasRead = true } }
        .onChange(of: heard) { if let heard { led.insert(heard) } }
        .navigationTitle("Final review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { LeaveButton(name: "Cancel", review: review) } }
        .modifier(BarUnless(isCramped: isCramped, bar: actions))
        // With and without the bar it is another list, which starts at its top.
        .onChange(of: isCramped) { position.scrollTo(y: offset) }
        // Outside the bar. Measured inside, it would change with the bar that it decides about.
        .onGeometryChange(for: Double.self) { $0.size.height } action: { space = $0 }
    }

    /// With large text and little height a bar would leave no room to read above it, so Confirm follows the statements
    /// instead.
    private var isCramped: Bool {
        textSize.isAccessibilitySize && (height == .compact || (space > 0 && space < leastHeight))
    }

    @ViewBuilder private var actions: some View {
        // Confirm keeps its place when Read on goes, so a second tap on Read on never lands on it.
        if height == .compact {
            HStack(spacing: 12) {
                obstacle
                Spacer(minLength: 0)
                if !review.hasRead { readOnButton.buttonStyle(.roomy) }
                confirmButton.buttonStyle(.roomy(prominent: true))
            }
        } else {
            VStack(spacing: 8) {
                obstacle
                if !review.hasRead { readOnButton }
                confirmButton.buttonStyle(.roomy(prominent: true, wide: true))
            }
        }
    }

    @ViewBuilder private var obstacle: some View {
        if let obstacle = review.obstacle { Text(obstacle).font(.footnote) }
    }

    private var readOnButton: some View {
        Button("Read on", systemImage: "arrow.down", action: readOn).key(.review)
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

    private func readOn() {
        let part = review.gaps.entries.isEmpty || isRead(.gaps) ? ReviewPart.statements : .gaps
        withAnimation(reducesMotion ? nil : .smooth) {
            position.scrollTo(y: part == .gaps ? gaps.next : statements.next)
        }
        // Scrolling says nothing to who listens. They are led to each part once, and not back with every tap.
        if led.insert(part).inserted { heard = part }
    }
}

private struct BarUnless<Bar: View>: ViewModifier {
    let isCramped: Bool
    let bar: Bar

    func body(content: Content) -> some View {
        if isCramped { content } else { content.actionBar { bar } }
    }
}

/// Keeps a part of the list measured while it scrolls.
private struct Follow: ViewModifier {
    @Binding var reading: Reading
    /// Until the part has stood still for a moment.
    @State private var settling: Task<Void, Never>?

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Reading.Block.self) {
            let inList = $0.frame(in: .named("list"))
            let inSight = $0.frame(in: .named("sight"))
            return Reading.Block(height: inList.height, inList: inList.minY, inSight: inSight.minY)
        } action: {
            reading.block = $0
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
    /// How high the part is, and where it starts in the list and on the screen.
    struct Block: Equatable {
        var height = 0.0
        var inList = 0.0
        var inSight = 0.0
    }

    var block = Block() {
        didSet {
            // Another width or text size sets the lines anew.
            if block.height != oldValue.height {
                seen = 0
                isInPlace = false
            }
            look()
        }
    }
    var sight = 0.0 { didSet { look() } }
    /// The part has stood still for a moment. The list is laid out in steps, and until the pictures have their room
    /// this part can lie where they will be. Nobody has read it there.
    var isInPlace = false { didSet { look() } }
    private var seen = 0.0

    var isDone: Bool { block.height > 0 && seen >= block.height - 1 }
    /// Where to scroll to go on, with the last line seen still in sight.
    var next: Double { block.inList + max(0, seen - 40) }

    private mutating func look() {
        guard isInPlace else { return }
        let top = -block.inSight
        if top <= seen, top + sight > seen { seen = min(top + sight, block.height) }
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
        VStack(alignment: .leading, spacing: 12) {
            Text("Held back").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("Everything here is queued too, but not in this list. It waits in the queue.")
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(held.keys.sorted(), id: \.self) { item in
                    if let row = session.index.rows[item], let reason = held[item] {
                        NamedItem(row: row, line: reason.line(now: session.locks(on: row)))
                    }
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
