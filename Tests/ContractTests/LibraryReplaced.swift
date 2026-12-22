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

    /// The app is killed at every single point while it starts over. The next launch ends where this one would have,
    /// and the user hears of everything, also of a kept copy that went missing in the old library.
    @Test func aKillWhileStartingOverLosesNothing() async throws {
        for index in 0... {
            let suite = LibraryReplaced(), bench = suite.bench
            let engine = try await suite.launch()
            try await engine.queue.deleteOriginal(replacedBy: "copy-1")
            let batch = try #require(await engine.queue.send("video")?.summary).id
            bench.library.remove(["copy-1"])
            await engine.deliver(bench.library)
            try await engine.queue.sendAndDie("a", "b", removing: false, bench.library)
            let attempt = try #require(engine.queue.updates.value.unresolved).id
            bench.library.replaceIdentifiers()

            let outside = Outside(bench)
            outside.before(.number(index)) { outside.kill() }
            _ = try await outside.launch()
            guard let call = outside.interrupted else { break }
            let place: Comment = "before call \(index), \(call)"
            let relaunched = try await bench.launch()
            let told = try bench.notices.map(\.id)
            #expect(told.count == 3 && Set(told) == [.keptItems(batch: batch), .attempt(attempt), .library], place)
            #expect(relaunched.settled.map(\.removed) == [0], place)
            #expect(relaunched.index.state.value.rows.keys.sorted() == ["a'", "b'", "c'"], place)
            #expect(relaunched.queue.updates.value.decisions.isEmpty, place)
            #expect(relaunched.queue.updates.value.locks == .open, place)
            for id in ["a", "b", "c", "video", "copy-1"] as [ItemID] {
                #expect(!bench.attempts.names(id) && !bench.copyStorage.names(id), place)
            }
        }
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

    // MARK: Limited access

    /// iOS gives no history at limited access. When nothing the app knows is in view any more, the user has chosen
    /// other photos or deleted these, and it is the same library.
    @Test(arguments: Heard.allCases, [true, false])
    func aNewSelectionIsNoDifferentLibrary(heard: Heard, isEmpty: Bool) async throws {
        var engine = try await launch()
        bench.library.setAccess(.limited)
        await engine.deliver(bench.library)
        await engine.setSharesLibrary(true)
        for id in bench.library.identifiers() { bench.library.setSelected(false, id) }
        if !isEmpty { bench.library.add(.photo("new", at: 500)) }
        _ = bench.library.takeNotices()
        engine = try await hear(heard, engine)

        #expect(engine.status.value.app.notices.isEmpty)
        #expect(engine.status.value.app.sharesLibrary == true)
        #expect(engine.index.state.value.rows.keys.sorted() == (isEmpty ? [] : ["new"]))
        #expect(engine.queue.updates.value.decisions.isEmpty)
        #expect(engine.queue.updates.value.vanished == 3)
    }

    /// Everything in the selection is deleted, and the app comes to the front before Photos has answered.
    @Test func deletingAWholeSelectionIsNoDifferentLibrary() async throws {
        bench.library.setAccess(.limited)
        let engine = try await bench.launch(holding: [.photo("a"), .photo("b", at: 60)])
        await engine.setSharesLibrary(true)
        for id in ["a", "b"] as [ItemID] { try await engine.queue.delete(id, from: .months) }
        bench.library.onPrompt { [bench] items in
            bench.library.remove(Set(items))
            await engine.enterForeground()
            return .delete
        }
        #expect(await engine.queue.send("a", "b")?.summary?.removed == 2)
        await engine.deliver(bench.library)
        #expect(engine.status.value.app.notices.isEmpty)
        #expect(engine.status.value.app.sharesLibrary == true)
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
