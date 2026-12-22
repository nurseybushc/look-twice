import Foundation

/// Why a copy job did not start.
public enum CopyRefusal: Error, Hashable, Sendable {
    /// The copy gate is closed in this build.
    case switchedOff
    /// iOS hides albums below full access, so a copy could not join its original's.
    case needsFullAccess
    case anotherJobRuns
    case unavailable
    case locked(Set<Lock>)
    /// The kind of item is left out of copy jobs, or this choice is not offered for it.
    case notOffered
    /// The video is edited, and the copy makes its edits permanent.
    case needsOverride
    case journalFailed
}

/// The queue starts copy jobs because a job locks its original, and locks are the queue's.
extension DeleteQueue {
    /// Writes a job to the copy journal with the original as it is now, and locks the original. One step.
    public func beginCopy(of id: ItemID, as kind: CopyKind, originalLength: Int64?, overriding: Bool = false)
        throws(CopyRefusal) -> CopyRecord
    {
        if rules.hold(.oneJobWithFullAccess) {
            guard library.access() == .full else { throw .needsFullAccess }
            guard copies.running == nil else { throw .anotherJobRuns }
        }
        guard let item = read([id])[id] else { throw .unavailable }
        let locks = locks.on(item)
        guard locks.isEmpty else { throw .locked(locks) }
        guard !item.isEdited || (overriding && item.media == .video) else {
            throw item.media == .video ? .needsOverride : .notOffered
        }
        let record = CopyRecord(
            id: UUID(), original: id, kind: kind, startedAt: now(), originalState: ItemState(item),
            originalLength: originalLength)
        do { try copies.begin(record) } catch { throw .journalFailed }
        if let list = snapshot, !list.isUsed, list.concerned.contains(id) { snapshot = nil }
        validate([id])
        return record
    }

    /// The copy maker wrote something to the journal about a job: it ended, saved its copy, or read a file.
    public func copyChanged(_ record: CopyRecord) {
        validate(Set(record.halves))
    }
}

extension CopyRecord {
    /// The original, and the copy once there is one.
    var halves: [ItemID] { [original] + (pairedCopy.map { [$0] } ?? []) }
}
