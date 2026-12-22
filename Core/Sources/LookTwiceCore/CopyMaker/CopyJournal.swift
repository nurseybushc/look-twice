import Foundation
import Synchronization

/// Every copy job, in a small append-only log outside the store.
///
/// It is a locked class and not an actor because one entry is written from inside a Photos change
/// request, which cannot wait. Each entry is a whole record, so the last one for a job is its state.
public final class CopyJournal: Sendable {
    private enum Entry: Codable {
        case record(CopyRecord)
        case dropped(UUID)
    }

    private struct State {
        var records: [UUID: CopyRecord] = [:]
        var entries = 0
    }

    private let storage: any JournalStorage
    private let state: Mutex<State>

    public init(_ storage: any JournalStorage) throws {
        self.storage = storage
        var found = State()
        for data in try storage.read() {
            found.entries += 1
            switch try? JSONDecoder().decode(Entry.self, from: data) {
            case .record(let record): found.records[record.id] = record
            case .dropped(let id): found.records[id] = nil
            case nil: continue
            }
        }
        state = Mutex(found)
    }

    /// Every job on record, oldest first.
    public var records: [CopyRecord] { state.withLock { $0.records.values }.sorted(by: Self.isOlder) }

    public subscript(id: UUID) -> CopyRecord? { state.withLock { $0.records[id] } }

    /// The job that holds its original's lock.
    public var running: CopyRecord? { oldest(where: \.isRunning) }

    /// The record of the job that saved this item. One that was out of view when its job ended can come back.
    public func record(ofCopy copy: ItemID) -> CopyRecord? { oldest { $0.copy == copy } }

    /// There is one at most. Were there two, every run would still choose the same one.
    private func oldest(where matches: (CopyRecord) -> Bool) -> CopyRecord? {
        state.withLock { $0.records.values.filter(matches) }.min(by: Self.isOlder)
    }

    private static func isOlder(_ a: CopyRecord, _ b: CopyRecord) -> Bool {
        (a.startedAt, a.id.uuidString) < (b.startedAt, b.id.uuidString)
    }

    /// Every pair a job made, checked or not.
    public var pairs: CopyPairs {
        state.withLock { state in
            var pairs = CopyPairs()
            for record in state.records.values {
                if let copy = record.copy { pairs.add(copy: copy, original: record.original) }
            }
            return pairs
        }
    }

    /// Writes a new job. If this throws, there is no job.
    public func begin(_ record: CopyRecord) throws {
        try state.withLock { try write(record, &$0) }
    }

    /// Writes a step that has to be on disk before the job goes on. If this throws, nothing changed.
    ///
    /// Cutting access settles a job while its export or save request may still be running. A job settled
    /// that way can take no further step, so its request is refused here and given no file to save.
    @discardableResult
    public func advance(_ id: UUID, _ change: (inout CopyRecord) -> Void) throws -> CopyRecord {
        try state.withLock {
            guard var record = $0.records[id], record.isRunning else { throw JobClosed() }
            change(&record)
            try write(record, &$0)
            return record
        }
    }

    public struct JobClosed: Error {}

    private func write(_ record: CopyRecord, _ state: inout State) throws {
        try storage.append(JSONEncoder().encode(Entry.record(record)))
        state.records[record.id] = record
        state.entries += 1
    }

    /// Records something that would be found out again if the write were lost, so a failed write is not
    /// an error: what the app knows now still holds until it quits.
    public func note(_ id: UUID, _ change: (inout CopyRecord) -> Void) {
        state.withLock {
            guard var record = $0.records[id] else { return }
            change(&record)
            guard record != $0.records[id] else { return }
            $0.records[id] = record
            $0.entries += 1
            if let data = try? JSONEncoder().encode(Entry.record(record)) { try? storage.append(data) }
        }
    }

    /// Forgets jobs, and rewrites the log so their identifiers leave the disk.
    public func drop(_ ids: Set<UUID>) {
        state.withLock { state in
            let known = ids.filter { state.records[$0] != nil }
            guard !known.isEmpty else { return }
            for id in known { state.records[id] = nil }
            if (try? rewrite(&state)) == nil {
                for id in known {
                    if let data = try? JSONEncoder().encode(Entry.dropped(id)) { try? storage.append(data) }
                }
            }
        }
    }

    /// Shortens the log to one entry per job.
    public func compact() {
        state.withLock {
            if $0.entries > $0.records.count { try? rewrite(&$0) }
        }
    }

    public func erase() throws {
        try state.withLock {
            $0.records = [:]
            try rewrite(&$0)
        }
    }

    private func rewrite(_ state: inout State) throws {
        try storage.replace(with: state.records.values.map { try JSONEncoder().encode(Entry.record($0)) })
        state.entries = state.records.count
    }
}
