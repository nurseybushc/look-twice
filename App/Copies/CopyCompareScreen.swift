import LookTwiceCore
import SwiftUI

/// An original beside its copy, before the user decides about the original. It is there only while the copy
/// is a tested replacement.
struct CopyCompareScreen: View {
    let copy: ItemID

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let entry = session.overview.copies.first { $0.copy == copy }
        Group {
            if session.status.access != .full {
                NeedsFullAccess()
            } else if let entry, entry.isReplacement, let row = session.index.rows[copy],
                let original = session.index.rows[entry.originals[0]]
            {
                CopyComparison(original: original, copy: row, copySize: entry.copySize ?? row.size)
                    // Another pair begins anew. A film of the last one would stand under the name of the next.
                    .id(copy)
            } else {
                gone(entry)
            }
        }
        // A copy that is read again comes back by itself, and Queue the original with it.
        .settles(after: entry?.isReplacement)
        .navigationTitle("Original and copy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func gone(_ entry: CopyListEntry?) -> some View {
        Explanation(
            title: "Nothing to compare now", symbol: "rectangle.on.rectangle.slash",
            lines: entry.map { [$0.line, "The original can’t be queued as replaced by this copy."] }
                ?? ["This copy can’t be found in your library any more."]
        )
        .actionBar { Button("See all copies") { navigator.go(to: .copies) } }
    }
}

private struct CopyComparison: View {
    let original: AssetRow
    let copy: AssetRow
    let copySize: ItemSize

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var zoom = Zoom()
    @State private var originalFile = Original()
    @State private var copyFile = Original()
    @State private var measuring = Measuring()
    /// When Keep both was asked for last.
    @State private var lastKeep: ContinuousClock.Instant?
    @State private var space = CGSize.zero
    @State private var position = ScrollPosition(edge: .top)
    /// About as high as the three lines under a picture.
    @ScaledMetric private var wordsHeight = 66.0
    /// The same for the note about reading the original, with the space above it.
    @ScaledMetric(relativeTo: .footnote) private var noteHeight = 26.0
    /// The three lines and Play beside them need about this width.
    @ScaledMetric private var playWidth = 230.0
    /// With less Play stands below the lines, and the note takes a second line.
    @ScaledMetric private var narrowHeight = 70.0
    /// Leaves room for the facts beside it.
    @ScaledMetric(relativeTo: .footnote) private var stillWidth = 160.0

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                CopyDecisionNote(original: original, copy: copy)
                if let saving {
                    Text("The copy is \(ItemSize.format(saving)) smaller.")
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                pair
                Group {
                    if original.size.isEstimate { UnknownSaving(original: original, measuring: measuring) }
                    if original.media == .photo {
                        Button("Full quality", systemImage: "photo.badge.arrow.down") {
                            originalFile.showFullQuality(of: original, in: session)
                            copyFile.showFullQuality(of: copy, in: session)
                        }
                        .key(.fullQuality)
                        .buttonStyle(.roomy)
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
            }
            .padding()
        }
        .scrollPosition($position)
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            space = $0
        }
        .toolbar { ToolbarItem { ZoomButtons(zoom: $zoom) } }
        .actionBar { actions }
        // The line that said the copy is ready would cover Play.
        .onAppear { session.message = nil }
        .onDisappear {
            originalFile.close()
            copyFile.close()
        }
        // What has just been queued is said at the top.
        .onChange(of: isAnyQueued) { if isAnyQueued { position.scrollTo(edge: .top) } }
    }

    /// Only from two sizes that are known. An estimate can be far off.
    private var saving: Int64? {
        let saved = original.size.bytes - copySize.bytes
        return original.size.isEstimate || copySize.isEstimate || saved <= 0 ? nil : saved
    }

    // MARK: The two pictures

    private var pair: some View {
        let layout =
            isSideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(spacing: 20))
        return layout {
            side("Original", original, original.size, originalFile, .play) { OriginalNote(original: originalFile) }
            side("Copy", copy, copySize, copyFile, .playOther) {
                if case .failed = copyFile.state {
                    Label(
                        "The copy could not be loaded. It may be in iCloud and out of reach right now.",
                        systemImage: "exclamationmark.icloud"
                    )
                    .font(.footnote)
                }
            }
        }
    }

    /// - Parameter note: what the user has to know about Play, right below it.
    private func side(
        _ name: LocalizedStringResource, _ row: AssetRow, _ size: ItemSize, _ file: Original, _ key: KeyboardShortcut,
        @ViewBuilder note: () -> some View
    ) -> some View {
        // The same in both halves, also when Play would fit beside the lines of one of them.
        let layout = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(BesideOrBelow())
        return VStack(alignment: .leading, spacing: 8) {
            ItemViewer(row: row, original: file, zoom: $zoom)
                .frame(height: pictureHeight)
            layout {
                facts(name, row, size)
                if row.moves {
                    playButton(name, row, file, key)
                } else {
                    // In the place where the original has Play.
                    Text(SafetyWords.silentStill)
                        .font(.footnote)
                        .frame(idealWidth: stillWidth, maxWidth: stillWidth, alignment: .leading)
                }
            }
            note()
        }
        .frame(maxWidth: .infinity)
        // One half is read to its end before the other begins.
        .accessibilityElement(children: .contain)
    }

    private func facts(_ name: LocalizedStringResource, _ row: AssetRow, _ size: ItemSize) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.headline)
            SizeText(size: size)
            Text(row.pixelText).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(String(localized: name)): \(row.spokenName)"))
        .accessibilityValue(value(row, size))
    }

    private func playButton(
        _ name: LocalizedStringResource, _ row: AssetRow, _ file: Original, _ key: KeyboardShortcut
    ) -> some View {
        Button("Play", systemImage: "play.fill") { file.play(row, in: session) }
            .key(key)
            .buttonStyle(.roomy)
            .accessibilityLabel(Text("Play, \(String(localized: name))"))
    }

    private func value(_ row: AssetRow, _ size: ItemSize) -> String {
        [String(localized: size.text), String(localized: size.mark), row.pixelText].formatted(
            .list(type: .and, width: .narrow))
    }

    /// Whichever makes the pictures larger. Large text needs the whole width for itself.
    private var isSideBySide: Bool {
        if textSize.isAccessibilitySize, space.width < 700 { return false }
        return pictureHeight(sideBySide: true) > pictureHeight(sideBySide: false)
    }

    /// Never so low that there is nothing left to see. The screen scrolls then.
    private var pictureHeight: Double { max(140, pictureHeight(sideBySide: isSideBySide)) }

    /// As high as the width allows, while both pictures and the words under them fit on the screen at once.
    private func pictureHeight(sideBySide: Bool) -> Double {
        let width = width(sideBySide: sideBySide)
        let words = wordsHeight + (width < playWidth ? narrowHeight : 0)
        let others = noteHeight + (sideBySide ? words + 80 : 2 * words + 100)
        let height = (space.height - others) / (sideBySide ? 1 : 2)
        return min(width / original.ratio, height)
    }

    /// The width that one of the two has.
    private func width(sideBySide: Bool) -> Double { sideBySide ? (space.width - 44) / 2 : space.width - 32 }

    private var isNarrow: Bool { width(sideBySide: isSideBySide) < playWidth }

    // MARK: Deciding

    private var isAnyQueued: Bool { session.isQueued(original.id) || session.isQueued(copy.id) }

    @ViewBuilder private var actions: some View {
        let isLocked = !session.locks(on: original).isEmpty
        // While Photos has not answered a request about one of them, there is nothing to take back.
        if !isLocked || !isAnyQueued {
            Button("Keep both") { Task { await keepBoth() } }
                .key(.keepBoth)
        }
        // The two take the place of each other, so neither gets the second half of a double tap on the other.
        if session.isQueued(original.id) || (isLocked && isAnyQueued) {
            Button("See the queue") { session.taps.take { navigator.go(to: .queue) } }
                .key(.review)
        } else if !isLocked {
            Button("Queue the original", role: .destructive) {
                session.taps.take { Task { await session.queueOriginal(of: copy.id) } }
            }
            .key(.queueOriginal)
        }
    }

    /// Takes back what is queued, or leaves when there is nothing to take back.
    private func keepBoth() async {
        // Not with one press. iOS repeats a key that is held down, and what was taken back should be seen.
        let isRepeated = lastKeep.map { .now - $0 < Taps.pause * 2 } ?? false
        lastKeep = .now
        session.catchUp()
        let queued = [original.id, copy.id].filter { session.queue.decisions[$0] != nil }
        if queued.isEmpty, !isRepeated { navigator.back() }
        for item in queued { await session.keep(item) }
    }
}

/// Where the two stand with the delete queue, and what that means for the other half.
private struct CopyDecisionNote: View {
    let original: AssetRow
    let copy: AssetRow
    @Environment(Session.self) private var session

    var body: some View {
        if let lock = session.locks(on: original).line {
            Banner(title: "The original is locked", line: lock, symbol: "lock.fill")
        } else if let decision = session.queue.decisions[original.id] {
            if let reason = decision.stale {
                needsLook("The original needs another look", reason)
            } else if decision.replacedBy?.item == copy.id {
                queued(
                    "The original is in the delete queue",
                    "It is deleted only while this copy stays. Queueing the copy instead takes the original out of the queue."
                )
            } else {
                queued(
                    "The original is in the delete queue",
                    "It is queued, but not as replaced by this copy. To tie it to the copy, choose Keep both and then Queue the original."
                )
            }
        } else if let decision = session.queue.decisions[copy.id] {
            if let reason = decision.stale {
                needsLook("The copy needs another look", reason)
            } else {
                queued(
                    "The copy is in the delete queue",
                    "A copy and its original are never deleted together. Queueing the original takes the copy out of the queue."
                )
            }
        }
    }

    private func queued(_ title: LocalizedStringResource, _ line: LocalizedStringResource) -> some View {
        Banner(title: title, line: line, symbol: Mark.queued.symbol, tint: .red)
    }

    private func needsLook(_ title: LocalizedStringResource, _ reason: StaleReason) -> some View {
        Banner(title: title, line: reason.line, symbol: Mark.needsLook.symbol, tint: .orange)
    }
}

/// Reads the original on the user's request, so that the two sizes can be compared.
private struct UnknownSaving: View {
    let original: AssetRow
    let measuring: Measuring
    @Environment(Session.self) private var session

    var body: some View {
        Text("The size of the original is an estimate, so what the copy saves is not known yet.")
        if measuring.progress != nil {
            ProgressView("Reading the file")
        } else {
            Button("Measure", systemImage: "ruler") { measuring.start([original.id], in: session) }
                .key(.measure)
                .buttonStyle(.roomy)
        }
        ForEach((measuring.outcome?.lines ?? []).map { String(localized: $0) }, id: \.self) { Text($0).font(.footnote) }
    }
}

nonisolated extension AssetRow {
    fileprivate var pixelText: String {
        "\(pixelWidth.formatted(.number.grouping(.never))) × \(pixelHeight.formatted(.number.grouping(.never)))"
    }
}
