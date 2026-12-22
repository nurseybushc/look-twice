import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// What is reported, when, and with which ranking.
@Suite struct ListingTests {
    let bench = SimilarityBench()

    /// Four look-alikes whose first two are closer to each other than to the rest, so Strict splits them.
    private func fill() async {
        for (id, look) in [("a", 0), ("b", 0.05), ("c", 0.15), ("d", 0.18)] as [(ItemID, Double)] {
            await bench.put(.photo(id, at: look), look: look)
        }
        for id in ["x", "y"] as [ItemID] { await bench.put(.photo(id, at: 500), look: 0) }
        for id in ["burst1", "burst2"] as [ItemID] { await bench.put(.burst(id, "one", at: 900)) }
        await bench.pass()
    }

    /// A pair that is the same at both levels is in the first list, so it keeps what the user set on it.
    @Test func aNewLevelReadsNothingAndListsWhatStaysAtOnce() async throws {
        await fill()
        #expect(await bench.members == [["a", "b", "c", "d"], ["burst1", "burst2"], ["x", "y"]])
        bench.analyzer.fake.resetCounts()
        await bench.set(.strict)
        await bench.pass()
        #expect(await bench.members == [["a", "b"], ["burst1", "burst2"], ["c", "d"], ["x", "y"]])
        #expect(await bench.lists.count == 1)
        #expect(bench.analyzer.fake.printed.isEmpty && bench.analyzer.fake.scored.isEmpty)
        for group in await bench.groups where !group.isBurst {
            #expect(group.kind == .lookAlike(.strict) && group.threshold == 0.1 && group.revision == 2)
        }
        try await bench.check()

        // After a relaunch the scores are gone, and only groups that are new at this level need them.
        await bench.relaunch()
        await bench.set(.relaxed)
        await bench.pass()
        #expect(await bench.members == [["a", "b", "c", "d"], ["burst1", "burst2"], ["x", "y"]])
        #expect(await bench.lists.first?.map(\.members).contains(["x", "y"]) == true)
        #expect(await bench.lists.first?.allSatisfy { $0.isBurst || $0.kind == .lookAlike(.relaxed) } == true)
        #expect(bench.analyzer.fake.printed.isEmpty)
        #expect(bench.analyzer.fake.scored.sorted() == ["a", "b", "c", "d"])
        try await bench.check()
    }

    @Test func closingTheLevelLeavesTheBursts() async throws {
        await fill()
        await bench.set(nil as GroupingLevel?)
        await bench.pass()
        #expect(await bench.members == [["burst1", "burst2"]])
        try await bench.check()
    }

    /// The threshold of a level is part of its evidence, and a new one makes new groups.
    @Test func aNewThresholdRegroups() async throws {
        await fill()
        var gates = Gates.levelsOnly
        gates.levels[.standard] = 0.1
        await bench.relaunch(gates: gates)
        await bench.pass()
        #expect(await bench.members == [["a", "b"], ["burst1", "burst2"], ["c", "d"], ["x", "y"]])
        #expect(await bench.groups.allSatisfy { $0.isBurst || $0.threshold == 0.1 })
        #expect(await bench.lists.allSatisfy { $0.allSatisfy { $0.isBurst || $0.threshold == 0.1 } })
    }

    /// A first scan can take long, and the user is looking at recent photos.
    @Test func theNewestPhotosAreReadFirst() async throws {
        for run in 1...3 {
            for number in 0..<40 {
                await bench.put(.photo(.p(run * 100 + number), at: Double(run * 1000 + number)), look: Double(number))
            }
        }
        await bench.pass()
        let runs = bench.analyzer.fake.printed.map { $0.rawValue.dropFirst().first! }
        #expect(runs.count == 120 && runs == runs.sorted(by: >))
    }

    /// The old groups of a run stay listed until all of its new ones are ranked.
    @Test func aRunChangesInOneStep() async throws {
        await fill()
        await bench.put(.photo("bb", at: 0.1), look: 0.1)
        await bench.pass()
        #expect(await bench.lists.count == 1)
        try await bench.check()
    }

    // MARK: Ranking and scores

    @Test func aFavoriteMarkRanksAgainWithoutLooking() async throws {
        await fill()
        #expect(await bench.group("a").keeper == "d", "all alike, so the later one")
        bench.analyzer.fake.resetCounts()
        await bench.change("b") { $0.state.isFavorite = true }
        await bench.pass()
        #expect(await bench.group("a").keeper == "b")
        #expect(await bench.group("a").reason == .field(.marked))
        #expect(bench.analyzer.fake.scored.isEmpty)
    }

    /// The scores are not stored, so after a relaunch the photos of a group that has to be ranked again are
    /// scored again, and no others.
    @Test func afterARelaunchOnlyAGroupThatChangedIsScored() async throws {
        await fill()
        await bench.relaunch()
        bench.analyzer.fake.resetCounts()
        await bench.change("b") { $0.state.isFavorite = true }
        await bench.pass()
        #expect(await bench.group("a").keeper == "b")
        #expect(bench.analyzer.fake.scored.sorted() == ["a", "b", "c", "d"] && bench.analyzer.fake.printed.isEmpty)
        try await bench.check()
    }

    /// If one photo cannot be scored, the score counts for none of its group. It is tried again once per launch.
    @Test func aScoreThatIsMissingCountsForNobody() async throws {
        let burst = ["a", "b", "c"] as [ItemID]
        for (id, aesthetics) in zip(burst, [0.9, 0.5, 0.1]) {
            await bench.put(.burst(id, "one"))
            bench.analyzer.fake.set(ImageScores(aesthetics: aesthetics), for: id)
        }
        bench.analyzer.set(skip: .failed, for: "b")
        await bench.pass()
        #expect(await bench.groups.first?.ranking == ["c", "b", "a"])
        #expect(await bench.groups.first?.reason == .field(.identifier))
        #expect(await (bench.rows["a"]?.faceCount, bench.rows["b"]?.faceCount) == (0, nil))
        await bench.pass()
        #expect(bench.analyzer.fake.scored.count == 3)

        await bench.relaunch()
        await bench.pass()
        #expect(bench.analyzer.fake.scored.count == 4, "only the one that failed")
        bench.analyzer.set(skip: nil, for: "b")
        await bench.relaunch()
        await bench.pass()
        #expect(await bench.groups.first?.ranking == ["a", "b", "c"])
        #expect(await bench.groups.first?.reason == .field(.aesthetics))
    }

    /// A burst photo is never compared, so only the missing face count tells that its content changed.
    @Test func anEditedBurstPhotoIsScoredAgain() async throws {
        for id in ["a", "b"] as [ItemID] {
            await bench.put(.burst(id, "one"))
            bench.analyzer.fake.set(ImageScores(aesthetics: id == "a" ? 0.9 : 0.1), for: id)
        }
        await bench.pass()
        #expect(await bench.groups.first?.keeper == "a")
        bench.analyzer.fake.resetCounts()
        bench.analyzer.fake.set(ImageScores(aesthetics: 1), for: "b")
        await bench.put(.burst("b", "one"))
        await bench.pass()
        #expect(bench.analyzer.fake.scored == ["b"])
        #expect(await bench.groups.first?.keeper == "b")
    }

    @Test func facesAndTheUtilityFlagAreReportedWhateverGatesAreOpen() async throws {
        await bench.put(.photo("a"), look: 0)
        await bench.put(.photo("b"), look: 0)
        await bench.put(.photo("alone", at: 5000), look: 0)
        bench.analyzer.fake.set(ImageScores(aesthetics: 0, isUtility: true, faces: [0.4, 0.8]), for: "a")
        await bench.pass()
        #expect(await (bench.rows["a"]?.faceCount, bench.rows["a"]?.isUtility) == (2, true))
        #expect(await (bench.rows["b"]?.faceCount, bench.rows["b"]?.isUtility) == (0, false))
        #expect(await bench.rows["alone"]?.isUtility == nil, "the gate of the utility list is closed")

        // Once it opens, the rest is looked at, and nothing twice.
        await bench.relaunch(gates: .withUtilityList)
        bench.analyzer.fake.resetCounts()
        await bench.pass()
        await bench.pass()
        #expect(bench.analyzer.fake.scored == ["alone"])
        #expect(await bench.rows["alone"]?.isUtility == false)
    }

    /// Screenshots and the like are not analyzed, so they are not in the utility list either.
    @Test func onlyAnalyzedPhotosAreLookedAtForTheUtilityList() async throws {
        let bench = SimilarityBench(gates: .withUtilityList)
        var screenshot = LibraryItem.photo("screenshot")
        screenshot.traits = .screenshot
        await bench.put(screenshot)
        await bench.put(.photo("unreadable", at: 100), look: 0)
        bench.analyzer.set(skip: .noLocalPreview, for: "unreadable")
        await bench.put(.photo("photo", at: 200), look: 0)
        await bench.pass()
        #expect(bench.analyzer.fake.scored == ["photo"])
    }
}

extension SimilarityBench {
    func group(_ member: ItemID) -> PhotoGroup { groups.first { $0.members.contains(member) }! }
}
