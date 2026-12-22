import Bench
import Foundation
import LookTwiceCore
import Testing

@testable import evaluate

/// Sets whose result can be counted by hand.
@Suite struct JudgingTests {
    private var set = HandmadeSet()

    /// Photos closer than this look alike to the app.
    private let threshold = 0.1

    private func tally() async throws -> Tally {
        let measured = try await set.measured()
        return measured.tally(try await measured.groups(under: threshold).map(\.members))
    }

    private func level(_ level: GroupingLevel, floor: Double? = nil) async throws -> Verdict {
        let settings = Settings(levels: [level: threshold], usefulnessFloor: floor)
        return try #require(try await set.measured().levelVerdicts(settings).first)
    }

    private func other(_ gate: String, faceBandWidth: Double? = nil) async throws -> Verdict {
        // Both levels form the same groups, and what is in them counts once.
        let settings = Settings(levels: [.strict: threshold, .standard: 2 * threshold], faceBandWidth: faceBandWidth)
        return try #require(try await set.measured().otherVerdicts(settings).first { $0.gate == gate })
    }

    // MARK: Groups

    /// The app compares a photo with the next ten only, so a long series falls into groups. What that costs is known.
    @Test mutating func aHundredLookAlikesAreNineCorrectGroupsOfEleven() async throws {
        for number in 100..<200 { set.add("\(number)", at: Double(number) / 2, look: 0, lookAlikes: "series") }
        let tally = try await tally()
        #expect("\(tally.correct)" == "9 of 9" && tally.mixed.isEmpty)
        #expect("\(tally.surfaced)" == "90 of 99")
        #expect("\(tally.pairs)" == "495 of 4950")
    }

    /// A protected photo is not one a person could remove, but it is one that stays.
    @Test mutating func protectedPhotosAreNeitherOfferedNorSurfaced() async throws {
        for number in 0..<5 {
            set.add("a\(number)", at: Double(number), look: 0, lookAlikes: "a") {
                $0.isFavorite = number == 1
                $0.isEdited = number == 3
            }
        }
        #expect("\(try await tally().surfaced)" == "3 of 3")
        // All three beside the RAW photo could go. It is in no group, so one of them is a keeper.
        for number in 0..<4 {
            set.add("b\(number)", at: Double(100 + number), look: 0, lookAlikes: "b") {
                $0.files[0].isRAW = number == 0
            }
        }
        #expect("\(try await tally().surfaced)" == "5 of 6")
        for number in 0..<3 { set.add("c\(number)", at: Double(200 + number), look: 0, lookAlikes: "c") }
        #expect("\(try await tally().surfaced)" == "7 of 8")
        #expect("\(try await tally().correct)" == "3 of 3")
    }

    @Test(arguments: [nil, "b"])
    mutating func aGroupIsWrongAsSoonAsOnePairIs(others: String?) async throws {
        for number in 0..<3 { set.add("a\(number)", at: Double(number), look: 0, lookAlikes: "a") }
        set.add("other", at: 3, look: 0, lookAlikes: others)
        let tally = try await tally()
        #expect("\(tally.correct)" == "0 of 1" && tally.wrong == [["a0", "a1", "a2", "other"]])
        // It surfaces nothing, though three of its pairs are look-alikes. All of it is one scene.
        #expect("\(tally.surfaced)" == "0 of 2" && "\(tally.pairs)" == "3 of 3")
        #expect(tally.mixed.isEmpty)
    }

    @Test mutating func twoPhotosThatAreNobodysLookAlikesAreNoPair() async throws {
        set.add("one", at: 0, look: 0)
        set.add("two", at: 1, look: 0)
        #expect("\(try await tally().correct)" == "0 of 1")
    }

    @Test mutating func aBurstCountsForNoLevel() async throws {
        set.addLookAlikes(1, of: 2)
        for number in 0..<5 { set.add("burst\(number)", at: Double(number), look: 0) { $0.burst = "burst" } }
        #expect("\(try await tally().correct)" == "1 of 1")
    }

    // MARK: Levels

    @Test(arguments: [(59, 0, true), (93, 1, true), (92, 1, false)])
    mutating func aLevelPassesByItsLowerBound(groups: Int, wrong: Int, passes: Bool) async throws {
        set.addLookAlikes(groups - wrong, of: 2)
        for number in 0..<wrong {
            for name in ["x", "y"] { set.add("\(name)\(number)", at: Double(-1000 * (number + 1)), look: -1) }
        }
        let verdict = try await level(.strict)
        #expect(verdict.passes == passes && verdict.gaps.isEmpty)
        let outcome = passes ? "passes" : "does not pass: too many of its groups are wrong"
        #expect(verdict.description == "level-strict \(outcome).\n    \"result\": \"\(verdict.result)\",\n")
        #expect(verdict.result.hasPrefix("\(groups - wrong) of \(groups) groups are correct"))
        #expect(verdict.result.hasSuffix(" Wrong: x0 + y0.") == (wrong == 1))
    }

    @Test mutating func aSetWithTooFewGroupsHasNoResult() async throws {
        set.addLookAlikes(58, of: 3)
        for level in GroupingLevel.allCases {
            let verdict = try await self.level(level, floor: 0.5)
            #expect(!verdict.passes)
            #expect(verdict.gaps == ["it has 58 groups, and no claim can rest on fewer than 59"])
            #expect(verdict.description.hasPrefix("level-\(level.rawValue) cannot be judged: it has 58 groups"))
            #expect(!verdict.description.contains("result"))
        }
    }

    @Test(arguments: [300, 100, 0])
    mutating func oneGroupThatMixesScenesFailsEveryLevel(others: Int) async throws {
        set.addLookAlikes(others, of: 2)
        set.add("tree", at: -1, look: -9, scene: "a tree")
        set.add("cat", at: -2, look: -9, scene: "a cat")
        for level in GroupingLevel.allCases {
            let verdict = try await self.level(level, floor: 0.5)
            #expect(verdict.description.hasPrefix("level-\(level.rawValue) does not pass: a group mixes scenes.\n"))
        }
    }

    /// Of 100 photos that could go, 60 are in the groups.
    @Test(arguments: [(0.6, true), (0.601, false)])
    mutating func standardHasToReachItsFloorAsWell(floor: Double, passes: Bool) async throws {
        set.addLookAlikes(60, of: 2)
        for number in 1...40 {
            for look in [-1.0, -2] {
                set.add("\(number)\(look)", at: Double(-1000 * number), look: look, lookAlikes: "far\(number)")
            }
        }
        #expect(try await level(.standard, floor: floor).passes == passes)
        #expect(try await level(.strict, floor: floor).passes)
        #expect(try await level(.standard).passes == false)
    }

    /// Protected photos alone could fill a set, and then the floor would mean nothing.
    @Test mutating func usefulnessCountsFromAHundredPhotos() async throws {
        set.addLookAlikes(99, of: 2)
        #expect(try await level(.standard, floor: 0.5).gaps == ["the set offers 99 photos to remove, and it takes 100"])
        #expect(try await level(.relaxed).passes)
    }

    // MARK: Keepers

    /// Two photos with one face each: `sharp` has the better face, and `pretty` the better picture.
    private mutating func addPortraits(_ number: Int, chosen: String, facesInPretty: [Double] = [0.3]) {
        for (name, scores) in [
            ("sharp", ImageScores(aesthetics: 0, faces: [0.9])),
            ("pretty", ImageScores(aesthetics: 1, faces: facesInPretty)),
        ] {
            set.add(
                "\(name)\(number)", at: Double(1000 * number), look: 0, lookAlikes: "\(number)",
                isKeeper: name == chosen, scores: scores)
        }
    }

    @Test mutating func theFaceBandHasToAgreeWithAPersonAtLeastAsOften() async throws {
        addPortraits(0, chosen: "sharp")
        #expect(
            try await other("face-band", faceBandWidth: 0.2).gaps
                == ["no group has photos with different numbers of faces"])
        addPortraits(1, chosen: "pretty", facesInPretty: [0.3, 0.3])
        let better = try await other("face-band", faceBandWidth: 0.2)
        #expect(better.passes)
        #expect(better.result.contains("in 2 of 2 with the band and in 1 of 2 without it"))
        #expect(better.result.contains("ignored in 1 of 1 groups"))

        addPortraits(2, chosen: "pretty")
        #expect(try await other("face-band", faceBandWidth: 0.2).passes)
        addPortraits(3, chosen: "pretty")
        let worse = try await other("face-band", faceBandWidth: 0.2)
        #expect(worse.faults == ["the keeper is a person's choice less often with the band"])
    }

    @Test mutating func aFaceBandNeedsAGroupInWhichItCounts() async throws {
        addPortraits(0, chosen: "nobody")
        addPortraits(1, chosen: "pretty", facesInPretty: [0.3, 0.3])
        #expect(
            try await other("face-band", faceBandWidth: 0.2).gaps
                == ["no group has the same faces in every photo and a keeper a person chose"])
    }

    /// One face may have gone undetected, so the photo would look stronger than it is.
    @Test mutating func aBandThatCountsWhereFaceCountsDifferIsAFault() async throws {
        addPortraits(0, chosen: "sharp")
        addPortraits(1, chosen: "pretty", facesInPretty: [0.3, 0.3])
        func groups(_ first: [ItemID], _ second: [ItemID]) -> [PhotoGroup.ID: PhotoGroup] {
            let groups = [PhotoGroup.of(first), PhotoGroup.of(second)]
            return Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        }
        let plain = groups(["pretty0", "sharp0"], ["pretty1", "sharp1"])
        let banded = groups(["sharp0", "pretty0"], ["sharp1", "pretty1"])
        let verdict = try await set.measured().faceBand(banded, plain)
        #expect(verdict.faults.last == "the band counted where the face counts differ")
    }

    @Test mutating func keepersAreComparedOnlyWhereAPersonChoseOneThatIsThere() async throws {
        addPortraits(0, chosen: "pretty")
        addPortraits(1, chosen: "sharp")
        addPortraits(2, chosen: "nobody")
        // The chosen photo is in no group.
        for (number, look) in [0.0, 0, 5].enumerated() {
            set.add("far\(number)", at: Double(9000 + number), look: look, lookAlikes: "far", isKeeper: look == 5)
        }
        let measured = try await set.measured()
        #expect("\(measured.agreement(try await measured.groups(under: threshold)))" == "1 of 2")
        #expect("\(measured.agreement(try await measured.groups(under: threshold, faceBandWidth: 0.2)))" == "1 of 2")
    }

    /// What goes into a gate's file, word for word.
    @Test mutating func theResultOfALevelNamesEveryNumber() async throws {
        addPortraits(0, chosen: "sharp")
        set.add("blurred", at: 1, look: 1, lookAlikes: "0")
        set.add("raw", at: 2, look: 0) { $0.files[0].isRAW = true }
        let settings = Settings(levels: [.strict: threshold], faceBandWidth: 0.2)
        #expect(try await set.measured().levelVerdicts(settings).map(\.result) == [
            """
            1 of 1 groups are correct, so the share is above 5.00% with 95% confidence. 0 mix scenes. 1 of 2 removable \
            photos are surfaced (50.00%), 1 of 3 pairs of look-alikes share a group, and 3 of 4 photos were analyzed. \
            The keeper is a person's choice in 1 of 1 groups, and in 0 of 1 without the face band.
            """
        ])
    }

    // MARK: Only here

    /// Adds groups in which Vision finds a second face that the keeper does not have.
    private mutating func addLines(_ count: Int, counted: Int?) {
        for number in 0..<count {
            let name = "\(counted ?? -1)-\(number)"
            let second = Double(set.items.count * 1000)
            set.add(
                "keeper\(name)", at: second, look: 0, lookAlikes: name,
                scores: ImageScores(aesthetics: 1, faces: [0.5]))
            set.add(
                "photo\(name)", at: second, look: 0, lookAlikes: name, counted: .some(counted),
                scores: ImageScores(aesthetics: 0, faces: [0.5, 0.5]))
        }
    }

    @Test(arguments: [(16, 4, true), (15, 5, false)])
    mutating func fourOfFiveOnlyHereLinesHaveToBeRight(right: Int, wrong: Int, passes: Bool) async throws {
        addLines(right, counted: 2)
        addLines(wrong, counted: 1)
        let verdict = try await other("only-here")
        #expect(verdict.passes == passes && verdict.gaps.isEmpty)
        #expect(verdict.result.hasPrefix("\(right) of 20 lines are right"))
        #expect(verdict.result.contains("photo1-0 + keeper1-0"))
    }

    @Test mutating func onlyHereTakesTwentyLinesThatAPersonHasCounted() async throws {
        addLines(19, counted: 2)
        #expect(try await other("only-here").gaps == ["it shows 19 lines, and it takes 20"])
        addLines(1, counted: nil)
        #expect(try await other("only-here").gaps == ["nobody has counted the faces in photo-1-0"])
    }

    // MARK: Utility images

    @Test(arguments: [(29, 0, true), (45, 1, true), (44, 1, false)])
    mutating func theUtilityFlagPassesByItsLowerBound(right: Int, wrong: Int, passes: Bool) async throws {
        for number in 0..<right + wrong {
            set.add(
                "flagged\(number)", at: Double(1000 * number), look: 0, isUtility: number >= wrong,
                scores: ImageScores(aesthetics: 0, isUtility: true))
        }
        // The app is not judged by what it misses.
        set.add("missed", at: -1000, look: 0, isUtility: true)
        let verdict = try await other("utility-list")
        #expect(verdict.passes == passes && verdict.gaps.isEmpty)
        #expect(verdict.result.contains("Wrong: flagged0.") == (wrong == 1))
    }

    @Test mutating func theUtilityFlagTakesTwentyNinePhotos() async throws {
        for number in 0..<28 {
            set.add(
                "\(number)", at: Double(1000 * number), look: 0, isUtility: true,
                scores: ImageScores(aesthetics: 0, isUtility: true))
        }
        #expect(
            try await other("utility-list").gaps
                == ["28 photos carry the flag, and no claim can rest on fewer than 29"])
    }
}
