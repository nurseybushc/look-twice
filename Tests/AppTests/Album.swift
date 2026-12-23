import AVFoundation
import LookTwiceFake
import Photos
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// The app on a library in memory, with groups of photos that look alike.
final class Album {
    let library = FakeLibrary()
    let pictures = PaintedPictures()
    let model: AppModel
    var navigator: Navigator { model.navigator }
    var session: Session { model.library! }
    private let analyzer = FakeAnalyzer()
    private let pixels: [ItemID: CGSize]

    convenience init(_ groups: [ItemID]..., pixels: [ItemID: CGSize] = [:]) async throws {
        try await self.init(groups, pixels: pixels)
    }

    /// - Parameters:
    ///   - groups: The photos of each group in capture order. The first group is the latest. One photo is no group.
    ///   - pixels: The size of each photo that has another one than most.
    init(_ groups: [[ItemID]], pixels: [ItemID: CGSize] = [:]) async throws {
        self.pixels = pixels
        var gates = Gates()
        // The fake analyzer says how far apart two photos are, so any threshold does.
        gates.levels = [.standard: 1]
        let parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: library, exporter: FakeExporter(library), files: library,
            analyzer: analyzer, store: MemoryStore(), attemptJournal: MemoryJournal(), copyJournal: MemoryJournal(),
            gates: gates, workspace: .temporaryDirectory.appending(component: UUID().uuidString))
        let session = Session(engine: try await ReviewEngine(parts), media: pictures)
        model = AppModel(own: OwnLibrary { session } askForAccess: {} chooseMore: {}, container: nil)
        for (number, photos) in groups.enumerated() { add(photos, hour: -number) }
        await model.start()
        await session.engine.finishWork()
        let count = groups.count { $0.count > 1 }
        // The app is a moment behind its engine.
        try await until {
            session.hasWholeLibrary && session.overview.groupsToReview.count == count && !session.status.isAnalyzing
        }
    }

    /// Adds a group. A later hour makes it a later one.
    func add(_ photos: [ItemID], hour: Int) {
        for (number, photo) in photos.enumerated() {
            let taken = Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(hour * 3600 + number))
            let size = pixels[photo] ?? CGSize(width: 4000, height: 3000)
            analyzer.set(look: Double(hour) * 10, for: photo)
            library.add(
                LibraryItem(id: photo, capturedAt: taken, pixelWidth: Int(size.width), pixelHeight: Int(size.height)))
        }
    }

    /// Tells the app something new about the index alone, as in the moment before the rest follows.
    func changeIndex(_ change: (inout IndexState) -> Void) {
        var index = session.engine.index.state.value
        change(&index)
        session.engine.index.state.send(index)
    }

    /// The same for the queue, which is ahead of the lists for a moment.
    func changeQueue(_ change: (inout QueueState) -> Void) {
        var queue = session.engine.queue.updates.value
        change(&queue)
        session.engine.queue.updates.send(queue)
    }

    /// The photo of the open group, or both of the open comparison.
    var shown: [ItemID]? { navigator.path.last.flatMap { navigator.photosShown[$0] } }

    /// The groups to review, as the app lists them.
    var groups: [PhotoGroup] { session.overview.groupsToReview.compactMap { session.group($0) } }
}

/// Pictures of one color each.
final class PaintedPictures: ItemMedia {
    /// The color of a photo's preview.
    var paints: [ItemID: Paint] = [:]
    /// The color of every original, so that it can be told from its preview.
    let original = Paint.cyan
    /// Previews that take their time.
    var late: Set<ItemID> = []
    /// How large the last one had to be.
    private(set) var lastLongEdge = 0

    func thumbnail(of item: ItemID, longEdge: Int) async -> CGImage? {
        lastLongEdge = longEdge
        while late.contains(item), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
        return paints[item]?.image
    }

    func fullImage(of item: ItemID) async throws -> CGImage { original.image }
    func livePhoto(of item: ItemID) async throws -> PHLivePhoto { throw ItemFileError.unavailable }
    func playerItem(of item: ItemID) async throws -> AVPlayerItem { throw ItemFileError.unavailable }
}
