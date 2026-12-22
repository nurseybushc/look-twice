import Foundation

/// One line of the Copy screen: a pair, a job that came to nothing, or a copy with no original in view.
public struct CopyListEntry: Identifiable, Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        case running
        /// Nothing was saved. The job can run again.
        case ended(CopyRecord.End)
        case pair(CopyStanding)
        /// The only version this app can see.
        case onlyVersion
    }

    public let id: String
    public let status: Status
    /// More than one when a rebuilt copy's name fits several items.
    public let originals: [ItemID]
    public let copy: ItemID?
    public let record: CopyRecord?
    public let offersCheckAgain: Bool

    /// The compare screen opens only for a copy that passed both checks and has not changed since.
    public var isReplacement: Bool { status == .pair(.replacement) }
}

extension CopyListEntry {
    /// Lists what the journal knows and what file names tell. Newest first.
    public static func all(rows: [ItemID: AssetRow], records: [CopyRecord], pairs: CopyPairs) -> [CopyListEntry] {
        var entries: [(date: Date, entry: CopyListEntry)] = []
        var listed: Set<ItemID> = []
        for record in records {
            guard let original = rows[record.original] else { continue }
            let status: Status
            if let end = record.end {
                status = .ended(end)
            } else if record.isRunning {
                status = .running
            } else if let copy = record.pairedCopy.flatMap({ rows[$0] }) {
                status = .pair(record.standing(original: original.state, copy: copy.state))
                listed.insert(copy.id)
            } else {
                continue
            }
            entries.append(
                (record.startedAt, CopyListEntry(
                    id: record.id.uuidString, status: status, originals: [record.original], copy: record.pairedCopy,
                    record: record, offersCheckAgain: false)))
        }
        for copy in rows.values where copy.markedName != nil && !listed.contains(copy.id) {
            let originals = pairs.originals(of: copy.id).filter { rows[$0] != nil }.sorted()
            let isUnedited = CopyName(copy.markedName ?? "")?.madeFromEdited == false
                && originals.allSatisfy { rows[$0]?.state.isEdited == false }
            entries.append(
                (copy.capturedAt ?? .distantPast, CopyListEntry(
                    id: copy.id.rawValue, status: originals.isEmpty ? .onlyVersion : .pair(.notChecked),
                    originals: originals, copy: copy.id, record: nil,
                    offersCheckAgain: originals.count == 1 && isUnedited)))
        }
        return entries.sorted { ($1.date, $0.entry.id) < ($0.date, $1.entry.id) }.map(\.entry)
    }
}
