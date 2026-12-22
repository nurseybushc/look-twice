import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import LookTwiceStore
import Testing

/// The queue and the engine on real files: kills, writes that fail, and access that comes and goes.
@Suite struct StoredSessionTests {
    private let bench: StoredBench

    init() throws { bench = try StoredBench() }

    // MARK: Kills

    @Test func queueGoesOnAfterAKillAtAnyStep() async throws {
        for (second, id) in ["a", "b", "c", "d", "e"].enumerated() {
            bench.library.add(.photo(ItemID(id), at: Double(second)))
        }
        let group = PhotoGroup.of("a", "b", "c"), other = PhotoGroup.of("d", "e")
        let steps: [(DeleteQueue) async throws -> Void] = [
            { await $0.update(groups: [group, other]) }, { try await $0.queueOthers(in: group.id) },
            { try await $0.makeKeeper("b", in: group.id) }, { try await $0.queueOthers(in: group.id) },
            { try await $0.delete("b", from: .compare) }, { try await $0.keep("b") },
            { try await $0.queueOthers(in: group.id) }, { try await $0.keepAll(in: other.id) },
            { try await $0.delete("d", from: .months) }, { await $0.leaveOut(true, ["d"]) },
        ]
        var queue = try await bench.launchQueue()
        for (number, step) in steps.enumerated() {
            try await step(queue)
            let shown = queue.updates.value
            queue = try await bench.launchQueue()
            #expect(queue.updates.value == shown, "after step \(number)")
        }
        #expect(queue.updates.value.decisions.values.map(\.stale) == [nil, nil, nil])

        // A request that never gets its answer is still open after a kill, and nothing else is sent until it is closed.
        bench.library.onPrompt { _ in .noAnswer(removing: true) }
        let list = try await queue.review(["a", "c"])
        Task { [queue] in await queue.confirm(list) }
        try #require(await eventually { !bench.library.requests.isEmpty })
        queue = try await bench.launchQueue()
        #expect(queue.updates.value.unresolved?.items == ["a", "c"])
        #expect(await queue.confirm(try await queue.review(["d"])) == .notSent(.attemptUnresolved))
        let summary = try #require(await queue.reconcile(as: .unanswered))
        #expect((summary.removed, summary.present, summary.notCheckable) == (0, 0, 2))

        // Closed is closed, and the keeper it rested on is still watched.
        queue = try await bench.launchQueue()
        #expect(queue.updates.value.unresolved == nil)
        #expect(await queue.reconcile(as: .unanswered) == nil)
        #expect(queue.updates.value.decisions.keys.sorted() == ["d"])
        bench.library.remove(["b"])
        #expect(await queue.missingSupports().count == 1)
        #expect(bench.library.requests == [["a", "c"]])
    }

    /// The user's choice of what goes into the next batch lasts as long as the decision does.
    @Test func whatIsLeftOutOfTheNextBatchIsBackInWhenItIsQueuedAgain() async throws {
        bench.library.add(.photo("a"))
        try await bench.launchQueue().delete("a", from: .months)
        await (try await bench.launchQueue()).leaveOut(true, ["a", "not queued"])
        let queue = try await bench.launchQueue()
        #expect(queue.updates.value.decisions.mapValues(\.isLeftOut) == ["a": true])
        await queue.leaveOut(false, ["a"])
        #expect(queue.updates.value.decisions["a"]?.isLeftOut == false)

        await queue.leaveOut(true, ["a"])
        try await queue.keep("a")
        try await queue.delete("a", from: .months)
        #expect(queue.updates.value.decisions["a"]?.isLeftOut == false)
    }

    @Test func engineGoesOnAfterAKillAtAnyStep() async throws {
        bench.library.holdNotices()
        for id in ["a", "b"] as [ItemID] { bench.library.add(.photo(id)) }
        bench.library.add(.video("v"), content: Data(repeating: 7, count: 1000))
        let month = YearMonth(year: 2024, month: 10)
        func copy(_ engine: ReviewEngine) throws -> ItemID {
            try #require(engine.queue.updates.value.pairs.originalsByCopy.first { $0.value == ["v"] }?.key)
        }
        let steps: [(ReviewEngine) async throws -> Void] = [
            { await $0.setReviewed(true, ["a"], in: month) }, { await $0.setSharesLibrary(false) },
            { await $0.setLevel(.strict) }, { try await $0.measure("a") },
            { _ = try await $0.copies.make(.video1080, of: "v") },
            { try await $0.queue.deleteOriginal(replacedBy: copy($0)) },
            { try await $0.queue.delete("a", from: .months) }, { [bench] _ in bench.library.edit("a") },
        ]
        var engine = try await bench.launch()
        for (number, step) in steps.enumerated() {
            try await step(engine)
            await engine.deliver(bench.library)
            let (rows, queue) = (engine.index.state.value.rows, engine.queue.updates.value)
            engine = try await bench.launch()
            #expect(engine.index.state.value.rows == rows, "after step \(number)")
            #expect(engine.queue.updates.value == queue, "after step \(number)")
        }
        let app = try #require(try SwiftDataStore(file: bench.data.store).appState())
        #expect(app.months == [month: MonthProgress(reviewed: ["a"])])
        #expect((app.sharesLibrary, app.level) == (false, .strict))
        #expect(engine.queue.updates.value.decisions["a"]?.stale == .edited)
        #expect(engine.queue.updates.value.decisions["v"]?.replacedBy?.item == (try copy(engine)))
    }

    /// The index asks Photos only for what changed, and nothing changed about this photo.
    @Test func rowThatCannotBeReadIsBackAfterTheLaunch() async throws {
        for id in ["a", "b", "c"] as [ItemID] { bench.library.add(.photo(id)) }
        let rows = try await bench.launch().index.state.value.rows
        #expect(rows.count == 3)
        try sql("UPDATE ZSTOREDRECORD SET ZJSON = X'00' WHERE ZKEY = 'row/b'", in: bench.data.store)
        #expect(try await bench.launch().index.state.value.rows == rows)
        #expect(try await bench.launch().index.state.value.rows == rows)
    }

    // MARK: Writes that fail

    #if os(macOS)
    /// In a process of its own, because the limit that makes the writes fail holds for all of it.
    @Test func nothingIsSentWhileNothingCanBeWritten() async {
        await #expect(processExitsWith: .success) {
            let bench = try StoredBench()
            bench.library.holdNotices()
            for id in ["a", "b"] as [ItemID] { bench.library.add(.photo(id)) }
            let engine = try await bench.launch()
            try await engine.queue.delete("a", from: .months)
            let list = try await engine.queue.review(["a"])

            limitFiles(to: 0)
            #expect(await engine.queue.confirm(list) == .notSent(.journalFailed))
            #expect(bench.library.requests.isEmpty)
            #expect(engine.queue.updates.value.unresolved == nil)
            try await engine.queue.delete("b", from: .months)
            #expect(engine.queue.updates.value.isUnsaved)
            bench.library.add(.photo("c"))
            await engine.deliver(bench.library)
            #expect(await !engine.index.isSaved)

            // The next change writes everything that was missed.
            limitFiles(to: nil)
            try await engine.queue.keep("a")
            #expect(!engine.queue.updates.value.isUnsaved)
            let relaunched = try await bench.launch()
            #expect(relaunched.queue.updates.value.decisions.keys.sorted() == ["b"])
            #expect(relaunched.index.state.value.rows.keys.sorted() == ["a", "b", "c"])
        }
    }
    #endif

    // MARK: Access and privacy

    @Test func revokedAccessLeavesNothingOnDiskButCounts() async throws {
        bench.library.holdNotices()
        for id in ["photo 1", "photo 2", "photo 3"] as [ItemID] { bench.library.add(.photo(id)) }
        bench.library.add(.video("clip"), content: Data(repeating: 7, count: 1000))
        var engine = try await bench.launch()
        let copy = try #require(try await engine.copies.make(.video1080, of: "clip").pairedCopy)
        for id in ["photo 1", "photo 2"] as [ItemID] { try await engine.queue.delete(id, from: .months) }
        _ = await engine.queue.confirm(try await engine.queue.review(["photo 1"]))
        await engine.setReviewed(true, ["photo 3"], in: YearMonth(year: 2024, month: 10))
        await engine.deliver(bench.library)
        #expect(try !bench.folder.files(holding: "photo 3").isEmpty)

        bench.library.setAccess(.declined)
        await engine.deliver(bench.library)
        for trace in ["photo ", "clip", copy.rawValue, "looktwice-copy"] {
            #expect(try bench.folder.files(holding: trace) == [], "\(trace)")
        }
        #expect(try bench.folder.files(holding: "\"removed\":1") == ["LookTwice/attempts.journal"])

        // The same engine goes on, and a later launch finds the same.
        bench.library.setAccess(.full)
        await engine.deliver(bench.library)
        for _ in 0..<2 {
            #expect(engine.index.state.value.rows.keys.sorted() == ["clip", copy, "photo 2", "photo 3"].sorted())
            #expect(engine.queue.updates.value.pairs.isCopy(copy, of: "clip"))
            #expect(engine.queue.updates.value.decisions.isEmpty)
            engine = try await bench.launch()
        }
    }

    @Test func nothingOfAReplacedLibraryStaysOnDisk() async throws {
        bench.library.holdNotices()
        for id in ["photo 1", "photo 2"] as [ItemID] { bench.library.add(.photo(id)) }
        let engine = try await bench.launch()
        try await engine.queue.delete("photo 1", from: .months)
        #expect(try !bench.folder.files(holding: "\"photo 1\"").isEmpty)
        bench.library.replaceIdentifiers()
        let relaunched = try await bench.launch()
        #expect(relaunched.status.value.app.notices == [.libraryReplaced])
        #expect(relaunched.index.state.value.rows.keys.sorted() == ["photo 1'", "photo 2'"])
        for id in ["photo 1", "photo 2"] { #expect(try bench.folder.files(holding: "\"\(id)\"") == []) }
    }

    @Test func namesAndScoresStayOutOfTheFiles() async throws {
        bench.library.holdNotices()
        for (id, second) in [("a", 0), ("b", 1)] as [(ItemID, Double)] {
            bench.library.add(.photo(id, at: second, name: "Passport \(id).HEIC"))
            bench.analyzer.set(look: 0.5 + second / 100, for: id)
            bench.analyzer.set(ImageScores(aesthetics: 0.123_456 + second), for: id)
        }
        bench.library.add(.video("v", name: "Clip.MOV"), content: Data(repeating: 7, count: 1000))
        let engine = try await bench.launch()
        _ = try await engine.copies.make(.video1080, of: "v")
        try await engine.queue.delete("a", from: .groups)
        await engine.deliver(bench.library)
        #expect(try bench.folder.files(holding: "Passport") == [])
        #expect(try bench.folder.files(holding: ".123456") == [])
        // Only a copy's name is kept, because it names the original.
        #expect(try !bench.folder.files(holding: "looktwice-copy--Clip.MOV.mov").isEmpty)
    }
}

extension DeleteQueue {
    /// Opens the final review of these, and names the list it froze.
    fileprivate func review(_ items: [ItemID]) throws -> Snapshot.ID {
        _ = openReview(of: items)
        return try #require(updates.value.openReview)
    }
}
