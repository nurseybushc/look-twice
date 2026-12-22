import LookTwiceCore
import Testing

@testable import LookTwice

/// Why one photo of a group is its keeper.
@Suite struct ReasonWordsTests {
    /// The last two fields of the ranking only break ties, so their words must not call one photo better.
    @Test(arguments: RankField.allCases) func onlyATieIsCalledLevel(field: RankField) {
        let isTie = field == .captureTime || field == .identifier
        let reason = PhotoGroup.Reason.field(field)
        for line in [reason.keeperLine, reason.otherLine] {
            #expect(String(localized: line).contains("level") == isTie)
        }
    }
}
