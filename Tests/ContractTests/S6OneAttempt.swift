import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Safety rule 6: nothing is sent while an earlier attempt is unresolved, which it is from the moment it is
/// written to the journal, before the iOS prompt appears, until its outcome is recorded.
@Suite struct S6OneAttempt {
    let bench = QueueBench()

    @Test func theAttemptIsOnDiskBeforePhotosIsAsked() async throws {
        let queue = try await bench.launch(group: ["keeper", "other", "third"])
        try await queue.queueOthers(in: PhotoGroup.of("keeper", "other", "third").id)
        bench.library.onPrompt { [bench] _ in
            #expect(bench.attempts.names("other") && bench.attempts.names("third") && bench.attempts.names("keeper"))
            #expect(queue.updates.value.unresolved?.items == ["other", "third"])
            return .delete
        }
        #expect(await queue.send("other", "third")?.summary?.removed == 2)
        #expect(queue.updates.value.unresolved == nil)
    }

    @Test func whatCannotBeWrittenDownIsNotSent() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        bench.attempts.fail()
        #expect(await queue.send("a")?.refusal == .journalFailed)
        #expect(bench.library.requests.isEmpty)
        // The photo is back in the queue and nothing is locked.
        #expect(queue.updates.value.unresolved == nil)
        #expect(queue.updates.value.locks == .open)
        #expect(queue["a"] != nil && queue["a"]?.stale == nil)
        bench.attempts.fail(false)
        #expect(await queue.send("a")?.summary?.removed == 1)
        #expect(bench.library.requests == [["a"]])
    }

    /// The final review still opens, so the user can go on choosing.
    @Test func confirmIsRefusedWhileTheFirstPromptIsUp() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        let prompt = HeldPrompt(bench.library)
        async let first = queue.send("a")
        try await prompt.appears()
        let opening = await queue.openReview(of: ["a", "b"])
        #expect(opening.held == ["a": .locked([.unresolvedAttempt])])
        let list = try #require(opening.list)
        #expect(list.items == ["b"])
        #expect(await queue.confirm(list.id).refusal == .attemptUnresolved)
        #expect(bench.library.requests == [["a"]])

        prompt.answer(.delete)
        #expect(await first?.summary?.removed == 1)
        // That Confirm sent nothing, so its list is not used up.
        bench.library.onPrompt { _ in .delete }
        #expect(await queue.confirm(list.id).summary?.removed == 1)
        #expect(bench.library.requests == [["a"], ["b"]])
    }

    @Test func nothingInTheRequestCanBeKept() async throws {
        let queue = try await bench.launch(group: ["keeper", "other", "third"])
        let group = PhotoGroup.of("keeper", "other", "third").id
        try await queue.queueOthers(in: group)
        let prompt = HeldPrompt(bench.library)
        async let answer = queue.send("other")
        try await prompt.appears()
        let unresolved = DecisionRefusal.locked([.unresolvedAttempt])
        await #expect(throws: unresolved) { try await queue.keep("other") }
        await #expect(throws: unresolved) { try await queue.makeKeeper("other", in: group) }
        await #expect(throws: unresolved) { try await queue.keepAll(in: group) }
        #expect(queue["other"] != nil && queue["third"] != nil)
        // The others can be.
        try await queue.keep("third")
        #expect(queue["third"] == nil)

        prompt.answer(.dontAllow)
        #expect(await answer?.summary?.outcome == .refused)
        try await queue.keep("other")
        #expect(queue["other"] == nil)
    }

    /// The app was closed under the prompt. Until the attempt is settled, the new launch sends nothing.
    @Test func anUnansweredAttemptHoldsOverARelaunch() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        try await queue.sendAndDie("a", removing: false, bench.library)

        let relaunched = try await bench.launch()
        #expect(relaunched.updates.value.locks.unresolved == ["a"])
        #expect(await relaunched.openReview(of: ["a"]).held == ["a": .locked([.unresolvedAttempt])])
        #expect(await relaunched.send("b")?.refusal == .attemptUnresolved)
        #expect(bench.library.requests == [["a"]])

        #expect(await relaunched.reconcile(as: .unanswered)?.present == 1)
        await relaunched.send("a", "b")
        #expect(bench.library.requests == [["a"], ["a", "b"]])
    }

    /// The disk is full when the first answer comes, so the journal goes on showing that request as open. The next
    /// one waits until its outcome is written down.
    @Test func theNextRequestWaitsForTheOutcomeOfTheLastOne() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        bench.library.onPrompt { [bench] _ in
            bench.attempts.fail()
            return .delete
        }
        #expect(await queue.send("a")?.summary?.removed == 1)
        #expect(queue.updates.value.isUnsaved)
        #expect(await queue.send("b")?.refusal == .journalFailed)
        #expect(bench.library.requests == [["a"]])

        bench.attempts.fail(false)
        bench.library.onPrompt { [bench] _ in
            #expect(bench.attempts.names("b") && !bench.attempts.names("a"))
            return .delete
        }
        #expect(await queue.send("b")?.summary?.removed == 1)
        #expect(!queue.updates.value.isUnsaved)
    }

    /// There is room again. Whatever the user does next writes the outcome down, so no launch finds the request open.
    @Test func anOutcomeIsWrittenDownOnceThereIsRoom() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        try await queue.delete("a", from: .months)
        bench.library.onPrompt { [bench] _ in
            bench.attempts.fail()
            return .delete
        }
        await queue.send("a")
        bench.attempts.fail(false)
        try await queue.delete("b", from: .months)
        #expect(!queue.updates.value.isUnsaved && !bench.attempts.names("a"))
        #expect(try await bench.launch().updates.value.unresolved == nil)
    }

    /// There is room for the next request, and none for what came of the last one, which takes more.
    @Test func aRequestIsNotWrittenDownBeforeTheLastOutcome() async throws {
        struct OnlyRequests: JournalStorage {
            let storage: MemoryJournal
            func read() throws -> [Data] { try storage.read() }
            func append(_ entry: Data) throws {
                guard entry.text.hasPrefix(#"{"opened"#) else { throw CocoaError(.fileWriteOutOfSpace) }
                try storage.append(entry)
            }
            func replace(with entries: [Data]) throws { throw CocoaError(.fileWriteOutOfSpace) }
        }
        let bench = EngineBench()
        for item in [.photo("a"), .photo("b", at: 100)] as [LibraryItem] { bench.library.add(item) }
        var parts = bench.parts()
        parts.attemptJournal = OnlyRequests(storage: bench.attempts)
        let engine = try await bench.launch(parts)
        for id in ["a", "b"] as [ItemID] { try await engine.queue.delete(id, from: .months) }
        #expect(await engine.queue.send("a")?.summary?.removed == 1)
        #expect(await engine.queue.send("b")?.refusal == .journalFailed)
        #expect(bench.library.requests == [["a"]])
    }

    /// A damaged entry, or one from a later version of the app. It may have been a request, so it counts as one, and
    /// so does the request before it that was never closed.
    @Test(arguments: [true, false])
    func anEntryNobodyCanReadCountsAsARequest(followsARequest: Bool) async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        if followsARequest { try await queue.sendAndDie("a", removing: false, bench.library) }
        let requests = bench.library.requests
        try bench.attempts.append(Data(#"{"something":"else"}"#.utf8))

        let relaunched = try await bench.launch()
        #expect(relaunched.updates.value.locks.unresolved == (followsARequest ? ["a"] : []))
        #expect(await relaunched.send("b")?.refusal == .attemptUnresolved)
        #expect(bench.library.requests == requests)
        #expect(await relaunched.reconcile(as: .unanswered)?.count == (followsARequest ? 1 : 0))
        #expect(await relaunched.send("b")?.summary?.removed == 1)
    }

    // MARK: Switched off

    /// Nobody knows yet whether `other` was deleted, and the app asks for the photo that was kept instead.
    @Test func withoutRuleS6TheKeptPhotoFollowsBeforeTheFirstAnswer() async throws {
        func requests(_ rules: ContractRules) async throws -> [[ItemID]] {
            let bench = QueueBench()
            let queue = try await bench.launch(group: ["keeper", "other", "third"], rules: rules)
            try await queue.queueOthers(in: PhotoGroup.of("keeper", "other", "third").id)
            try await queue.keep("third")
            bench.library.onPrompt { items in
                guard items == ["other"] else { return .delete }
                _ = try? await queue.delete("keeper", from: .months)
                await queue.send("keeper")
                return .delete
            }
            await queue.send("other")
            return bench.library.requests
        }
        #expect(try await requests(ContractRules()) == [["other"]])
        #expect(try await requests(ContractRules(switchedOff: [.oneAttemptAtATime])) == [["other"], ["keeper"]])
    }
}
