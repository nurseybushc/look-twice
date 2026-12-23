import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Copy rule 6: a copy job runs only with full Photos access, one at a time, in the foreground.
@Suite struct C6OneJobFullAccess {
    let bench = QueueBench()

    @Test(arguments: PhotosAccess.allCases)
    func noJobStartsBelowFullAccess(access: PhotosAccess) async throws {
        bench.library.add(.video("video"), content: .file)
        let (queue, maker, journal) = try await bench.launchWithCopies()
        bench.library.setAccess(access)
        guard access != .full else {
            #expect(try await maker.make(.video1080, of: "video").check == .passed)
            return
        }
        await #expect(throws: CopyRefusal.needsFullAccess) { try await maker.offer(for: "video") }
        await #expect(throws: CopyRefusal.needsFullAccess) { try await maker.make(.video1080, of: "video") }
        // The queue starts jobs, so it looks for itself.
        await #expect(throws: CopyRefusal.needsFullAccess) {
            try await queue.beginCopy(of: "video", as: .video1080)
        }
        #expect(journal.records.isEmpty)
        #expect(bench.library.entries.count == 1)
    }

    /// Access is cut while the file is being written, and the app has not heard of it.
    @Test func nothingIsSavedBelowFullAccess() async throws {
        let bench = EngineBench(), outside = Outside(bench)
        bench.library.add(.video("video"), content: .file)
        let engine = try await outside.launch()
        bench.library.holdNotices()
        outside.before(.named("written")) { bench.library.setAccess(.limited) }
        #expect(try await engine.copies.make(.video1080, of: "video").end == .interrupted)
        #expect(!outside.calls.contains("save"))
        #expect(bench.library.entries.count == 1)
    }

    @Test func aSecondJobIsRefusedWhileOneRuns() async throws {
        let bench = EngineBench(), outside = Outside(bench)
        for id in ["first", "second"] as [ItemID] { bench.library.add(.video(id), content: .file) }
        let engine = try await outside.launch()
        outside.before(.named("write")) {} then: {
            await #expect(throws: CopyRefusal.anotherJobRuns) { try await engine.copies.make(.video1080, of: "second") }
            #expect(engine.queue.updates.value.locks.copying == "first")
        }
        #expect(try await engine.copies.make(.video1080, of: "first").check == .passed)
        #expect(try await engine.copies.make(.video1080, of: "second").check == .passed)
        #expect(outside.interrupted == "write")
        #expect(bench.library.entries.count == 4)
    }

    /// A cut in access settles the first job while its copy is saved or read, and then access is back. The job ends with
    /// the next one at work, and takes neither its file nor its progress away.
    @Test(arguments: ["saved", "digest"])
    func aJobThatEndsLateLeavesTheNextOneAlone(call: String) async throws {
        let bench = EngineBench(), outside = Outside(bench), screen = Conditions()
        for id in ["first", "second"] as [ItemID] { bench.library.add(.video(id), content: .file) }
        bench.library.holdNotices()
        let engine = try await outside.launch(conditions: screen)
        let gate = AsyncStream.makeStream(of: Void.self)
        let second = Task {
            _ = await gate.stream.first { true }
            return try await engine.copies.make(.video1080, of: "second")
        }
        outside.before(.named(call)) {
            bench.library.setAccess(.limited)
        } then: {
            await engine.deliver(bench.library)
            bench.library.setAccess(.full)
            await engine.deliver(bench.library)
            // The next job gets as far as the folder for its file.
            screen.isOn.send(false)
            gate.continuation.yield()
            #expect(await eventually { FileManager.default.fileExists(atPath: bench.workspace.path()) })
        }
        _ = try await engine.copies.make(.video1080, of: "first")
        #expect(engine.copies.progress.value?.original == "second")
        screen.isOn.send(true)
        #expect(try await second.value.check == .passed)
        #expect(engine.copies.progress.value == nil)
        #expect(!FileManager.default.fileExists(atPath: bench.workspace.path()))
    }

    /// A cut in access also stops the export, which would go on beside the next job otherwise.
    @Test func aCutInAccessStopsTheExport() async throws {
        let bench = EngineBench(), outside = Outside(bench)
        bench.library.add(.video("video"), content: .file)
        bench.library.holdNotices()
        let engine = try await outside.launch()
        outside.before(.named("write")) {
            bench.library.setAccess(.limited)
        } then: {
            await engine.deliver(bench.library)
            #expect(Task.isCancelled)
        }
        _ = try await engine.copies.make(.video1080, of: "video")
        #expect(outside.interrupted == "write")
    }

    /// The journal holds one running job and one record of a copy at most. Were there more, every run would still pick
    /// the same one: the oldest, and of two from the same moment the one whose identifier comes first.
    @Test func theJournalNamesTheSameJobInEveryRun() throws {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for _ in 1...20 {
            let journal = try CopyJournal(MemoryJournal())
            var records = (0..<10).map { place in
                CopyRecord(
                    id: UUID(), original: "video", kind: .video1080,
                    startedAt: start.addingTimeInterval(Double(place / 2)), originalState: ItemState(modifiedAt: nil))
            }
            for index in records.indices { records[index].copy = "copy" }
            for record in records.shuffled() { try journal.begin(record) }
            let first = records[...1].min { $0.id.uuidString < $1.id.uuidString }
            #expect(journal.running == first)
            #expect(journal.record(ofCopy: "copy") == first)
        }
    }

    /// iOS takes the app off the screen, so the export stops. Back on screen it starts from the beginning.
    @Test func aJobWaitsWhileTheAppIsAway() async throws {
        let bench = EngineBench()
        bench.library.add(.video("video"), content: .file)
        let screen = Conditions()
        var parts = bench.parts()
        parts.conditions = screen
        let engine = try await bench.launch(parts)
        screen.isOn.send(false)
        let job = Task { try await engine.copies.make(.video1080, of: "video") }
        try #require(await eventually { engine.queue.updates.value.locks.copying != nil })
        for _ in 1...100 { await Task.yield() }
        #expect(bench.library.entries.count == 1)
        #expect(engine.queue.updates.value.locks.copying == "video")
        screen.isOn.send(true)
        #expect(try await job.value.check == .passed)
    }

    /// The app leaves the screen in the middle of an export. That one is stopped, and on return it is run again.
    @Test func anExportThatIsCutShortStartsAgain() async throws {
        let bench = EngineBench(), outside = Outside(bench), screen = Conditions()
        bench.library.add(.video("video"), content: .file)
        let engine = try await outside.launch(conditions: screen)
        outside.before(.named("write")) {} then: {
            screen.isOn.send(false)
            #expect(await eventually { Task.isCancelled })
            screen.isOn.send(true)
        }
        #expect(try await engine.copies.make(.video1080, of: "video").check == .passed)
        #expect(outside.calls.count { $0 == "write" } == 2)
        #expect(outside.calls.count { $0 == "written" } == 1)
        #expect(bench.library.entries.count == 2)
    }

    /// iOS can end the export before it says that the app is leaving the screen.
    @Test func anExportThatIOSEndsStartsAgain() async throws {
        bench.library.add(.video("video"), content: .file)
        bench.exporter.onWrite { $0.cuts = 1 }
        let (_, maker, _) = try await bench.launchWithCopies()
        #expect(try await maker.make(.video1080, of: "video").check == .passed)
        #expect(bench.library.entries.count == 2)
    }

    @Test func aClosedGateHidesCopyJobs() async throws {
        bench.library.add(.video("video"), content: .file)
        var gates = Gates.open
        gates.copyJobs = false
        let (_, maker, journal) = try await bench.launchWithCopies(gates: gates)
        await #expect(throws: CopyRefusal.switchedOff) { try await maker.offer(for: "video") }
        await #expect(throws: CopyRefusal.switchedOff) { try await maker.make(.video1080, of: "video") }
        await #expect(throws: CheckAgainRefusal.switchedOff) { try await maker.checkAgain("video") }
        #expect(journal.records.isEmpty)
    }

    // MARK: Switched off

    /// At limited access iOS shows no albums, so the copy ends up in none, and nothing can tell.
    @Test func withoutRuleC6ACopyIsMadeThatIsInNoAlbum() async throws {
        func copiesOutsideTheAlbum(_ rules: ContractRules) async throws -> Int {
            let bench = EngineBench(), outside = Outside(bench)
            bench.library.add(.video("video"), content: .file, placement: .inAnAlbum)
            bench.library.setAccess(.limited)
            let engine = try await outside.launch(rules: rules)
            _ = try? await engine.copies.make(.video1080, of: "video")
            return bench.library.entries.values.count { $0.placement.albums.isEmpty }
        }
        #expect(try await copiesOutsideTheAlbum(ContractRules()) == 0)
        #expect(try await copiesOutsideTheAlbum(ContractRules(switchedOff: [.oneJobWithFullAccess])) == 1)
    }
}
