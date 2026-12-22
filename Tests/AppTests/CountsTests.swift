import AppIntents
import LookTwiceFake
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// What the app leaves for the widget and for Shortcuts. Each test has defaults of its own.
@Suite(.timeLimit(.minutes(5))) final class CountsTests {
    private let name = "counts-\(UUID().uuidString)"
    private let container: CountsContainer

    init() throws { container = CountsContainer(try #require(UserDefaults(suiteName: name))) }
    deinit { UserDefaults.standard.removePersistentDomain(forName: name) }

    /// An app that has read its library, and the library itself.
    private func app(_ access: PhotosAccess = .full) async throws -> (AppModel, FakeLibrary) {
        let model = AppModel(own: .inMemory(access), container: container)
        await model.start()
        let session = try #require(model.library)
        await session.engine.finishWork()
        return (model, try #require(session.pictures.media as? SampleMedia).library)
    }

    /// Gives up when the time limit cancels the test.
    private func until(_ isSo: () -> Bool) async throws {
        while !isSo() {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    // MARK: Whose counts

    @Test func theUsersOwnLibraryIsCounted() async throws {
        let (model, _) = try await app()
        await model.leaveForeground()
        let first = try #require(container.counts)
        #expect(first.queued == 0)
        // The only item of its month.
        await model.library?.delete("screen-recipe", from: .screenshots)
        await model.leaveForeground()
        #expect(container.counts?.queued == 1)
        #expect(container.counts?.monthsLeft == first.monthsLeft - 1)
    }

    @Test func theSampleLibraryIsNotCountedWhileTheUserLooksAtIt() async throws {
        let (model, _) = try await app()
        await model.leaveForeground()
        let own = try #require(container.counts)
        await model.tour(true)
        let sample = try #require(model.session)
        try #require(sample.isSample)
        #expect(sample.counts == nil)
        await sample.delete("screen-recipe", from: .screenshots)
        #expect(sample.engine.queue.updates.value.decisions.count == 1)
        #expect(container.counts == own)
        await model.leaveForeground()
        #expect(container.counts == own)
    }

    @Test(arguments: [PhotosAccess.notAsked, .declined, .restricted])
    func withoutAccessThereAreNoCounts(access: PhotosAccess) async throws {
        // From a time when there was access.
        container.counts = SharedCounts()
        let (model, _) = try await app(access)
        #expect(container.counts == nil)
        let sample = try #require(model.session)
        #expect(sample.counts == nil)
        await sample.delete("screen-recipe", from: .screenshots)
        await model.leaveForeground()
        #expect(container.counts == nil)
    }

    // MARK: When

    @Test func everyChangeIsSharedWhileTheAppStaysOpen() async throws {
        let session = try await OwnLibrary.inMemory(.full).open()
        session.counts = CountsWriter(session.engine, in: container, atMostEvery: .zero)
        await session.start()
        await session.engine.finishWork()
        try await until { container.counts?.queued == 0 }
        for (earlier, item) in (["bench", "leaves", "cabin"] as [ItemID]).enumerated() {
            await session.delete(item, from: .months)
            try await until { container.counts?.queued == earlier + 1 }
        }
    }

    /// As when the user opens the rest of the library to the app.
    @Test func noNumberIsSharedFromHalfwayThroughTheLibrary() async throws {
        let (model, _) = try await app()
        await model.leaveForeground()
        let all = try #require(container.counts)
        let index = try #require(model.library).engine.index.state
        var part = index.value
        part.reading = .init(done: 1, total: part.rows.count)
        part.rows = part.rows.filter { $0.key == "bench" }
        index.send(part)
        await model.leaveForeground()
        #expect(container.counts == all)
        // The same rows, once they are all there is.
        part.reading = nil
        index.send(part)
        await model.leaveForeground()
        #expect(container.counts?.monthsLeft == 1)
    }

    @Test func aLossOfAccessClearsTheCountsBeforeAnyScreenShowsIt() async throws {
        let (model, library) = try await app()
        await model.leaveForeground()
        #expect(container.counts != nil)
        library.setAccess(.declined)
        try await until { model.access == .declined }
        #expect(container.counts == nil)
        await model.leaveForeground()
        #expect(container.counts == nil)
    }

    /// A large library takes a while to count, and access can go away meanwhile.
    @Test func whatWasBeingCountedDoesNotComeBack() async throws {
        let session = try await OwnLibrary.inMemory(.full).open()
        await session.start()
        let engine = session.engine
        await engine.finishWork()
        let writer = CountsWriter(engine, in: container)
        await writer.share()
        #expect(container.counts != nil)
        // The main actor takes both in this order: the round has read the library by then, and could not write yet.
        let round = Task { await writer.share() }
        let loss = Task {
            var lost = engine.status.value
            lost.app.historyToken = nil
            engine.status.send(lost)
            writer.follow(lost)
            #expect(container.counts == nil)
        }
        await loss.value
        _ = await round.value
        #expect(container.counts == nil)
    }

    @Test func aLibraryInThePlaceOfAnotherDoesNotShowItsCounts() async throws {
        let (model, library) = try await app()
        await model.library?.delete("bench", from: .months)
        await model.leaveForeground()
        #expect(container.counts?.queued == 1)
        library.replaceIdentifiers()
        try await until { model.library?.status.app.notices.contains(.libraryReplaced) == true }
        // The new one may have been counted by now.
        #expect(container.counts?.queued != 1)
        await model.library?.engine.finishWork()
        await model.leaveForeground()
        #expect(container.counts?.queued == 0)
    }

    // MARK: Without an App Group

    @Test func aBuildWithoutAnAppGroupSharesNothing() async throws {
        let model = AppModel(own: .inMemory(.full), container: nil)
        await model.start()
        await model.library?.engine.finishWork()
        await model.leaveForeground()
        #expect(model.sharedCounts == nil)
    }

    // MARK: The Shortcut

    @Test func theShortcutReturnsWhatWasSharedAndLeavesTheAppClosed() async throws {
        var counts = SharedCounts()
        (counts.queued, counts.monthsLeft, counts.skipped) = (3, 12, 1204)
        container.counts = counts
        let shortcut = GetCount()
        let model = AppModel(own: .inMemory(.full), container: container)
        shortcut.model = model
        for (kind, number) in [(.queued, 3), (.monthsLeft, 12), (.skipped, 1204)] as [(CountKind, Int)] {
            shortcut.count = kind
            #expect(try await shortcut.perform().value == number)
        }
        #expect(model.library == nil)
    }

    @Test func withNothingSharedTheShortcutSaysSoAndNotZero() async {
        let shortcut = GetCount()
        shortcut.model = AppModel(own: .inMemory(.full), container: container)
        shortcut.count = .queued
        await #expect(throws: NothingShared.self) { try await shortcut.perform().value }
    }
}
