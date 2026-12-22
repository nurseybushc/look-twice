import LookTwiceCore
import SwiftUI

/// The frozen list: how much it is, what it would empty, every item, what was held back, and what deleting
/// means. Confirm waits until the last part has been on screen.
struct ReviewList: View {
    @Bindable var review: FinalReview
    @State private var position = ScrollPosition()
    @State private var reading = Reading()
    @ScaledMetric private var tileWidth = 104.0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ReviewSummary(review: review)
                if !review.gaps.entries.isEmpty { GapsNotice(gaps: review.gaps) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: 8, alignment: .top)], spacing: 12) {
                    ForEach(review.list.entries, id: \.item.id) { ReviewTile(review: review, entry: $0) }
                }
                if !review.held.isEmpty { HeldBack(held: review.held) }
                StatementList(review: review)
                    .onGeometryChange(for: Reading.Block.self) {
                        let inList = $0.frame(in: .named("list"))
                        return Reading.Block(
                            height: inList.height, inList: inList.minY, inSight: $0.frame(in: .named("sight")).minY)
                    } action: {
                        reading.block = $0
                    }
            }
            .frame(maxWidth: 700)
            .padding()
            .frame(maxWidth: .infinity)
            .coordinateSpace(.named("list"))
        }
        .scrollPosition($position)
        // The part of the screen between the title and the actions. Text under either has not been seen.
        .coordinateSpace(.named("sight"))
        .onGeometryChange(for: Double.self) { $0.size.height } action: { reading.sight = $0 }
        .onChange(of: reading.isDone) { if reading.isDone { review.hasRead = true } }
        .navigationTitle("Final review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { LeaveButton(name: "Cancel", review: review) } }
        .actionBar {
            // One above the other at any size, so a second tap on Read on never lands on Confirm.
            VStack(spacing: 8) {
                if let obstacle = review.obstacle { Text(obstacle).font(.footnote).frame(maxWidth: .infinity) }
                if !review.hasRead {
                    Button("Read on", systemImage: "arrow.down", action: readOn).keyboardShortcut(.review)
                }
                Button("Confirm", role: .destructive, action: review.confirm)
                    .buttonStyle(.roomy(prominent: true, wide: true))
                    .keyboardShortcut(.confirm)
                    .disabled(review.obstacle != nil)
            }
        }
    }

    private func readOn() {
        withAnimation(reducesMotion ? nil : .smooth) { position.scrollTo(y: reading.next) }
    }
}

/// How far down the statements have been on screen, with nothing skipped. Text can be larger than the
/// screen, so a statement counts by its lines and not as a whole.
nonisolated private struct Reading {
    /// The statements: how high they are, and where they start in the list and on the screen.
    struct Block: Equatable {
        var height = 0.0
        var inList = 0.0
        var inSight = 0.0
    }

    var block = Block() {
        didSet {
            // Another width or text size sets the lines anew.
            if block.height != oldValue.height { seen = 0 }
            look()
        }
    }
    var sight = 0.0 { didSet { look() } }
    private var seen = 0.0

    var isDone: Bool { block.height > 0 && seen >= block.height - 1 }
    /// Where to scroll to go on, with the last line seen still in sight.
    var next: Double { block.inList + max(0, seen - 40) }

    private mutating func look() {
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
            SizeText(size: .total(of: rows.map(\.size)))
            Text(kinds(of: rows)).foregroundStyle(.secondary)
            if !review.held.isEmpty {
                Text("\(review.held.count) more are held back. The reasons are below the pictures.").font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func kinds(of rows: [AssetRow]) -> String {
        var counts: [Kind: Int] = [:]
        for row in rows { counts[Kind(row), default: 0] += 1 }
        return counts.sorted { $0.key < $1.key }.map { String(localized: $0.key.count($0.value)) }.formatted(.list(type: .and))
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
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(row.spokenName)
        .accessibilityValue(spoken(row))
        .accessibilityInputLabels([Text(row.spokenName), Text(row.typeName)])
    }

    /// What the item is and what goes with it. That it is queued goes without saying here.
    private func marks(of row: AssetRow) -> some View {
        FlowLayout(spacing: 4) {
            if row.media == .video { Mark(name: "\(row.durationText)", symbol: "video.fill") }
            ForEach(shownMarks(of: row), id: \.symbol) { $0 }
        }
    }

    private func shownMarks(of row: AssetRow) -> [Mark] {
        // Its files are named below, where they have room.
        Mark.besidesQueued(for: row, in: session)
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
        return (length + shownMarks(of: row).map { String(localized: $0.name) } + notes)
            .formatted(.list(type: .and, width: .narrow))
    }
}

private struct HeldBack: View {
    let held: [ItemID: HoldReason]
    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Held back").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("These are queued too, but not in this list. They wait in the queue.")
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(held.keys.sorted(), id: \.self) { item in
                    if let row = session.index.rows[item], let reason = held[item] {
                        NamedItem(row: row, line: reason.line)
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

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ItemPicture(item: row.id).frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.spokenName).font(.subheadline.weight(.semibold))
                if let line { Text(line).font(.subheadline) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
