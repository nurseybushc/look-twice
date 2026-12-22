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
            try await queue.beginCopy(of: "video", as: .video1080, originalLength: nil)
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

    /// iOS takes the app off the screen, so the export stops. Back on screen it starts from the beginning.
    @Test func aJobWaitsWhileTheAppIsAway() async throws {
        let bench = EngineBench()
        bench.library.add(.video("video"), content: .file)
        let screen = Screen()
        var parts = bench.parts()
        parts.conditions = screen
        let engine = try await bench.launch(parts)
        screen.isOn.send(false)
        let job = Task { try await engine.copies.make(.video1080, of: "video") }
        while engine.queue.updates.value.locks.copying == nil { await Task.yield() }
        for _ in 1...100 { await Task.yield() }
        #expect(bench.library.entries.count == 1)
        #expect(engine.queue.updates.value.locks.copying == "video")
        screen.isOn.send(true)
        #expect(try await job.value.check == .passed)
    }

    /// The app leaves the screen in the middle of an export. That one is stopped, and on return it is run again.
    @Test func anExportThatIsCutShortStartsAgain() async throws {
        let bench = EngineBench(), outside = Outside(bench), screen = Screen()
        bench.library.add(.video("video"), content: .file)
        let engine = try await outside.launch(conditions: screen)
        outside.before(.named("write")) {} then: {
            screen.isOn.send(false)
            while !Task.isCancelled { await Task.yield() }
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
            let album = Placement.Album(id: "album", title: "Album", acceptsAdditions: true)
            bench.library.add(.video("video"), content: .file, placement: Placement(albums: [album]))
            bench.library.setAccess(.limited)
            let engine = try await outside.launch(rules: rules)
            _ = try? await engine.copies.make(.video1080, of: "video")
            return bench.library.entries.values.count { $0.placement.albums.isEmpty }
        }
        #expect(try await copiesOutsideTheAlbum(ContractRules()) == 0)
        #expect(try await copiesOutsideTheAlbum(ContractRules(switchedOff: [.oneJobWithFullAccess])) == 1)
    }

    /// Work may run while the app is on screen.
    private struct Screen: WorkConditions {
        let isOn = Broadcast(true)
        var allowsWork: Bool { isOn.value }
        func updates() -> AsyncStream<Bool> { isOn.values() }
    }
}
