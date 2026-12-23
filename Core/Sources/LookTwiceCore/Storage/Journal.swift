import Foundation

/// A small append-only log. The copy maker writes one entry from inside a Photos change request, and the
/// delete queue writes one before it asks iOS, so every write is synchronous and on disk when it returns.
public protocol JournalStorage: Sendable {
    /// Whole entries, oldest first. A last entry that was cut short is left out.
    func read() throws -> [Data]
    func append(_ entry: Data) throws
    /// Replaces the whole log in one step.
    func replace(with entries: [Data]) throws
}
