import Bench
import LookTwiceCore
import LookTwiceFake
import Testing

/// Copy rule 5: a copy and its original never both hold a delete decision. Queueing one removes the other's
/// decision, and while one is in an unresolved attempt the other is locked.
///
/// That a copy is never the keeper for its own original is in `S4KeeperStays`.
@Suite struct C5NeverBoth {
    let bench = QueueBench()

    /// Whatever the check said, and whichever comes first.
    @Test(arguments: [true, false], [true, false])
    func queueingOneHalfTakesOutTheOther(hasPassed: Bool, originalFirst: Bool) async throws {
        if !hasPassed { bench.library.onSave(SaveBehavior(alter: { $0.item.capturedAt = nil })) }
        bench.library.add(.video("video"), content: .file)
        let (queue, maker, _) = try await bench.launchWithCopies()
        let copy = try #require(try await maker.make(.video1080, of: "video").pairedCopy)
        let halves: [ItemID] = originalFirst ? ["video", copy] : [copy, "video"]
        #expect(try await queue.delete(halves[0], from: .videos).released.isEmpty)
        #expect(try await queue.delete(halves[1], from: .videos).released == [halves[0]])
        #expect(queue.updates.value.decisions.keys.sorted() == [halves[1]])
        await queue.send("video", copy)
        #expect(bench.library.requests == [[halves[1]]])
        #expect(bench.library.keeps(halves[0]))
    }

    /// A group decision made on a copy or an original counts as well.
    @Test func queueTheOthersTakesOutTheOtherHalf() async throws {
        let (queue, _, copy) = try await bench.launchWithCopy(of: .live("live"), as: .still)
        for (second, id) in (["keeper", "other"] as [ItemID]).enumerated() {
            bench.library.add(.photo(id, at: Double(second)))
        }
        try await queue.deleteOriginal(replacedBy: copy)
        let group = PhotoGroup.of("keeper", "other", copy)
        await queue.update(groups: [group])
        let effect = try await queue.queueOthers(in: group.id)
        #expect(effect.queued == ["other", copy])
        #expect(effect.released == ["live"])
        #expect(queue["live"] == nil)
    }

    /// Two queued items turn out to be a pair. The later decision stands, as it would have if the app had known.
    @Test(arguments: [true, false])
    func aPairThatComesToLightKeepsTheLaterDecision(originalFirst: Bool) async throws {
        bench.library.add(.video("original"))
        bench.library.add(.video("copy", at: 3600, name: "looktwice-copy--original.MOV.mov"))
        let queue = try await bench.launch()
        let halves: [ItemID] = originalFirst ? ["original", "copy"] : ["copy", "original"]
        for id in halves { try await queue.delete(id, from: .videos) }
        var pairs = CopyPairs()
        pairs.add(copy: "copy", original: "original")
        await queue.update(pairs: pairs)
        #expect(queue.updates.value.decisions.keys.sorted() == [halves[1]])
    }

    /// An original, its copy and the copy of that are queued before the app knows that they belong together. What is
    /// left is what would have been left if it had known.
    @Test(arguments: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]])
    func aChainThatComesToLightKeepsTheLaterDecisions(order: [Int]) async throws {
        // The pairs are in a dictionary, and other names put them in another order.
        for number in 0..<20 {
            let chain = ["a", "b", "c"].map { ItemID("\($0)\(number)") }
            var pairs = CopyPairs()
            for (copy, original) in zip(chain.dropFirst(), chain) { pairs.add(copy: copy, original: original) }
            func queued(knownFirst: Bool) async throws -> [ItemID] {
                let queue = try await QueueBench().launch(photos: chain)
                if knownFirst { await queue.update(pairs: pairs) }
                for index in order { try await queue.delete(chain[index], from: .videos) }
                await queue.update(pairs: pairs)
                return queue.updates.value.decisions.keys.sorted()
            }
            #expect(try await queued(knownFirst: false) == queued(knownFirst: true))
        }
    }

    /// A copy that fits two originals is the other half of each.
    @Test func aCopyWithTwoOriginalsIsKeptApartFromBoth() async throws {
        for id in ["first", "second"] as [ItemID] { bench.library.add(.video(id, name: "clip.MOV")) }
        bench.library.add(.video("copy", name: "looktwice-copy--clip.MOV.mov"))
        let queue = try await bench.launch()
        for id in ["first", "second"] as [ItemID] { try await queue.delete(id, from: .videos) }
        #expect(try await queue.delete("copy", from: .videos).released == ["first", "second"])
        #expect(try await queue.delete("first", from: .videos).released == ["copy"])
    }

    /// Whichever half is in the request, the other one might be all that is left. That holds over a relaunch,
    /// until the attempt is settled.
    @Test(arguments: [true, false])
    func theOtherHalfOfAnUnansweredRequestIsLocked(sendsOriginal: Bool) async throws {
        let (queue, _, copy) = try await bench.launchWithCopy()
        let (sent, other): (ItemID, ItemID) = sendsOriginal ? ("video", copy) : (copy, "video")
        try await queue.delete(sent, from: .videos)
        try await queue.sendAndDie(sent, removing: true, bench.library)
        let relaunched = try await bench.launch()
        for queue in [queue, relaunched] {
            for overridden: Set<Protection> in [[], .all] {
                await #expect(throws: DecisionRefusal.locked([.otherHalfUnresolved])) {
                    try await queue.delete(other, from: .videos, overriding: overridden)
                }
            }
            await #expect(throws: CopyRefusal.locked([.otherHalfUnresolved])) {
                try await queue.beginCopy(of: other, as: .video1080)
            }
        }
        _ = await relaunched.reconcile(as: .unanswered)
        #expect(relaunched.updates.value.locks == .open)
        try await relaunched.delete(other, from: .videos)
        #expect(relaunched["video"] != nil || relaunched[copy] != nil)
    }

    // MARK: Switched off

    /// The user queues the original, then its copy. This rule leaves one of them queued, and safety rule 7 backs it up
    /// at the moment of sending. Both go in one batch only with both rules off.
    @Test(
        arguments: [
            ([.copyIntactAndPairsApart], [["copy-1"]]), ([.pairNeverBothQueued], []),
            ([.copyIntactAndPairsApart, .pairNeverBothQueued], [["video", "copy-1"]]),
        ] as [(Set<ContractRule>, [[ItemID]])])
    func withoutRulesC5AndS7BothVersionsGoInOneBatch(off: Set<ContractRule>, requests: [[ItemID]]) async throws {
        let (queue, _, copy) = try await bench.launchWithCopy(rules: ContractRules(switchedOff: off))
        for id in ["video", copy] { try await queue.delete(id, from: .videos) }
        await queue.send("video", copy)
        #expect(bench.library.requests == requests)
    }
}
