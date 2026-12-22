import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import LookTwiceStore
import Testing

@Suite struct SwiftDataStoreTests {
    private let folder: TemporaryFolder
    private let store: SwiftDataStore

    init() throws {
        folder = try TemporaryFolder()
        store = try SwiftDataStore(file: folder.store)
    }

    @Test func newStoreIsEmpty() throws {
        #expect(try StoreContents(store) == StoreContents(MemoryStore()))
    }

    @Test func recordsOfEveryShapeAreOnDiskWhenTheCallReturns() throws {
        let expected = MemoryStore()
        let calls: [(any Store) throws -> Void] = [
            { try $0.save(rows: Sample.rows) }, { try $0.save(distances: Sample.distances) },
            { try $0.save(groups: Sample.groups) }, { try $0.save(decisions: Sample.decisions) },
            { try $0.save(appState: Sample.appState) }, { try $0.remove(rows: [Sample.rows[1].id]) },
            { try $0.remove(distances: [ItemPair("a", "c")]) }, { try $0.remove(groups: [Sample.groups[0].id]) },
            { try $0.remove(decisions: [Sample.decisions[1].item]) }, { try $0.erase() },
        ]
        for (number, call) in calls.enumerated() {
            try call(store)
            try call(expected)
            #expect(try folder.copy().storeContents() == StoreContents(expected), "after call \(number)")
        }
    }

    @Test func savingAgainReplacesTheRecordAndTheLastOneInACallCounts() throws {
        var row = Sample.rows[0]
        try store.save(rows: [row])
        row.faceCount = 1
        var last = row
        last.faceCount = 2
        try store.save(rows: [row, last])
        #expect(try store.rows() == [last])

        // A pair has one distance, whatever revision it comes from.
        let pair = ItemPair("a", "b")
        try store.save(distances: [PairDistance(pair: pair, distance: 1, revision: 1)])
        let distances = [2, 3].map { PairDistance(pair: pair, distance: Double($0), revision: $0) }
        try store.save(distances: distances)
        #expect(try store.distances() == [distances[1]])
    }

    @Test func savingNothingAndRemovingWhatIsNotThereAreFine() throws {
        try Sample.fill(store)
        let before = try StoreContents(store)
        try store.save(rows: [])
        try store.save(distances: [])
        try store.save(groups: [])
        try store.save(decisions: [])
        try store.remove(rows: ["nobody"])
        try store.remove(rows: [])
        try store.remove(distances: [ItemPair("a", "nobody"), ItemPair("nobody", "no one")])
        try store.remove(groups: [PhotoGroup.ID(members: ["nobody"])])
        try store.remove(decisions: ["nobody"])
        #expect(try StoreContents(store) == before)
    }

    /// What is left would still name a photo that the app can no longer fetch.
    @Test func noRecordIsLeftOnceEverythingWasRemoved() throws {
        try Sample.fill(store)
        try store.remove(rows: Set(Sample.rows.map(\.id)))
        try store.remove(distances: Set(Sample.distances.map(\.pair)))
        try store.remove(groups: Set(Sample.groups.map(\.id)))
        try store.remove(decisions: Set(Sample.decisions.map(\.item)))
        #expect(try sql("SELECT ZKEY FROM ZSTOREDRECORD", in: folder.store) == ["state"])
    }

    /// One duration that is not a number would otherwise keep its whole batch from being saved.
    @Test func numbersThatAreNotFiniteAreKept() throws {
        for duration in [Double.infinity, -.infinity] {
            var row = Sample.rows[0]
            row.duration = duration
            try store.save(rows: [row])
            #expect(try store.rows() == [row])
        }
        try store.save(distances: [PairDistance(pair: ItemPair("a", "b"), distance: .nan, revision: 1)])
        #expect(try store.distances().map(\.distance.isNaN) == [true])
    }

    @Test func agreesWithTheStoreInMemoryInAnyOrderOfCalls() throws {
        var random = SeededGenerator(seed: 5)
        let memory = MemoryStore()
        let ids = (0..<10).map { ItemID("\($0)") }
        for step in 0..<400 {
            func some<Element>(_ all: [Element]) -> [Element] { all.filter { _ in Bool.random(using: &random) } }
            func number(_ limit: Int) -> Int { Int.random(in: 0..<limit, using: &random) }
            func pairs() -> [ItemPair] {
                (0..<number(12)).map { _ in ids.shuffled(using: &random) }.map { ItemPair($0[0], $0[1]) }
            }
            func group() -> PhotoGroup {
                let ranking = Array(ids.shuffled(using: &random).prefix(2 + number(3)))
                return PhotoGroup(kind: .lookAlike(.standard), members: ranking.sorted(), ranking: ranking, lostOn: [:])
            }
            let call: (any Store) throws -> Void
            switch number(11) {
            case 0:
                let size = ItemSize(bytes: Int64(step), source: .exact)
                let rows = some(ids).map { AssetRow(.photo($0), size: size) }
                call = { try $0.save(rows: rows) }
            case 1:
                let gone = Set(some(ids))
                call = { try $0.remove(rows: gone) }
            case 2, 3:
                let distances = pairs().map { PairDistance(pair: $0, distance: Double(step), revision: number(2)) }
                call = { try $0.save(distances: distances) }
            case 4:
                let gone = Set(pairs())
                call = { try $0.remove(distances: gone) }
            case 5:
                let groups = [group(), group()]
                call = { try $0.save(groups: groups) }
            case 6:
                let gone = Set(some(try memory.groups()).map(\.id))
                call = { try $0.remove(groups: gone) }
            case 7:
                let time = Date(timeIntervalSinceReferenceDate: Double(step))
                let decisions = some(ids).map {
                    Decision(item: $0, state: ItemState(modifiedAt: time), source: .months, decidedAt: time)
                }
                call = { try $0.save(decisions: decisions) }
            case 8:
                let gone = Set(some(ids))
                call = { try $0.remove(decisions: gone) }
            case 9:
                var state = AppState()
                state.months[YearMonth(year: 2024, month: 1)] = MonthProgress(reviewed: Set(some(ids)))
                call = { try $0.save(appState: state) }
            default:
                guard number(5) == 0 else { continue }
                call = { try $0.erase() }
            }
            try call(store)
            try call(memory)
            try #require(try StoreContents(store) == StoreContents(memory), "after step \(step)")
            if step.isMultiple(of: 10) {
                try #require(try folder.copy().storeContents() == StoreContents(memory), "after step \(step)")
            }
        }
    }

    // MARK: Several actors at once

    @Test func callsMadeAtTheSameTimeLoseNothing() async throws {
        let rows = (0..<400).map { AssetRow(.photo(ItemID("row \($0)")), size: ItemSize(bytes: 1, source: .exact)) }
        let distances = (0..<400).map { PairDistance(pair: ItemPair("a", ItemID("\($0)")), distance: 1, revision: 1) }
        let decisions = (0..<400).map {
            Decision(item: ItemID("\($0)"), state: ItemState(modifiedAt: nil), source: .months, decidedAt: Date())
        }
        try await withThrowingTaskGroup(of: Void.self) { [store] tasks in
            for start in stride(from: 0, to: 400, by: 20) {
                tasks.addTask { try store.save(rows: Array(rows[start..<start + 20])) }
                // All of them go into the record of one photo.
                tasks.addTask { try store.save(distances: Array(distances[start..<start + 20])) }
                tasks.addTask {
                    for decision in decisions[start..<start + 20] { try store.save(decisions: [decision]) }
                }
                tasks.addTask { _ = try StoreContents(store) }
            }
            try await tasks.waitForAll()
        }
        let contents = try StoreContents(store)
        #expect(contents.rows == rows.sorted { $0.id < $1.id })
        #expect(Set(contents.distances) == Set(distances) && contents.distances.count == 400)
        #expect(contents.decisions == decisions.sorted { $0.item < $1.item })
    }

    @Test func eraseAmongOtherCallsLeavesAStoreThatWorks() async throws {
        try await withThrowingTaskGroup(of: Void.self) { [store] tasks in
            for _ in 0..<10 {
                tasks.addTask { try Sample.fill(store) }
                tasks.addTask { _ = try StoreContents(store) }
                tasks.addTask { try store.erase() }
                tasks.addTask { try store.remove(rows: Set(Sample.rows.map(\.id))) }
            }
            try await tasks.waitForAll()
        }
        try store.erase()
        #expect(try StoreContents(store) == StoreContents(MemoryStore()))
        try store.save(rows: Sample.rows)
        #expect(try folder.copy().storeContents().rows.count == Sample.rows.count)
    }
}
