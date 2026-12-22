import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@Suite struct EngineSmokeTests {
    let bench = EngineBench()

    @Test func accessCutDuringAnAttempt() async throws {
        bench.library.holdNotices()
        for id in ["a", "b", "c"] as [ItemID] { bench.library.add(.photo(id)) }
        let engine = try await bench.launch()
        #expect(engine.index.state.value.rows.count == 3)
        for id in ["a", "b"] as [ItemID] { try await engine.queue.delete(id, from: .months) }
        guard case .opened(let list, _) = await engine.openReview(of: ["a", "b"]) else { Issue.record("no review"); return }
        bench.library.onPrompt { _ in .noAnswer(removing: false) }
        Task { await engine.queue.confirm(list.id) }
        while engine.queue.updates.value.unresolved == nil { await Task.yield() }
        bench.library.setSelected(false, "a")
        bench.library.setAccess(.limited)
        await engine.deliver(bench.library)
        #expect(engine.queue.updates.value.unresolved == nil)
        guard case .attemptSettled(let summary) = engine.status.value.app.notices.first else { Issue.record("no notice"); return }
        #expect(summary.outcome == .accessReduced)
        #expect((summary.removed, summary.present, summary.notCheckable) == (0, 1, 1))
        #expect(engine.index.state.value.rows.keys.sorted() == ["b", "c"])
        #expect(engine.queue.updates.value.decisions.keys.sorted() == ["b"])
        // Losing access altogether erases everything but the counts.
        bench.library.setAccess(.declined)
        await engine.deliver(bench.library)
        #expect(engine.index.state.value.rows.isEmpty)
        #expect(try bench.store.decisions().isEmpty)
        #expect(engine.status.value.app.notices.count == 1)
    }

    @Test func pairSurvivesTheStore() async throws {
        bench.library.holdNotices()
        bench.library.add(.video("v"), content: Data(repeating: 7, count: 1000))
        let engine = try await bench.launch()
        let copy = try #require(try await engine.copies.make(.video1080, of: "v").pairedCopy)
        bench.library.setAccess(.declined)
        await engine.deliver(bench.library)
        bench.library.setAccess(.full)
        await engine.deliver(bench.library)
        #expect(engine.queue.updates.value.pairs.isCopy(copy, of: "v"))
        await #expect(throws: DecisionRefusal.notAReplacement(.notChecked)) {
            try await engine.queue.deleteOriginal(replacedBy: copy)
        }
        try await engine.queue.delete("v", from: .videos)
        #expect(try await engine.queue.delete(copy, from: .videos).released == ["v"])
        #expect(try await engine.copies.checkAgain(copy).check == .passed)
        #expect(try await engine.queue.deleteOriginal(replacedBy: copy).released == [copy])
    }

    @Test func everyIdentifierChanged() async throws {
        bench.library.holdNotices()
        for id in ["a", "b"] as [ItemID] { bench.library.add(.photo(id)) }
        let engine = try await bench.launch()
        try await engine.queue.delete("a", from: .months)
        guard case .opened(let list, _) = await engine.openReview(of: ["a"]) else { Issue.record("no review"); return }
        bench.library.onPrompt { _ in .noAnswer(removing: false) }
        Task { await engine.queue.confirm(list.id) }
        while engine.queue.updates.value.unresolved == nil { await Task.yield() }
        await engine.setSharesLibrary(true)
        bench.library.replaceIdentifiers()
        let relaunched = try await bench.launch()
        let notices = relaunched.status.value.app.notices
        #expect(notices.contains(.libraryReplaced))
        #expect(notices.contains { if case .attemptSettled(let s) = $0 { s.notCheckable == 1 && s.removed == 0 } else { false } })
        #expect(relaunched.index.state.value.rows.keys.sorted() == ["a'", "b'"])
        #expect(relaunched.status.value.app.sharesLibrary == nil)
        #expect(relaunched.queue.updates.value.decisions.isEmpty)
    }
}
