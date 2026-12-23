import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// Safety rule 3: a snapshot is used once. After one send attempt it can never be sent again.
@Suite struct S3UsedOnce {
    let bench = QueueBench()

    @Test(arguments: [PromptChoice.delete, .dontAllow, .fail(.error(about: []))])
    func aListIsSpentWhateverPhotosAnswers(choice: PromptChoice) async throws {
        bench.library.onPrompt { _ in choice }
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        #expect(await queue.confirm(list.id).summary != nil)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests == [["a"]])
    }

    /// The second Confirm comes while the prompt of the first is up.
    @Test func aListInFlightCannotBeConfirmedAgain() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        bench.library.onPrompt { _ in
            #expect(await queue.confirm(list.id).refusal == .noOpenReview)
            return .dontAllow
        }
        #expect(await queue.confirm(list.id).summary?.outcome == .refused)
        #expect(bench.library.requests == [["a"]])
    }

    @Test func ofTwoConfirmsAtOnceOneIsSent() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        let list = try await queue.review("a", "b")
        async let one = queue.confirm(list.id)
        async let two = queue.confirm(list.id)
        let answers = await [one, two]
        #expect(answers.count { $0.summary != nil } == 1)
        #expect(answers.count { $0.refusal == .noOpenReview } == 1)
        #expect(bench.library.requests == [["a", "b"]])
    }

    /// A list whose attempt could not be written down was not sent, and it is spent all the same.
    @Test func aListIsSpentWhenTheJournalFails() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        bench.attempts.fail()
        #expect(await queue.confirm(list.id).refusal == .journalFailed)
        #expect(queue.updates.value.openReview == nil)
        bench.attempts.fail(false)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
    }

    // MARK: Switched off

    /// The user said Don't Allow, and the same Confirm asks iOS again without a new final review.
    @Test func withoutRuleS3ARefusedListIsSentAgain() async throws {
        func requests(_ rules: ContractRules) async throws -> [[ItemID]] {
            let bench = QueueBench()
            bench.library.onPrompt { _ in .dontAllow }
            let queue = try await bench.launch(photos: ["a"], rules: rules)
            try await queue.delete("a", from: .months)
            let list = try await queue.review("a")
            for _ in 1...2 { _ = await queue.confirm(list.id) }
            return bench.library.requests
        }
        #expect(try await requests(ContractRules()) == [["a"]])
        #expect(try await requests(ContractRules(switchedOff: [.snapshotUsedOnce])) == [["a"], ["a"]])
    }
}
