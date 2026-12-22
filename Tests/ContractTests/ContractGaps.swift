import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// Sequences that keep every rule as it is written and still leave the user with less than they decided. The
/// contract would have to say more, and that is for a person to decide.
@Suite struct ContractGaps {
    /// The user queues a video, and then says on the compare screen that its copy replaces it.
    @Test func anOriginalQueuedTwiceDoesNotRestOnItsCopy() async throws {
        let bench = QueueBench()
        let (queue, _, copy) = try await bench.launchWithCopy()
        try await queue.delete("video", from: .videos)
        try await queue.deleteOriginal(replacedBy: copy)
        bench.library.remove([copy])
        await queue.send("video")
        withKnownIssue("A photo decision stays as it was, so the later choice does not tie it to the copy.") {
            #expect(bench.library.keeps("video"))
        }
    }

    /// The copy in the middle is gone, and what is left are the original and the copy of its copy.
    @Test func anOriginalAndTheCopyOfItsCopyGoInOneBatch() async throws {
        let bench = QueueBench()
        bench.library.add(.video("video"), content: .file)
        let (queue, maker, _) = try await bench.launchWithCopies()
        for original in ["video", "copy-1"] as [ItemID] {
            _ = try await maker.make(original == "video" ? .videoOwnSize : .video1080, of: original)
        }
        bench.library.remove(["copy-1"])
        for id in ["video", "copy-2"] as [ItemID] { try await queue.delete(id, from: .videos) }
        await queue.sendEverything()
        withKnownIssue("A pair is a copy and the item it was made from, so these two count as strangers.") {
            #expect(!bench.library.entries.isEmpty)
        }
    }

    /// The first prompt is still up when access is cut. That settles the attempt and unlocks its photos, so the user
    /// can decide the other way round, and then both prompts are answered.
    @Test func aPromptThatOutlivesItsAttemptTakesTheOnlyPhotoLeft() async throws {
        let bench = QueueBench(), group = PhotoGroup.of("keeper", "other")
        let queue = try await bench.launch(group: ["keeper", "other"])
        try await queue.queueOthers(in: group.id)
        let prompt = HeldPrompt(bench.library)
        async let first = queue.send("other")
        try await prompt.appears()
        bench.library.setAccess(.limited)
        _ = await queue.reconcile(as: .accessReduced)
        try await queue.makeKeeper("other", in: group.id)
        try await queue.queueOthers(in: group.id)
        bench.library.onPrompt { _ in .delete }
        await queue.send("keeper")
        prompt.answer(.delete)
        #expect(await first == .settledEarlier)
        withKnownIssue("An attempt counts as resolved once it is settled, and iOS can still carry it out.") {
            #expect(!bench.library.entries.isEmpty)
        }
    }
}
