import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// Safety rule 1: only a confirmed snapshot is sent. It is the exact list the final review showed, frozen with
/// the state of each photo and of every keeper or copy that a delete in it rests on.
@Suite struct S1ConfirmedList {
    let bench = QueueBench()

    @Test func sendsTheListShownAndNothingElse() async throws {
        let queue = try await bench.launch(photos: ["a", "b", "c", "undecided"])
        for id in ["a", "b", "c"] as [ItemID] { try await queue.delete(id, from: .months) }
        let list = try await queue.review("c", "undecided", "a")
        #expect(list.items == ["c", "a"])
        #expect(bench.library.requests.isEmpty)
        #expect(await queue.confirm(list.id).summary?.removed == 2)
        #expect(bench.library.requests == [["c", "a"]])
        #expect(bench.library.keeps("b", "undecided"))
        #expect(queue["b"] != nil)
    }

    @Test func opensOnNothingButDecisions() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        try await queue.delete("b", from: .months)
        #expect(await queue.openReview(of: ["a"]) == .refused(.nothingToSend, held: [:]))
        #expect(await queue.openReview(of: []) == .refused(.nothingToSend, held: [:]))
    }

    @Test func freezesEachPhotoAndWhatItRestsOn() async throws {
        let (queue, copy) = try await launchWithKeeperAndCopy()
        let list = try await queue.review("other", "video")
        #expect(list.entries.map(\.item) == ["other", "video"].map { bench.library[$0]?.item })
        #expect(list.supports == bench.library.items(["keeper", copy]))
    }

    // MARK: Which list counts

    @Test func aNewReviewReplacesTheOpenOne() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
        let first = try await queue.review("a")
        let second = try await queue.review("b")
        #expect(await queue.confirm(first.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
        #expect(await queue.confirm(second.id).summary?.removed == 1)
        #expect(bench.library.requests == [["b"]])
    }

    /// The list on screen is gone as soon as the next review is asked for, whether or not that one opens.
    @Test func aReviewThatDoesNotOpenStillEndsTheOneBefore() async throws {
        let queue = try await bench.launch(photos: ["a", "b"])
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        #expect(await queue.openReview(of: ["b"]).refusal == .nothingToSend)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
    }

    @Test func aClosedReviewCannotBeConfirmed() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        await queue.closeReview(list.id)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
        #expect(queue["a"]?.stale == nil && queue["a"] != nil)
    }

    /// A screen can say that it closed after the next one has opened.
    @Test func closingAnEarlierReviewLeavesTheOpenOne() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let earlier = try await queue.review("a"), open = try await queue.review("a")
        await queue.closeReview(earlier.id)
        #expect(await queue.confirm(open.id).summary?.removed == 1)
    }

    @Test func theListDiesWithTheApp() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        let relaunched = try await bench.launch()
        #expect(relaunched["a"] != nil)
        #expect(relaunched.updates.value.openReview == nil)
        #expect(await relaunched.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
    }

    // MARK: What voids it

    enum Part: CaseIterable { case photoAgainstAKeeper, photoWithACopy, keeper, copy }

    /// Any change voids the list, also one that leaves every decision standing.
    @Test(arguments: Part.allCases, [Change.removed, .hidden, .edited, .favorited, .dated, .captioned])
    func aChangeToAnythingInItVoidsTheList(part: Part, change: Change) async throws {
        let (queue, copy) = try await launchWithKeeperAndCopy()
        let list = try await queue.review("other", "video")
        change.happen(to: id(part, copy), in: bench.library)
        await queue.deliver(bench.library)
        #expect(queue.updates.value.openReview == nil)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
    }

    @Test(arguments: Part.allCases, [true, false])
    func aNewDecisionOnAnythingInItVoidsTheList(part: Part, isDelete: Bool) async throws {
        let (queue, copy) = try await launchWithKeeperAndCopy()
        let list = try await queue.review("other", "video")
        if isDelete {
            try await queue.delete(id(part, copy), from: .months)
        } else {
            try await queue.keep(id(part, copy))
        }
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
    }

    /// The table's other actions that decide something: each touches the group the list's delete was made on.
    @Test func anActionOnItsGroupVoidsTheList() async throws {
        let group = PhotoGroup.of("keeper", "other", "third")
        let actions: [@Sendable (DeleteQueue) async throws -> Void] = [
            { try await $0.queueOthers(in: group.id) }, { try await $0.makeKeeper("other", in: group.id) },
            { try await $0.makeKeeper("third", in: group.id) }, { try await $0.keepAll(in: group.id) },
        ]
        for action in actions {
            let bench = QueueBench()
            let queue = try await bench.launch(group: ["keeper", "other", "third"])
            try await queue.queueOthers(in: group.id)
            let list = try await queue.review("other")
            try await action(queue)
            #expect(await queue.confirm(list.id).refusal == .noOpenReview)
            #expect(bench.library.requests.isEmpty)
        }
    }

    /// `third` is in the group of a photo in the list, but no delete in the list rests on it.
    @Test(arguments: ["elsewhere", "third"] as [ItemID], [Change.removed, .hidden, .edited, .favorited, .dated])
    func aChangeElsewhereLeavesTheListOpen(id: ItemID, change: Change) async throws {
        bench.library.add(.photo("elsewhere", at: 500))
        let queue = try await bench.launch(group: ["keeper", "other", "third"])
        try await queue.delete("elsewhere", from: .months)
        try await queue.queueOthers(in: PhotoGroup.of("keeper", "other", "third").id)
        let list = try await queue.review("other")
        change.happen(to: id, in: bench.library)
        bench.library.add(.photo("new", at: 501))
        await queue.deliver(bench.library)
        try await queue.keep(id)
        #expect(await queue.confirm(list.id).summary?.removed == 1)
        #expect(bench.library.requests == [["other"]])
    }

    /// A copy job counts as a change to its original, and to nothing else.
    @Test func aCopyJobOnAKeeperVoidsTheList() async throws {
        bench.library.add(.video("elsewhere", at: 500), content: .file)
        bench.library.add(.live("keeper"), content: .file)
        bench.library.add(.photo("other", at: 1))
        let (queue, maker, _) = try await bench.launchWithCopies()
        await queue.update(groups: [.of("keeper", "other")])
        try await queue.queueOthers(in: PhotoGroup.of("keeper", "other").id)
        let list = try await queue.review("other")
        _ = try await maker.make(.video1080, of: "elsewhere")
        #expect(queue.updates.value.openReview == list.id)
        _ = try await maker.make(.still, of: "keeper")
        #expect(queue.updates.value.openReview == nil)
    }

    /// When Photos cannot say what changed, it may have been anything in the list.
    @Test func aChangeWithoutDetailsVoidsTheList() async throws {
        let queue = try await bench.launch(photos: ["a"])
        try await queue.delete("a", from: .months)
        let list = try await queue.review("a")
        await queue.libraryChanged(.withoutDetails)
        #expect(await queue.confirm(list.id).refusal == .noOpenReview)
        #expect(bench.library.requests.isEmpty)
    }

    /// The app comes to the front, and the history names what changed meanwhile.
    @Test(arguments: ["a", "elsewhere"] as [ItemID])
    func aChangeWhileTheAppWasAwayVoidsTheListThatHoldsIt(id: ItemID) async throws {
        let bench = EngineBench()
        bench.library.holdNotices()
        let engine = try await bench.launch(holding: [.photo("a"), .photo("elsewhere", at: 500)])
        try await engine.queue.delete("a", from: .months)
        let list = try await engine.queue.review("a")
        bench.library.edit(id)
        await engine.enterForeground()
        #expect(engine.queue.updates.value.openReview == (id == "a" ? nil : list.id))
    }

    // MARK: Batches

    @Test func rawPhotosGoInABatchOfTheirOwnAndLast() async throws {
        bench.library.add(.raw("raw"))
        bench.library.add(.raw("raw2", at: 1))
        let queue = try await bench.launch(photos: ["a", "b"])
        for id in ["raw", "raw2"] as [ItemID] { try await queue.delete(id, from: .months, overriding: .all) }
        for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }

        #expect(await queue.openReview(of: ["raw", "a"]) == .refused(.mixesRAW, held: [:]))
        #expect(await queue.openReview(of: ["raw"]) == .refused(.rawGoesLast, held: [:]))
        await queue.send("a")
        #expect(await queue.openReview(of: ["raw", "raw2"]).refusal == .rawGoesLast)
        // A stale decision could not be sent, so nothing waits for it.
        bench.library.edit("b")
        await queue.deliver(bench.library)
        #expect(queue["b"]?.stale == .edited)
        await queue.send("raw", "raw2")
        #expect(bench.library.requests == [["a"], ["raw", "raw2"]])
    }

    /// A user who shares a library ticks that statement on each list.
    @Test func aSharedLibraryNeedsItsStatementTicked() async throws {
        let bench = EngineBench()
        let engine = try await bench.launch(holding: [.photo("a")])
        try await engine.queue.delete("a", from: .months)
        await engine.setSharesLibrary(true)
        let list = try #require(await engine.openReview(of: ["a"]).list)
        #expect(list.needsSharedLibraryTick)
        #expect(await engine.queue.confirm(list.id).refusal == .needsSharedLibraryTick)
        #expect(bench.library.requests.isEmpty)
        #expect(await engine.queue.confirm(list.id, sharedLibraryTicked: true).summary?.removed == 1)
    }

    // MARK: Switched off

    /// `b` is queued too, but the list the user confirmed does not hold it.
    @Test func withoutRuleS1APhotoIsSentThatNoListShowed() async throws {
        func photosLeft(_ rules: ContractRules) async throws -> [ItemID] {
            let bench = QueueBench()
            let queue = try await bench.launch(photos: ["a", "b"], rules: rules)
            for id in ["a", "b"] as [ItemID] { try await queue.delete(id, from: .months) }
            await queue.send("a")
            return bench.library.identifiers()
        }
        #expect(try await photosLeft(ContractRules()) == ["b"])
        #expect(try await photosLeft(ContractRules(switchedOff: [.confirmedSnapshotOnly])).isEmpty)
    }

    // MARK: Steps

    /// Two deletes that rest on something: `other` on `keeper`, and `video` on its copy.
    private func launchWithKeeperAndCopy() async throws -> (DeleteQueue, copy: ItemID) {
        for (second, id) in (["keeper", "other"] as [ItemID]).enumerated() {
            bench.library.add(.photo(id, at: 100 + Double(second)))
        }
        let (queue, _, copy) = try await bench.launchWithCopy()
        await queue.update(groups: [.of("keeper", "other")])
        try await queue.queueOthers(in: PhotoGroup.of("keeper", "other").id)
        try await queue.deleteOriginal(replacedBy: copy)
        return (queue, copy)
    }

    private func id(_ part: Part, _ copy: ItemID) -> ItemID {
        switch part {
        case .photoAgainstAKeeper: "other"
        case .photoWithACopy: "video"
        case .keeper: "keeper"
        case .copy: copy
        }
    }
}
