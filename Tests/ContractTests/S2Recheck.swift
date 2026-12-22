import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// Safety rule 2: a snapshot is rechecked immediately before sending, and one fault means that nothing is sent.
///
/// Here every notice is late, so only the recheck can find the change. What it finds about keepers is in
/// `S4KeeperStays`, about copies in `S7CopyStays`, and about protections and locks in `S5LocksAndProtections`.
@Suite struct S2Recheck {
    let bench = QueueBench()

    @Test(arguments: Change.allCases)
    func oneChangedPhotoCancelsTheWholeList(change: Change) async throws {
        bench.library.add(.photo("a"))
        change.prepare("a", in: bench.library)
        let queue = try await bench.launch(photos: ["a", "b"])
        // An edit to revert, or a mark to take off, protects the photo, so the user overrides that.
        try await queue.delete("a", from: .months, overriding: true)
        try await queue.delete("b", from: .months)
        let list = try await queue.review("b", "a")
        change.happen(to: "a", in: bench.library)

        let isGone = Change.outOfView.contains(change)
        #expect(await queue.confirm(list.id).refusal == .changed(isGone ? .photoUnavailable("a") : .photoChanged("a")))
        #expect(bench.library.requests.isEmpty)

        // Both are back in the queue: one stale or gone, the other as it was. The list is used up.
        #expect(isGone ? queue["a"] == nil : queue["a"]?.stale != nil)
        #expect(queue.updates.value.vanished == (isGone ? 1 : 0))
        #expect(queue["b"]?.stale == nil && queue["b"] != nil)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
        #expect(await queue.send("a", "b")?.summary?.removed == 1)
        #expect(bench.library.requests == [["b"]])
    }

    /// The recheck sees the library at the moment of Confirm, not what changed and changed back before it.
    @Test func aPhotoThatWasOutOfViewForAWhileIsSentOnceItIsBack() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        bench.library.setHidden(true, "a")
        bench.library.setHidden(false, "a")
        #expect(await queue.confirm(list.id).summary?.removed == 1)
    }

    /// Everything is as confirmed when iOS is asked, and the app never asks for a photo it could not see.
    @Test func whatIsSentWasSeenUnchangedAtThatMoment() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        let list = try await queue.review("a", "b")
        bench.library.onPrompt { [bench] items in
            #expect(items == list.items)
            #expect(items.map { bench.library.items([$0])[$0] } == list.entries.map(\.item))
            return .delete
        }
        #expect(await queue.confirm(list.id).summary?.removed == 2)
    }

    // MARK: Switched off

    @Test func withoutRuleS2AnEditedPhotoIsDeleted() async throws {
        func editIsLost(_ rules: ContractRules) async throws -> Bool {
            let bench = QueueBench()
            let queue = try await bench.launch(photos: ["a"], rules: rules)
            try await queue.delete("a", from: .months)
            let list = try await queue.review("a")
            bench.library.edit("a")
            _ = await queue.confirm(list.id)
            return !bench.library.keeps("a")
        }
        #expect(try await !editIsLost(ContractRules()))
        #expect(try await editIsLost(ContractRules(switchedOff: [.recheckBeforeSending])))
    }
}
