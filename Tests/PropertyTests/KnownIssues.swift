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

    /// The favorite mark is taken off and put on again before the app looks. It finds the photo as it was when the user
    /// overrode the mark, and does not ask again.
    @Test func anOverrideOutlivesItsProtection() async throws {
        let play = try await play(
            [["id": "a", "favorite": true]],
            [
                ["delete", "a", "override"], ["unfavorite", "a", "late"], ["favorite", "a"], ["freeze", ["a"]],
                ["confirm"],
            ])
        withKnownIssue { #expect(play.faults.last == []) }
    }
}
