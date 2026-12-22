import Foundation
import Testing

@testable import evaluate

@Suite struct ShareTests {
    /// 59 groups without an error, 93 with one, or 300 with up to eight.
    @Test(arguments: [
        (59, 59, true), (58, 58, false), (92, 93, true), (91, 92, false), (292, 300, true), (291, 300, false),
    ])
    func soManyCorrectGroupsShowA95PercentShare(correct: Int, groups: Int, areEnough: Bool) {
        #expect((Share(part: correct, whole: groups).lowerBound >= 0.95) == areEnough)
    }

    @Test func ninetyFiveOfAHundredShowLess() {
        #expect(percent(Share(part: 95, whole: 100).lowerBound) == "89.77%")
    }

    /// With nothing wrong, or with nothing but one right, the bound can be worked out by hand.
    @Test(arguments: [1, 2, 10, 59, 1000, 20_000])
    func theBoundIsTheOneByClopperAndPearson(whole: Int) {
        let root = 1 / Double(whole)
        #expect(abs(Share(part: whole, whole: whole).lowerBound - pow(0.05, root)) < 1e-9)
        #expect(abs(Share(part: 1, whole: whole).lowerBound - (1 - pow(0.95, root))) < 1e-9)
        #expect(Share(part: 0, whole: whole).lowerBound == 0)
    }

    @Test func noClaimRestsOnFewer() {
        #expect(Share.fewest(toReach: PassMark.precision) == 59)
        #expect(Share.fewest(toReach: PassMark.utility) == 29)
    }
}
