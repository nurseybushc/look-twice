import AVFoundation
import LookTwiceCore
import LookTwiceFake
import Photos
import SwiftUI

/// The library the tour runs on. Its photos are bundled with the app, and nothing done to them reaches
/// Photos.
enum SampleLibrary {
    static func open() async throws -> Session {
        let library = FakeLibrary()
        let parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: library, exporter: FakeExporter(library), files: library,
            analyzer: FakeAnalyzer(), store: MemoryStore(), attemptJournal: MemoryJournal(), copyJournal: MemoryJournal(),
            gates: .allClosed, workspace: FileManager.default.temporaryDirectory.appending(component: "sample"))
        return Session(engine: try await ReviewEngine(parts), media: SampleMedia(), isSample: true)
    }
}

struct SampleMedia: ItemMedia {
    func thumbnail(of item: ItemID, longEdge: Int) async -> CGImage? { nil }
    func fullImage(of item: ItemID) async throws -> CGImage { throw ItemFileError.unavailable }
    func livePhoto(of item: ItemID) async throws -> PHLivePhoto { throw ItemFileError.unavailable }
    func playerItem(of item: ItemID) async throws -> AVPlayerItem { throw ItemFileError.unavailable }
}
