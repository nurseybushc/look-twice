import Foundation

/// Every delete request, written to disk before iOS is asked, and what is left of it afterwards.
///
/// Only the delete queue holds one, so its locks can be read back after a relaunch.
struct AttemptJournal {
    private enum Entry: Codable {
        case opened(Attempt)
        /// Everything that outlives an attempt. It closes any attempt before it.
        case settled(closed: [AttemptSummary], watches: [Watch])
    }

    private let storage: any JournalStorage
    /// The request whose outcome is unknown.
    private(set) var open: Attempt?
    private(set) var closed: [AttemptSummary] = []
    private(set) var watches: [Watch] = []

    init(_ storage: any JournalStorage) throws {
        self.storage = storage
        for data in try storage.read() {
            switch try? JSONDecoder().decode(Entry.self, from: data) {
            case .opened(let attempt): open = attempt
            case .settled(let closed, let watches):
                open = nil
                self.closed = closed
                self.watches = watches
            case nil: continue
            }
        }
    }

    /// If this throws, there is no attempt and nothing may be sent.
    mutating func begin(_ attempt: Attempt) throws {
        try storage.append(JSONEncoder().encode(Entry.opened(attempt)))
        open = attempt
    }

    /// Keeps the counts and drops the identifiers of the photos the request tried to delete.
    mutating func close(_ summary: AttemptSummary, watch: Watch?) {
        open = nil
        closed.append(summary)
        if let watch { watches.append(watch) }
        settle()
    }

    mutating func setWatches(_ watches: [Watch]) {
        guard watches != self.watches else { return }
        self.watches = watches
        // An open attempt has to stay on disk, so the watches wait for it to close.
        if open == nil { settle() }
    }

    /// Erases what names a photo. The counts stay when only access was lost.
    mutating func erase(keepingCounts: Bool) {
        open = nil
        watches = []
        if !keepingCounts { closed = [] }
        settle()
    }

    private func settle() {
        guard let data = try? JSONEncoder().encode(Entry.settled(closed: closed, watches: watches)) else { return }
        // Rewriting takes the photo identifiers off the disk. If it fails, closing the attempt still counts.
        if (try? storage.replace(with: [data])) == nil { try? storage.append(data) }
    }
}
