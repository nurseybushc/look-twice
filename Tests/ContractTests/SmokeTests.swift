import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@Suite struct SmokeTests {
    let bench = QueueBench()

    @Test func queueReviewConfirm() async throws {
        for id in ["a", "b", "c"] as [ItemID] { bench.library.add(.photo(id)) }
        let queue = try await bench.launch()
        await queue.update(groups: [.of("a", "b", "c")])
        let effect = try await queue.queueOthers(in: PhotoGroup.of("a", "b", "c").id)
        #expect(effect.queued == ["b", "c"])
        guard case .opened(let list, let held) = await queue.openReview(of: ["b", "c"]) else {
            Issue.record("The review did not open.")
            return
        }
        #expect(held.isEmpty)
        #expect(list.supports.keys.sorted() == ["a"])
        guard case .answered(let summary, _) = await queue.confirm(list.id) else {
            Issue.record("Nothing was sent.")
            return
        }
        #expect(summary.removed == 2)
        #expect(bench.library.requests == [["b", "c"]])
        #expect(queue.updates.value.decisions.isEmpty)
        #expect(await queue.confirm(list.id) == .notSent(.noOpenReview))
        // The keeper goes missing afterwards, and that is reported once.
        #expect(await queue.missingSupports().isEmpty)
        bench.library.remove(["a"])
        let notices = await queue.missingSupports()
        #expect(notices.count == 1)
        await queue.reported(notices)
        #expect(await queue.missingSupports().isEmpty)
    }

    @Test func keeperQueuedMakesGroupDecisionsStale() async throws {
        for id in ["a", "b"] as [ItemID] { bench.library.add(.photo(id)) }
        let queue = try await bench.launch()
        let group = PhotoGroup.of("a", "b")
        await queue.update(groups: [group])
        try await queue.queueOthers(in: group.id)
        try await queue.delete("a", from: .months)
        let state = queue.updates.value
        #expect(state.decisions["b"]?.stale == .keeperQueued)
        #expect(state.decisions["a"]?.stale == .lastOfGroup)
        #expect(await queue.openReview(of: ["a", "b"]) == .refused(.nothingToSend, held: ["a": .stale(.lastOfGroup), "b": .stale(.keeperQueued)]))
    }

    @Test func lateEditCancelsTheSend() async throws {
        bench.library.holdNotices()
        bench.library.add(.photo("a"))
        let queue = try await bench.launch()
        try await queue.delete("a", from: .months)
        guard case .opened(let list, _) = await queue.openReview(of: ["a"]) else { Issue.record("no review"); return }
        bench.library.edit("a")
        #expect(await queue.confirm(list.id) == .notSent(.changed(.photoChanged("a"))))
        #expect(bench.library.requests.isEmpty)
        #expect(queue.updates.value.decisions["a"]?.stale == .edited)
    }

    @Test func relaunchReconciles() async throws {
        for id in ["a", "b"] as [ItemID] { bench.library.add(.photo(id)) }
        bench.library.onPrompt { _ in .noAnswer(removing: false) }
        let queue = try await bench.launch()
        try await queue.delete("a", from: .months)
        try await queue.delete("b", from: .months)
        guard case .opened(let list, _) = await queue.openReview(of: ["a", "b"]) else { Issue.record("no review"); return }
        let sending = Task { await queue.confirm(list.id) }
        while queue.updates.value.unresolved == nil { await Task.yield() }
        await #expect(throws: DecisionRefusal.locked([.unresolvedAttempt])) { try await queue.keep("a") }
        sending.cancel()
        bench.library.setHidden(true, "a")
        let relaunched = try await bench.launch()
        #expect(relaunched.updates.value.locks.unresolved == ["a", "b"])
        let summary = try #require(await relaunched.reconcile(as: .unanswered))
        #expect(summary.removed == 0)
        #expect(summary.notCheckable == 1)
        #expect(summary.present == 1)
        #expect(relaunched.updates.value.decisions.keys.sorted() == ["b"])
        #expect(!bench.attempts.entries.contains { String(decoding: $0, as: UTF8.self).contains("opened") })
    }
}
