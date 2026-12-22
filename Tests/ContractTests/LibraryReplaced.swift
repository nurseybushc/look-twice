import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// What the app does when Photos cannot say what changed, and how it tells a different library from one that lost
/// its history or its photos.
@Suite struct LibraryReplaced {
    let bench = EngineBench()

    enum Heard: CaseIterable { case byNotice, inForeground, atLaunch }

    // MARK: A different library

    /// Every identifier changed, with a request unanswered, a decision, and a copy pair on record. Nothing is
    /// reported as deleted, and the pair is found again by its file name.
    @Test(arguments: Heard.allCases)
    func aDifferentLibraryStartsOver(heard: Heard) async throws {
        var engine = try await launch()
        await engine.setSharesLibrary(true)
        try await engine.queue.sendAndDie("a", "b", removing: false, bench.library)
        bench.library.replaceIdentifiers()
        engine = try await hear(heard, engine)

        let summary = try #require(engine.settled.first)
        #expect(summary.outcome == .libraryReplaced)
        #expect((summary.removed, summary.present, summary.notCheckable) == (0, 0, 2))
        #expect(engine.status.value.app.notices == [.attemptSettled(summary), .libraryReplaced])

        #expect(engine.index.state.value.rows.keys.sorted() == bench.library.identifiers())
        #expect(try bench.store.rows().map(\.id).sorted() == bench.library.identifiers())
        #expect(engine.queue.updates.value.decisions.isEmpty)
        #expect(engine.queue.updates.value.locks == .open)
        #expect(engine.queue.updates.value.vanished == 0)
        #expect(engine.status.value.app.sharesLibrary == nil)
        for id in ["a", "b", "c", "video", "copy-1"] as [ItemID] {
            #expect(!bench.attempts.names(id) && !bench.copyStorage.names(id))
        }
        let pairs = engine.queue.updates.value.pairs
        #expect(pairs.originals(of: "copy-1'") == ["video'"])
        await #expect(throws: DecisionRefusal.notAReplacement(.notChecked)) {
            try await engine.queue.deleteOriginal(replacedBy: "copy-1'")
        }
        #expect(bench.library.requests == [["a", "b"]])
    }

    /// The pair is known again before the user can send anything, so both halves never go together.
    @Test func thePairHoldsInTheNewLibrary() async throws {
        _ = try await launch()
        bench.library.replaceIdentifiers()
        let engine = try await bench.launch()
        try await engine.queue.delete("video'", from: .videos)
        #expect(try await engine.queue.delete("copy-1'", from: .videos).released == ["video'"])
        await engine.queue.sendEverything()
        #expect(bench.library.requests == [["copy-1'"]])
    }

    /// Its original stayed behind in the old library, so the copy is all there is.
    @Test func aCopyWithoutItsOriginalIsTheOnlyVersion() async throws {
        _ = try await launch()
        bench.library.remove(["video"])
        bench.library.replaceIdentifiers()
        let engine = try await bench.launch()
        #expect(try engine.copyList(bench).map(\.status) == [.onlyVersion])
        try await engine.queue.delete("copy-1'", from: .videos)
        #expect(try await engine.queue.review("copy-1'").entries.map(\.isOnlyVersion) == [true])
    }

    // MARK: The same library

    /// The history is gone and the photos are not. Everything is compared again, and a change nobody saw counts as
    /// an edit.
    @Test(arguments: Heard.allCases)
    func aLostHistoryIsNoDifferentLibrary(heard: Heard) async throws {
        var engine = try await launch()
        bench.library.setDate(.distantPast, "a")
        bench.library.remove(["b"])
        bench.library.add(.photo("new", at: 500))
        _ = bench.library.takeNotices()
        bench.library.loseHistory()
        engine = try await hear(heard, engine)

        #expect(engine.status.value.app.notices.isEmpty)
        #expect(try await engine.index.state.value.rows == bench.rowsOfAFirstScan())
        #expect(engine.queue["a"]?.stale == .edited)
        #expect(engine.queue["b"] == nil)
        #expect(engine.queue["c"] != nil && engine.queue["c"]?.stale == nil)
        // The pair kept its record and its check.
        #expect(try engine.copyList(bench).map(\.status) == [.pair(.replacement)])
    }

    /// Photos sends a notice and leaves out what it is about.
    @Test func aNoticeWithoutDetailsComparesEverything() async throws {
        let engine = try await launch()
        bench.library.edit("a")
        bench.library.remove(["b"])
        bench.library.add(.photo("new", at: 500))
        _ = bench.library.takeNotices()
        await engine.libraryChanged(.withoutDetails)
        await engine.finishWork()
        #expect(try await engine.index.state.value.rows == bench.rowsOfAFirstScan())
        #expect(engine.queue["a"]?.stale == .edited)
        #expect(engine.status.value.app.notices.isEmpty)
    }

    /// The user deleted everything in Photos, and the history says so. That is not a different library.
    @Test func anEmptiedLibraryIsNoDifferentLibrary() async throws {
        var engine = try await launch()
        bench.library.remove(Set(bench.library.identifiers()))
        engine = try await bench.launch()
        #expect(engine.status.value.app.notices.isEmpty)
        #expect(engine.queue.updates.value.decisions.isEmpty)
        #expect(engine.queue.updates.value.vanished == 3)
        #expect(engine.index.state.value.rows.isEmpty)
    }

    // MARK: Steps

    private func launch() async throws -> ReviewEngine {
        let engine = try await bench.launch(holding: [
            .photo("a"), .photo("b", at: 60), .photo("c", at: 120), .video("video", at: 300),
        ])
        _ = try await engine.copies.make(.video1080, of: "video")
        await engine.deliver(bench.library)
        for id in ["a", "b", "c"] as [ItemID] { try await engine.queue.delete(id, from: .months) }
        return engine
    }

    private func hear(_ heard: Heard, _ engine: ReviewEngine) async throws -> ReviewEngine {
        switch heard {
        case .byNotice:
            await engine.libraryChanged(.withoutDetails)
            await engine.finishWork()
        case .inForeground:
            await engine.enterForeground()
            await engine.finishWork()
        case .atLaunch: return try await bench.launch()
        }
        return engine
    }
}

extension EngineBench {
    /// The index as an app that knows nothing yet builds it from the library as it is now.
    func rowsOfAFirstScan() async throws -> [ItemID: AssetRow] {
        var parts = parts()
        parts.store = MemoryStore()
        parts.attemptJournal = MemoryJournal()
        parts.copyJournal = MemoryJournal()
        return try await launch(parts).index.state.value.rows
    }
}
