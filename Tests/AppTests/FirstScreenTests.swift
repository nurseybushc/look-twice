import Foundation
import LookTwiceFake
import Synchronization
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// When the first screen comes up, and what it may say by then. One after the other, because most of them hold up a
/// thread, and a build machine has three. So every test that holds back a library is in here.
@Suite(.serialized, .timeLimit(.minutes(5))) struct FirstScreenTests {
    private let months = URL(string: "looktwice://months")!

    // MARK: The first launch

    @Test(arguments: [PhotosAccess.limited, .full])
    func itIsThereWhileTheLibraryIsRead(access: PhotosAccess) async throws {
        let photos = try await OwnPhotos(access)
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let model = photos.app(through: library)
        try await inTime { await model.start() }
        #expect(model.phase == .ready)
        let session = try #require(model.session)
        #expect(!session.isSample)
        #expect(session.index.rows.isEmpty)
        // And not that there is nothing in it.
        #expect(session.isReading)
        #expect(session.isGathering)

        library.letGo()
        try await until { !session.isGathering }
        #expect(session.index.rows.count == photos.library.entries.count)
        #expect(session.overview.report.library.count == photos.library.entries.count)
    }

    @Test(arguments: [PhotosAccess.notAsked, .declined, .restricted])
    func theSamplePhotosAreAllThereAtOnce(access: PhotosAccess) async throws {
        let model = AppModel(own: .inMemory(access), container: nil)
        await model.start()
        let session = try #require(model.session)
        #expect(session.isSample)
        #expect(!session.isGathering)
        #expect(session.overview.report.library.count > 0)
        #expect(session.overview.report.library.count == session.index.rows.count)
    }

    @Test func anEmptyLibraryIsSaidToBeEmptyOnceItWasRead() async throws {
        let photos = try await OwnPhotos()
        photos.library.remove(Set(photos.library.entries.keys))
        let model = photos.app()
        await model.start()
        let session = try #require(model.session)
        try await until { !session.isGathering }
        #expect(session.index.rows.isEmpty)
    }

    /// Access can be taken away and come back while the app runs. The word that everything was read can then come in a
    /// moment before the items do.
    @Test func aLibraryThatComesBackIsNeverSaidToBeEmpty() async throws {
        let photos = try await OwnPhotos()
        let session = try await photos.session()
        await session.start()
        try await until { !session.isGathering && !session.isStarting }
        photos.library.setAccess(.declined)
        try await until { session.status.access == .declined && session.index.rows.isEmpty }

        photos.library.setAccess(.full)
        var wasSaidToBeEmpty = false
        try await until {
            if session.index.rows.isEmpty, !session.isGathering { wasSaidToBeEmpty = true }
            return !session.index.rows.isEmpty
        }
        #expect(!wasSaidToBeEmpty)
    }

    // MARK: Later launches

    /// Only what has changed since is read, so nobody is told to wait, and no number starts at zero.
    @Test func afterTheFirstTimeItHasItsNumbersAtOnce() async throws {
        let photos = try await OwnPhotos()
        try await photos.readBefore()
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let session = try await photos.session(through: library)
        try await inTime { await session.start() }
        #expect(!session.isReading)
        #expect(!session.isGathering)
        #expect(session.overview.report.library.count == photos.library.entries.count)
        #expect(library.rounds == 0)
    }

    /// Photos has no history for the app at limited access, and one that ends at some time at full access. Then
    /// everything is read again, and what is known from the last time is shown meanwhile.
    @Test(arguments: [PhotosAccess.limited, .full])
    func whatIsKnownIsShownWhileEverythingIsReadAgain(access: PhotosAccess) async throws {
        let photos = try await OwnPhotos(access)
        try await photos.readBefore()
        photos.library.loseHistory()
        photos.library.remove(["bench"])
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let session = try await photos.session(through: library)
        try await inTime { await session.start() }
        let known = photos.library.entries.count + 1
        #expect(session.index.rows.count == known)
        #expect(session.overview.report.library.count == known)
        // It is the same at every launch, so it is said from the start.
        if access == .limited { #expect(session.isReading) }

        library.letGo()
        try await until { !session.isReading && !session.isStarting }
        #expect(session.index.rows["bench"] == nil)
        #expect(session.index.rows.count == known - 1)
        #expect(library.rounds == 1)
    }

    /// The app was closed in the middle of its first read.
    @Test func partOfALibraryIsNotTakenForTheWholeOfIt() async throws {
        let photos = try await OwnPhotos()
        try await photos.readBefore()
        let some = try photos.store.rows().prefix(5)
        try photos.store.erase()
        try photos.store.save(rows: Array(some))
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let session = try await photos.session(through: library)
        try await inTime { await session.start() }
        #expect(session.index.rows.count == 5)
        #expect(session.isReading)

        library.letGo()
        try await until { !session.isGathering }
        #expect(session.index.rows.count == photos.library.entries.count)
    }

    /// The app was killed while iOS asked, and by now the user lets it see less than before.
    @Test func whatWasLeftUnfinishedIsSettledBeforeIt() async throws {
        let photos = try await OwnPhotos()
        let killed = try await photos.session()
        await killed.start()
        await killed.engine.finishWork()
        await killed.delete("bench", from: .months)
        try await killed.send("bench", from: photos.library)
        photos.library.holdNotices()
        photos.library.setSelected(false, "cabin")
        photos.library.setAccess(.limited)

        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let session = try await photos.session(through: library)
        #expect(session.engine.queue.updates.value.unresolved != nil)
        try await inTime {
            await session.start()
            // At this moment, and not a little later, when the session has heard more from the engine.
            #expect(session.queue.unresolved == nil)
            #expect(!session.status.app.notices.isEmpty)
            #expect(session.index.rows["cabin"] == nil)
            #expect(session.index.rows["bench"] != nil)
        }
    }

    // MARK: What can happen meanwhile

    /// It is stored then. But no photo is compared for a library that nobody shows any more.
    @Test func stoppingWaitsForTheReadAndForNothingElse() async throws {
        var photos = try await OwnPhotos()
        photos.analyzer = EndlessAnalyzer()
        photos.gates.levels = [.standard: 1]
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let session = try await photos.session(through: library)
        try await inTime { await session.start() }
        let stop = Task { await session.stop() }
        try await Task.sleep(for: .milliseconds(100))
        library.letGo()
        try await inTime { await stop.value }
        #expect(try photos.store.rows().count == photos.library.entries.count)
        #expect(!session.engine.status.value.isAnalyzing)
    }

    /// iOS brings the app to the foreground at launch as well.
    @Test func theLibraryIsReadOnce() async throws {
        let photos = try await OwnPhotos(.limited)
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let model = photos.app(through: library)
        try await inTime { await model.start() }
        try await inTime { await model.enterForeground() }
        library.letGo()
        try await until { model.library?.isStarting == false }
        #expect(library.rounds == 1)
        // From here on it is looked at each time.
        await model.enterForeground()
        #expect(library.rounds == 2)
    }

    @Test(arguments: PhotosAccess.allCases)
    func aLinkThatStartsTheAppOpensItsScreenMeanwhile(access: PhotosAccess) async throws {
        let photos = try await OwnPhotos(access)
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let model = photos.app(through: library)
        // iOS hands over the link while the app opens its library.
        let start = Task { await model.start() }
        try await inTime { await model.open(months) }
        #expect(model.phase == .ready)
        #expect(model.navigator.place == .months)
        // The launch screen has seen access go from not known to what it is.
        await model.accessChanged()
        #expect(model.navigator.place == .months)

        library.letGo()
        await start.value
        try await until { model.library?.isStarting == false }
        await model.accessChanged()
        #expect(model.navigator.place == .months)
        #expect(model.session?.isSample == (access.reach == 0))
    }

    /// The user can go on at once, also with what the library is still read for.
    @Test func anItemCanBeQueuedMeanwhile() async throws {
        let photos = try await OwnPhotos(.limited)
        try await photos.readBefore()
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let session = try await photos.session(through: library)
        try await inTime { await session.start() }
        try await inTime { await session.delete("bench", from: .months) }
        #expect(session.engine.queue.updates.value.decisions["bench"] != nil)
        library.letGo()
        try await until { !session.isStarting }
        #expect(session.engine.queue.updates.value.decisions["bench"] != nil)
    }

    @Test func aTourBegunMeanwhileGoesOn() async throws {
        let photos = try await OwnPhotos(.notAsked)
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let model = photos.app(through: library) { photos.library.setAccess(.full) }
        await model.start()
        let asking = Task { await model.askForAccess(sharesLibrary: false) }
        try await until { model.access == .full }
        await model.tour(true)
        library.letGo()
        await asking.value
        #expect(model.isTouring)
        #expect(model.session?.isSample == true)
    }

    @Test func theQuestionAboutTheSharedLibraryIsAnsweredMeanwhile() async throws {
        let photos = try await OwnPhotos()
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let model = photos.app(through: library)
        try await inTime { await model.start() }
        #expect(model.needsSharedLibraryAnswer)
        let session = try #require(model.library)
        try await inTime { await session.engine.setSharesLibrary(true) }
        try await until { !model.needsSharedLibraryAnswer }

        library.letGo()
        try await until { !session.isStarting }
        #expect(session.engine.status.value.app.sharesLibrary == true)
    }

    /// The library is read after iOS has answered. The user can change the answer in Settings before that ends.
    @Test func aLaterAnswerToItStays() async throws {
        let photos = try await OwnPhotos(.notAsked)
        let library = HeldLibrary(photos.library)
        defer { library.letGo() }
        let model = photos.app(through: library) { photos.library.setAccess(.full) }
        await model.start()
        let engine = try #require(model.library).engine
        let asking = Task { await model.askForAccess(sharesLibrary: true) }
        try await until { model.access == .full }
        #expect(engine.status.value.app.sharesLibrary == true)
        await engine.setSharesLibrary(false)

        library.letGo()
        await asking.value
        #expect(engine.status.value.app.sharesLibrary == false)
    }
}

/// Reads no further than a test lets it, as a large library takes its time.
private nonisolated final class HeldLibrary: PhotoLibrary {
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
    func history(since token: HistoryToken) throws(HistoryUnavailable) -> Set<ItemID> {
        try library.history(since: token)
    }
    func notices() -> AsyncStream<LibraryNotice> { library.notices() }
}

/// Is never done with a photo, unless it is told to stop.
private nonisolated struct EndlessAnalyzer: ImageAnalyzer {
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

/// Does what must not have to wait for something that is held.
private func inTime(_ location: SourceLocation = #_sourceLocation, _ work: @escaping () async -> Void) async throws {
    var isDone = false
    Task {
        await work()
        isDone = true
    }
    try await until(location) { isDone }
}
