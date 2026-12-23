import LookTwiceCore
import SwiftUI

/// A copy that passed both checks, with both sizes. A tap puts it beside its original.
struct ReadyRow: View {
    let entry: CopyListEntry
    @Environment(Session.self) private var session

    var body: some View {
        if let copy = entry.copy, let original = session.index.rows[entry.originals[0]],
            let row = session.index.rows[copy]
        {
            NavigationLink(value: Step.copyCompare(copy)) {
                Reflow(spacing: 12) {
                    ItemPicture(item: original.id)
                        .frame(width: 72, height: 72)
                        .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "\(String(localized: original.typeName)), \(original.dayText)").font(.headline)
                        size("Original", original.size)
                        size("Copy", entry.copySize ?? row.size)
                        QueuedHalf(original: original.id, copy: copy)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func size(_ name: LocalizedStringResource, _ size: ItemSize) -> some View {
        FlowLayout(spacing: 6) {
            Text(name).foregroundStyle(.secondary)
            Text(size.text)
            Text(size.mark).foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }
}

/// Which half of a pair is in the queue. Never both are.
struct QueuedHalf: View {
    let original: ItemID?
    let copy: ItemID
    @Environment(Session.self) private var session

    var body: some View {
        if let original, let decision = session.queue.decisions[original] {
            if decision.stale == nil {
                Mark(name: "Original in queue", symbol: Mark.queued.symbol, tint: .red)
            } else {
                Mark(name: "Original needs another look", symbol: Mark.needsLook.symbol, tint: .orange)
            }
        } else if let decision = session.queue.decisions[copy] {
            if decision.stale == nil {
                Mark(name: "Copy in queue", symbol: Mark.queued.symbol, tint: .red)
            } else {
                Mark(name: "Copy needs another look", symbol: Mark.needsLook.symbol, tint: .orange)
            }
        }
    }
}

/// A job that saved nothing.
struct UnmadeRow: View {
    let item: ItemID
    let kind: CopyKind
    var name: LocalizedStringResource = "Not started"
    let lines: [LocalizedStringResource]
    let tryAgain: () -> Void
    let dismiss: () -> Void
    @Environment(Session.self) private var session

    var body: some View {
        let isInView = session.index.rows[item] != nil
        VStack(alignment: .leading, spacing: 10) {
            JobSubject(item: item, kind: kind)
            // Where the item is gone, that is said in the place of its name.
            Standing(name: name, symbol: "xmark.circle", lines: isInView ? lines : [])
            FlowLayout {
                if isInView { Button("Try again", action: tryAgain) }
                Button("Dismiss", action: dismiss)
            }
            .buttonStyle(.roomy)
        }
    }
}

/// Where a job or a copy stands, and why.
private struct Standing: View {
    let name: LocalizedStringResource
    let symbol: String
    let lines: [LocalizedStringResource]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Not a Label: a list would give its symbol a column of its own.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(name).fontWeight(.semibold)
            }
            ForEach(lines, id: \.key) { Text($0) }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// The original of a job and what is to be made of it.
struct JobSubject: View {
    let item: ItemID
    let kind: CopyKind
    @Environment(Session.self) private var session

    var body: some View {
        Reflow(spacing: 12) {
            ItemPicture(item: item)
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                if let row = session.index.rows[item] {
                    Text(verbatim: "\(String(localized: row.typeName)), \(row.dayText)").font(.headline)
                } else {
                    Text("This can’t be found in your library any more.")
                }
                Text(kind.name).font(.subheadline).foregroundStyle(.secondary)
            }
            // A list would rather cut a line off than give its row more height.
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A copy that can't stand in for its original, and why. It is kept or deleted like any other item.
struct OtherCopyRow: View {
    let entry: CopyListEntry
    /// Only while one copy can be checked, since a key would not say which.
    let hasKey: Bool

    @Environment(Session.self) private var session
    @State private var refusal: CheckAgainRefusal?

    var body: some View {
        if let copy = entry.copy, let row = session.index.rows[copy] {
            // The list is a moment behind, and would offer a check that is over once more.
            let isChecking =
                session.copyRunner.checking.contains(copy)
                || session.engine.copies.records.contains { $0.pairedCopy == copy && $0.check != .unread }
            VStack(alignment: .leading, spacing: 10) {
                ItemRow(row: row, source: .copies)
                Standing(
                    name: entry.name, symbol: entry.symbol,
                    lines: [entry.line] + entry.faults.map(\.line)
                        + ((entry.checkRefusal ?? refusal).map { [$0.line] } ?? []))
                if entry.offersCheckAgain {
                    // Both files are read to the end, and a long video takes a while.
                    Button(isChecking ? "Checking" : "Check again", systemImage: "arrow.clockwise") { check(copy) }
                        .key(hasKey ? .checkAgain : nil)
                        .disabled(isChecking)
                        // The style that a label has in a list cuts a word off when the text is large.
                        .labelStyle(.titleAndIcon)
                        .buttonStyle(.roomy)
                }
            }
        }
    }

    private func check(_ copy: ItemID) {
        let runner = session.copyRunner
        guard runner.checking.insert(copy).inserted else { return }
        refusal = nil
        Task {
            do throws(CheckAgainRefusal) {
                let record = try await session.engine.copies.checkAgain(copy)
                session.say(
                    record.check == .passed
                        ? "It passed. You can compare it with its original now."
                        : "It did not pass. It stays in your library.")
            } catch {
                refusal = error
                session.say(error.line)
            }
            runner.checking.remove(copy)
        }
    }
}

nonisolated extension CopyListEntry {
    /// The length of the file that was checked, which is known even when iOS reports none.
    var copySize: ItemSize? { record?.file.map { ItemSize(bytes: $0.length, source: .measured) } }

    fileprivate var name: LocalizedStringResource {
        if case .pair(let standing) = status { standing.name } else { "The only version" }
    }

    var line: LocalizedStringResource {
        if status == .pair(.notChecked), record != nil { return "This copy could not be checked after it was saved." }
        if case .pair(let standing) = status { return standing.line }
        return "Its original is not in this app’s reach. It may be deleted or hidden, so this copy may be all there is."
    }

    fileprivate var symbol: String {
        switch status {
        case .pair(.awaitingDigest): "hourglass"
        case .pair(.notChecked): "questionmark.circle"
        case .onlyVersion: "exclamationmark.triangle"
        case .pair(.fromEarlierVersion): "clock.arrow.circlepath"
        default: "xmark.circle"
        }
    }

    fileprivate var faults: [CopyFault] {
        if status == .pair(.failed), case .failed(let faults) = record?.check { faults } else { [] }
    }
}
