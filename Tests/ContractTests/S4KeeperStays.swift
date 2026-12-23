import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Safety rule 4: a group decision is sent only while its keeper stays, and no group is emptied in one batch.
///
/// These are the keeper's row and the whole group's row of the table of what a delete rests on.
@Suite struct S4KeeperStays {
    let bench = QueueBench()

    // MARK: The keeper stays as it was

    /// The keeper is deleted, hidden, taken out of a limited selection, edited or reverted, at any moment.
    @Test(arguments: Change.outOfView + Change.content, Moment.allCases)
    func nothingIsSentOnceItsKeeperIsGoneOrEdited(change: Change, moment: Moment) async throws {
        let queue = try await launch(for: change)
        let answer = try await queue.send("other", moment, bench.library) { [bench] in
            change.happen(to: "keeper", in: bench.library)
        }
        #expect(answer?.refusal == moment.refusal(.keeperGone("other")))

        // The late notices, a new final review and a relaunch change nothing about that.
        await queue.deliver(bench.library)
        #expect(await queue.send("other", "third") == nil)
        let relaunched = try await bench.launch()
        await relaunched.validate()
        #expect(await relaunched.send("other", "third") == nil)
        #expect(bench.library.requests.isEmpty)
        for id in ["other", "third"] as [ItemID] {
            #expect(relaunched[id]?.stale == (Change.outOfView.contains(change) ? .keeperUnavailable : .keeperEdited))
        }
    }

    /// A mark or a date is no edit while the app runs and Photos says so. A change nobody classified is one.
    @Test(arguments: Change.metadata, Moment.allCases)
    func aMarkOrADateOnTheKeeperStopsNothingOnceItIsKnownToBeOne(change: Change, moment: Moment) async throws {
        let queue = try await launch(for: change)
        let answer = try await queue.send("other", moment, bench.library) { [bench] in
            change.happen(to: "keeper", in: bench.library)
        }
        if moment.isSeen {
            // The open list was void at once, and a new one goes out.
            if answer?.summary == nil { await queue.send("other") }
            #expect(bench.library.requests == [["other"]])
        } else {
            #expect(answer?.refusal == moment.refusal(.keeperGone("other")))
            await queue.deliver(bench.library)
            #expect(await queue.send("other") == nil)
            #expect(bench.library.requests.isEmpty)
            #expect(queue["other"]?.stale == .keeperEdited)
        }
    }

    /// The keeper goes by the user's own decision on it, and what was decided against it stays.
    @Test(arguments: [false, true])
    func nothingIsSentOnceItsKeeperIsQueued(duringReview: Bool) async throws {
        let queue = try await launch()
        try await queue.keep("third")
        let open = duringReview ? try await queue.review("other") : nil
        try await queue.delete("keeper", from: .months)
        if let open { #expect(await queue.confirm(open.id).refusal == .noOpenReview) }
        #expect(await queue.openReview(of: ["keeper", "other"]).held == ["other": .stale(.keeperQueued)])
        await queue.send("keeper", "other")
        #expect(bench.library.requests == [["keeper"]])
        #expect(await queue.send("other") == nil)
        #expect(bench.library.keeps("other", "third"))
    }

    /// The group gets another keeper just before the tap, for example because that photo was edited on another device.
    /// The photo that was marked as kept is not queued then.
    @Test func queueTheOthersIsRefusedForAKeeperThatHasChangedSince() async throws {
        let queue = try await bench.launch(group: ["a", "b"])
        let group = PhotoGroup.of("b", "a")
        await queue.update(groups: [group])
        await #expect(throws: DecisionRefusal.regrouped) { try await queue.queueOthers(in: group.id, keeping: "a") }
        #expect(queue.updates.value.decisions.isEmpty)
        #expect(try await queue.queueOthers(in: group.id, keeping: "b").queued == ["a"])
    }

    // MARK: The keeper is no copy of the photo

    /// A copy that ranks above its original is refused as its keeper, whether or not it passed its checks.
    @Test func aPhotoIsNeverQueuedAgainstItsOwnCopy() async throws {
        let (queue, _, copy) = try await bench.launchWithCopy(of: .live("live"), as: .still)
        bench.library.add(.photo("other", at: 1))
        let group = PhotoGroup.of(copy, "live", "other")
        await queue.update(groups: [group])
        #expect(try await queue.queueOthers(in: group.id).queued == ["other"])
        #expect(queue["live"] == nil)
    }

    /// The pair comes to light only after the decision: the copy's date had been moved in Photos, and now it
    /// is moved back.
    @Test(arguments: Moment.allCases)
    func aPhotoIsNeverSentAgainstItsOwnCopy(moment: Moment) async throws {
        bench.library.add(.photo("copy", at: 3600, name: "looktwice-copy--live.HEIC.heic"))
        bench.library.add(.live("live"))
        let queue = try await bench.launch(group: ["copy", "live"])
        try await queue.queueOthers(in: PhotoGroup.of("copy", "live").id)
        #expect(queue["live"]?.stale == nil && queue["live"] != nil)
        let answer = try await queue.send("live", moment, bench.library) { [bench] in
            bench.library.setDate(bench.library["live"]?.item.capturedAt, "copy")
        }
        #expect(answer?.refusal == moment.refusal(.keeperGone("live")))
        await queue.deliver(bench.library)
        #expect(await queue.send("live") == nil)
        #expect(bench.library.requests.isEmpty)
        #expect(queue["live"]?.stale == (moment.isSeen ? .keeperIsItsCopy : .keeperEdited))
    }

    // MARK: No group is emptied in one batch

    @Test(arguments: [["keeper", "a", "b"], ["keeper", "b", "a"], ["a", "keeper", "b"], ["b", "keeper", "a"],
                      ["a", "b", "keeper"], ["b", "a", "keeper"]] as [[ItemID]])
    func theKeeperIsHeldBackInWhateverOrderAGroupIsQueued(order: [ItemID]) async throws {
        let queue = try await bench.launch(group: ["keeper", "a", "b"])
        for id in order { try await queue.delete(id, from: .months) }
        #expect(queue["keeper"]?.stale == .lastOfGroup)
        let opening = await queue.openReview(of: order)
        #expect(opening.list?.items == order.filter { $0 != "keeper" })
        #expect(opening.held == ["keeper": .stale(.lastOfGroup)])
        // Deciding on it again does not help while the others are queued.
        try await queue.delete("keeper", from: .months)
        await queue.send("keeper", "a", "b")
        #expect(bench.library.requests == [["a", "b"]])
        #expect(bench.library.keeps("keeper"))
    }

    /// Once the others are gone, the last photo is in no group and can be queued again.
    @Test func deletingAWholeGroupTakesTwoBatches() async throws {
        let queue = try await bench.launch(group: ["keeper", "a", "b"])
        for id in ["keeper", "a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        await queue.send("keeper", "a", "b")
        #expect(queue["keeper"]?.stale == .lastOfGroup)
        #expect(await queue.send("keeper") == nil)
        try await queue.delete("keeper", from: .months)
        await queue.send("keeper")
        #expect(bench.library.requests == [["a", "b"], ["keeper"]])
    }

    /// A photo counts as queued with any decision, also one that could not be sent.
    @Test func aStaleDecisionCountsTowardsAFullGroup() async throws {
        let queue = try await bench.launch(group: ["keeper", "a", "b"])
        try await queue.delete("a", from: .months)
        bench.library.edit("a")
        await queue.deliver(bench.library)
        #expect(queue["a"]?.stale == .edited)
        try await queue.delete("b", from: .months)
        try await queue.delete("keeper", from: .months)
        #expect(queue["keeper"]?.stale == .lastOfGroup)
        await queue.send("keeper", "a", "b")
        #expect(bench.library.requests == [["b"]])
    }

    /// A photo out of view cannot be the one that stays, whether the app has heard of it or not.
    @Test(arguments: Change.outOfView, [true, false])
    func aPhotoOutOfViewDoesNotCountAsTheOneThatStays(change: Change, isSeen: Bool) async throws {
        bench.library.add(.photo("b", at: 2))
        change.prepare("b", in: bench.library)
        let queue = try await bench.launch(group: ["keeper", "a", "b"])
        change.happen(to: "b", in: bench.library)
        if isSeen { await queue.deliver(bench.library) }
        for id in ["a", "keeper"] as [ItemID] { try await queue.delete(id, from: .months) }
        await queue.send("keeper", "a")
        #expect(bench.library.requests == [["a"]])
        #expect(bench.library.keeps("keeper"))
    }

    /// With the keeper out of view, the best photo that is left is held back in its place.
    @Test(arguments: Change.outOfView)
    func theNextBestIsHeldBackWhenTheKeeperIsOutOfView(change: Change) async throws {
        bench.library.add(.photo("keeper"))
        change.prepare("keeper", in: bench.library)
        let queue = try await bench.launch(group: ["keeper", "a", "b"])
        for id in ["b", "a"] as [ItemID] { try await queue.delete(id, from: .months) }
        let list = try await queue.review("a", "b")
        change.happen(to: "keeper", in: bench.library)
        #expect(await queue.confirm(list.id).refusal == .changed(.groupEmptied("keeper")))
        #expect(queue["a"]?.stale == .lastOfGroup)
        await queue.send("a", "b")
        #expect(bench.library.requests == [["b"]])
    }

    /// The one photo that nobody queued goes just before Confirm. All that are left are queued then, so their keeper
    /// is held back, with the others on the list or without them.
    @Test(arguments: [["keeper"], ["a"], ["keeper", "a"]] as [[ItemID]], [Moment.duringReview, .duringReviewUnseen])
    func theKeeperIsHeldBackOnceEveryPhotoLeftIsQueued(listed: [ItemID], moment: Moment) async throws {
        let queue = try await bench.launch(group: ["keeper", "a", "last"])
        bench.library.holdNotices()
        for id in ["keeper", "a"] as [ItemID] { try await queue.delete(id, from: .months) }
        let list = try #require(await queue.openReview(of: listed).list)
        bench.library.remove(["last"])
        if moment.isSeen { await queue.deliver(bench.library) }
        _ = await queue.confirm(list.id)
        #expect(bench.library.keeps("keeper"))

        // Nor does it go with a second list, before the user has looked at it again.
        await queue.deliver(bench.library)
        await queue.send("keeper", "a")
        await queue.send("keeper", "a")
        #expect(queue["keeper"]?.stale == .lastOfGroup)
        #expect(bench.library.requests == [["a"]])
    }

    /// Photos queued one by one turn out to be a whole group. The list that was open goes with it.
    @Test func aRegroupHoldsBackTheKeeperOfAGroupThatIsAlreadyQueued() async throws {
        let queue = try await bench.launch(photos: ["a", "b", "c"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        let list = try await queue.review("a", "b")
        await queue.update(groups: [.of("b", "a")])
        #expect(queue["b"]?.stale == .lastOfGroup)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        // A photo that joins and is not queued can be the one that stays, but stale is stale.
        await queue.update(groups: [.of("b", "a", "c")])
        await queue.send("a", "b")
        #expect(bench.library.requests == [["a"]])
    }

    /// The chosen keeper is the one held back, not the one that ranks first.
    @Test func theKeeperTheUserChoseIsHeldBack() async throws {
        let queue = try await bench.launch(group: ["best", "a", "b"])
        try await queue.makeKeeper("b", in: PhotoGroup.of("best", "a", "b").id)
        for id in ["b", "a", "best"] as [ItemID] { try await queue.delete(id, from: .months) }
        await queue.send("best", "a", "b")
        #expect(bench.library.requests == [["best", "a"]])
    }

    /// An action says at once what needs another look because of it.
    @Test func anActionNamesWhatItMadeStale() async throws {
        let queue = try await launch()
        #expect(
            try await queue.delete("keeper", from: .months).stale
                == ["other": .keeperQueued, "third": .keeperQueued, "keeper": .lastOfGroup])
        // Decided on again, only the keeper is held back anew.
        #expect(try await queue.delete("keeper", from: .months).stale == ["keeper": .lastOfGroup])
    }

    /// About what is in an open request there is nothing to decide before the answer.
    @Test func anActionDoesNotNameWhatIsInAnOpenRequest() async throws {
        let queue = try await launch()
        let prompt = HeldPrompt(bench.library)
        let list = try await queue.review("other")
        async let answer = queue.confirm(list.id)
        try await prompt.appears()
        #expect(
            try await queue.delete("keeper", from: .months).stale
                == ["third": .keeperQueued, "keeper": .lastOfGroup])
        prompt.answer(.dontAllow)
        _ = await answer
    }

    // MARK: The record is lost

    /// A group decision is lost with the store, so nothing is sent.
    @Test func aLostStoreTakesTheGroupDecisionsWithIt() async throws {
        let queue = try await launch()
        let list = try await queue.review("other")
        try bench.store.erase()
        let relaunched = try await bench.launch()
        #expect(await relaunched.confirm(list.id).refusal == .noOpenReview)
        #expect(await relaunched.openReview(of: ["other", "third"]).refusal == .nothingToSend)
        #expect(bench.library.requests.isEmpty)
    }

    /// Without its group a photo stands alone, until the next scan brings the group back.
    @Test func theNextScanBringsBackWhatHoldsAGroupTogether() async throws {
        _ = try await launch()
        try bench.store.erase()
        let relaunched = try await bench.launch()
        for id in ["keeper", "other", "third"] as [ItemID] { try await relaunched.delete(id, from: .months) }
        await relaunched.update(groups: [group])
        await relaunched.send("keeper", "other", "third")
        #expect(bench.library.requests == [["other", "third"]])
    }

    // MARK: Switched off

    /// The keeper was deleted on another device, and the notice is late.
    @Test func withoutRuleS4NoPhotoOfAGroupIsLeft() async throws {
        func photosLeft(_ rules: ContractRules) async throws -> [ItemID] {
            let bench = QueueBench()
            let queue = try await bench.launch(group: ["keeper", "other"], rules: rules)
            try await queue.queueOthers(in: PhotoGroup.of("keeper", "other").id)
            let list = try await queue.review("other")
            bench.library.remove(["keeper"])
            _ = await queue.confirm(list.id)
            return bench.library.identifiers()
        }
        #expect(try await photosLeft(ContractRules()) == ["other"])
        #expect(try await photosLeft(ContractRules(switchedOff: [.keeperStays])).isEmpty)
    }

    /// The other half of the rule: both photos were queued one by one.
    @Test func withoutRuleS4AGroupIsEmptiedInOneBatch() async throws {
        func photosLeft(_ rules: ContractRules) async throws -> [ItemID] {
            let bench = QueueBench()
            let queue = try await bench.launch(group: ["keeper", "other"], rules: rules)
            for id in ["keeper", "other"] as [ItemID] { try await queue.delete(id, from: .months) }
            await queue.send("keeper", "other")
            return bench.library.identifiers()
        }
        #expect(try await photosLeft(ContractRules()) == ["keeper"])
        #expect(try await photosLeft(ContractRules(switchedOff: [.keeperStays])).isEmpty)
    }

    // MARK: Steps

    private let group = PhotoGroup.of("keeper", "other", "third")

    /// `other` and `third` are queued against `keeper`.
    private func launch(for change: Change? = nil) async throws -> DeleteQueue {
        bench.library.add(.photo("keeper"))
        change?.prepare("keeper", in: bench.library)
        let queue = try await bench.launch(group: ["keeper", "other", "third"])
        try await queue.queueOthers(in: group.id)
        return queue
    }
}
