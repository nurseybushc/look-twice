import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Groups as the whole app sees them: what the user set on a group, and what was decided in it, through
/// changes in Photos, another level, and a relaunch.
@Suite struct EngineGroupsTests {
    let bench = EngineBench()

    init() { bench.library.holdNotices() }

    /// Adds photos a second apart that all look the same, best first.
    private func add(_ photos: ItemID..., at second: Double = 0, look: Double = 0, burst: String? = nil) {
        for (rank, id) in photos.enumerated() {
            var item = LibraryItem.photo(id, at: second + Double(rank))
            item.burst = burst
            bench.library.add(item)
            show(id, look: look, score: 0.9 - Double(rank) / 10)
        }
    }

    private func show(_ id: ItemID, look: Double, score: Double) {
        bench.analyzer.set(look: look, for: id)
        bench.analyzer.set(ImageScores(aesthetics: score), for: id)
    }

    @Test func aGroupDecisionLastsWhileItsPhotoHasTheSameKeeper() async throws {
        add("a", "b", "c", "d")
        let engine = try await bench.launch()
        try await engine.queue.delete("d", from: .months)
        try await engine.queue.queueOthers(in: #require(engine.group(of: "a")).id)
        #expect(engine.decided == ["b": .waiting, "c": .waiting, "d": .waiting])

        // A weaker photo joins. Nobody has decided about it, and the rest stands.
        add("e", at: 4)
        show("e", look: 0, score: 0)
        await engine.deliver(bench.library)
        #expect(engine.group(of: "a")?.members == ["a", "b", "c", "d", "e"])
        #expect(engine.decided == ["b": .waiting, "c": .waiting, "d": .waiting])

        // A better one takes the place of the keeper. The decision on d was made on that photo alone.
        add("f", at: 5)
        show("f", look: 0, score: 1)
        await engine.deliver(bench.library)
        #expect(engine.group(of: "a")?.keeper == "f")
        #expect(engine.decided == ["b": .stale(.regrouped), "c": .stale(.regrouped), "d": .waiting])
    }

    /// Keep all is about these photos and no others.
    @Test func aGroupKeptWholeIsListedAgainWhenAPhotoJoinsOrLeaves() async throws {
        add("a", "b", "c")
        let engine = try await bench.launch()
        try await engine.queue.makeKeeper("b", in: #require(engine.group(of: "a")).id)
        try await engine.queue.keepAll(in: #require(engine.group(of: "a")).id)
        #expect(engine.group(of: "a")?.isReviewed == true)

        add("d", at: 3)
        show("d", look: 0, score: 0)
        await engine.deliver(bench.library)
        #expect(engine.group(of: "a")?.members == ["a", "b", "c", "d"])
        #expect(engine.group(of: "a")?.isReviewed == false && engine.group(of: "a")?.keeper == "a")

        try await engine.queue.keepAll(in: #require(engine.group(of: "a")).id)
        #expect(engine.group(of: "a")?.isReviewed == true)
        bench.library.remove(["d"])
        await engine.deliver(bench.library)
        #expect(engine.group(of: "a")?.members == ["a", "b", "c"])
        #expect(engine.group(of: "a")?.isReviewed == false)
    }

    /// The keeper leaves for another run. Both runs are grouped again, and only what was decided against it
    /// needs another look.
    @Test func aDateThatMovesAPhotoRegroupsBothRuns() async throws {
        for number in 0..<30 { add(ItemID("one-\(number + 10)"), at: Double(number), look: Double(number / 3)) }
        for number in 0..<30 { add(ItemID("two-\(number + 10)"), at: 1000 + Double(number), look: Double(number / 3)) }
        let engine = try await bench.launch()
        show("one-25", look: 5, score: 1)
        bench.library.edit("one-25")
        await engine.deliver(bench.library)
        #expect(engine.group(of: "one-25")?.keeper == "one-25")
        try await engine.queue.queueOthers(in: #require(engine.group(of: "one-25")).id)
        #expect(engine.decided == ["one-26": .waiting, "one-27": .waiting])

        bench.analyzer.resetCounts()
        bench.library.setDate(Date(timeIntervalSinceReferenceDate: 750_000_000 + 1015.5), "one-25")
        await engine.deliver(bench.library)
        #expect(bench.analyzer.printed.count <= 41)
        #expect(engine.group(of: "one-26")?.members == ["one-26", "one-27"])
        #expect(engine.group(of: "one-25")?.members == ["two-25", "one-25", "two-26", "two-27"])
        #expect(engine.decided == ["one-26": .stale(.regrouped), "one-27": .stale(.regrouped)])
    }

    /// A favorite mark leaves the picture as it is, so what was found out about it stays.
    @Test func aFavoriteMarkHasNoPictureReadAgain() async throws {
        add("a", "b", "c")
        let engine = try await bench.launch()
        // The app hears of the new photos first, so the mark is the only news after that.
        await engine.deliver(bench.library)
        bench.analyzer.resetCounts()
        bench.library.setFavorite(true, "b")
        await engine.deliver(bench.library)
        #expect(engine.group(of: "a")?.keeper == "b")
        #expect(bench.analyzer.printed.isEmpty && bench.analyzer.scored.isEmpty)
    }

    /// With everything else the same, the photo taken last is the keeper.
    @Test func aDateThatMovesRanksTheGroupAgain() async throws {
        add("a", "b")
        show("b", look: 0, score: 0.9)
        let engine = try await bench.launch()
        #expect(engine.group(of: "a")?.keeper == "b")
        bench.library.setDate(Date(timeIntervalSinceReferenceDate: 750_000_002), "a")
        await engine.deliver(bench.library)
        #expect(engine.group(of: "a")?.keeper == "a")
    }

    /// Changing the level clears what was decided in look-alike groups. Bursts do not depend on it, and what
    /// the user set on a group stays while its photos are the same.
    @Test func anotherLevelClearsTheGroupDecisionsOfLookAlikes() async throws {
        add("a", "b")
        // At Standard this is one group of three, at Strict only the first two match.
        add("c", "d", at: 100)
        add("e", at: 102)
        show("e", look: 0.15, score: 0)
        add("p", "q", "r", at: 200, burst: "burst")
        let engine = try await bench.launch()
        let same = try #require(engine.group(of: "a")).id
        try await engine.queue.makeKeeper("b", in: same)
        try await engine.queue.setReviewed(true, same)
        #expect(engine.group(of: "a")?.isReviewed == true)
        for id in ["b", "c", "p"] as [ItemID] {
            try await engine.queue.queueOthers(in: #require(engine.group(of: id)).id)
        }
        try await engine.queue.delete("e", from: .months)
        // The level in use again is no other level.
        await engine.setLevel(.standard)
        await engine.finishWork()
        #expect(engine.decided.keys.sorted() == ["a", "d", "e", "q", "r"])

        bench.analyzer.resetCounts()
        await engine.setLevel(.strict)
        await engine.finishWork()
        #expect(bench.analyzer.printed.isEmpty)
        #expect(engine.group(of: "c")?.members == ["c", "d"] && engine.group(of: "e") == nil)
        #expect(engine.decided == ["e": .waiting, "q": .waiting, "r": .waiting])
        #expect(engine.group(of: "a")?.keeper == "b" && engine.group(of: "a")?.isReviewed == true)
        #expect(engine.group(of: "a")?.reason == .chosenByUser)
        #expect(engine.group(of: "a")?.reason(for: "a") == .chosenByUser)
        #expect(engine.group(of: "a")?.kind == .lookAlike(.strict))
        // And over the next change as well.
        await engine.setLevel(.standard)
        await engine.finishWork()
        #expect(engine.group(of: "a")?.keeper == "b")
    }

    /// The keeper is gone, so no group is listed at either level, and its photo still waits for another look.
    @Test func anotherLevelClearsAGroupDecisionWithNoGroupListed() async throws {
        add("a", "b")
        let engine = try await bench.launch()
        try await engine.queue.queueOthers(in: #require(engine.group(of: "a")).id)
        bench.library.remove(["a"])
        await engine.deliver(bench.library)
        #expect(engine.queue.updates.value.groups.isEmpty)
        #expect(engine.decided == ["b": .stale(.keeperUnavailable)])

        await engine.setLevel(.strict)
        await engine.finishWork()
        #expect(engine.decided.isEmpty)
    }

    /// Without a capture date a photo has no neighbors to be compared with.
    @Test func aPhotoThatIsGivenADateIsCompared() async throws {
        add("a", "b")
        bench.library.setDate(nil, "b")
        let engine = try await bench.launch()
        // The app hears of the new photos first, so the date is the only news after that.
        await engine.deliver(bench.library)
        #expect(engine.queue.updates.value.groups.isEmpty)
        bench.library.setDate(Date(timeIntervalSinceReferenceDate: 750_000_001), "b")
        await engine.deliver(bench.library)
        #expect(engine.group(of: "a")?.members == ["a", "b"])
    }

    @Test func aRelaunchBringsEverythingBackWithoutLookingAgain() async throws {
        add("a", "b", "c")
        add("d", "e", at: 100)
        let engine = try await bench.launch()
        try await engine.queue.makeKeeper("b", in: #require(engine.group(of: "a")).id)
        try await engine.queue.queueOthers(in: #require(engine.group(of: "a")).id)
        try await engine.queue.keepAll(in: #require(engine.group(of: "d")).id)
        let before = engine.queue.updates.value
        #expect(before.groups.count == 2)

        bench.analyzer.resetCounts()
        let relaunched = try await bench.launch()
        #expect(relaunched.queue.updates.value.groups == before.groups)
        #expect(relaunched.decided == ["a": .waiting, "c": .waiting])
        #expect(bench.analyzer.printed.isEmpty && bench.analyzer.scored.isEmpty)
    }

    /// The gate of the last open level has closed, for example because its evidence no longer holds.
    @Test func withoutAnOpenLevelLookAlikesAndTheirGroupDecisionsGo() async throws {
        add("a", "b")
        add("p", "q", at: 100, burst: "burst")
        let engine = try await bench.launch()
        for id in ["a", "p"] as [ItemID] {
            try await engine.queue.queueOthers(in: #require(engine.group(of: id)).id)
        }
        var gates = Gates.open
        gates.levels = [:]
        let relaunched = try await bench.launch(gates: gates)
        #expect(relaunched.queue.updates.value.groups.map(\.members) == [["p", "q"]])
        #expect(relaunched.decided == ["q": .waiting])
    }

    /// The copy has the better score, and it failed its check.
    @Test func aFailedCopyIsNeverGroupedWithItsLivePhoto() async throws {
        var live = LibraryItem.photo("live")
        live.traits = [.live]
        live.files.append(LibraryFile(role: .pairedVideo, name: "live.MOV", type: "com.apple.quicktime-movie"))
        bench.library.add(live, content: .file)
        add("other", at: 1)
        show("live", look: 0, score: 0)
        let engine = try await bench.launch()
        #expect(engine.group(of: "live")?.keeper == "other")

        bench.library.onSave(SaveBehavior { $0.content.append(1) })
        let record = try await engine.copies.make(.still, of: "live")
        let copy = try #require(record.copy)
        #expect(record.check != .passed)
        show(copy, look: 0, score: 1)
        await engine.deliver(bench.library)
        #expect(engine.group(of: "live")?.members == ["live", "other"])
        #expect(engine.group(of: copy) == nil)

        // Without the original it is a photo like any other.
        bench.library.remove(["live"])
        await engine.deliver(bench.library)
        #expect(engine.group(of: copy)?.members == [copy, "other"])
        #expect(engine.group(of: copy)?.keeper == copy)
    }

    /// Only the photos the app can still see are grouped, and nothing about the rest is left in the store.
    @Test func whatIsOutOfReachLeavesItsGroup() async throws {
        add("a", "b", "c", "d")
        let engine = try await bench.launch()
        try await engine.queue.queueOthers(in: #require(engine.group(of: "a")).id)
        bench.library.setSelected(false, "b")
        bench.library.setAccess(.limited)
        await engine.deliver(bench.library)
        #expect(engine.queue.updates.value.groups.map(\.members) == [["a", "c", "d"]])
        #expect(engine.decided == ["c": .waiting, "d": .waiting])
        #expect(try bench.store.distances().allSatisfy { $0.pair.first != "b" && $0.pair.second != "b" })

        bench.analyzer.resetCounts()
        bench.library.setAccess(.full)
        await engine.deliver(bench.library)
        #expect(engine.group(of: "b")?.members == ["a", "b", "c", "d"])
        #expect(engine.decided == ["c": .waiting, "d": .waiting])
        #expect(Set(bench.analyzer.printed) == ["a", "b", "c", "d"])
    }
}

private enum Standing: Equatable {
    case waiting
    case stale(StaleReason)
}

extension ReviewEngine {
    fileprivate nonisolated func group(of item: ItemID) -> PhotoGroup? {
        queue.updates.value.groups.first { $0.members.contains(item) }
    }

    /// Every decision, and whether it could be sent.
    fileprivate nonisolated var decided: [ItemID: Standing] {
        queue.updates.value.decisions.mapValues { $0.stale.map(Standing.stale) ?? .waiting }
    }
}
