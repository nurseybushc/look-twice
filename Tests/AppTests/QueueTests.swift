import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@testable import LookTwice

/// The delete queue on screen, and the way from it into a final review.
@Suite(.timeLimit(.minutes(5))) struct QueueTests {
    private let navigator = Navigator()
    private let library = FakeLibrary()

    /// Four look-alikes, two photos by themselves and two RAW photos. No gate offers groups or RAW photos yet.
    private func open() async throws -> Session {
        let analyzer = FakeAnalyzer()
        func add(_ id: ItemID, at second: Double, look: Double, isRAW: Bool = false) {
            library.add(
                LibraryItem(
                    id: id, capturedAt: Date(timeIntervalSinceReferenceDate: 800_000_000 + second),
                    files: [LibraryFile(role: .photo, name: id.rawValue, type: "public.data", isRAW: isRAW)]))
            analyzer.set(look: look, for: id)
        }
        for number in 1...4 { add(ItemID("look-\(number)"), at: Double(number), look: Double(number) / 10) }
        add("bench", at: 100_000, look: 100)
        add("tree", at: 200_000, look: 200)
        add("raw-1", at: 300_000, look: 300, isRAW: true)
        add("raw-2", at: 400_000, look: 400, isRAW: true)

        var gates = Gates()
        gates.levels[.standard] = 1
        gates.rawQueueing = true
        let parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: library, exporter: FakeExporter(library), files: library,
            analyzer: analyzer, store: MemoryStore(), attemptJournal: MemoryJournal(), copyJournal: MemoryJournal(),
            gates: gates, workspace: .temporaryDirectory.appending(component: UUID().uuidString))
        let media = SampleMedia(library: library, manifest: try SampleManifest.load())
        let session = Session(engine: try await ReviewEngine(parts), media: media)
        await session.start()
        await session.engine.finishWork()
        try await until { session.index.rows.count == 8 && session.queue.groups.count == 1 }
        navigator.go(to: .queue)
        return session
    }

    /// Gives up when the time limit cancels the test.
    private func until(_ isSo: () -> Bool) async throws {
        while !isSo() {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    private func queue(_ items: ItemID..., in session: Session) async throws {
        // A RAW photo is protected, so it is asked about.
        for item in items { await session.delete(item, from: .months, overriding: [.raw]) }
        try await until { items.allSatisfy(session.isQueued) }
    }

    // MARK: The way into the final review

    @Test func aReviewComesUpOverTheQueueAndNowhereElse() async throws {
        let session = try await open()
        try await queue("bench", "tree", in: session)
        // The user has gone Home while the list was being frozen.
        navigator.go(to: .home)
        await session.openReview(over: navigator)
        #expect(session.review == nil)
        // Left open, the list would stay frozen behind a screen that does not show it.
        #expect(session.engine.queue.updates.value.openReview == nil)

        navigator.go(to: .queue)
        await session.openReview(over: navigator)
        let review = try #require(session.review)
        #expect(Set(review.list.items) == ["bench", "tree"])
        #expect(session.engine.queue.updates.value.openReview == review.list.id)
    }

    /// The next list takes a moment to freeze, and Photos can answer meanwhile.
    @Test func aReviewDoesNotTakeThePlaceOfAnAnswer() async throws {
        let session = try await open()
        try await queue("bench", in: session)
        await session.openReview(over: navigator)
        let first = try #require(session.review)
        first.hasRead = true
        first.confirm()
        try await until { if case .answered = first.stage { true } else { false } }
        try await queue("tree", in: session)
        await session.openReview(over: navigator)
        #expect(session.review === first)
        #expect(session.engine.queue.updates.value.openReview == nil)
    }

    @Test func theQueueKnowsThatAReviewIsBeingOpened() async throws {
        let session = try await open()
        try await queue("bench", in: session)
        let opening = Task { await session.openReview(over: navigator) }
        await Task.yield()
        #expect(session.isOpeningReview)
        await opening.value
        #expect(!session.isOpeningReview)
        #expect(session.review != nil)
    }
}
