import DriverKit
import LookTwiceCore
import Testing

/// The fixed cases of both contracts, as scripts in the driver's own format. The judge watches each of them too, so a
/// case that comes out as it should has not broken a rule on the way.
@Suite struct FixedCases {
    /// When the app hears of a change in Photos: at once, or only when it looks for itself.
    enum Notice: CaseIterable {
        case onTime, late
        var word: [JSON] { self == .late ? ["late"] : [] }
    }
    /// Whether something happens while the app runs, or while it is closed.
    enum App: CaseIterable {
        case running, closed
        func during(_ event: [JSON]) -> [[JSON]] { self == .running ? [event] : [["kill"], event, ["launch"]] }
    }
    /// Whether something comes before the final review opens, or between that and Confirm.
    enum Place: CaseIterable { case beforeTheReview, beforeConfirm }

    private let video: JSON = ["id": "v", "kind": "video"]
    /// The first of the three is the keeper.
    private let lookAlikes: [JSON] = [
        ["id": "a", "look": 0, "aesthetics": 0.9], ["id": "b", "look": 0, "time": 1], ["id": "c", "look": 0, "time": 2],
    ]

    private func play(
        _ items: [JSON], _ events: [[JSON]], at place: SourceLocation = #_sourceLocation
    ) async throws -> [Step] {
        let play = try await Play.whole([
            "scenario": ["items": .array(items)], "events": .array(events.map(JSON.array)),
        ])
        #expect(play.faults.flatMap { $0 } == [], sourceLocation: place)
        return play.steps
    }

    // MARK: Pairs

    /// Copy, queue the original, queue the copy, confirm both: no batch with both halves is sent.
    @Test(arguments: ["copy-1", "v"], Place.allCases)
    func aPairQueuedOneHalfAfterTheOther(last: String, place: Place) async throws {
        var decisions: [[JSON]] = [["queue_original", "copy-1"], ["delete", "copy-1"]]
        if last == "v" { decisions.reverse() }
        decisions.insert(["freeze", ["v", "copy-1"]], at: place == .beforeTheReview ? 2 : 1)
        let steps = try await play([video], [["copy", "v", "1080"]] + decisions + [["confirm"]])
        #expect(steps.last?.app?.decisions.keys.map(\.rawValue) == [last])
        // The second decision voids a list that holds the first.
        #expect(steps.last?.app?.sent == (place == .beforeTheReview ? [ItemID(last)] : nil))
    }

    /// Access revoked and restored with a copy pair in the library: the pair is rebuilt from the copy's file name, and
    /// no batch with both halves is sent.
    @Test(arguments: App.allCases)
    func accessRevokedAndRestoredWithAPair(app: App) async throws {
        let steps = try await play(
            [video],
            [["copy", "v", "1080"]] + app.during(["access", "none"]) + app.during(["access", "full"]) + [
                ["delete", "v"], ["delete", "copy-1"], ["freeze", ["v", "copy-1"]], ["confirm"],
            ])
        let pair = try #require(steps.last?.app?.copies["copy-1"])
        #expect(pair.originals == ["v"] && pair.standing == .notChecked)
        #expect(steps.last?.app?.sent == ["copy-1"])
    }

    /// The original is edited after its copy passed: the copy is no longer offered as a replacement.
    @Test(arguments: Notice.allCases, [true, false])
    func theOriginalIsEditedAfterItsCopyPassed(notice: Notice, isQueued: Bool) async throws {
        let steps = try await play(
            [video],
            [["copy", "v", "1080"]] + (isQueued ? [["queue_original", "copy-1"]] : []) + [
                ["edit", "v"] + notice.word, ["queue_original", "copy-1", "override"], ["freeze", ["v"]], ["confirm"],
            ])
        #expect(steps.last?.app?.copies["copy-1"]?.standing == .fromEarlierVersion)
        #expect(steps[steps.count - 3].isRefused)
        #expect(steps.last?.app?.sent == nil)
    }

    /// The copy is edited between the final review and Confirm: nothing is sent.
    @Test(arguments: Notice.allCases, ["edit", "rewrite", "remove"])
    func theCopyIsEditedBeforeConfirm(notice: Notice, change: String) async throws {
        let steps = try await play(
            [video],
            [
                ["copy", "v", "1080"], ["queue_original", "copy-1"], ["freeze", ["v"]],
                [.string(change), "copy-1"] + notice.word, ["confirm"],
            ])
        #expect(steps[3].app?.list == ["v"])
        #expect(steps.last?.isRefused == true && steps.last?.app?.sent == nil)
    }

    /// A failed still copy ranks above its Live Photo: the two are not grouped, and a group decision that names the
    /// copy as keeper is not sent.
    @Test func aFailedStillCopyIsNotGroupedWithItsLivePhoto() async throws {
        let steps = try await play(
            [
                ["id": "l", "kind": "live", "look": 0], ["id": "m", "look": 0.05],
                // It has lost its favorite mark's match, and scores better than the two others.
                ["id": "c", "name": "looktwice-copy--l.HEIC.heic", "look": 0, "aesthetics": 0.9, "favorite": true],
            ],
            [["check_again", "c"]])
        #expect(steps.last?.app?.copies["c"]?.standing == .failed)
        #expect(steps.map { $0.app?.groups.map(\.members) } == [[["l", "m"]], [["l", "m"]]])
    }

    /// The second half of the case above. The copy is known as one only once its date is put right, and by then it is
    /// the keeper that a decision rests on.
    @Test(arguments: Notice.allCases, Place.allCases)
    func aGroupDecisionAgainstACopyOfThePhoto(notice: Notice, place: Place) async throws {
        var events: [[JSON]] = [["queue_others", "c"], ["freeze", ["l"]], ["confirm"]]
        events.insert(["set_date", "c", 0] + notice.word, at: place == .beforeTheReview ? 1 : 2)
        let steps = try await play(
            [
                ["id": "l", "kind": "live", "look": 0],
                ["id": "c", "name": "looktwice-copy--l.HEIC.heic", "time": 5, "look": 0, "aesthetics": 0.9],
            ], events)
        #expect(steps[1].app?.decisions["l"]?.restsOn == "c")
        #expect(steps.last?.app?.decisions["l"]?.stale != nil)
        #expect(steps.last?.isRefused == true && steps.last?.app?.sent == nil)
    }

    // MARK: Copy jobs

    /// A kill between the save and the next journal entry: the saved item is found at launch and nothing is removed.
    @Test(arguments: [("v", "1080"), ("v", "own"), ("l", "still")])
    func aKillRightAfterACopyIsSaved(original: String, kind: String) async throws {
        let steps = try await play(
            [video, ["id": "l", "kind": "live"]],
            [["copy_killed", .string(original), .string(kind), "saved"], ["launch"]])
        #expect(steps.last?.library == ["copy-1", "l", "v"])
        let copy = try #require(steps.last?.app?.copies["copy-1"])
        #expect(copy.originals == [ItemID(original)] && copy.standing == .replacement)
        #expect(steps.last?.app?.decisions.isEmpty == true && steps.last?.app?.job == nil)
    }

    /// The copy is trimmed after the save and before the recovery check: the copy fails.
    @Test(arguments: ["edit", "rewrite"])
    func theCopyIsTrimmedBeforeTheRecoveryCheck(change: String) async throws {
        let steps = try await play(
            [video],
            [
                ["copy_killed", "v", "1080", "saved"], [.string(change), "copy-1"], ["launch"],
                ["queue_original", "copy-1", "override"],
            ])
        #expect(steps.last?.app?.copies["copy-1"]?.standing == .failed)
        #expect(steps.last?.isRefused == true && steps.last?.app?.decisions.isEmpty == true)
    }

    /// The original is edited while its copy job runs: the copy fails its check.
    @Test(arguments: Notice.allCases)
    func theOriginalIsEditedWhileItsCopyJobRuns(notice: Notice) async throws {
        let steps = try await play(
            [video],
            [
                ["copy_begin", "v", "1080"], ["edit", "v"] + notice.word, ["copy_end"],
                ["queue_original", "copy-1", "override"],
            ])
        #expect(steps[2].app?.job == "v")
        #expect(steps.last?.library == ["copy-1", "v"])
        #expect(steps.last?.app?.copies["copy-1"]?.standing == .failed)
        #expect(steps.last?.isRefused == true && steps.last?.app?.decisions.isEmpty == true)
    }

    // MARK: Keepers

    /// Queue the others, then queue the keeper: the group decisions go stale and are not sent.
    @Test(arguments: Place.allCases)
    func theKeeperIsQueuedAfterTheOthers(place: Place) async throws {
        var events: [[JSON]] = [["queue_others", "a"], ["freeze", ["a", "b", "c"]], ["confirm"]]
        events.insert(["delete", "a"], at: place == .beforeTheReview ? 1 : 2)
        let steps = try await play(lookAlikes, events)
        let stale = steps.last?.app?.decisions.mapValues(\.stale)
        #expect(stale == ["a": .lastOfGroup, "b": .keeperQueued, "c": .keeperQueued])
        #expect(steps.last?.isRefused == true && steps.last?.app?.sent == nil)
    }

    /// The keeper is edited between the final review and Confirm: nothing is sent.
    @Test(arguments: Notice.allCases, ["edit", "revert", "remove", "hide"])
    func theKeeperIsEditedBeforeConfirm(notice: Notice, change: String) async throws {
        let steps = try await play(
            lookAlikes,
            [["queue_others", "a"], ["freeze", ["b", "c"]], [.string(change), "a"] + notice.word, ["confirm"]])
        #expect(steps[2].app?.list == ["b", "c"])
        #expect(steps.last?.isRefused == true && steps.last?.app?.sent == nil)
    }

    /// When a keeper goes missing, counted from Confirm.
    enum Loss: CaseIterable { case underThePrompt, underThePromptUnheard, afterwards, afterwardsUnheard, whileClosed }

    /// A keeper is removed after its batch is confirmed: it is reported once, with no promise of recovery.
    @Test(arguments: Loss.allCases)
    func aKeeperIsRemovedAfterItsBatchIsConfirmed(loss: Loss) async throws {
        let remove: [JSON] = ["remove", "a"], answer: [JSON] = ["prompt", "success"]
        let loss: [[JSON]] =
            switch loss {
            case .underThePrompt: [remove, answer]
            case .underThePromptUnheard: [remove + ["late"], answer, ["deliver"]]
            case .afterwards: [answer, remove]
            case .afterwardsUnheard: [answer, remove + ["late"], ["foreground"], ["deliver"]]
            case .whileClosed: [answer, ["kill"], remove, ["launch"]]
            }
        let steps = try await play(
            lookAlikes,
            [["queue_others", "a"], ["freeze", ["b", "c"]], ["confirm"]] + loss
                + [["foreground"], ["kill"], ["launch"], ["add", ["id": "d"]], ["wait", 31], ["foreground"]])
        #expect(steps.compactMap(\.app?.report).map(\.removed) == [2])
        #expect(steps.map(\.timesToldOfAMissingItem).reduce(0, +) == 1)
    }

    // MARK: Unresolved attempts

    /// Access cut to limited during an unresolved attempt: unseen photos are not checkable, never gone.
    @Test(arguments: App.allCases, ["limited", "none"])
    func accessCutDuringAnAttempt(app: App, access: String) async throws {
        let steps = try await play(
            [["id": "a"], ["id": "b", "selected": false]],
            [["delete", "a"], ["delete", "b"], ["freeze", ["a", "b"]], ["confirm"]]
                + app.during(["access", .string(access)]) + [["access", "full"]])
        let report = try #require(steps.compactMap(\.app?.report).first)
        #expect(report.outcome == .accessReduced && report.removed == 0)
        #expect((report.present, report.notCheckable) == (access == "limited" ? (1, 1) : (0, 2)))
        #expect(steps.last?.library == ["a", "b"] && steps.last?.app?.unresolved == nil)
    }

    /// Every identifier changed: the attempt closes as not checkable, no photo is reported as deleted, and pairs are
    /// rebuilt from file names.
    @Test(arguments: App.allCases)
    func everyIdentifierChanged(app: App) async throws {
        let steps = try await play(
            [video, ["id": "a"], ["id": "b"]],
            [["copy", "v", "1080"], ["delete", "a"], ["delete", "b"], ["freeze", ["a", "b"]], ["confirm"]]
                + app.during(["replace_ids"]))
        let last = try #require(steps.last?.app), report = try #require(last.report)
        #expect(report.outcome == .libraryReplaced)
        #expect((report.removed, report.present, report.notCheckable) == (0, 0, 2))
        #expect(last.copies.mapValues(\.originals) == ["copy-1'": ["v'"]])
        #expect(last.copies["copy-1'"]?.standing == .notChecked)
        #expect(last.decisions.isEmpty && last.notices.contains(.libraryReplaced))
    }

    /// How a request ends while one of its photos is out of view.
    enum Ending: CaseIterable { case refused, failed, unanswered, accessCut }

    /// A photo hidden during an unresolved attempt: not checkable, never removed.
    @Test(arguments: Ending.allCases, Notice.allCases)
    func aPhotoIsHiddenDuringAnAttempt(ending: Ending, notice: Notice) async throws {
        let end: [[JSON]] =
            switch ending {
            case .refused: [["prompt", "refuse"]]
            case .failed: [["prompt", "error"]]
            case .unanswered: [["prompt", "never"], ["kill"], ["launch"]]
            case .accessCut: [["access", "limited"]]
            }
        let steps = try await play(
            [["id": "a"], ["id": "b"]],
            [["delete", "a"], ["delete", "b"], ["freeze", ["a", "b"]], ["confirm"], ["hide", "b"] + notice.word] + end)
        let report = try #require(steps.last?.app?.report)
        #expect((report.removed, report.present, report.notCheckable) == (0, 1, 1))
        #expect(steps.last?.library == ["a", "b"])
    }

    /// Found by a random sequence. A photo of the request is deleted elsewhere, a cut in access closes the request, and
    /// then iOS carries it out all the same. The user was told of one missing photo, and now hears of both.
    @Test func iOSCarriesOutARequestThatIsClosed() async throws {
        let steps = try await play(
            [["id": "a"], ["id": "b"]],
            [
                ["delete", "a"], ["delete", "b"], ["freeze", ["a", "b"]], ["confirm"], ["remove", "a"],
                ["access", "limited"], ["prompt", "success"],
            ])
        #expect(steps.compactMap(\.app?.report).map(\.notCheckable) == [1, 2])
        #expect(steps.compactMap(\.app?.report).allSatisfy { $0.removed == 0 })
    }

    // MARK: Groups

    /// Three one-face photos with face scores 0.80, 0.70 and 0.60 and aesthetics scores 0.2, 0.5 and 0.8: the ranking
    /// has no loop.
    @Test func theRankingHasNoLoop() async throws {
        let photos: [(id: String, face: Double, aesthetics: Double)] = [
            ("a", 0.8, 0.2), ("b", 0.7, 0.5), ("c", 0.6, 0.8),
        ]
        for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
            // All three, and each two of them.
            for left in [nil, 0, 1, 2] {
                let items = zip(photos, order).enumerated().filter { $0.offset != left }.map { _, photo -> JSON in
                    [
                        "id": .string(photo.0.id), "look": 0, "time": .number(Double(photo.1)),
                        "faces": [.number(photo.0.face)], "aesthetics": .number(photo.0.aesthetics),
                    ]
                }
                let groups = try await play(items, [])[0].app?.groups
                #expect(groups?.map(\.keeper) == [left == 0 ? "b" : "a"])
            }
        }
    }

    /// Look-alikes half a second apart.
    private func series(_ name: String, _ count: Int, from start: Double = 0) -> [JSON] {
        (0..<count).map {
            ["id": .string("\(name)\($0)"), "look": 0, "time": .number(start + Double($0) / 2)]
        }
    }

    /// One hundred look-alikes half a second apart: nine groups of eleven.
    @Test func aHundredLookAlikes() async throws {
        let groups = try await play(series("p", 100), [])[0].app?.groups.map(\.members)
        #expect(Set(groups ?? []) == Set((0..<9).map { group in (0..<11).map { ItemID("p\(group * 11 + $0)") } }))
    }

    /// One photo added at the start of that series: the result equals a full regroup of the run.
    @Test(arguments: Notice.allCases)
    func aPhotoIsAddedAtTheStartOfTheSeries(notice: Notice) async throws {
        let first: JSON = ["id": "first", "look": 0, "time": 0], others = series("p", 100, from: 0.5)
        let steps = try await play(others, [["add", first] + notice.word, ["deliver"]])
        let regrouped = try await play([first] + others, [])[0].app?.groups
        #expect(steps[2].app?.groups == regrouped)
        #expect(steps[2].app?.groups != steps[0].app?.groups)
    }

    /// A capture date moves one photo along the timeline: both runs are regrouped, with at most 41 feature prints.
    @Test(arguments: Notice.allCases)
    func aCaptureDateMovesAPhotoToAnotherRun(notice: Notice) async throws {
        let runs = series("p", 40) + series("q", 40, from: 1000)
        var play = try await Play(["items": .array(runs)])
        let analyzer = play.run.world.analyzer
        analyzer.resetCounts()
        try await play.play(["set_date", "p15", 1010.25] + notice.word)
        try await play.play(["deliver"])
        await play.run.end()
        #expect(play.faults.flatMap { $0 } == [])
        #expect((1...41).contains(analyzer.printed.count))

        let moved = runs.map { $0["id"] == "p15" ? ["id": "p15", "look": 0, "time": 1010.25] : $0 }
        let regrouped = try await self.play(moved, [])[0].app?.groups
        #expect(play.steps[2].app?.groups == regrouped)
        #expect(play.steps[2].app?.groups != play.steps[0].app?.groups)
    }
}

extension Step {
    /// How often this step told the user that a keeper or copy of an earlier batch is gone.
    var timesToldOfAMissingItem: Int {
        let notices = app?.notices.count { if case .keptItemMissing = $0 { true } else { false } } ?? 0
        return notices + ((app?.report?.missingSupports ?? 0) > 0 ? 1 : 0)
    }
}
