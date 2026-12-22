import DriverKit
import LookTwiceCore
import Testing

/// Where the app falls short with every rule switched on, each in a sequence as short as it gets. When one is mended,
/// its test fails and becomes an ordinary one, and `RandomSequences` no longer sets its fault aside.
@Suite struct KnownIssues {
    private func play(_ items: [JSON], _ events: [[JSON]]) async throws -> Play {
        try await Play.whole(["scenario": ["items": .array(items)], "events": .array(events.map(JSON.array))])
    }

    /// The favorite mark is taken off and put on again, the date is changed in between, and one notice tells of all
    /// that. The app sees a favorite with another date, which alone would leave the decision as it is, so it does not
    /// ask about the mark again. Without the new date it does.
    @Test func aNewDateHidesAMarkThatWasPutBack() async throws {
        let play = try await play(
            [["id": "a", "favorite": true]],
            [
                ["delete", "a", "override"], ["unfavorite", "a", "late"], ["set_date", "a", 5, "late"],
                ["favorite", "a"], ["freeze", ["a"]], ["confirm"],
            ])
        withKnownIssue { #expect(play.faults.last == []) }
    }
}
