import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import LookTwiceStore
import SwiftData
import Testing

/// What becomes of the file when it is erased, damaged, cut short or written by another version. The journals lie next
/// to it in every one of these tests, and nothing the store does may touch them.
@Suite struct StoreFileTests {
    private let folder: TemporaryFolder
    private static let journals = [
        "attempts.journal": Data("an open attempt\n".utf8), "copies.journal": Data("a copy\n".utf8),
    ]
    private static let nothing = Result { try StoreContents(MemoryStore()) }

    init() throws {
        folder = try TemporaryFolder()
        for (name, bytes) in Self.journals { try bytes.write(to: folder.url.appending(component: name)) }
        try Sample.fill(SwiftDataStore(file: folder.store))
    }

    /// Opens the store that is in a folder, and checks that it works and has left the journals alone.
    /// - Returns: what it held.
    @discardableResult
    private func open(_ folder: TemporaryFolder) throws -> StoreContents {
        let contents = try folder.storeContents()
        let row = AssetRow(.photo("new"), size: ItemSize(bytes: 1, source: .exact))
        try SwiftDataStore(file: folder.store).save(rows: [row])
        #expect(try SwiftDataStore(file: folder.store).rows().contains(row))
        let files = try folder.contents()
        #expect(files.filter { Self.journals.keys.contains($0.key) } == Self.journals)
        let others = Set(files.keys).subtracting(Self.journals.keys)
        #expect(others.isSubset(of: ["test.store", "test.store-wal", "test.store-shm"]))
        return contents
    }

    // MARK: Erasing

    @Test func eraseLeavesNothingOfTheOldLibraryInAnyFile() throws {
        let store = try SwiftDataStore(file: folder.store)
        let rows = (0..<300).map { AssetRow(.photo(ItemID("old-\($0)")), size: ItemSize(bytes: 1, source: .exact)) }
        try store.save(rows: rows)
        // Removed records are the ones that could be left behind.
        try store.remove(rows: Set(rows[..<150].map(\.id)))
        #expect(try !folder.files(holding: "old-").isEmpty)
        #expect(try !folder.files(holding: "decided").isEmpty)
        try store.erase()
        for trace in ["old-", "decided", "kept", "plain", "analysis", "looktwice-copy", "historyToken"] {
            #expect(try folder.files(holding: trace) == [], "\(trace)")
        }
        #expect(try StoreContents(store) == Self.nothing.get())
        // The same object goes on, and what it saves is there after a relaunch.
        try store.save(rows: Sample.rows)
        #expect(try open(folder.copy()).rows.count == Sample.rows.count)
    }

    /// Until the old library is off the disk, a call may neither answer from it nor write next to it.
    @Test func eraseThatFailsIsFinishedByTheNextCall() throws {
        let store = try SwiftDataStore(file: folder.store)
        func setMode(_ mode: Int) throws {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.url.path)
        }
        try setMode(0o500)
        #expect(throws: (any Error).self) { try store.erase() }
        #expect(throws: (any Error).self) { try store.decisions() }
        #expect(throws: (any Error).self) { try store.save(rows: Sample.rows) }
        try setMode(0o700)
        #expect(try store.decisions().isEmpty)
        #expect(try folder.files(holding: "decided") == [])
        #expect(try open(folder) == Self.nothing.get())
    }

    /// The engine erases again after a relaunch, so all that matters is that it has a store to erase.
    @Test(arguments: [["-wal"], ["-wal", "-shm"], ["-wal", "-shm", ""], ["-shm"], [""], ["", "-shm"]])
    func eraseCutShortLeavesAStoreThatOpens(deleted: [String]) throws {
        for suffix in deleted { try FileManager.default.removeItem(atPath: folder.store.path + suffix) }
        try open(folder)
    }

    // MARK: Damage

    enum Damage: CaseIterable { case empty, text, noise, firstHalf, noHeader, folder }

    @Test(arguments: Damage.allCases)
    func fileThatIsNoStoreIsReplaced(damage: Damage) throws {
        try gatherInOneFile()
        let bytes = try Data(contentsOf: folder.store)
        try FileManager.default.removeItem(at: folder.store)
        switch damage {
        case .empty: try Data().write(to: folder.store)
        case .text: try Data("This is no store.".utf8).write(to: folder.store)
        case .noise: try noise(100_000).write(to: folder.store)
        case .firstHalf: try bytes.prefix(bytes.count / 2).write(to: folder.store)
        case .noHeader: try (Data(count: 100) + bytes.dropFirst(100)).write(to: folder.store)
        case .folder: try FileManager.default.createDirectory(at: folder.store, withIntermediateDirectories: false)
        }
        #expect(try open(folder) == Self.nothing.get())
    }

    /// Whatever is damaged, the app goes on with a store that works. It may have lost records, and it made none up.
    @Test(arguments: [0, 100, 2048, 4000]) func damageToAnyPageLosesRecordsAndNothingElse(from start: Int) throws {
        // Enough for records that fill several pages, and for an index of more than one.
        let rows = (0..<200).map { AssetRow(.photo(ItemID("row \($0)")), size: ItemSize(bytes: 1, source: .exact)) }
        try SwiftDataStore(file: folder.store).save(rows: rows)
        var state = Sample.appState
        state.months[YearMonth(year: 2024, month: 3)] = MonthProgress(reviewed: rows.map(\.id))
        try SwiftDataStore(file: folder.store).save(appState: state)
        try gatherInOneFile()
        let bytes = try Data(contentsOf: folder.store)
        let healthy = try folder.copy().storeContents()
        var harmed = 0
        for page in stride(from: 0, to: bytes.count, by: 4096) {
            let damaged = try folder.copy()
            var changed = bytes
            changed.replaceSubrange(page + start..<page + 4096, with: noise(4096 - start))
            try changed.write(to: damaged.store)
            let contents = try open(damaged)
            #expect(Set(contents.rows).isSubset(of: healthy.rows))
            #expect(Set(contents.distances).isSubset(of: healthy.distances))
            #expect(Set(contents.groups).isSubset(of: healthy.groups))
            #expect(Set(contents.decisions).isSubset(of: healthy.decisions))
            var state = healthy.appState
            if contents.rows != healthy.rows { state?.historyToken = nil }
            #expect(contents.appState == nil || contents.appState == state)
            if contents != healthy { harmed += 1 }
        }
        #expect(harmed > 20)
    }

    /// A power cut can take back the latest calls, but each of them only as a whole.
    @Test func logCutAnywhereEndsAtAWholeCall() throws {
        try gatherInOneFile()
        let store = try SwiftDataStore(file: folder.store)
        let more = (0..<30).map { AssetRow(.photo(ItemID("row \($0)")), size: ItemSize(bytes: 1, source: .exact)) }
        let calls: [() throws -> Void] = [
            { try store.save(rows: more) }, { try store.remove(rows: Set(more[..<15].map(\.id))) },
            { try store.remove(distances: Set(Sample.distances.map(\.pair))) },
            { try store.save(distances: Sample.distances) }, { try store.save(decisions: []) },
            { try store.remove(decisions: Set(Sample.decisions.map(\.item))) },
            { try store.save(appState: AppState()) },
        ]
        var states = [try StoreContents(store)]
        for call in calls {
            try call()
            states.append(try StoreContents(store))
        }
        let files = try folder.copy()
        let log = try Data(contentsOf: files.log)
        #expect(try files.copy().storeContents() == states.last)
        var reached: Set<Int> = []
        // The log is a row of pages, each with a header of 24 bytes. This cuts it once inside every one of them.
        for length in Array(stride(from: 0, to: log.count, by: 4096 + 24)) + [log.count] {
            let cut = try files.copy()
            try log.prefix(length).write(to: cut.log)
            let state = states.firstIndex(of: try cut.storeContents())
            reached.insert(try #require(state, "cut after \(length) of \(log.count) bytes"))
        }
        // Every call but the empty one, and the one that puts the same distances back, leaves a state of its own.
        #expect(reached == [0, 1, 2, 3, 6, 7])
    }

    // MARK: Another version

    enum LaterSchema: VersionedSchema {
        static let versionIdentifier = Schema.Version(2, 0, 0)
        static var models: [any PersistentModel.Type] { [StoredRecord.self] }

        @Model final class StoredRecord {
            @Attribute(.unique) var name: String
            var bytes: Data
            var writtenAt: Date

            init(name: String, bytes: Data, writtenAt: Date) {
                self.name = name
                self.bytes = bytes
                self.writtenAt = writtenAt
            }
        }
    }

    @Test func storeOfALaterVersionIsReplaced() throws {
        try SwiftDataStore(file: folder.store).erase()
        for suffix in ["", "-wal", "-shm"] { try FileManager.default.removeItem(atPath: folder.store.path + suffix) }
        do {
            let schema = Schema(versionedSchema: LaterSchema.self)
            let context = ModelContext(
                try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.store)))
            context.insert(LaterSchema.StoredRecord(name: "row/a", bytes: Data("{}".utf8), writtenAt: Date()))
            try context.save()
        }
        #expect(try open(folder) == Self.nothing.get())
    }

    // MARK: Unreadable records

    private static let keys = [
        "row/plain", "distances/a", "group/\(Sample.groups[0].id.rawValue)", "decision/decided 3", "state",
    ]

    @Test(arguments: keys) func recordThatCannotBeReadIsDroppedAlone(key: String) throws {
        let before = try folder.storeContents()
        try sql("UPDATE ZSTOREDRECORD SET ZJSON = CAST('{\"id\":7}' AS BLOB) WHERE ZKEY = '\(key)'", in: folder.store)
        let after = try folder.storeContents()
        #expect(after.rows == before.rows.filter { key != "row/\($0.id)" })
        #expect(after.distances == before.distances.filter { key != "distances/\($0.pair.first)" })
        #expect(after.groups == before.groups.filter { key != "group/\($0.id.rawValue)" })
        #expect(after.decisions == before.decisions.filter { key != "decision/\($0.item)" })
        #expect(after != before)
        // It is off the disk too, because nobody would ever ask for it to be removed.
        #expect(try sql("SELECT ZKEY FROM ZSTOREDRECORD WHERE ZKEY = '\(key)'", in: folder.store).isEmpty)

        // The index looks only at what changed since the history token, so without it the missing row is found again.
        var state: AppState? = Sample.appState
        if key.hasPrefix("row/") { state?.historyToken = nil }
        if key == "state" { state = nil }
        #expect(after.appState == state)
        #expect(try open(folder) == after)
    }

    // MARK: A full disk

    #if os(macOS)
    // In processes of their own, because the limit that makes the writes fail holds for all of it.

    @Test func callThatFailsChangesNothing() async {
        await #expect(processExitsWith: .success) {
            let folder = try TemporaryFolder()
            let store = try SwiftDataStore(file: folder.store)
            try Sample.fill(store)
            let before = try StoreContents(store)
            let row = AssetRow(.photo("new"), size: ItemSize(bytes: 1, source: .exact))
            // Every write goes to the end of the log first, so none succeeds once the log cannot grow.
            limitFiles(to: try Data(contentsOf: folder.log).count)
            let calls: [() throws -> Void] = [
                { try store.save(rows: [row]) }, { try store.remove(rows: Set(Sample.rows.map(\.id))) },
                { try store.save(distances: [PairDistance(pair: ItemPair("a", "z"), distance: 1, revision: 1)]) },
                { try store.remove(distances: Set(Sample.distances.map(\.pair))) },
                { try store.save(groups: [.of("x", "y")]) }, { try store.remove(groups: Set(Sample.groups.map(\.id))) },
                { try store.save(decisions: [Sample.decisions[0]]) },
                { try store.remove(decisions: Set(Sample.decisions.map(\.item))) },
                { try store.save(appState: AppState()) },
            ]
            for (number, call) in calls.enumerated() {
                #expect(throws: (any Error).self, "call \(number)") { try call() }
                #expect(try StoreContents(store) == before, "after call \(number)")
            }
            // A launch in this state still finds everything.
            #expect(try folder.storeContents() == before)
            limitFiles(to: nil)
            // Nothing of a failed call turns up later either.
            #expect(try folder.copy().storeContents() == before)
            try store.save(rows: [row])
            #expect(try folder.copy().storeContents().rows.count == before.rows.count + 1)
        }
    }

    /// People open a photo cleaner when their disk is full.
    @Test(arguments: [true, false]) func healthyStoreStaysWhenItCannotBeOpenedForLackOfRoom(withLog: Bool) async {
        await #expect(processExitsWith: .success) { [withLog] in
            let folder = try TemporaryFolder()
            try Sample.fill(SwiftDataStore(file: folder.store))
            let filled = try folder.storeContents()
            if !withLog {
                try sql("PRAGMA wal_checkpoint(TRUNCATE)", in: folder.store)
                for suffix in ["-wal", "-shm"] {
                    try FileManager.default.removeItem(atPath: folder.store.path + suffix)
                }
            }
            // A copy of the files: the store that was just let go of may still have its own open, and then another one
            // opens without writing anything.
            let copy = try folder.copy()
            limitFiles(to: 0)
            #expect(throws: (any Error).self) { try SwiftDataStore(file: copy.store) }
            limitFiles(to: nil)
            #expect(try copy.storeContents() == filled)
        }
    }
    #endif

    // MARK: Helpers

    /// Moves what is in the log of recent writes into the file itself.
    private func gatherInOneFile() throws {
        try sql("PRAGMA wal_checkpoint(TRUNCATE)", in: folder.store)
        #expect(try Data(contentsOf: folder.log).isEmpty)
    }

    private func noise(_ count: Int) -> Data {
        var random = SeededGenerator(seed: 3)
        return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &random) })
    }
}

extension TemporaryFolder {
    fileprivate var log: URL { url.appending(component: "test.store-wal") }
}
