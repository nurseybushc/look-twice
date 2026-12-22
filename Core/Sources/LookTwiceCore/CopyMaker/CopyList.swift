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
    /// Why a pair without a check result cannot be checked again. nil when it can, and for every other entry.
    public let checkRefusal: CheckAgainRefusal?

    public var offersCheckAgain: Bool { status == .pair(.notChecked) && checkRefusal == nil }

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
            let copy = record.pairedCopy.flatMap { rows[$0] }
            // The copy of a job that is still running can be in view already.
            if let copy { listed.insert(copy.id) }
            let status: Status
            var refusal: CheckAgainRefusal?
            if let end = record.end {
                // The copy was out of view when the job was settled, and is back. So it was saved after all.
                if let copy = record.copy, rows[copy] != nil { continue }
                status = .ended(end)
            } else if record.isRunning {
                status = .running
            } else if let copy {
                status = .pair(record.standing(original: original.state, copy: copy.state))
                if record.check == .unread, let name = record.file?.name {
                    refusal = CheckAgainRefusal(name, originals: [original.state])
                }
            } else {
                continue
            }
            entries.append(
                (record.startedAt, CopyListEntry(
                    id: record.id.uuidString, status: status, originals: [record.original], copy: record.pairedCopy,
                    record: record, checkRefusal: refusal)))
        }
        for copy in rows.values where !listed.contains(copy.id) {
            guard let name = copy.markedName else { continue }
            let originals = pairs.originals(of: copy.id).filter { rows[$0] != nil }.sorted()
            let states = originals.compactMap { rows[$0]?.state }
            entries.append(
                (copy.capturedAt ?? .distantPast, CopyListEntry(
                    id: copy.id.rawValue, status: originals.isEmpty ? .onlyVersion : .pair(.notChecked),
                    originals: originals, copy: copy.id, record: nil,
                    checkRefusal: originals.isEmpty ? nil : CheckAgainRefusal(name, originals: states))))
        }
        return entries.sorted { ($1.date, $0.entry.id) < ($0.date, $1.entry.id) }.map(\.entry)
    }
}
