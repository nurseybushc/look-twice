import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Copy rule 2: every copy is journaled before it exists. The new item's identifier is on disk before the save
/// commits, and if it cannot be written the request is given no file to save.
@Suite struct C2JournaledFirst {
    let bench = QueueBench()

    /// The kill comes inside the request: the identifier is there, and the item is not yet.
    @Test func theIdentifierIsOnDiskBeforeTheItemIsThere() async throws {
        bench.library.add(.video("video"), content: .file)
        let (_, maker, _) = try await bench.launchWithCopies()
        bench.library.onSave(SaveBehavior(stop: .beforeCommit))
        Task { _ = try? await maker.make(.video1080, of: "video") }
        try #require(await eventually { bench.copyStorage.names("copy-1") })
        #expect(!bench.library.keeps("copy-1"))
    }

    @Test func aWriteThatFailsInsideTheRequestSavesNothing() async throws {
        let bench = EngineBench(), outside = Outside(bench)
        bench.library.add(.video("video"), content: .file)
        let engine = try await outside.launch()
        // From the start of the request on, nothing can be written.
        outside.before(.named("save")) { bench.copyStorage.fail() }
        let record = try await engine.copies.make(.video1080, of: "video")
        #expect(record.end == .failed([.journalWriteFailed]))
        #expect(bench.library.entries.keys.sorted() == ["video"])
    }

    /// No job without its first entry either: its original would be unlocked after a relaunch.
    @Test func aJobThatCannotBeWrittenDownDoesNotStart() async throws {
        bench.library.add(.video("video"), content: .file)
        let (queue, maker, journal) = try await bench.launchWithCopies()
        bench.copyStorage.fail()
        await #expect(throws: CopyRefusal.journalFailed) { try await maker.make(.video1080, of: "video") }
        #expect(journal.records.isEmpty)
        #expect(queue.updates.value.locks == .open)
        #expect(bench.library.entries.count == 1)
    }

    // MARK: Switched off

    /// The disk is full when the copy is saved.
    @Test func withoutRuleC2ACopyIsSavedThatNoJournalKnows() async throws {
        func unknownCopies(_ rules: ContractRules) async throws -> [ItemID] {
            let bench = EngineBench(), outside = Outside(bench)
            bench.library.add(.video("video"), content: .file)
            let engine = try await outside.launch(rules: rules)
            outside.before(.named("save")) { bench.copyStorage.fail() }
            _ = try await engine.copies.make(.video1080, of: "video")
            return bench.library.identifiers().filter { $0 != "video" && !bench.copyStorage.names($0) }
        }
        #expect(try await unknownCopies(ContractRules()).isEmpty)
        #expect(try await unknownCopies(ContractRules(switchedOff: [.journaledBeforeSaved])) == ["copy-1"])
    }
}
