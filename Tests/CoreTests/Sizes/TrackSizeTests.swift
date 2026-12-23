import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization
import Testing

/// Track sizes, which take a read of each video, and measured sizes, which take a read of every file.
@Suite struct TrackSizeTests {
    private let files = TrackReader()
    private let sizes: SizeProvider

    init() { sizes = SizeProvider(files: files) }

    private func video(_ id: ItemID, _ size: ItemSize = .estimated(1), editedAt: Date? = nil) -> AssetRow {
        AssetRow(LibraryItem(id: id, media: .video, contentChangedAt: editedAt), size: size)
    }

    /// Runs one pass and returns what each report gave.
    private func pass(_ rows: [AssetRow]) async -> [[ItemID: ItemSize]] {
        let reports = Reports()
        await sizes.readTracks(Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })) { reports.add($0) }
        return reports.all
    }

    /// Starts a pass that is not allowed to work yet, and returns once it waits.
    private func startPass(_ rows: [AssetRow], under conditions: Pause) async -> (Task<Void, Never>, Reports) {
        let sizes = SizeProvider(files: files, conditions: conditions)
        let reports = Reports()
        let pass = Task {
            await sizes.readTracks(Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })) { reports.add($0) }
            conditions.passHasEnded()
        }
        for await _ in conditions.asked { break }
        return (pass, reports)
    }

    private func tracks(_ bytes: Int64) -> ItemSize { ItemSize(bytes: bytes, source: .tracks) }

    @Test func onlyVideosWithNothingBetterThanAnEstimateAreRead() async {
        for id in ["v", "exact", "measured", "read", "photo"] as [ItemID] { files.lengths[id] = 70 }
        let photo = AssetRow(LibraryItem(id: "photo"), size: .estimated(9))
        let reports = await pass([
            video("v"), video("exact", .known(9)), video("measured", ItemSize(bytes: 9, source: .measured)),
            video("read", tracks(9)), photo,
        ])
        #expect(reports == [["v": tracks(70)]])
        #expect(files.reads == ["v"])
        #expect(tracks(70).isEstimate)
    }

    /// A video in iCloud, one whose tracks report no length, and one whose length comes out at zero.
    @Test func anUnknownLengthLeavesTheEstimate() async {
        files.lengths["none"] = .some(nil)
        files.lengths["zero"] = 0
        files.lengths["v"] = 70
        let reports = await pass([video("not here"), video("none"), video("zero"), video("v")])
        #expect(reports == [["v": tracks(70)]])
        #expect(files.reads.count == 4)
    }

    @Test func aVideoIsNotReadAgainUntilItIsEditedOrTheAppRestarts() async {
        files.lengths["v"] = 70
        let rows = [video("v"), video("not here")]
        _ = await pass(rows)
        // Both leave view and come back, and the index starts again from an estimate.
        #expect(await pass([]) == [])
        #expect(await pass(rows) == [["v": tracks(70)]])
        #expect(files.reads.count == 2)

        let edited = Date()
        files.lengths["v"] = 90
        files.lengths["not here"] = 40
        #expect(await pass([video("v", editedAt: edited), video("not here")]) == [["v": tracks(90)]])
        #expect(files.reads.count == 3)
        // The next launch starts with nothing remembered.
        let relaunched = SizeProvider(files: files)
        await relaunched.readTracks(["not here": video("not here")]) { _ in }
        #expect(files.reads.count == 4)
    }

    @Test func theLargestAreReadFirstAndReportsComeInBatches() async {
        let videos = (0..<120).map { video(ItemID("\($0)"), .estimated(Int64($0 / 2))) }
        for video in videos { files.lengths[video.id] = 5 }
        let reports = await pass(videos)
        #expect(files.reads == videos.sorted { ($1.size.bytes, $0.id) < ($0.size.bytes, $1.id) }.map(\.id))
        // One report for each video would have the screens work out their lists 120 times.
        #expect((2...10).contains(reports.count))
        #expect(reports.reduce(0) { $0 + $1.count } == 120)
        #expect(reports.first?["119"] != nil)
    }

    @Test func nothingIsReadUntilWorkIsAllowed() async {
        let conditions = Pause()
        files.lengths["v"] = 70
        let (pass, reports) = await startPass([video("v")], under: conditions)
        #expect(files.reads.isEmpty)
        conditions.resume()
        await pass.value
        #expect(reports.all == [["v": tracks(70)]])
    }

    @Test func aPassThatIsCancelledWhileItWaitsReadsNothing() async {
        let (pass, reports) = await startPass([video("a"), video("b")], under: Pause())
        pass.cancel()
        await pass.value
        #expect(files.reads.isEmpty)
        #expect(reports.all.isEmpty)
    }

    /// The index has moved on by then, so what a cancelled pass found is kept for the next one.
    @Test func aCancelledPassReportsNothingAndTheNextOneGoesOnFromThere() async {
        for id in ["a", "b", "c"] as [ItemID] { files.lengths[id] = 70 }
        let rows = [video("a"), video("b"), video("c")]
        files.beforeRead = { if $0 == "b" { withUnsafeCurrentTask { $0?.cancel() } } }
        #expect(await Task { await pass(rows) }.value == [])
        #expect(files.reads == ["a", "b"])
        files.beforeRead = nil
        #expect(await pass(rows) == [["a": tracks(70), "b": tracks(70), "c": tracks(70)]])
        #expect(files.reads == ["a", "b", "c"])
    }

    /// A read that fails because the pass was cancelled says nothing about the video.
    @Test func aReadThatWasCutShortIsTriedAgain() async {
        files.beforeRead = { _ in withUnsafeCurrentTask { $0?.cancel() } }
        #expect(await Task { await pass([video("v")]) }.value == [])
        files.beforeRead = nil
        files.lengths["v"] = 70
        #expect(await pass([video("v")]) == [["v": tracks(70)]])
        #expect(files.reads == ["v", "v"])
    }

    // MARK: In the engine

    /// The fake library's files are 1000 bytes long, and a tenth of each is not samples.
    @Test func theIndexShowsATrackSizeAndThenTheMeasuredOne() async throws {
        let stage = try await ReviewStage(.video("v"), .photo("a", at: 100))
        #expect(stage.rows["v"]?.size == tracks(900))
        #expect(stage.rows["a"]?.size.source == .estimate)
        try await stage.engine.measure("v")
        try await stage.engine.measure("a")
        #expect(stage.rows["v"]?.size == ItemSize(bytes: 1000, source: .measured))
        #expect(stage.rows["a"]?.size == ItemSize(bytes: 1000, source: .measured))
        // A favorite mark leaves the file as it is, and an edit makes both sizes out of date.
        stage.library.setFavorite(true, "a")
        await stage.deliver()
        #expect(stage.rows["a"]?.size == ItemSize(bytes: 1000, source: .measured))
        stage.library.edit("v")
        stage.library.edit("a")
        await stage.deliver()
        #expect(stage.rows["v"]?.size == tracks(900))
        #expect(stage.rows["a"]?.size.source == .estimate)
    }

    /// The length of its tracks can come in after the video was edited, and is that of the old file then.
    @Test func aSizeReadBeforeAnEditIsLeftOut() async throws {
        let stage = try await ReviewStage(.video("v"))
        let seen = stage.rows
        stage.library.edit("v")
        await stage.deliver()
        await stage.engine.index.record(["v": AnalysisUpdate.Finding(size: tracks(1))], about: seen)
        #expect(stage.rows["v"]?.size == tracks(900))
    }

    /// The length of its tracks can come in after the user had the file measured.
    @Test func aMeasuredSizeStays() async throws {
        let stage = try await ReviewStage(.video("v"))
        try await stage.engine.measure("v")
        let index = stage.engine.index
        await index.record(["v": AnalysisUpdate.Finding(size: tracks(900))], about: index.state.value.rows)
        #expect(stage.rows["v"]?.size == ItemSize(bytes: 1000, source: .measured))
    }

    @Test func aVideoOnlyInICloudCannotBeMeasured() async throws {
        let stage = try await ReviewStage(.photo("a"))
        stage.library.add(.video("v", at: 100), content: Data(count: 1000))
        stage.library.setOnDevice(false, "v")
        await stage.deliver()
        #expect(stage.rows["v"]?.size.source == .estimate)
        await #expect(throws: ItemFileError.notOnDevice) { try await stage.engine.measure("v") }
        #expect(stage.rows["v"]?.size.source == .estimate)
    }
}

/// Answers with the lengths a test gives, and notes every read. A video without one is only in iCloud.
private final class TrackReader: ItemFiles {
    private struct State {
        var lengths: [ItemID: Int64?] = [:]
        var reads: [ItemID] = []
        var beforeRead: (@Sendable (ItemID) -> Void)?
    }

    private let state = Mutex(State())

    var lengths: [ItemID: Int64?] {
        get { state.withLock { $0.lengths } }
        set { state.withLock { $0.lengths = newValue } }
    }
    var beforeRead: (@Sendable (ItemID) -> Void)? {
        get { state.withLock { $0.beforeRead } }
        set { state.withLock { $0.beforeRead = newValue } }
    }
    var reads: [ItemID] { state.withLock { $0.reads } }

    func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64? {
        beforeRead?(video)
        let length = state.withLock { state in
            state.reads.append(video)
            return state.lengths[video]
        }
        guard let length else { throw .notOnDevice }
        return length
    }

    func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64 { throw .unavailable }
    func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest { throw .unavailable }
    func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest { throw .unavailable }
}

private final class Reports: Sendable {
    private let updates = Mutex<[[ItemID: ItemSize]]>([])
    func add(_ update: AnalysisUpdate) { updates.withLock { $0.append(update.findings.compactMapValues(\.size)) } }
    var all: [[ItemID: ItemSize]] { updates.withLock { $0 } }
}

/// Work is not allowed until `resume`.
private final class Pause: WorkConditions {
    private let isAllowed = Mutex(false)
    private let changes = AsyncStream.makeStream(of: Bool.self)
    private let asks = AsyncStream.makeStream(of: Void.self)

    var allowsWork: Bool { isAllowed.withLock { $0 } }
    /// Yields each time somebody starts to wait, and ends with the pass.
    var asked: AsyncStream<Void> { asks.stream }
    func passHasEnded() { asks.continuation.finish() }

    func updates() -> AsyncStream<Bool> {
        asks.continuation.yield()
        return changes.stream
    }

    func resume() {
        isAllowed.withLock { $0 = true }
        changes.continuation.yield(true)
    }
}
