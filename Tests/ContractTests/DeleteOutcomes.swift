import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// How a request ends: with success, with Don't Allow, with an error, or with no answer at all. Only a success
/// answer establishes a removal, nothing is ever sent again on its own, and once an attempt is settled its journal
/// names none of its photos.
@Suite struct DeleteOutcomes {
    let bench = EngineBench()

    @Test(arguments: [PhotosAccess.full, .limited])
    func successReportsWhatIsGone(access: PhotosAccess) async throws {
        let engine = try await launch(access)
        let summary = try #require(await engine.queue.send("a", "b")?.summary)
        #expect(summary.outcome == .removed)
        #expect((summary.removed, summary.present, summary.notCheckable) == (2, 0, 0))
        #expect(engine.queue.updates.value.decisions.keys.sorted() == ["c"])
        #expect(engine.queue.updates.value.vanished == 0, "The user asked for it, so nothing left the queue unasked.")
        try await expectSettled(engine)
        #expect(bench.library.identifiers() == ["c"])
    }

    /// Photos reports the change before it answers the request.
    @Test func aNoticeThatComesBeforeTheAnswerCountsNothing() async throws {
        let engine = try await launch()
        bench.library.onPrompt { [bench] _ in
            bench.library.remove(["a", "b"])
            await engine.deliver(bench.library)
            return .delete
        }
        #expect(await engine.queue.send("a", "b")?.summary?.removed == 2)
        #expect(engine.queue.updates.value.vanished == 0)
    }

    /// Photos says it is done, and one of the photos is still there.
    @Test func successCountsOnlyWhatIsGone() async throws {
        struct Forgetful: PhotoDeleter {
            let library: FakeLibrary
            func delete(_ items: [ItemID]) async -> DeleteAnswer {
                library.remove([items[0]])
                return .success
            }
        }
        for id in ["a", "b"] as [ItemID] { bench.library.add(.photo(id)) }
        var parts = bench.parts()
        parts.deleter = Forgetful(library: bench.library)
        let engine = try await bench.launch(parts)
        for id in ["a", "b"] as [ItemID] { try await engine.queue.delete(id, from: .months) }
        let summary = try #require(await engine.queue.send("a", "b")?.summary)
        #expect((summary.removed, summary.present, summary.notCheckable) == (1, 1, 0))
        #expect(engine.queue.updates.value.decisions.keys.sorted() == ["b"])
    }

    /// The decisions come back as they were, and sending them again takes a new final review.
    @Test(
        arguments: [
            PromptChoice.dontAllow, .fail(.noAccess), .fail(.notDeletable(["b"])), .fail(.error(about: ["a"])),
        ], [PhotosAccess.full, .limited])
    func aRequestThatRemovedNothingLeavesTheDecisions(choice: PromptChoice, access: PhotosAccess) async throws {
        let engine = try await launch(access)
        let decisions = engine.queue.updates.value.decisions
        bench.library.onPrompt { _ in choice }
        let answer = await engine.queue.send("a", "b")
        let summary = try #require(answer?.summary)
        #expect((summary.removed, summary.present, summary.notCheckable) == (0, 2, 0))
        if case .fail(let failure) = choice {
            #expect(summary.outcome == .failed)
            #expect(answer == .answered(summary, failure: failure))
        } else {
            #expect(summary.outcome == .refused)
        }
        #expect(engine.queue.updates.value.decisions == decisions)
        try await expectSettled(engine)

        bench.library.onPrompt { _ in .delete }
        await engine.queue.send("a", "b")
        #expect(bench.library.requests == [["a", "b"], ["a", "b"]])
    }

    /// The app was closed under the prompt. The next launch tells how many it can still see, and calls nothing
    /// removed, whatever Photos did and at any access.
    @Test(arguments: [true, false], [PhotosAccess.full, .limited])
    func aRequestWithNoAnswerIsNeverCalledARemoval(isRemoved: Bool, access: PhotosAccess) async throws {
        let engine = try await launch(access)
        try await engine.queue.sendAndDie("a", "b", removing: isRemoved, bench.library)
        // While it waits, coming back to the app settles nothing.
        await engine.enterForeground()
        #expect(engine.queue.updates.value.unresolved != nil)

        let relaunched = try await bench.launch()
        let summary = try #require(relaunched.settled.first)
        #expect(summary.outcome == .unanswered)
        #expect((summary.removed, summary.present, summary.notCheckable) == (isRemoved ? (0, 0, 2) : (0, 2, 0)))
        #expect(relaunched.queue.updates.value.decisions.keys.sorted() == (isRemoved ? ["c"] : ["a", "b", "c"]))
        #expect(relaunched.queue.updates.value.stale.isEmpty)
        try await expectSettled(relaunched)

        // It is told once.
        let notice = try #require(relaunched.status.value.app.notices.first)
        await relaunched.dismiss(notice)
        _ = try await bench.launch()
        #expect(try bench.notices.isEmpty)
    }

    /// Photos had deleted one of the two before it ran into an error.
    @Test func anErrorHalfwayCallsNothingRemoved() async throws {
        let engine = try await launch()
        bench.library.onPrompt { [bench] _ in
            bench.library.remove(["a"])
            return .fail(.error(about: ["b"]))
        }
        let summary = try #require(await engine.queue.send("a", "b")?.summary)
        #expect((summary.removed, summary.present, summary.notCheckable) == (0, 1, 1))
        #expect(engine.queue.updates.value.decisions.keys.sorted() == ["b", "c"])
        try await expectSettled(engine)
    }

    /// Hidden or taken out of the selection under the prompt. It may be deleted for all the app knows.
    @Test(
        arguments: [PromptChoice.dontAllow, .fail(.error(about: [])), .noAnswer(removing: false)],
        [Change.hidden, .deselected])
    func aPhotoThatLeavesViewUnderThePromptIsNotCheckable(choice: PromptChoice, change: Change) async throws {
        var engine = try await launch(change == .deselected ? .limited : .full)
        var summary: AttemptSummary?
        if case .noAnswer = choice {
            try await engine.queue.sendAndDie("a", "b", removing: false, bench.library)
            change.happen(to: "a", in: bench.library)
            engine = try await bench.launch()
            summary = engine.settled.first
        } else {
            bench.library.onPrompt { [bench] _ in
                change.happen(to: "a", in: bench.library)
                return choice
            }
            summary = await engine.queue.send("a", "b")?.summary
        }
        #expect(summary?.removed == 0 && summary?.present == 1 && summary?.notCheckable == 1)
        #expect(engine.queue.updates.value.decisions.keys.sorted() == ["b", "c"])
        #expect(bench.library.keeps("a"))
        try await expectSettled(engine)
    }

    /// What changed under the prompt comes back as a decision that needs another look.
    @Test(arguments: [Change.edited, .favorited], [true, false])
    func aPhotoThatChangesUnderThePromptComesBackStale(change: Change, isSeen: Bool) async throws {
        let engine = try await launch()
        let prompt = HeldPrompt(bench.library)
        async let answer = engine.queue.send("a", "b")
        try await prompt.appears()
        change.happen(to: "a", in: bench.library)
        if isSeen { await engine.deliver(bench.library) }
        prompt.answer(.dontAllow)
        #expect(await answer?.summary?.present == 2)
        #expect(engine.queue["a"]?.stale != nil)
        if isSeen { #expect(engine.queue["a"]?.stale == (change == .edited ? .edited : .favorited)) }
        #expect(engine.queue["b"]?.stale == nil)
        bench.library.onPrompt { _ in .delete }
        await engine.queue.send("a", "b")
        #expect(bench.library.requests == [["a", "b"], ["b"]])
    }

    /// Access is cut under the prompt, which settles the attempt. The answer that comes later changes no count.
    @Test(arguments: [PhotosAccess.limited, .declined], [PromptChoice.delete, .dontAllow])
    func anAnswerThatComesAfterAccessWasCutChangesNoCount(access: PhotosAccess, choice: PromptChoice) async throws {
        let engine = try await launch()
        let prompt = HeldPrompt(bench.library)
        async let answer = engine.queue.send("a", "b")
        try await prompt.appears()
        bench.library.setSelected(false, "a")
        bench.library.setAccess(access)
        await engine.deliver(bench.library)
        let told = engine.status.value.app.notices
        let summary = try #require(engine.settled.first)
        #expect(summary.outcome == .accessReduced && summary.removed == 0)
        #expect(summary.notCheckable == (access == .limited ? 1 : 2))
        #expect(!bench.attempts.names("a") && !bench.attempts.names("b"))

        prompt.answer(choice)
        #expect(await answer == .settledEarlier)
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices == told)
        #expect(engine.queue["a"] == nil)
        #expect((engine.queue["b"] != nil) == (access == .limited && bench.library.keeps("b")))
        try await expectSettled(engine)
    }

    /// Access is cut under the prompt with both photos still in view, so the user hears that nothing was deleted. Then
    /// they choose Delete. That is told in place of the first notice, whether or not they have seen it, and still
    /// nothing is called removed.
    @Test(arguments: [true, false])
    func aRequestCarriedOutAfterItWasSettledIsToldAnew(isFirstSeen: Bool) async throws {
        let engine = try await launch()
        let prompt = HeldPrompt(bench.library)
        async let answer = engine.queue.send("a", "b")
        try await prompt.appears()
        bench.library.setAccess(.limited)
        await engine.deliver(bench.library)
        let first = try #require(engine.settled.first)
        #expect((first.present, first.notCheckable) == (2, 0))
        if isFirstSeen { await engine.dismiss(.attemptSettled(first)) }

        prompt.answer(.delete)
        #expect(await answer == .settledEarlier)
        await engine.deliver(bench.library)
        await engine.enterForeground()
        #expect(engine.status.value.app.notices.map(\.id) == [.attempt(first.id)])
        let second = try #require(engine.settled.first)
        #expect(second.outcome == .accessReduced)
        #expect((second.removed, second.present, second.notCheckable) == (0, 0, 2))
        #expect(engine.queue.updates.value.decisions.keys.sorted() == ["c"])
        #expect(engine.queue.updates.value.vanished == 0)
        #expect(try bench.notices == [.attemptSettled(second)])
        try await expectSettled(engine)
    }

    /// The cut took one of the two out of view, so the user hears that it could not be checked and that the other is
    /// still there. Then that one goes too. Without a photo that was still there, nothing new is told.
    @Test(arguments: [true, false])
    func whatWasSaidToBeStillThereIsCorrected(isOneInView: Bool) async throws {
        let engine = try await launch()
        let prompt = HeldPrompt(bench.library)
        async let answer = engine.queue.send("a", "b")
        try await prompt.appears()
        bench.library.setSelected(false, "a")
        bench.library.setSelected(isOneInView, "b")
        bench.library.setAccess(.limited)
        await engine.deliver(bench.library)
        let first = try #require(engine.settled.first)
        #expect((first.present, first.notCheckable) == (isOneInView ? (1, 1) : (0, 2)))
        await engine.dismiss(.attemptSettled(first))

        prompt.answer(.delete)
        #expect(await answer == .settledEarlier)
        await engine.enterForeground()
        #expect(engine.settled.map(\.notCheckable) == (isOneInView ? [2] : []))
        #expect(engine.settled.allSatisfy { $0.present == 0 && $0.removed == 0 })
        try await expectSettled(engine)
    }

    /// The answer came, and the disk is full. The user has seen the result, and the next launch settles the
    /// attempt that is still on disk without calling anything removed or sending it again.
    @Test func anOutcomeThatCannotBeWrittenIsSettledAtTheNextLaunch() async throws {
        let engine = try await launch()
        bench.library.onPrompt { [bench] _ in
            bench.attempts.fail()
            return .delete
        }
        #expect(await engine.queue.send("a", "b")?.summary?.removed == 2)
        bench.attempts.fail(false)
        let relaunched = try await bench.launch()
        #expect(relaunched.settled.map(\.notCheckable) == [2])
        try await expectSettled(relaunched)
    }

    // MARK: What the user has to be told

    /// The app is killed at every single point while it settles what an earlier launch had left. Whatever is closed by
    /// then is told at the next launch.
    @Test func aKillNeverLosesWhatTheUserHasToBeTold() async throws {
        for index in 0... {
            let suite = DeleteOutcomes(), bench = suite.bench
            try await suite.launch().queue.sendAndDie("a", "b", removing: true, bench.library)
            let outside = Outside(bench)
            outside.before(.number(index)) { outside.kill() }
            _ = try await outside.launch()
            guard let call = outside.interrupted else { break }
            let engine = try await bench.launch()
            #expect(engine.settled.map(\.notCheckable) == [2], "before call \(index), \(call)")
        }
    }

    /// The disk is full at the launch that settles it. The user sees the notice there, and may have missed it.
    @Test func aNoticeThatCannotBeSavedIsToldAgain() async throws {
        try await launch().queue.sendAndDie("a", "b", removing: false, bench.library)
        bench.store.fail()
        #expect(try await bench.launch().settled.count == 1)
        bench.store.fail(false)
        #expect(try await bench.launch().settled.count == 1)
    }

    /// Nothing has changed since the last launch, and nobody has seen the notice yet.
    @Test func aNoticeNobodyHasSeenIsThereAtTheNextLaunch() async throws {
        try await launch().queue.sendAndDie("a", "b", removing: false, bench.library)
        let first = try await bench.launch().settled, second = try await bench.launch().settled
        #expect(first.count == 1 && second == first)
    }

    /// With no room to write the journal anew, the outcome was only added to it. The next launch makes up for that.
    @Test func aLaunchTakesThePhotosOfASettledRequestOffTheDisk() async throws {
        bench.library.add(.photo("a"))
        var parts = bench.parts()
        parts.attemptJournal = NearlyFull(storage: bench.attempts)
        let engine = try await bench.launch(parts)
        try await engine.queue.delete("a", from: .months)
        #expect(await engine.queue.send("a")?.summary?.removed == 1)
        #expect(bench.attempts.names("a"))
        _ = try await bench.launch()
        #expect(!bench.attempts.names("a"))
        #expect(bench.attempts.entries.count == 1 && bench.attempts.entries[0].text.contains(#""removed":1"#))
    }

    // MARK: Steps

    /// Three queued photos. `c` never goes into a list.
    private func launch(_ access: PhotosAccess = .full) async throws -> ReviewEngine {
        bench.library.setAccess(access)
        let engine = try await bench.launch(holding: [.photo("a"), .photo("b", at: 1), .photo("c", at: 2)])
        for id in ["a", "b", "c"] as [ItemID] { try await engine.queue.delete(id, from: .months) }
        return engine
    }

    /// Nothing is locked, the journal names no photo of the request, and nothing is sent again by any event.
    private func expectSettled(_ engine: ReviewEngine) async throws {
        #expect(engine.queue.updates.value.unresolved == nil)
        #expect(engine.queue.updates.value.locks.unresolved.isEmpty)
        #expect(!bench.attempts.names("a") && !bench.attempts.names("b"))
        bench.library.touch("c")
        await engine.deliver(bench.library)
        await engine.enterForeground()
        _ = try await bench.launch()
        #expect(bench.library.requests == [["a", "b"]])
    }
}

extension ReviewEngine {
    /// The attempts the user has been told of that ended without an answer.
    nonisolated var settled: [AttemptSummary] {
        status.value.app.notices.compactMap { if case .attemptSettled(let summary) = $0 { summary } else { nil } }
    }
}
