import LookTwiceCore
import LookTwiceFake
import LookTwicePhotos
import LookTwiceStore
import SwiftUI

/// Runs the engine on a few made-up photos and says how many it counted. That proves the app links every
/// module and launches. The screens take its place.
struct ShellView: View {
    @State private var itemCount: Int?

    var body: some View {
        Group {
            if let itemCount { Text("\(itemCount) items") } else { ProgressView() }
        }
        .task { itemCount = try? await Self.countItems() }
    }

    private static func countItems() async throws -> Int {
        let library = FakeLibrary()
        for number in 1...6 {
            library.add(
                LibraryItem(
                    id: ItemID("made-up-\(number)"), capturedAt: Date(timeIntervalSinceNow: Double(number) * -3600),
                    pixelWidth: 4032, pixelHeight: 3024))
        }
        let engine = try await ReviewEngine(
            ReviewEngine.Parts(
                library: library, deleter: library, saver: library, exporter: FakeExporter(library), files: library,
                analyzer: FakeAnalyzer(), store: MemoryStore(), attemptJournal: MemoryJournal(),
                copyJournal: MemoryJournal(),
                gates: Gates(builtIn: Bundle.main.url(forResource: "Gates", withExtension: "json")),
                workspace: .temporaryDirectory))
        await engine.start()
        return engine.index.state.value.rows.count
    }
}
