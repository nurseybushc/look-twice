import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Which photos end up together.
@Suite struct GroupingTests {
    let bench = SimilarityBench()

    @Test func aHundredLookAlikesMakeNineGroupsOfEleven() async throws {
        for number in 0..<100 { await bench.put(.photo(.p(number), at: Double(number) / 2), look: 0) }
        await bench.pass()
        let groups = await bench.members
        #expect(groups.count == 9)
        #expect(groups == (0..<9).map { group in (0..<11).map { .p(group * 11 + $0) } })
        // Ninety of the 99 photos a person could remove.
        #expect(groups.reduce(0) { $0 + $1.count - 1 } == 90)
        try await bench.check()
    }

    @Test(arguments: [(59.9, true), (60, true), (60.1, false)])
    func twoPhotosAreComparedUpToAMinuteApart(seconds: Double, areGrouped: Bool) async throws {
        await bench.put(.photo("a", at: 0), look: 0)
        await bench.put(.photo("b", at: seconds), look: 0)
        await bench.pass()
        #expect(await bench.members == (areGrouped ? [["a", "b"]] : []))
        try await bench.check()
    }

    @Test(arguments: [(9, true), (10, false)])
    func aPhotoIsComparedWithTheNextTen(between: Int, areGrouped: Bool) async throws {
        await bench.put(.photo("a", at: 0), look: 0)
        for number in 0..<between { await bench.put(.photo(.p(number), at: 1), look: 100 * Double(number + 1)) }
        await bench.put(.photo("z", at: 2), look: 0)
        await bench.pass()
        #expect(await bench.members == (areGrouped ? [["a", "z"]] : []))
        try await bench.check()
    }

    @Test(arguments: [(0.19, true), (0.2, false), (0.21, false)])
    func aDistanceHasToBeUnderTheThreshold(distance: Double, areGrouped: Bool) async throws {
        await bench.put(.photo("a", at: 0), look: 0)
        await bench.put(.photo("b", at: 1), look: distance)
        await bench.pass()
        #expect(await bench.members == (areGrouped ? [["a", "b"]] : []))
        try await bench.check()
    }

    /// a and b match, and b and c, but a and c do not. No photo joins a group on the strength of one member.
    @Test func everyPairInAGroupIsUnderTheThreshold() async throws {
        for (id, look) in [("a", 0), ("b", 0.15), ("c", 0.3), ("d", 0.31)] as [(ItemID, Double)] {
            await bench.put(.photo(id, at: look), look: look)
        }
        await bench.pass()
        #expect(await bench.members == [["a", "b"], ["c", "d"]])
        try await bench.check()
    }

    /// x fits both groups and joins the one that started last.
    @Test func aPhotoJoinsTheNewestGroupItFits() async throws {
        for (place, (id, look)) in ([("a", 0), ("b", 0.3), ("c", 0.01), ("d", 0.29), ("x", 0.15)] as [(ItemID, Double)])
            .enumerated()
        { await bench.put(.photo(id, at: Double(place)), look: look) }
        await bench.pass()
        #expect(await bench.members == [["a", "c"], ["b", "d", "x"]])
        try await bench.check()
    }

    /// Photos a minute apart follow each other without end, and still no group reaches past a gap.
    @Test func runsAreNeverJoined() async throws {
        for number in 0..<20 { await bench.put(.photo(.p(number), at: Double(number) * (number < 10 ? 1 : 61)), look: 0) }
        await bench.pass()
        #expect(await bench.members == [(0..<10).map { .p($0) }])
        try await bench.check()
    }

    @Test func photosTakenAtTheSameMomentGoByIdentifier() async throws {
        for number in (0..<13).shuffled() { await bench.put(.photo(.p(number)), look: 0) }
        await bench.pass()
        #expect(await bench.members == [(0..<11).map { .p($0) }, [.p(11), .p(12)]])
        try await bench.check()
    }

    @Test func whatIsNoPhotoToCompareStaysOut() async throws {
        await bench.put(.photo("a"), look: 0)
        await bench.put(.photo("b"), look: 0)
        var screenshot = LibraryItem.photo("screenshot")
        screenshot.traits = .screenshot
        var raw = LibraryItem.photo("raw")
        raw.files[0].isRAW = true
        var undated = LibraryItem.photo("undated")
        undated.capturedAt = nil
        for item in [screenshot, raw, undated, .video("video")] { await bench.put(item, look: 0) }
        await bench.pass()
        #expect(await bench.members == [["a", "b"]])
        #expect(Set(bench.analyzer.fake.printed) == ["a", "b"])
        for item in ["screenshot", "raw", "undated"] as [ItemID] {
            #expect(await bench.rows[item]?.analysis == .skipped(.excludedType))
        }
        #expect(await bench.rows["video"]?.analysis == .notNeeded)
    }

    /// With no level open there are no look-alike groups. Photos are read all the same, so the report says
    /// which could be, and a level that opens later finds its distances.
    @Test func withNoLevelOpenOnlyBurstsAreGrouped() async throws {
        await bench.set(nil as GroupingLevel?)
        await bench.put(.photo("a"), look: 0)
        await bench.put(.photo("b"), look: 0)
        for id in ["x", "y"] as [ItemID] { await bench.put(.burst(id, "one")) }
        await bench.pass()
        #expect(await bench.groups.map(\.kind) == [.burst("one")])
        try await bench.check()
        bench.analyzer.fake.resetCounts()
        await bench.set(.strict)
        await bench.pass()
        #expect(await bench.members == [["a", "b"], ["x", "y"]])
        #expect(bench.analyzer.fake.printed.isEmpty)
    }

    // MARK: Copies

    @Test func aCopyStaysOutWhileItsOriginalIsInView() async throws {
        await bench.put(.photo("live"), look: 0)
        await bench.put(.photo("other"), look: 0)
        await bench.put(.photo("still"), look: 0)
        await bench.set(CopyPairs(copy: "still", original: "live"))
        await bench.pass()
        #expect(await bench.members == [["live", "other"]])
        try await bench.check()

        bench.analyzer.fake.resetCounts()
        await bench.remove("live")
        await bench.pass()
        #expect(await bench.members == [["other", "still"]])
        #expect(bench.analyzer.fake.printed.sorted() == ["other", "still"])
        try await bench.check()

        await bench.put(.photo("live"), look: 0)
        await bench.pass()
        #expect(await bench.members == [["live", "other"]])
        try await bench.check()
    }

    /// Copies of two different videos or photos are strangers to each other.
    @Test func aCopyIsComparedOnceNoItemItWasMadeFromIsInView() async throws {
        for id in ["copy", "first", "second"] as [ItemID] { await bench.put(.photo(id), look: 0) }
        var pairs = CopyPairs(copy: "copy", original: "first")
        pairs.add(copy: "copy", original: "second")
        await bench.set(pairs)
        await bench.pass()
        #expect(await bench.members == [["first", "second"]])
        await bench.remove("first")
        await bench.pass()
        #expect(await bench.members == [])
        await bench.remove("second")
        await bench.pass()
        #expect(await bench.rows["copy"]?.analysis == .analyzed)
        try await bench.check()
    }

    /// The rule that keeps a copy out of its original's group has a switch, so the checker can miss it.
    @Test func withoutRuleC5ACopyIsGroupedWithItsOriginal() async throws {
        let bench = SimilarityBench(rules: ContractRules(switchedOff: [.pairNeverBothQueued]))
        await bench.put(.photo("live"), look: 0)
        await bench.put(.photo("still"), look: 0)
        await bench.set(CopyPairs(copy: "still", original: "live"))
        await bench.pass()
        #expect(await bench.members == [["live", "still"]])
    }

    // MARK: Bursts

    @Test func everyPhotoOfABurstIsInOneGroup() async throws {
        var raw = LibraryItem.burst("raw", "one", at: 30)
        raw.files[0].isRAW = true
        var pick = LibraryItem.burst("pick", "one", at: 900)
        pick.isBurstPick = true
        for number in 0..<30 { await bench.put(.burst(.p(number), "one", at: Double(number))) }
        await bench.put(raw)
        await bench.put(pick)
        await bench.put(.burst("alone", "two"))
        await bench.put(.photo("single", at: 1), look: 0)
        await bench.pass()
        let group = try #require(await bench.groups.first)
        #expect(await bench.groups.count == 1)
        #expect(group.kind == .burst("one") && group.members.count == 32)
        #expect(group.members.last == "pick" && group.keeper == "pick" && group.reason == .field(.marked))
        #expect(group.revision == nil && group.threshold == nil)
        try await bench.check()

        await bench.remove("pick")
        await bench.pass()
        #expect(await bench.groups.first?.members.count == 31)
        try await bench.check()
    }
}

extension CopyPairs {
    init(copy: ItemID, original: ItemID) {
        self.init()
        add(copy: copy, original: original)
    }
}

extension LibraryItem {
    static func burst(_ id: ItemID, _ burst: String, at seconds: Double = 0) -> LibraryItem {
        var item = LibraryItem.photo(id, at: seconds)
        item.burst = burst
        return item
    }
}
