import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Safety rule 7: an original queued with a smaller copy as its replacement is sent only while that copy is
/// intact, and an original never goes in one batch with a copy made from it.
///
/// These are the copy's row and the pair's row of the table of what a delete rests on. What a job checks before
/// a copy counts as a replacement is in `C4BothChecks`.
@Suite struct S7CopyStays {
    let bench = QueueBench()

    // MARK: The copy stays as it was checked

    /// The copy is deleted, hidden, taken out of a limited selection, or edited, at any moment.
    @Test(arguments: Change.outOfView + [.edited], Moment.allCases)
    func nothingIsSentOnceTheCopyIsGoneOrEdited(change: Change, moment: Moment) async throws {
        let (queue, _, copy) = try await launchReplaced()
        if change == .deselected { bench.library.setAccess(.limited) }
        let answer = try await queue.send("video", moment, bench.library) { [bench] in
            change.happen(to: copy, in: bench.library)
        }
        #expect(answer?.refusal == moment.refusal(.copyNotIntact("video")))
        #expect(queue["video"]?.stale == (change == .edited ? .copyChanged : .copyUnavailable))

        // The late notices, a new final review and a relaunch change nothing about that.
        await queue.deliver(bench.library)
        #expect(await queue.send("video") == nil)
        let (relaunched, maker, _) = try await bench.launchWithCopies()
        await relaunched.validate()
        await maker.rereadTouchedCopies()
        #expect(await relaunched.send("video") == nil)
        #expect(bench.library.requests.isEmpty)
    }

    /// A mark or a date moves the copy's modification date, and so would a trim. Its file is read again before
    /// anything rests on it.
    @Test(arguments: Change.metadata, Moment.allCases)
    func aTouchedCopyIsReadAgainFirst(change: Change, moment: Moment) async throws {
        let (queue, maker, copy) = try await launchReplaced()
        let answer = try await queue.send("video", moment, bench.library) { [bench] in
            change.happen(to: copy, in: bench.library)
        }
        #expect(answer?.refusal == moment.refusal(.copyNotIntact("video")))
        await queue.deliver(bench.library)
        #expect(await queue.openReview(of: ["video"]).held == ["video": .copyBeingChecked])
        #expect(bench.library.requests.isEmpty)

        await maker.rereadTouchedCopies()
        await queue.send("video")
        #expect(bench.library.requests == [["video"]])
        #expect(bench.library.keeps(copy))
    }

    /// The copy's file is another one now, and only its digest tells.
    @Test(arguments: Moment.allCases)
    func aTrimmedCopyReplacesNothing(moment: Moment) async throws {
        let (queue, maker, copy) = try await launchReplaced()
        let answer = try await queue.send("video", moment, bench.library) { [bench] in
            bench.library.replaceContent(Data("trimmed".utf8), of: copy)
        }
        #expect(answer?.refusal == moment.refusal(.copyNotIntact("video")))
        await queue.deliver(bench.library)
        await maker.rereadTouchedCopies()
        #expect(queue["video"]?.stale == .copyChanged)
        #expect(await queue.send("video") == nil)
        #expect(bench.library.requests.isEmpty)
        await #expect(throws: DecisionRefusal.notAReplacement(.changed)) {
            try await queue.deleteOriginal(replacedBy: copy)
        }
    }

    /// A copy that is only in iCloud after a touch cannot be read, so nobody knows that it is still intact.
    @Test func aTouchedCopyThatIsNotOnTheDeviceReplacesNothing() async throws {
        let (queue, maker, copy) = try await launchReplaced()
        bench.library.touch(copy)
        bench.library.setOnDevice(false, copy)
        await queue.deliver(bench.library)
        await maker.rereadTouchedCopies()
        #expect(await queue.openReview(of: ["video"]).held == ["video": .copyBeingChecked])
        bench.library.setOnDevice(true, copy)
        await maker.rereadTouchedCopies()
        await queue.send("video")
        #expect(bench.library.requests == [["video"]])
    }

    /// An edit the app saw stays with the decision. One it never saw left the copy as it was checked.
    @Test(arguments: [true, false])
    func anEditOfTheCopyThatWasTakenBack(isSeen: Bool) async throws {
        let (queue, maker, copy) = try await launchReplaced()
        bench.library.edit(copy)
        if isSeen { await queue.deliver(bench.library) }
        bench.library.revert(copy)
        await queue.deliver(bench.library)
        await maker.rereadTouchedCopies()
        await queue.send("video")
        #expect(queue["video"]?.stale == (isSeen ? .copyChanged : nil))
        #expect(bench.library.requests == (isSeen ? [] : [["video"]]))
        // Either way the copy itself is a replacement again.
        if isSeen {
            try await queue.deleteOriginal(replacedBy: copy)
            await queue.send("video")
            #expect(bench.library.requests == [["video"]])
        }
    }

    /// Each of these takes the original back to "Needs another look" and says nothing against its copy.
    enum Detour: CaseIterable { case markedAsFavorite, copiedAgain, lastOfItsGroup, copyTouchedToo }

    /// The user looks again and chooses Delete. That says nothing new about the copy, so the original rests on it as
    /// before.
    @Test(arguments: Detour.allCases)
    func anOriginalDecidedOnAgainStaysTiedToItsCopy(detour: Detour) async throws {
        let (queue, maker, copy) = try await bench.launchWithCopy(of: .live("live"), as: .still)
        bench.library.add(.photo("other", at: 1))
        await queue.deliver(bench.library)
        await queue.update(groups: [.of("live", "other")])
        try await queue.deleteOriginal(replacedBy: copy)
        switch detour {
        case .markedAsFavorite:
            bench.library.setFavorite(true, "live")
        case .copiedAgain:
            _ = try await maker.make(.still, of: "live")
        case .lastOfItsGroup:
            try await queue.delete("other", from: .months)
            await queue.send("other")
        case .copyTouchedToo:
            bench.library.setFavorite(true, "live")
            bench.library.touch(copy)
        }
        await queue.deliver(bench.library)
        #expect(queue["live"]?.stale != nil)

        try await queue.delete("live", from: .months, overriding: .all)
        #expect(queue["live"]?.stale == nil && queue["live"]?.replacedBy?.item == copy)
        bench.library.remove([copy])
        await queue.send("live")
        #expect(bench.library.requests.allSatisfy { !$0.contains("live") })
        #expect(bench.library.keeps("live"))
    }

    /// The copy has gone too, and Photos has not said so yet. The tap finds it out, so the user hears of it before the
    /// original can go by itself.
    @Test func anOriginalDecidedOnAgainFirstSaysThatItsCopyIsGone() async throws {
        let (queue, _, copy) = try await launchReplaced()
        bench.library.setFavorite(true, "video")
        await queue.deliver(bench.library)
        bench.library.remove([copy])
        let effect = try await queue.delete("video", from: .copies, overriding: .all)
        #expect(effect.stale == ["video": .copyUnavailable])
        #expect(await queue.send("video") == nil)

        try await queue.delete("video", from: .copies, overriding: .all)
        #expect(queue["video"]?.stale == nil && queue["video"]?.restsOn == nil)
        await queue.send("video")
        #expect(bench.library.requests == [["video"]])
    }

    /// Once the copy replaces the original no longer, what the user decides is about the original alone.
    @Test func anOriginalDecidedOnAgainWithoutItsCopyRestsOnNothing() async throws {
        let (queue, _, copy) = try await launchReplaced()
        bench.library.edit(copy)
        await queue.deliver(bench.library)
        #expect(queue["video"]?.stale == .copyChanged)
        try await queue.delete("video", from: .copies)
        #expect(queue["video"]?.stale == nil && queue["video"]?.replacedBy == nil)
    }

    // MARK: The original stays as it was checked

    @Test(arguments: Moment.allCases)
    func nothingIsSentOnceTheOriginalIsEdited(moment: Moment) async throws {
        let (queue, _, copy) = try await launchReplaced()
        let answer = try await queue.send("video", moment, bench.library) { [bench] in bench.library.edit("video") }
        #expect(answer?.refusal == moment.refusal(.photoChanged("video")))
        await queue.deliver(bench.library)
        #expect(queue["video"]?.stale == .edited)
        // Undoing the edit does not bring back the version that was checked.
        bench.library.revert("video")
        await queue.deliver(bench.library)
        #expect(await queue.send("video") == nil)
        #expect(bench.library.requests.isEmpty)
        await #expect(throws: DecisionRefusal.notAReplacement(.fromEarlierVersion)) {
            try await queue.deleteOriginal(replacedBy: copy)
        }
    }

    @Test(arguments: Moment.allCases)
    func aNewDateOnTheOriginalIsNoEditOnceItIsKnownToBeOne(moment: Moment) async throws {
        let (queue, _, copy) = try await launchReplaced()
        let answer = try await queue.send("video", moment, bench.library) { [bench] in
            Change.dated.happen(to: "video", in: bench.library)
        }
        #expect(answer?.summary?.removed == (moment == .beforeReview ? 1 : nil))
        if moment == .duringReview { await queue.send("video") }
        #expect(bench.library.requests == (moment.isSeen ? [["video"]] : []))
        #expect(bench.library.keeps(copy))
        if !moment.isSeen { #expect(queue["video"]?.stale == .edited) }
    }

    // MARK: Never both in one batch

    /// Two photos that were not a pair when they were queued: the copy's date had been moved in Photos. No
    /// record tells of the pair, so it comes to light from the file names alone.
    @Test(arguments: Moment.allCases)
    func aPairThatComesToLightLateIsNeverSentTogether(moment: Moment) async throws {
        bench.library.add(.video("video"))
        bench.library.add(.video("copy", at: 3600, name: "looktwice-copy--video.MOV.mov"))
        let queue = try await bench.launch()
        bench.library.holdNotices()
        for id in ["copy", "video"] as [ItemID] { try await queue.delete(id, from: .videos) }
        let open = moment.isDuringReview ? try await queue.review("copy", "video") : nil
        bench.library.setDate(bench.library["video"]?.item.capturedAt, "copy")
        if moment.isSeen { await queue.deliver(bench.library) }
        if let open {
            let refusal = await queue.confirm(open.id).refusal
            #expect(refusal == (moment.isSeen ? .noOpenReview : .changed(.photoChanged("copy"))))
        }
        await queue.send("copy", "video")
        for request in bench.library.requests { #expect(request != ["copy", "video"]) }
        #expect(bench.library.entries.count == 1)
    }

    /// Deleting both takes two batches, and the second one says that nothing else is left.
    @Test func deletingBothTakesTwoBatches() async throws {
        let (queue, _, copy) = try await launchReplaced()
        await queue.send("video")
        try await queue.delete(copy, from: .videos)
        let list = try await queue.review(copy)
        #expect(list.entries.map(\.isOnlyVersion) == [true])
        #expect(await queue.confirm(list.id).summary?.removed == 1)
        #expect(bench.library.requests == [["video"], [copy]])
    }

    // MARK: The record is lost

    /// Without its record the pair is known from the file name. The copy is no replacement until it is checked
    /// again, and the two are still never both queued.
    @Test func aCopyWhoseRecordIsLostReplacesNothingUntilItIsCheckedAgain() async throws {
        let (_, _, copy) = try await launchReplaced()
        try bench.store.erase()
        try bench.copyStorage.replace(with: [])
        let (queue, maker, _) = try await bench.launchWithCopies()
        await #expect(throws: DecisionRefusal.notAReplacement(.notChecked)) {
            try await queue.deleteOriginal(replacedBy: copy)
        }
        try await queue.delete(copy, from: .videos)
        #expect(try await queue.delete("video", from: .videos).released == [copy])
        #expect(try await queue.delete(copy, from: .videos).released == ["video"])

        #expect(try await maker.checkAgain(copy).check == .passed)
        #expect(try await queue.deleteOriginal(replacedBy: copy).released == [copy])
        await queue.send("video", copy)
        #expect(bench.library.requests == [["video"]])
    }

    /// The decision is still there and the record it rested on is not.
    @Test func aDecisionThatOutlivesItsRecordIsNotSent() async throws {
        let (_, _, copy) = try await launchReplaced()
        try bench.copyStorage.replace(with: [])
        let queue = try await bench.launch()
        #expect(queue["video"]?.replacedBy?.item == copy)
        #expect(await queue.send("video") == nil)
        #expect(bench.library.requests.isEmpty)
    }

    // MARK: Switched off

    /// The copy was deleted on another device, and the notice is late.
    @Test func withoutRuleS7BothVersionsAreGone() async throws {
        func itemsLeft(_ rules: ContractRules) async throws -> [ItemID] {
            let bench = QueueBench()
            let (queue, _, copy) = try await bench.launchWithCopy(rules: rules)
            try await queue.deleteOriginal(replacedBy: copy)
            let list = try await queue.review("video")
            bench.library.remove([copy])
            _ = await queue.confirm(list.id)
            return bench.library.identifiers()
        }
        #expect(try await itemsLeft(ContractRules()) == ["video"])
        #expect(try await itemsLeft(ContractRules(switchedOff: [.copyIntactAndPairsApart])).isEmpty)
    }

    /// The other half of the rule. With copy rule 5 off, both can be queued, and only this rule is left.
    @Test func withoutRuleS7BothHalvesGoInOneBatch() async throws {
        func requests(_ off: Set<ContractRule>) async throws -> [[ItemID]] {
            let bench = QueueBench()
            let (queue, _, copy) = try await bench.launchWithCopy(rules: ContractRules(switchedOff: off))
            for id in ["video", copy] { try await queue.delete(id, from: .videos) }
            await queue.send("video", copy)
            return bench.library.requests
        }
        #expect(try await requests([.pairNeverBothQueued]).isEmpty)
        let both = try await requests([.pairNeverBothQueued, .copyIntactAndPairsApart])
        #expect(both == [["video", "copy-1"]])
    }

    // MARK: Steps

    /// The original is queued as replaced by its copy.
    private func launchReplaced() async throws -> (queue: DeleteQueue, maker: CopyMaker, copy: ItemID) {
        let launched = try await bench.launchWithCopy()
        try await launched.queue.deleteOriginal(replacedBy: launched.copy)
        return launched
    }
}
