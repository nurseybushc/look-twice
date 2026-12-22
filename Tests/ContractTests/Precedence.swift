import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// Each photo holds at most one delete decision. These are the rows of the precedence table: what an earlier
/// decision and a later event come to, for both scopes, sendable and stale.
@Suite struct Precedence {
    let bench = QueueBench()

    enum Earlier: CaseIterable {
        case photo, stalePhoto, group, staleGroup
        var isGroup: Bool { self == .group || self == .staleGroup }
        var isStale: Bool { self == .stalePhoto || self == .staleGroup }
    }

    // MARK: Delete

    @Test func deleteMakesAPhotoDecision() async throws {
        let queue = try await launch()
        #expect(try await queue.delete("photo", from: .months).queued == ["photo"])
        #expect(queue["photo"]?.scope == .photo)
        #expect(queue["photo"]?.source == .months)
        #expect(queue.updates.value.decisions.count == 1)
    }

    /// A stale decision is made again. A sendable one was made already.
    @Test(arguments: Earlier.allCases)
    func deleteOnThePhotoLeavesASendablePhotoDecision(earlier: Earlier) async throws {
        let queue = try await launch(with: earlier)
        let before = queue["photo"]
        try await queue.delete("photo", from: .months)
        #expect(queue["photo"]?.scope == .photo)
        #expect(queue["photo"]?.stale == nil)
        if earlier == .photo { #expect(queue["photo"] == before) }
        await queue.send("photo")
        #expect(bench.library.requests == [["photo"]])
    }

    /// Deleting an original that is queued as replaced does not cut it loose from its copy.
    @Test func anOriginalQueuedAsReplacedStaysTiedToItsCopy() async throws {
        let (queue, _, copy) = try await bench.launchWithCopy()
        try await queue.deleteOriginal(replacedBy: copy)
        let before = queue["video"]
        #expect(before?.replacedBy?.item == copy)
        #expect(try await queue.delete("video", from: .videos).queued.isEmpty)
        #expect(queue["video"] == before)
    }

    // MARK: Queue the others

    @Test func queueTheOthersMakesGroupDecisions() async throws {
        let queue = try await launch()
        #expect(try await queue.queueOthers(in: group.id).queued == ["photo", "third"])
        for id in ["photo", "third"] as [ItemID] { #expect(queue[id]?.restsOn?.item == "keeper") }
        #expect(queue["keeper"] == nil)
    }

    @Test(arguments: [Earlier.photo, .stalePhoto])
    func queueTheOthersLeavesAPhotoDecisionAsItIs(earlier: Earlier) async throws {
        let queue = try await launch(with: earlier)
        let before = queue["photo"]
        #expect(try await queue.queueOthers(in: group.id).queued == ["third"])
        #expect(queue["photo"] == before)
        // So queueing the keeper touches only the group decision.
        try await queue.delete("keeper", from: .months)
        #expect(queue["photo"] == before)
        #expect(queue["third"]?.stale == .keeperQueued)
    }

    @Test(arguments: [Earlier.group, .staleGroup])
    func queueTheOthersMakesAGroupDecisionAgain(earlier: Earlier) async throws {
        let queue = try await launch(with: earlier)
        try await queue.queueOthers(in: group.id)
        #expect(queue["photo"]?.isGroupDecision == true)
        #expect(queue["photo"]?.stale == nil)
    }

    /// Nothing could stay for those decisions, so none is made.
    @Test func queueTheOthersNeedsAKeeperThatStays() async throws {
        let queue = try await launch()
        try await queue.delete("keeper", from: .months)
        await #expect(throws: DecisionRefusal.keeperQueued) { try await queue.queueOthers(in: group.id) }
        try await queue.keep("keeper")
        bench.library.setHidden(true, "keeper")
        await #expect(throws: DecisionRefusal.unavailable) { try await queue.queueOthers(in: group.id) }
        await queue.update(groups: [])
        await #expect(throws: DecisionRefusal.regrouped) { try await queue.queueOthers(in: group.id) }
        #expect(queue.updates.value.decisions.isEmpty)
    }

    // MARK: Keep

    @Test(arguments: Earlier.allCases)
    func keepRemovesTheDecisionAndNothingMore(earlier: Earlier) async throws {
        let queue = try await launch(with: earlier)
        try await queue.keep("photo")
        #expect(queue["photo"] == nil)
        // A Keep is not stored, so the photo can be queued with its group again.
        #expect(try await queue.queueOthers(in: group.id).queued == ["photo", "third"])
    }

    @Test(arguments: Earlier.allCases)
    func becomingTheKeeperRemovesTheDecision(earlier: Earlier) async throws {
        let queue = try await launch(with: earlier)
        try await queue.makeKeeper("photo", in: group.id)
        #expect(queue["photo"] == nil)
        #expect(queue.updates.value.groups.first?.keeper == "photo")
        #expect(try await queue.queueOthers(in: group.id).queued == ["keeper", "third"])
    }

    @Test(arguments: Earlier.allCases)
    func keepAllRemovesEveryDecisionAndBlocksNoLaterOne(earlier: Earlier) async throws {
        let queue = try await launch(with: earlier)
        try await queue.keepAll(in: group.id)
        #expect(queue.updates.value.decisions.isEmpty)
        #expect(queue.updates.value.groups.first?.isReviewed == true)
        try await queue.queueOthers(in: group.id)
        await queue.send("photo", "third")
        #expect(bench.library.requests == [["photo", "third"]])
    }

    // MARK: Its copy or its original is queued

    @Test(arguments: Earlier.allCases, [true, false])
    func queueingTheOtherHalfRemovesTheDecision(earlier: Earlier, isOriginal: Bool) async throws {
        bench.library.add(isOriginal ? .live("photo") : .photo("photo", name: "looktwice-copy--half.HEIC.heic"))
        bench.library.add(isOriginal ? .photo("half", name: "looktwice-copy--photo.HEIC.heic") : .live("half"))
        let queue = try await launch(with: earlier)
        #expect(try await queue.delete("half", from: .months).released == ["photo"])
        #expect(queue["photo"] == nil)
        #expect(queue["half"]?.stale == nil && queue["half"] != nil)
    }

    // MARK: It goes out of view

    @Test(arguments: Earlier.allCases, Change.outOfView)
    func aPhotoOutOfViewLosesItsDecisionAndIsCounted(earlier: Earlier, change: Change) async throws {
        bench.library.add(.photo("photo"))
        change.prepare("photo", in: bench.library)
        let queue = try await launch(with: earlier)
        change.happen(to: "photo", in: bench.library)
        await queue.deliver(bench.library)
        #expect(queue["photo"] == nil)
        #expect(queue.updates.value.vanished == 1)
    }

    // MARK: Something happens to its group

    /// Whatever happens to the group or its keeper, a photo decision rests on nothing but the user's choice.
    @Test(arguments: GroupEvent.allCases, [Earlier.photo, .group])
    func onlyAGroupDecisionFollowsItsGroup(event: GroupEvent, earlier: Earlier) async throws {
        let queue = try await launch(with: earlier)
        let before = queue["photo"]
        try await event.happen(to: queue, bench.library)
        if earlier == .photo {
            #expect(queue["photo"] == before)
        } else if let reason = event.reason {
            #expect(queue["photo"]?.stale == reason)
        } else {
            #expect(queue["photo"] == nil)
        }
        await queue.send("photo")
        #expect(bench.library.requests == (earlier == .photo ? [["photo"]] : []))
    }

    enum GroupEvent: CaseIterable {
        case keeperQueued, keeperEdited, keeperRemoved, keeperHidden
        case keeperChosen, levelChanged, otherKeeper, noGroup

        /// nil when the decision is cleared and not stale.
        var reason: StaleReason? {
            switch self {
            case .keeperQueued: .keeperQueued
            case .keeperEdited: .keeperEdited
            case .keeperRemoved, .keeperHidden: .keeperUnavailable
            case .keeperChosen, .levelChanged: nil
            case .otherKeeper, .noGroup: .regrouped
            }
        }

        func happen(to queue: DeleteQueue, _ library: FakeLibrary) async throws {
            let group = PhotoGroup.of("keeper", "photo", "third")
            switch self {
            case .keeperQueued: try await queue.delete("keeper", from: .months)
            case .keeperEdited: library.edit("keeper")
            case .keeperRemoved: library.remove(["keeper"])
            case .keeperHidden: library.setHidden(true, "keeper")
            case .keeperChosen: try await queue.makeKeeper("third", in: group.id)
            case .levelChanged: await queue.update(groups: [group], levelChanged: true)
            case .otherKeeper: await queue.update(groups: [.of("third", "keeper", "photo")])
            case .noGroup: await queue.update(groups: [])
            }
            await queue.deliver(library)
        }
    }

    /// The group is another one, but the photo is still judged against the same, unchanged keeper.
    @Test func aGroupDecisionStandsWhileItsKeeperIsTheSame() async throws {
        let queue = try await launch(with: .group)
        let before = queue["photo"]
        await queue.update(groups: [.of("keeper", "photo", "new")])
        #expect(queue["photo"] == before)
        await queue.update(groups: [.of("keeper", "photo")])
        #expect(queue["photo"] == before)
    }

    /// A level is about look-alikes, and a burst is a group at every level.
    @Test func aNewLevelLeavesTheDecisionsOnABurst() async throws {
        for (second, id) in (["keeper", "photo", "third"] as [ItemID]).enumerated() {
            bench.library.add(.burst(id, at: Double(second)))
        }
        let queue = try await launch(with: .group)
        let before = queue["photo"]
        await queue.update(groups: [group], levelChanged: true)
        #expect(queue["photo"] == before)
    }

    // MARK: Steps

    private let group = PhotoGroup.of("keeper", "photo", "third")

    /// `photo` holds the earlier decision, and nothing else holds one. A stale one was favorited for a moment.
    private func launch(with earlier: Earlier? = nil) async throws -> DeleteQueue {
        let queue = try await bench.launch(group: ["keeper", "photo", "third"])
        guard let earlier else { return queue }
        if earlier.isGroup {
            try await queue.queueOthers(in: group.id)
            try await queue.keep("third")
        } else {
            try await queue.delete("photo", from: .months)
        }
        if earlier.isStale {
            for isFavorite in [true, false] {
                bench.library.setFavorite(isFavorite, "photo")
                await queue.deliver(bench.library)
            }
        }
        try #require(queue["photo"]?.isGroupDecision == earlier.isGroup)
        try #require(queue["photo"]?.stale == (earlier.isStale ? .favorited : nil))
        return queue
    }
}
