import Foundation

/// Every delete request, written to disk before iOS is asked, and what is left of it afterwards.
///
/// Only the delete queue holds one, so its locks can be read back after a relaunch.
struct AttemptJournal {
    /// What outlives an attempt.
    struct Remains: Hashable, Codable {
        var closed: [AttemptSummary] = []
        var watches: [Watch] = []
        /// What the user has still to be told. The store can be erased before the app state holds it, and this
        /// log is not.
        var untold: [Notice] = []
    }

    private enum Entry: Codable {
        case opened(Attempt)
        /// It closes any attempt before it.
        case settled(Remains)
        /// Written while an attempt is open, and leaves it open.
        case noted(Remains)
    }

    struct Unsaved: Error {}

    private let storage: any JournalStorage
    /// The request whose outcome is unknown.
    private(set) var open: Attempt?
    private(set) var remains = Remains()
    /// A write failed, so the disk does not show how things stand. It is tried again with the next change.
    private(set) var isUnsaved = false

    init(_ storage: any JournalStorage) throws {
        self.storage = storage
        let entries = try storage.read()
        for data in entries {
            switch try? JSONDecoder().decode(Entry.self, from: data) {
            case .opened(let attempt): open = attempt
            case .settled(let remains): (open, self.remains) = (nil, remains)
            case .noted(let remains): self.remains = remains
            // This may have been a request, so nothing is sent before it is closed.
            case nil: open = open ?? .unreadable
            }
        }
        // What could only be added at the time still has the photos of closed attempts before it.
        if open == nil, entries.count > 1 { save() }
    }

    /// If this throws, there is no attempt and nothing may be sent.
    mutating func begin(_ attempt: Attempt) throws {
        // The outcome of the last request has to be on disk before the next one goes out. (Safety rule 6)
        if isUnsaved { save() }
        guard !isUnsaved else { throw Unsaved() }
        try storage.append(JSONEncoder().encode(Entry.opened(attempt)))
        open = attempt
    }

    /// Keeps the counts and drops the identifiers of the photos the request tried to delete.
    mutating func close(_ summary: AttemptSummary, watch: Watch?, untold: Notice?) {
        open = nil
        change {
            $0.closed.append(summary)
            if let watch { $0.watches.append(watch) }
            if let untold { $0.untold.append(untold) }
        }
    }

    mutating func change(_ change: (inout Remains) -> Void) {
        let earlier = remains
        change(&remains)
        if remains != earlier { save() }
    }

    /// Erases what names a photo. The counts stay when only access was lost, and so does what the user has still
    /// to be told.
    mutating func erase(keepingCounts: Bool) {
        open = nil
        remains.watches = []
        if !keepingCounts { remains.closed = [] }
        save()
    }

    /// Writes the log anew, which takes the photos of closed attempts off the disk. With no room for that, there
    /// may still be room for one more entry.
    mutating func save() {
        do {
            let settled = try JSONEncoder().encode(Entry.settled(remains))
            let opened = try open.map { try JSONEncoder().encode(Entry.opened($0)) }
            do {
                try storage.replace(with: [settled] + (opened.map { [$0] } ?? []))
            } catch {
                try storage.append(opened == nil ? settled : JSONEncoder().encode(Entry.noted(remains)))
            }
            isUnsaved = false
        } catch {
            isUnsaved = true
        }
    }
}

extension Attempt {
    /// An entry nobody can read. Which photos it named, and when, is not known.
    fileprivate static var unreadable: Attempt {
        Attempt(id: UUID(), snapshot: UUID(), startedAt: .distantPast, items: [], otherHalves: [], supports: [])
    }
}
