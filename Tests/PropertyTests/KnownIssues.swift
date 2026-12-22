import DriverKit
import LookTwiceCore
import Testing

/// Where the app falls short with every rule switched on, each in a sequence as short as it gets. When one is mended,
/// its test fails and becomes an ordinary one, and `RandomSequences` no longer sets its fault aside.
@Suite struct KnownIssues {
    private func play(_ items: [JSON], _ events: [[JSON]]) async throws -> Play {
        try await Play.whole(["scenario": ["items": .array(items)], "events": .array(events.map(JSON.array))])
    }

    /// Photos tells of one change after the other. Having heard of one, the app writes down how far the history goes by
    /// now, and that can be past the next one. If it is killed before it hears of that, it never goes back to it.
    ///
    /// Nothing wrong is sent, because the recheck reads the library. But a copy counts as the only version while its
    /// original is there, and a group lists a photo that is gone.
    @Test func aChangeIsMissedWhoseNoticeAKillCutOff() async throws {
        let steps = try await play(
            [["id": "a"], ["id": "b", "look": 0], ["id": "c", "look": 0]],
            [
                ["add", ["id": "copy", "name": "looktwice-copy--a.HEIC.heic"], "late"], ["remove", "b", "late"],
                ["touch", "a"], ["kill"], ["launch"],
            ]
        ).steps
        let app = try #require(steps.last?.app)
        withKnownIssue { #expect(app.copies["copy"]?.originals == ["a"]) }
        withKnownIssue { #expect(app.groups.isEmpty) }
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
