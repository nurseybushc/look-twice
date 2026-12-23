import DriverKit
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// A killed app is gone for good. If any of it ran on, the next launch could find what no killed app leaves behind, and
/// a sequence with a kill in it would show nothing.
@Suite struct Kills {
    /// Everything that outlives the app.
    private struct Remains: Hashable {
        let library: [ItemID: FakeLibrary.Entry], requests: [[ItemID]]
        let attempts, copies: [Data]
        let rows: Set<AssetRow>, distances: Set<PairDistance>, groups: Set<PhotoGroup>, decisions: Set<Decision>
        let app: AppState?

        init(_ world: World) throws {
            (library, requests) = (world.library.entries, world.library.requests)
            (attempts, copies) = (world.attempts.entries, world.copies.entries)
            rows = try Set(world.store.rows())
            distances = try Set(world.store.distances())
            groups = try Set(world.store.groups())
            decisions = try Set(world.store.decisions())
            app = try world.store.appState()
        }
    }

    /// Random sequences up to a moment at which iOS has been asked or a copy is being made, and then a kill.
    @Test func nothingIsTouchedAfterwards() async throws {
        let parts = try await sharedOut(Array(0..<2_000)) { seeds in
            var prompts = 0, jobs = 0
            for seed in seeds {
                var generator = Generator(seed: seed)
                var play = try await Play(generator.scenario())
                let world = play.run.world
                for number in 0..<25 {
                    let app = play.steps.last?.app
                    if number > seed % 20, app?.unresolved != nil || app?.job != nil { break }
                    try await play.play(generator.event(after: play.steps.last!, in: world.library))
                }
                guard let app = play.steps.last?.app else { continue }
                if app.unresolved != nil { prompts += 1 }
                if app.job != nil { jobs += 1 }

                let before = try Remains(world)
                try await play.play(["kill"])
                #expect(try Remains(world) == before, "\(play.script)")
                for _ in 0..<100 { await Task.yield() }
                #expect(try Remains(world) == before, "\(play.script)")
                await play.run.end()
            }
            return (prompts, jobs)
        }
        let prompts = parts.map(\.0).reduce(0, +), jobs = parts.map(\.1).reduce(0, +)
        print("Killed with a request open: \(prompts), with a copy being made: \(jobs)")
        #expect(prompts > 100 && jobs > 100)
    }

    /// Nothing is left that could wake up later. Without the kill, whatever waits for iOS or for its export still holds
    /// on to the library and the journals.
    @Test(arguments: [
        [["delete", "a"], ["freeze", ["a"]], ["confirm"]],
        [["delete", "a"], ["freeze", ["a"]], ["confirm"], ["prompt", "never"]],
        [["copy_begin", "v", "1080"]],
        [["delete", "a"], ["freeze", ["a"]], ["confirm"], ["copy_begin", "v", "1080"]],
    ] as [[[JSON]]], [true, false])
    func nothingOfItLivesOn(events: [[JSON]], isKilled: Bool) async throws {
        weak var library: FakeLibrary?, store: MemoryStore?, attempts: MemoryJournal?, copies: MemoryJournal?
        var isGone: Bool { library == nil && store == nil && attempts == nil && copies == nil }
        do {
            let run = Run(try Script(["scenario": ["items": [["id": "a"], ["id": "v", "kind": "video"]]]]))
            let world = run.world
            (library, store, attempts, copies) = (world.library, world.store, world.attempts, world.copies)
            _ = try await run.start()
            for event in events + (isKilled ? [["kill"]] : []) { _ = try await run.play(event) }
        }
        // Whoever lets go of it last may do so on another thread.
        for _ in 0..<(isKilled ? 100_000 : 1_000) where !isGone { await Task.yield() }
        #expect(isGone == isKilled)
    }

    /// A job that is killed on its way leaves its record as far as it had come, and a copy only if that was saved.
    @Test(arguments: [
        ("export", false, false), ("request", true, false), ("commit", true, true), ("saved", true, true),
    ])
    func aJobStopsWhereItIsKilled(moment: String, hasFile: Bool, hasCopy: Bool) async throws {
        var play = try await Play(["items": [["id": "v", "kind": "video"]]])
        try await play.play(["copy_killed", "v", "1080", .string(moment)])
        let records = try CopyJournal(play.run.world.copies).records
        #expect(records.count == 1 && records[0].isRunning && records[0].check == nil)
        #expect((records[0].file != nil) == hasFile)
        #expect(records[0].copy == (hasCopy ? "copy-1" : nil))
        #expect(play.steps[1].library == (moment == "saved" ? ["copy-1", "v"] : ["v"]))
        await play.run.end()
    }
}
