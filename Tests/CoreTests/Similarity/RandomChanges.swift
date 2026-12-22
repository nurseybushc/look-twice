import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization
import Testing

/// Hundreds of random libraries that change, with passes cut short and the app relaunched in between. After
/// each finished pass the groups equal those of the definition, and the store holds what it should.
@Suite struct RandomChanges {
    @Test(arguments: 0..<300)
    func groupsAlwaysEqualTheDefinition(seed: Int) async throws {
        var random = Seeded(UInt64(seed))
        let bench = SimilarityBench(gates: Bool.random(using: &random) ? .levelsOnly : .withUtilityList)
        let ids = (0..<40).map { ItemID.p($0) }

        func item(_ id: ItemID) -> LibraryItem {
            // Close together, so that runs, gaps and full windows all come up.
            let second = Double.random(in: 0..<400, using: &random).rounded()
            if Int.random(in: 0..<12, using: &random) == 0 {
                return .burst(id, ["one", "two"].randomElement(using: &random)!, at: second)
            }
            return .photo(id, at: second)
        }

        for _ in 0..<25 {
            for _ in 0..<Int.random(in: 1...6, using: &random) {
                let id = ids.randomElement(using: &random)!
                let look = Double.random(in: 0..<0.45, using: &random)
                switch Int.random(in: 0..<12, using: &random) {
                case 0..<5: await bench.put(item(id), look: look)
                case 5: await bench.remove(id)
                case 6 where await bench.rows[id] != nil:
                    let date = item(id).capturedAt
                    await bench.change(id) { $0.capturedAt = date }
                case 7 where await bench.rows[id] != nil: await bench.change(id) { $0.state.isFavorite.toggle() }
                case 8:
                    bench.analyzer.set(skip: Bool.random(using: &random) ? .noLocalPreview : .failed, for: id)
                    await bench.relaunch()
                    // What was read before keeps its place until it has to be read again.
                    if await bench.rows[id] != nil { await bench.put(item(id), look: look) }
                case 9:
                    bench.analyzer.set(skip: nil, for: id)
                    await bench.relaunch()
                case 10: await bench.set([GroupingLevel.strict, .standard, .relaxed, nil].randomElement(using: &random)!)
                default:
                    let other = ids.randomElement(using: &random)!
                    if other != id { await bench.set(CopyPairs(copy: id, original: other)) }
                }
            }
            if Int.random(in: 0..<3, using: &random) == 0 {
                let cut = Int.random(in: 1..<40, using: &random)
                let pass = Mutex<Task<Void, Never>?>(nil)
                bench.analyzer.onRequest { number in
                    guard number == cut else { return }
                    while pass.withLock({ $0 }) == nil { await Task.yield() }
                    pass.withLock { $0?.cancel() }
                }
                let task = Task { await bench.pass() }
                pass.withLock { $0 = task }
                await task.value
                bench.analyzer.onRequest(nil)
                if Bool.random(using: &random) { await bench.relaunch() }
                continue
            }
            await bench.pass()
            try await bench.check("seed \(seed)")
        }
    }
}
