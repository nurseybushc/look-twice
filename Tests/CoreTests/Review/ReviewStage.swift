import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// The engine on a fake library, for whatever depends on how the list, the rows and the pairs move together. What
/// happens in the library reaches the engine with `deliver`.
struct ReviewStage {
    let library: FakeLibrary
    let engine: ReviewEngine

    /// - Parameter items: no two photos closer in time than a minute, so the engine makes no groups of its own.
    init(_ items: LibraryItem..., gates: Gates = .open) async throws {
        let bench = EngineBench()
        library = bench.library
        for item in items { library.add(item, content: Data(repeating: 7, count: 1000)) }
        library.holdNotices()
        engine = try await bench.launch(gates: gates)
    }

    var rows: [ItemID: AssetRow] { engine.index.state.value.rows }
    var queue: QueueState { engine.queue.updates.value }

    func deliver() async { await engine.deliver(library) }

    func copy(_ original: ItemID, _ kind: CopyKind = .video1080) async throws -> ItemID {
        let copy = try #require(try await engine.copies.make(kind, of: original).pairedCopy)
        await deliver()
        return copy
    }

    func open(_ items: ItemID...) async throws -> Snapshot {
        let opening = await engine.openReview(of: items)
        let list: Snapshot? = if case .opened(let list, _) = opening { list } else { nil }
        return try #require(list)
    }
}
