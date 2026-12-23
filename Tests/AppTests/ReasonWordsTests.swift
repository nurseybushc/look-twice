import LookTwiceCore
import Testing

@testable import LookTwice

/// Why one photo of a group is its keeper.
@Suite struct ReasonWordsTests {
    /// The last two fields of the ranking only break ties, so their words must not call one photo better.
    @Test(arguments: RankField.allCases) func onlyATieIsCalledLevel(field: RankField) {
        let reason = PhotoGroup.Reason.field(field)
        for line in [reason.keeperLine, reason.otherLine] {
            #expect(String(localized: line).contains("level") == [.captureTime, .identifier].contains(field))
        }
    }

    /// Everywhere else in the app, marked means marked for deletion.
    @Test func aFavoriteIsNotCalledMarked() {
        let reason = PhotoGroup.Reason.field(.marked)
        for line in [reason.keeperLine, reason.otherLine] { #expect(!String(localized: line).contains("marked")) }
    }

    @Test func theUsersOwnChoiceIsCalledThat() {
        for line in [PhotoGroup.Reason.chosenByUser.keeperLine, PhotoGroup.Reason.chosenByUser.otherLine] {
            #expect(String(localized: line).hasPrefix("You chose"))
        }
    }
}
