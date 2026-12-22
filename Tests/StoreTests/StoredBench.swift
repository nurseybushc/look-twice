import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import LookTwiceStore

/// A delete queue or a whole engine whose store and journals are files, as in the app. Photos is a fake.
final class StoredBench {
    let library = FakeLibrary()
    let analyzer = FakeAnalyzer()
    private let clock = TestClock()
    private var launches: [TemporaryFolder]

    init() throws { launches = [try TemporaryFolder()] }

    /// What the latest launch has on disk.
    var folder: TemporaryFolder { launches[launches.count - 1] }
    var data: DataFolder { get throws { try DataFolder(in: folder.url) } }

    func launchQueue() async throws -> DeleteQueue {
        let data = try killAndOpen()
        return try await DeleteQueue(
            library: library, deleter: library, store: SwiftDataStore(file: data.store),
            journal: FileJournal(file: data.attemptJournal),
            copies: CopyJournal(FileJournal(file: data.copyJournal)), gates: .open, now: { [clock] in clock.now })
    }

    func launch() async throws -> ReviewEngine {
        let data = try killAndOpen()
        var parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: library, exporter: FakeExporter(library), files: library,
            analyzer: analyzer, store: try SwiftDataStore(file: data.store),
            attemptJournal: FileJournal(file: data.attemptJournal),
            copyJournal: FileJournal(file: data.copyJournal), gates: .open,
            workspace: folder.url.appending(component: "workspace"))
        parts.now = { [clock] in clock.now }
        let engine = try await ReviewEngine(parts)
        await engine.start()
        await engine.finishWork()
        return engine
    }

    /// Every launch works on a copy of the files as they are now. Whatever ran before stays on the old ones, so it is
    /// as good as killed.
    private func killAndOpen() throws -> DataFolder {
        launches.append(try folder.copy())
        return try data
    }
}
