import Foundation
import LookTwiceCore

extension ReviewEngine.Parts {
    /// Everything on this library and nothing on disk. What a caller has of its own it sets afterwards.
    public init(
        inMemory library: FakeLibrary, analyzer: any ImageAnalyzer = FakeAnalyzer(), gates: Gates = .allClosed
    ) {
        self.init(
            library: library, deleter: library, saver: library, exporter: FakeExporter(library), files: library,
            analyzer: analyzer, store: MemoryStore(), attemptJournal: MemoryJournal(), copyJournal: MemoryJournal(),
            gates: gates, workspace: .temporaryDirectory.appending(component: UUID().uuidString))
    }
}
