import Foundation
import LookTwiceCore
import Synchronization

/// A journal in memory that can be made to fail. It outlives an engine, as a file does.
public final class MemoryJournal: JournalStorage, Sendable {
    private struct State {
        var entries: [Data] = []
        var fails = false
    }

    private let state = Mutex(State())

    public init() {}

    public var entries: [Data] { state.withLock { $0.entries } }
    /// Makes every write throw until this is set back.
    public func fail(_ fails: Bool = true) { state.withLock { $0.fails = fails } }

    public func read() throws -> [Data] { entries }
    public func append(_ entry: Data) throws { try write { $0.append(entry) } }
    public func replace(with entries: [Data]) throws { try write { $0 = entries } }

    private func write(_ change: (inout [Data]) -> Void) throws {
        try state.withLock {
            if $0.fails { throw CocoaError(.fileWriteOutOfSpace) }
            change(&$0.entries)
        }
    }
}

/// A store in memory. The sample tour keeps nothing after the app closes.
public final class MemoryStore: Store, Sendable {
    private struct State {
        var rows: [ItemID: AssetRow] = [:]
        var distances: [ItemPair: PairDistance] = [:]
        var groups: [PhotoGroup.ID: PhotoGroup] = [:]
        var decisions: [ItemID: Decision] = [:]
        var appState: AppState?
        var fails = false
    }

    private let state = Mutex(State())

    public init() {}

    /// Makes every write throw until this is set back.
    public func fail(_ fails: Bool = true) { state.withLock { $0.fails = fails } }

    public func rows() throws -> [AssetRow] { state.withLock { Array($0.rows.values) } }
    public func save(rows: [AssetRow]) throws { try write { for row in rows { $0.rows[row.id] = row } } }
    public func remove(rows: Set<ItemID>) throws { try write { for id in rows { $0.rows[id] = nil } } }

    public func distances() throws -> [PairDistance] { state.withLock { Array($0.distances.values) } }
    public func save(distances: [PairDistance]) throws {
        try write { for distance in distances { $0.distances[distance.pair] = distance } }
    }
    public func remove(distances: Set<ItemPair>) throws {
        try write { for pair in distances { $0.distances[pair] = nil } }
    }

    public func groups() throws -> [PhotoGroup] { state.withLock { Array($0.groups.values) } }
    public func save(groups: [PhotoGroup]) throws { try write { for group in groups { $0.groups[group.id] = group } } }
    public func remove(groups: Set<PhotoGroup.ID>) throws { try write { for id in groups { $0.groups[id] = nil } } }

    public func decisions() throws -> [Decision] { state.withLock { Array($0.decisions.values) } }
    public func save(decisions: [Decision]) throws {
        try write { for decision in decisions { $0.decisions[decision.item] = decision } }
    }
    public func remove(decisions: Set<ItemID>) throws { try write { for id in decisions { $0.decisions[id] = nil } } }

    public func appState() throws -> AppState? { state.withLock { $0.appState } }
    public func save(appState: AppState) throws { try write { $0.appState = appState } }

    public func erase() throws { try write { $0 = State() } }

    private func write(_ change: (inout State) -> Void) throws {
        try state.withLock {
            if $0.fails { throw CocoaError(.fileWriteOutOfSpace) }
            change(&$0)
        }
    }
}
