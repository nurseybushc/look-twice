import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization
import Testing

/// How the engine gets through its work: what waits for what, and what a full disk or a kill does to it.
@Suite struct EngineWorkTests {
    private let bench = EngineBench()

    init() { bench.library.holdNotices() }

    // MARK: Side by side

    @Test func groupsDoNotWaitForTheLastVideo() async throws {
        for id in ["a", "b"] as [ItemID] {
            bench.library.add(.photo(id))
            bench.analyzer.set(look: 0, for: id)
        }
        bench.library.add(.video("video", at: 500), content: Data(count: 1000))
        let files = HeldFiles(library: bench.library)
        files.tracks.close()
        let engine = try await start { $0.files = files }

        #expect(await eventually { !engine.status.value.isAnalyzing })
        #expect(engine.queue.updates.value.groups.map(\.members) == [["a", "b"]])
        #expect(engine.index.state.value.rows["video"]?.size.source == .estimate)
        files.tracks.open()
        await engine.finishWork()
        #expect(engine.index.state.value.rows["video"]?.size.source == .tracks)
    }

    /// The copy is no replacement until its file has been read, and everything else goes on.
    @Test func theIndexDoesNotWaitForACopyThatIsRead() async throws {
        bench.library.add(.video("video"), content: Data(count: 1000))
        let files = HeldFiles(library: bench.library)
        var parts = bench.parts()
        parts.files = files
        let engine = try await bench.launch(parts)
        let copy = try #require(try await engine.copies.make(.video1080, of: "video").pairedCopy)
        await engine.deliver(bench.library)
        try await engine.queue.deleteOriginal(replacedBy: copy)

        files.digests.close()
        bench.library.touch(copy)
        bench.library.add(.photo("new", at: 500))
        await passOnNotices(to: engine)
        #expect(await eventually { engine.index.state.value.rows["new"] != nil })
        let opening = await engine.openReview(of: ["video"])
        #expect(opening.list == nil && opening.held == ["video": .copyBeingChecked])

        files.digests.open()
        await engine.finishWork()
        #expect(await engine.openReview(of: ["video"]).list != nil)
    }

    /// While iCloud brings photos in, changes keep coming for as long as an hour.
    @Test func changesThatKeepComingDoNotStartTheAnalysisOver() async throws {
        let old = (0..<5).map { ItemID("old-\($0)") }
        let new = (0..<20).map { ItemID("new-\($0)") }
        // None of them is close enough to another one to be read on its account.
        for (place, id) in old.enumerated() { bench.library.add(.photo(id, at: Double(place) * 1000)) }
        let analyzer = WatchedAnalyzer()
        let door = Door()
        door.close()
        analyzer.onRequest { if $0 == 3 { await door.pass() } }
        let engine = try await start { $0.analyzer = analyzer }
        #expect(await eventually { analyzer.requests > 2 })
        for (place, id) in new.enumerated() {
            bench.library.add(.photo(id, at: Double(place) * 1000 + 100_000))
            await passOnNotices(to: engine)
        }
        await engine.enterForeground()
        #expect(engine.index.state.value.rows.count == 25)

        door.open()
        #expect(await eventually { !engine.status.value.isAnalyzing })
        #expect(analyzer.fake.printed.sorted() == old)
        // The next one starts by itself after its pause.
        #expect(await eventually { analyzer.fake.printed.count == 25 })
        #expect(analyzer.fake.printed.sorted() == (old + new).sorted())
    }

    /// The queue is checked against the library only then. A change that waits for its pause belongs to the work too.
    @Test func theWorkIsNotDoneWhileAnAnalysisIsStillToCome() async throws {
        bench.library.add(.photo("old"))
        let analyzer = WatchedAnalyzer()
        let door = Door()
        door.close()
        analyzer.onRequest { _ in await door.pass() }
        let engine = try await start { $0.analyzer = analyzer }
        #expect(await eventually { analyzer.requests > 0 })
        bench.library.add(.photo("new", at: 1000))
        await passOnNotices(to: engine)

        door.open()
        await engine.finishWork()
        #expect(analyzer.fake.printed.contains("new"))
    }

    // MARK: Full disk

    /// With no space left, a scan that wrote everything again with every batch would take hours in a large library.
    @Test func aFullDiskCostsOneSmallWriteEachTime() async throws {
        for number in 0..<1200 {
            let id = ItemID("\(number)")
            bench.library.add(.photo(id, at: Double(number)))
            bench.analyzer.set(look: 0, for: id)
        }
        let store = MeasuredStore(store: bench.store)
        bench.store.fail()
        let engine = try await start { $0.store = store }
        // Said at once, not only when the comparing is done.
        #expect(engine.status.value.isUnsaved)
        await engine.finishWork()
        #expect(engine.status.value.isUnsaved)
        #expect(engine.index.state.value.rows.count == 1200)

        bench.store.fail(false)
        bench.library.touch("0")
        await engine.deliver(bench.library)
        #expect(!engine.status.value.isUnsaved)
        #expect(try bench.store.rows().count == 1200)
        #expect(try bench.store.distances().count == 1200 * 10 - 55)
        #expect(store.largestWrite == 500)
    }

    // MARK: Kill

    /// Photos can know of a change that no notice has told the app about, and then the app is closed.
    @Test func aChangeWhoseNoticeNeverCameIsFoundAtTheNextLaunch() async throws {
        for id in ["a", "b"] as [ItemID] { bench.library.add(.photo(id)) }
        let engine = try await bench.launch()
        bench.library.setFavorite(true, "a")
        bench.library.setFavorite(true, "b")
        await engine.deliver(bench.library, for: "a")
        #expect(favorites(engine) == ["a"])
        _ = bench.library.takeNotices()
        #expect(try await favorites(bench.launch()) == ["a", "b"])
    }

    // MARK: Steps

    /// Launches the app and waits for no analysis.
    private func start(_ change: (inout ReviewEngine.Parts) -> Void) async throws -> ReviewEngine {
        var parts = bench.parts()
        change(&parts)
        let engine = try await ReviewEngine(parts)
        await engine.start()
        return engine
    }

    /// Hands over what the library has kept back, and waits for no work.
    private func passOnNotices(to engine: ReviewEngine) async {
        for notice in bench.library.takeNotices() { await engine.libraryChanged(notice) }
    }

    private func favorites(_ engine: ReviewEngine) -> [ItemID] {
        engine.index.state.value.rows.values.filter(\.state.isFavorite).map(\.id).sorted()
    }
}

/// Holds back whoever comes to it while it is closed.
private final class Door: Sendable {
    private let isClosed = Mutex(false)

    func close() { isClosed.withLock { $0 = true } }
    func open() { isClosed.withLock { $0 = false } }
    func pass() async {
        while isClosed.withLock({ $0 }), (try? await Task.sleep(for: .milliseconds(5))) != nil {}
    }
}

/// A fake library's files, with a door before each read that takes long on a device.
private struct HeldFiles: ItemFiles {
    let library: FakeLibrary
    let tracks = Door()
    let digests = Door()

    func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64? {
        await tracks.pass()
        return try await library.trackLength(of: video)
    }
    func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest {
        await digests.pass()
        return try await library.digest(of: item)
    }
    func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest {
        try await library.stillDigest(of: livePhoto)
    }
    func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64 {
        try await library.measuredLength(of: item)
    }
}

/// Passes everything on, and notes how many records the largest write had.
private final class MeasuredStore: Store {
    private let store: MemoryStore
    private let largest = Mutex(0)

    init(store: MemoryStore) { self.store = store }

    var largestWrite: Int { largest.withLock { $0 } }
    private func note(_ count: Int) { largest.withLock { $0 = max($0, count) } }

    func rows() throws -> [AssetRow] { try store.rows() }
    func save(rows: [AssetRow]) throws {
        note(rows.count)
        try store.save(rows: rows)
    }
    func remove(rows: Set<ItemID>) throws { try store.remove(rows: rows) }
    func distances() throws -> [PairDistance] { try store.distances() }
    func save(distances: [PairDistance]) throws {
        note(distances.count)
        try store.save(distances: distances)
    }
    func remove(distances: Set<ItemPair>) throws { try store.remove(distances: distances) }
    func groups() throws -> [PhotoGroup] { try store.groups() }
    func save(groups: [PhotoGroup]) throws { try store.save(groups: groups) }
    func remove(groups: Set<PhotoGroup.ID>) throws { try store.remove(groups: groups) }
    func decisions() throws -> [Decision] { try store.decisions() }
    func save(decisions: [Decision]) throws { try store.save(decisions: decisions) }
    func remove(decisions: Set<ItemID>) throws { try store.remove(decisions: decisions) }
    func appState() throws -> AppState? { try store.appState() }
    func save(appState: AppState) throws { try store.save(appState: appState) }
    func erase() throws { try store.erase() }
}
