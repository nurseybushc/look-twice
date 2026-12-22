import Foundation
import LookTwiceFake
import Synchronization
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// The user's own library, with the sample photos in it, and what the app has stored about them. One launch after
/// another can open it.
struct OwnPhotos {
    let library: FakeLibrary
    let store = MemoryStore()
    let attempts = MemoryJournal()
    let copies = MemoryJournal()
    var gates = Gates.allClosed
    /// In place of the looks that the sample library has for its photos.
    var analyzer: (any ImageAnalyzer)?

    init(_ access: PhotosAccess = .full) async throws {
        let sample = try await OwnLibrary.inMemory(access).open()
        library = try #require(sample.pictures.media as? SampleMedia).library
    }

    /// The next launch.
    /// - Parameter reader: what stands between the app and the library.
    func session(through reader: HeldLibrary? = nil) async throws -> Session {
        let manifest = try SampleManifest.load()
        let looks = FakeAnalyzer()
        for item in manifest.items { if let look = item.look { looks.set(look: look, for: item.id) } }
        let parts = ReviewEngine.Parts(
            library: reader ?? library, deleter: library, saver: library, exporter: FakeExporter(library),
            files: library, analyzer: analyzer ?? looks, store: store, attemptJournal: attempts, copyJournal: copies,
            gates: gates, workspace: .temporaryDirectory.appending(component: UUID().uuidString))
        return Session(
            engine: try await ReviewEngine(parts), media: SampleMedia(library: library, manifest: manifest))
    }

    /// The whole app at its next launch.
    /// - Parameter askForAccess: stands in for iOS.
    func app(through reader: HeldLibrary? = nil, askForAccess: @escaping () async -> Void = {}) -> AppModel {
        let own = OwnLibrary {
            try await session(through: reader)
        } askForAccess: {
            await askForAccess()
        } chooseMore: {}
        let model = AppModel(own: own, container: nil)
        model.skipWelcome()
        return model
    }

    /// An earlier launch that read everything and was closed. The app hears of nothing that happens after it.
    func readBefore() async throws {
        let session = try await session()
        await session.start()
        await session.stop()
        try #require(store.rows().count == library.entries.count)
        library.holdNotices()
    }
}

extension AppModel {
    /// As if the user had closed the welcome. The app stores that, and nothing may be left of it: the UI tests start
    /// the same app after these.
    func skipWelcome() {
        showsWelcome = false
        UserDefaults.standard.removeObject(forKey: "hasSeenWelcome")
    }
}

/// Reads no further than a test lets it, as a large library takes its time.
nonisolated final class HeldLibrary: PhotoLibrary {
    private let library: FakeLibrary
    private let gate = DispatchSemaphore(value: 0)
    private let state = Mutex((isReading: false, rounds: 0))

    init(_ library: FakeLibrary) { self.library = library }

    func letGo() { gate.signal() }
    /// How often everything was read from the start.
    var rounds: Int { state.withLock(\.rounds) }

    /// The engine takes the token once all else is settled. After that it reads.
    func historyToken() -> HistoryToken? {
        state.withLock { $0.isReading = true }
        return library.historyToken()
    }

    func identifiers() -> [ItemID] {
        state.withLock { if $0.isReading { $0.rounds += 1 } }
        return library.identifiers()
    }

    /// One item by itself is what a decision looks at, and that goes through.
    func items(_ ids: Set<ItemID>) -> [ItemID: LibraryItem] {
        if ids.count > 1, state.withLock(\.isReading) {
            gate.wait()
            gate.signal()
        }
        return library.items(ids)
    }

    func items(capturedNear dates: Set<Date>) -> [LibraryItem] { library.items(capturedNear: dates) }
    func access() -> PhotosAccess { library.access() }
    func history(since token: HistoryToken) throws(HistoryUnavailable) -> LibraryHistory {
        try library.history(since: token)
    }
    func notices() -> AsyncStream<LibraryNotice> { library.notices() }
}

/// Is never done with a photo, unless it is told to stop.
nonisolated struct EndlessAnalyzer: ImageAnalyzer {
    let featurePrintRevision = 2

    func featurePrint(of item: ItemID) async throws(AnalysisSkip) -> any FeaturePrint {
        try? await Task.sleep(for: .seconds(100_000))
        throw .failed
    }

    func scores(of item: ItemID) async throws(AnalysisSkip) -> ImageScores {
        try? await Task.sleep(for: .seconds(100_000))
        throw .failed
    }
}

/// Waits for what happens by itself, and gives up long before the test's own time is over. So the test can still let
/// go of what it holds.
func until(_ location: SourceLocation = #_sourceLocation, _ isSo: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(20)
    while !isSo() {
        try #require(ContinuousClock.now < end, "This did not come in time.", sourceLocation: location)
        try await Task.sleep(for: .milliseconds(2))
    }
}

/// Does what must not have to wait for something that is held.
func inTime(_ location: SourceLocation = #_sourceLocation, _ work: @escaping () async -> Void) async throws {
    var isDone = false
    Task {
        await work()
        isDone = true
    }
    try await until(location) { isDone }
}
