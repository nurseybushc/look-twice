import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Copy rule 3: nothing a job saved is removed automatically. A copy from a failed or interrupted job stays in
/// the library, and the user keeps it or queues it like any other item.
@Suite struct C3NothingRemoved {
    let bench = QueueBench()

    enum Trouble: CaseIterable {
        /// It failed the library check.
        case failed
        /// The app was killed after the save, and then the check failed or passed.
        case interrupted, interruptedAndTrimmed
        /// Its original was deleted before the check could run.
        case original
    }

    @Test(arguments: Trouble.allCases)
    func aSavedCopyStaysAndIsTheUsersToQueue(trouble: Trouble) async throws {
        bench.library.add(.video("video"), content: .file)
        bench.library.onSave(
            SaveBehavior(
                stop: trouble == .failed ? nil : .afterCommit,
                alter: { if trouble == .failed { $0.content = Data("damaged".utf8) } }))
        let (_, maker, _) = try await bench.launchWithCopies()
        let job = Task { _ = try? await maker.make(.video1080, of: "video") }
        if trouble == .failed { await job.value }
        try #require(await eventually { bench.library.keeps("copy-1") })
        switch trouble {
        case .failed, .interrupted: break
        case .interruptedAndTrimmed: bench.library.replaceContent(Data("trimmed".utf8), of: "copy-1")
        case .original: bench.library.remove(["video"])
        }

        let (queue, settler, _) = try await bench.launchWithCopies()
        _ = await settler.settle()
        await queue.validate()
        await settler.rereadTouchedCopies()
        #expect(bench.library.keeps("copy-1"))
        #expect(bench.library.requests.isEmpty)
        #expect(queue.updates.value.decisions.isEmpty)
        try await queue.delete("copy-1", from: .copies)
        await queue.send("copy-1")
        #expect(bench.library.requests == [["copy-1"]])
    }

    // MARK: Switched off

    /// The copy lost its original's date, so it failed. The user never decided about it.
    @Test func withoutRuleC3AFailedCopyIsDeleted() async throws {
        func requests(_ rules: ContractRules) async throws -> [[ItemID]] {
            let bench = QueueBench()
            bench.library.add(.video("video"), content: .file)
            bench.library.onSave(SaveBehavior(alter: { $0.item.capturedAt = nil }))
            let (queue, maker, _) = try await bench.launchWithCopies(rules: rules)
            _ = try await maker.make(.video1080, of: "video")
            await queue.sendEverything()
            return bench.library.requests
        }
        #expect(try await requests(ContractRules()).isEmpty)
        #expect(try await requests(ContractRules(switchedOff: [.savedCopiesStay])) == [["copy-1"]])
    }
}
