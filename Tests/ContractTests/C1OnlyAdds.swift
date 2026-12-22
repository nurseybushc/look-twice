import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Copy rule 1: a copy job only adds. It never deletes, replaces or edits a library item, and never queues one.
///
/// `CopyInterruptions` holds the same against a job that is interrupted anywhere.
@Suite struct C1OnlyAdds {
    enum Ending: CaseIterable {
        case passed, failedOnTheFile, failedInTheRequest, failedInTheLibrary

        var saves: Bool { self == .passed || self == .failedInTheLibrary }

        func arrange(_ bench: QueueBench) {
            switch self {
            case .passed: break
            case .failedOnTheFile: bench.exporter.onWrite { $0.error = .failed("No codec.") }
            case .failedInTheRequest: bench.library.onSave(SaveBehavior(error: "Photos is busy."))
            case .failedInTheLibrary: bench.library.onSave(SaveBehavior(alter: { $0.item.capturedAt = nil }))
            }
        }
    }

    @Test(arguments: Ending.allCases, [CopyKind.video1080, .videoOwnSize, .still])
    func aJobAddsOneItemOrNone(ending: Ending, kind: CopyKind) async throws {
        let bench = QueueBench()
        bench.library.add(kind.isVideo ? .video("original") : .live("original"), content: .file)
        for id in ["queued", "bystander"] as [ItemID] { bench.library.add(.photo(id, at: 1)) }
        let (queue, maker, _) = try await bench.launchWithCopies()
        try await queue.delete("queued", from: .months)
        let decisions = queue.updates.value.decisions, before = bench.library.entries

        ending.arrange(bench)
        let record = try await maker.make(kind, of: "original")
        #expect(record.pairedCopy == (ending.saves ? "copy-1" : nil))
        let after = bench.library.entries
        #expect(Set(after.keys).subtracting(before.keys) == (ending.saves ? ["copy-1"] : []))
        for (id, entry) in before {
            #expect(after[id]?.item == entry.item)
            #expect(after[id]?.content == entry.content)
        }
        #expect(bench.library.requests.isEmpty)
        #expect(queue.updates.value.decisions == decisions)
    }

    // MARK: Switched off

    /// The user made a smaller copy, never queued its original, and sends what is in the queue.
    @Test func withoutRuleC1AJobGetsItsOriginalDeleted() async throws {
        func requests(_ rules: ContractRules) async throws -> [[ItemID]] {
            let bench = QueueBench()
            let (queue, _, _) = try await bench.launchWithCopy(rules: rules)
            await queue.sendEverything()
            return bench.library.requests
        }
        #expect(try await requests(ContractRules()).isEmpty)
        #expect(try await requests(ContractRules(switchedOff: [.copyOnlyAdds])) == [["video"]])
    }
}
