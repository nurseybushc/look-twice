import Foundation
import LookTwiceCore
import SQLite3
import SwiftData
import Synchronization

/// Rows, distances, groups, decisions and the app state, in one SwiftData file.
///
/// Losing this file is safe. The next scan finds rows, distances and groups again, and a photo whose decision is lost
/// is not sent. So a file that cannot be opened is erased and made anew, and a record that cannot be read is dropped.
/// What has to outlast the store is in the two journals. They are files of their own, and nothing here knows of them.
///
/// Several actors call this at the same time. A `ModelContext` must not be shared, so every call makes its own and lets
/// nothing of it out. The container may be shared. The lock around it keeps an erase from taking the file away under
/// another call.
public final class SwiftDataStore: Store {
    private typealias Record = StoreSchema1.StoredRecord

    private enum Kind: String {
        case row, distances, group, decision, state
        func key(_ id: some RawRepresentable<String>) -> String { rawValue + "/" + id.rawValue }
    }

    private let file: URL
    /// nil after an erase that did not get to its end. The next call finishes it first.
    private let container: Mutex<ModelContainer?>

    /// Throws when no store can be made here at all, as on a full disk. What is there then stays as it is.
    public init(file: URL) throws {
        self.file = file
        if !Self.isDamaged(file), let container = try? Self.open(file) {
            self.container = Mutex(container)
        } else {
            container = Mutex(try Self.replace(file))
        }
    }

    // MARK: Records

    public func rows() throws -> [AssetRow] { try read(.row) }
    public func save(rows: [AssetRow]) throws { try save(rows, .row) }
    public func remove(rows: Set<ItemID>) throws { try remove(rows.map(Kind.row.key), .row) }

    public func groups() throws -> [PhotoGroup] { try read(.group) }
    public func save(groups: [PhotoGroup]) throws { try save(groups, .group) }
    public func remove(groups: Set<PhotoGroup.ID>) throws { try remove(groups.map(Kind.group.key), .group) }

    public func decisions() throws -> [Decision] { try read(.decision) }
    public func save(decisions: [Decision]) throws { try save(decisions, .decision) }
    public func remove(decisions: Set<ItemID>) throws { try remove(decisions.map(Kind.decision.key), .decision) }

    public func appState() throws -> AppState? { try read(.state).first }
    public func save(appState: AppState) throws {
        try change(.state, [Kind.state.rawValue: Self.encoder.encode(appState)]) { new, _ in new }
    }

    // MARK: Distances

    /// The distances from one photo to those after it in identifier order. There are up to ten pairs for every photo,
    /// and a record for each pair would take several times as long to write.
    private struct Neighbors: Codable {
        struct Distance: Codable {
            let distance: Double
            let revision: Int
        }

        let photo: ItemID
        var distances: [ItemID: Distance] = [:]
    }

    public func distances() throws -> [PairDistance] {
        let stored: [Neighbors] = try read(.distances)
        return stored.flatMap { neighbors in
            neighbors.distances.map {
                PairDistance(pair: ItemPair(neighbors.photo, $0), distance: $1.distance, revision: $1.revision)
            }
        }
    }

    public func save(distances: [PairDistance]) throws {
        try change(.distances, Dictionary(grouping: distances) { Kind.distances.key($0.pair.first) }) { new, old in
            var neighbors = old.flatMap { try? Self.decoder.decode(Neighbors.self, from: $0) }
                ?? Neighbors(photo: new[0].pair.first)
            for entry in new {
                neighbors.distances[entry.pair.second] = .init(distance: entry.distance, revision: entry.revision)
            }
            return try Self.encoder.encode(neighbors)
        }
    }

    public func remove(distances: Set<ItemPair>) throws {
        try change(.distances, Dictionary(grouping: distances) { Kind.distances.key($0.first) }) { gone, old in
            guard let old, var neighbors = try? Self.decoder.decode(Neighbors.self, from: old) else { return nil }
            for pair in gone { neighbors.distances[pair.second] = nil }
            return neighbors.distances.isEmpty ? nil : try Self.encoder.encode(neighbors)
        }
    }

    // MARK: Reading and writing

    // JSON has no word for a number that is not finite. Without one, a single odd duration would keep its whole batch
    // from being saved, every time.
    private static let encoder = {
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return encoder
    }()
    private static let decoder = {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return decoder
    }()

    private func read<Value: Decodable>(_ kind: Kind) throws -> [Value] {
        let name = kind.rawValue
        let records = try withContext { context in
            let stored = try context.fetch(FetchDescriptor<Record>(predicate: #Predicate { $0.kind == name }))
            return stored.map { ($0.key, $0.json) }
        }
        // Decoding takes half of the time, and other calls need not wait for that.
        var values: [Value] = []
        var unreadable: [String] = []
        for (key, json) in records {
            if let value = try? Self.decoder.decode(Value.self, from: json) {
                values.append(value)
            } else {
                unreadable.append(key)
            }
        }
        // If this fails, they are still there the next time and are dropped then.
        if !unreadable.isEmpty { try? drop(unreadable, kind) }
        return values
    }

    private func drop(_ unreadable: [String], _ kind: Kind) throws {
        // With its history token, the app looks only at what changed since, and would never miss these rows.
        if kind == .row, var app = try appState() {
            app.historyToken = nil
            try save(appState: app)
        }
        try remove(unreadable, kind)
    }

    private func save<Value: Encodable & Identifiable>(_ values: [Value], _ kind: Kind) throws
    where Value.ID: RawRepresentable<String> {
        let json = Dictionary(try values.map { (kind.key($0.id), try Self.encoder.encode($0)) }) { $1 }
        try change(kind, json) { new, _ in new }
    }

    /// SwiftData can also delete all of these at once, and faster. But when that fails, it says nothing.
    private func remove(_ keys: [String], _ kind: Kind) throws {
        try change(kind, Dictionary(uniqueKeysWithValues: keys.map { ($0, ()) })) { _, _ in nil }
    }

    /// Replaces the record under each key by what `new` makes of it, all in one transaction. nil means no record.
    private func change<Change>(
        _ kind: Kind, _ changes: [String: Change], _ new: (Change, Data?) throws -> Data?
    ) throws {
        let keys = Array(changes.keys)
        try withContext { context in
            let stored = try context.fetch(FetchDescriptor<Record>(predicate: #Predicate { keys.contains($0.key) }))
            let records = Dictionary(stored.map { ($0.key, $0) }) { $1 }
            for (key, change) in changes {
                switch (records[key], try new(change, records[key]?.json)) {
                case (let record?, let json?): record.json = json
                case (let record?, nil): context.delete(record)
                case (nil, let json?): context.insert(Record(kind: kind.rawValue, key: key, json: json))
                case (nil, nil): break
                }
            }
            try context.save()
        }
    }

    private func withContext<Result: Sendable>(_ body: (ModelContext) throws -> Result) throws -> Result {
        try container.withLock {
            let container = try $0 ?? Self.startOver(file)
            $0 = container
            let context = ModelContext(container)
            // The caller goes on without what could not be saved, so it must not be saved later.
            context.autosaveEnabled = false
            return try body(context)
        }
    }

    // MARK: The file

    /// Erases the file itself. A removed record can be read in it until something is written over it.
    public func erase() throws {
        try container.withLock {
            $0 = nil
            $0 = try Self.startOver(file)
        }
    }

    private static func open(_ file: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: StoreSchema1.self)
        let container = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, url: file, cloudKitDatabase: .none))
        // SwiftData logs every change for other readers of the file. There are none, and the log only grows.
        try? ModelContext(container).deleteHistory(HistoryDescriptor<DefaultHistoryTransaction>())
        return container
    }

    /// Whether SQLite finds damage in the file. SwiftData opens such a file all the same. Then it fails wherever it
    /// comes across the damage, sometimes without a word.
    private static func isDamaged(_ file: URL) -> Bool {
        var database: OpaquePointer?
        var answer: OpaquePointer?
        defer {
            sqlite3_finalize(answer)
            sqlite3_close(database)
        }
        // Read-only, SQLite cannot open a healthy file whose log is gone.
        guard sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return false }
        // A store that has just been let go of may still be closing the file.
        sqlite3_busy_timeout(database, 5000)
        var result = sqlite3_prepare_v2(database, "PRAGMA quick_check(1)", -1, &answer, nil)
        if result == SQLITE_OK { result = sqlite3_step(answer) }
        if result == SQLITE_ROW { return String(cString: sqlite3_column_text(answer, 0)) != "ok" }
        // Any other failure, such as a full disk, says nothing about the file.
        return result == SQLITE_CORRUPT || result == SQLITE_NOTADB
    }

    /// Makes a store where there is none, or none that opens.
    private static func replace(_ file: URL) throws -> ModelContainer {
        // With a full disk, or before the device is first unlocked, a healthy store does not open either, and it has to
        // stay. Only if a new one can be made beside it is the file at fault.
        let trial = file.appendingPathExtension("trial")
        defer { try? delete(trial) }
        _ = try startOver(trial)
        return try startOver(file)
    }

    private static func startOver(_ file: URL) throws -> ModelContainer {
        try delete(file)
        return try open(file)
    }

    /// `ModelContainer.erase()` needs a store that opens, and the next write to its container ends the app. Here the
    /// log of recent writes goes first, so it can never be taken for that of a new file.
    private static func delete(_ file: URL) throws {
        for suffix in ["-wal", "-shm", ""] {
            do {
                try FileManager.default.removeItem(atPath: file.path + suffix)
            } catch CocoaError.fileNoSuchFile {}
        }
    }
}
