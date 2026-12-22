import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@Suite struct CopySmokeTests {
    let bench = QueueBench()

    @Test func copyPassesAndReplacesOriginal() async throws {
        bench.library.add(.video("v"), content: Data(repeating: 7, count: 1000))
        let (queue, maker, _) = try await bench.launchWithCopies()
        let record = try await maker.make(.video1080, of: "v")
        #expect(record.check == .passed)
        let copy = try #require(record.pairedCopy)
        #expect(bench.library[copy]?.item.fileName == "looktwice-copy--v.MOV.mov")
        try await queue.deleteOriginal(replacedBy: copy)
        guard case .opened(let list, _) = await queue.openReview(of: ["v"]) else { Issue.record("no review"); return }
        #expect(list.supports.keys.sorted() == [copy])
        #expect(list.entries[0].copies == [copy: .replacement])
        guard case .answered(let summary, _) = await queue.confirm(list.id) else { Issue.record("not sent"); return }
        #expect(summary.removed == 1)
        // The record went with the original, and the copy is known from its name alone.
        #expect(queue.updates.value.decisions.isEmpty)
        try await queue.delete(copy, from: .months)
        guard case .opened(let last, _) = await queue.openReview(of: [copy]) else { Issue.record("no review"); return }
        #expect(last.entries[0].isOnlyVersion)
    }

    @Test func editedCopyIsNoReplacement() async throws {
        bench.library.add(.video("v"), content: Data(repeating: 7, count: 1000))
        let (queue, maker, _) = try await bench.launchWithCopies()
        let copy = try #require(try await maker.make(.video1080, of: "v").pairedCopy)
        try await queue.deleteOriginal(replacedBy: copy)
        bench.library.edit(copy)
        await queue.libraryChanged(LibraryNotice(touched: [copy], kinds: [copy: .content]))
        #expect(queue.updates.value.decisions["v"]?.stale == .copyChanged)
    }

    @Test func killInsideTheSaveIsSettled() async throws {
        for stop in [SaveBehavior.Stop.beforeRequest, .beforeCommit, .afterCommit] {
            let bench = QueueBench()
            bench.library.add(.video("v"), content: Data(repeating: 7, count: 1000))
            let (queue, maker, journal) = try await bench.launchWithCopies()
            bench.library.onSave(SaveBehavior(stop: stop))
            Task { _ = try? await maker.make(.video1080, of: "v") }
            while !(maker.progress.value?.step == .saving) { await Task.yield() }
            try await Task.sleep(for: .milliseconds(50))
            #expect(queue.updates.value.locks.copying == "v")
            #expect(journal.running != nil)
            bench.library.onSave(SaveBehavior())
            let (again, settler, settled) = try await bench.launchWithCopies()
            #expect(again.updates.value.locks.copying == "v")
            #expect(await settler.settle() == false)
            #expect(again.updates.value.locks.copying == nil)
            let record = try #require(settled.records.first)
            if stop == .afterCommit {
                #expect(record.check == .passed)
                #expect(bench.library.entries.count == 2)
            } else {
                #expect(record.end == .interrupted)
                #expect(bench.library.entries.count == 1)
            }
        }
    }
}
