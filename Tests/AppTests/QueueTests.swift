import Foundation
import LookTwiceCore
import LookTwiceFake
import SwiftUI
import Testing

@testable import LookTwice

/// The delete queue on screen, and the way from it into a final review.
@Suite(.timeLimit(.minutes(5))) struct QueueTests {
    private let navigator = Navigator()
    private let library = FakeLibrary()

    /// Four look-alikes, two photos by themselves and two RAW photos. No gate offers groups or RAW photos yet.
    private func open(canDelete: Bool = true) async throws -> Session {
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
        gates.copyJobs = true
        gates.realDeletes = canDelete
        let parts = ReviewEngine.Parts(
            library: library, deleter: canDelete ? library : nil, saver: library, exporter: FakeExporter(library),
            files: library, analyzer: analyzer, store: MemoryStore(), attemptJournal: MemoryJournal(),
            copyJournal: MemoryJournal(), gates: gates,
            workspace: .temporaryDirectory.appending(component: UUID().uuidString))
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

    /// Opens the final review and confirms it. Photos never answers.
    private func sendWithoutAnswer(_ session: Session) async throws -> [ItemID] {
        library.onPrompt { _ in .noAnswer(removing: false) }
        await session.openReview(over: navigator)
        let review = try #require(session.review)
        review.hasRead = true
        review.confirm()
        try await until { session.queue.unresolved != nil }
        return review.list.items
    }

    // MARK: What a tap did besides

    /// The line is read on any screen, where nobody may be thinking of that group.
    @Test func aTapThatMakesOthersWaitSaysWhichOnes() async throws {
        let session = try await open()
        let group = try #require(session.queue.groups.first)
        await session.queueOthers(in: group)
        await session.delete(group.keeper, from: .groups)
        #expect(
            session.message?.text == """
                You queued the keeper of 3 photos, so they need another look now. Every photo of a group is queued now, \
                so its keeper is held back.
                """)
    }

    /// The original waited for another reason when its copy went, so nobody has said that yet.
    @Test func whoQueuesAnOriginalAgainHearsThatItsCopyIsGone() async throws {
        let session = try await open()
        library.add(
            LibraryItem(
                id: "film", media: .video, capturedAt: Date(timeIntervalSinceReferenceDate: 800_500_000),
                pixelWidth: 3840, pixelHeight: 2160, duration: 10,
                files: [LibraryFile(role: .video, name: "film.MOV", type: "com.apple.quicktime-movie")]))
        let copy = try #require(try await session.engine.copies.make(.video1080, of: "film").pairedCopy)
        await session.queueOriginal(of: copy)
        library.setFavorite(true, "film")
        try await until { session.queue.decisions["film"]?.stale == .favorited }
        library.holdNotices()
        library.remove([copy])
        await session.delete("film", from: .videos, overriding: [.favorite])
        #expect(session.message?.text == "Its smaller copy can’t be found any more, so it needs another look.")
    }

    // MARK: While a request is open

    /// Listed under “Needs another look”, it would have buttons that do nothing, and nobody would know that Photos may
    /// still delete it.
    @Test func anItemOfAnOpenRequestIsWaitingWhateverChangedAboutIt() async throws {
        let session = try await open()
        try await queue("bench", "tree", in: session)
        let asked = try await sendWithoutAnswer(session)
        library.setFavorite(true, "bench")
        try await until { session.queue.decisions["bench"]?.stale == .favorited }
        let batch = Batch(session)
        #expect(batch.waiting == asked)
        #expect(Set(asked) == ["bench", "tree"])
        #expect(batch.stale.isEmpty)
        #expect(batch.chosen.isEmpty)
    }

    /// Another keeper takes back what was queued against the earlier one. It does not take back the request.
    @Test func anItemOfAnOpenRequestIsWaitingWithoutItsDecisionToo() async throws {
        let session = try await open()
        let group = try #require(session.queue.groups.first)
        let next = try #require(group.members.first { $0 != group.keeper })
        await session.queueOthers(in: group)
        await session.keep(next)
        try await until { session.queue.decisions.count == 2 }
        let asked = try await sendWithoutAnswer(session)
        await session.makeKeeper(next, in: group.id)
        try await until { session.queue.decisions.isEmpty }
        #expect(asked.count == 2)
        #expect(Batch(session).waiting == asked)
    }

    @Test func whatChangedOutsideTheRequestStillNeedsAnotherLook() async throws {
        let session = try await open()
        try await queue("bench", in: session)
        _ = try await sendWithoutAnswer(session)
        try await queue("tree", in: session)
        library.edit("tree")
        try await until { session.queue.decisions["tree"]?.stale == .edited }
        #expect(Batch(session).stale.map(\.item) == ["tree"])
    }

    @Test func whoWaitsForPhotosIsToldWhatHelps() async throws {
        let session = try await open()
        try await queue("bench", "tree", in: session)
        _ = try await sendWithoutAnswer(session)
        let request = try #require(session.queue.unresolved)
        #expect(String(localized: request.line).contains("restart this device"))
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

    /// Below “Removed 3 photos”, that two were left out would be read as said of those.
    @Test func anAnswerDoesNotShowTheMessageOfAnotherScreen() async throws {
        let session = try await open()
        try await queue("bench", in: session)
        let choices = AsyncStream.makeStream(of: PromptChoice.self)
        library.onPrompt { _ in await choices.stream.first { _ in true } ?? .dontAllow }
        await session.openReview(over: navigator)
        let review = try #require(session.review)
        review.hasRead = true
        review.confirm()
        try await until { session.queue.unresolved != nil }
        await review.leave()
        session.say("Two were left out.")
        choices.continuation.yield(.delete)
        try await until { session.review === review }
        #expect(session.message == nil)
    }

    @Test func theQueueKnowsThatAReviewIsBeingOpened() async throws {
        let session = try await open()
        try await queue("bench", in: session)
        // The main actor takes both in this order, so the second one comes before the queue has answered the first.
        let opening = Task { await session.openReview(over: navigator) }
        let isOpening = Task { session.isOpeningReview }
        #expect(await isOpening.value)
        await opening.value
        #expect(!session.isOpeningReview)
        #expect(session.review != nil)
    }

    /// What it says about Confirm is what comes of Confirm, also while the app can't delete from the user's library.
    @Test(arguments: [true, false]) func aReviewSaysWhetherAnythingWillBeSent(canDelete: Bool) async throws {
        let session = try await open(canDelete: canDelete)
        try await queue("bench", in: session)
        await session.openReview(over: navigator)
        let review = try #require(session.review)
        #expect(String(localized: review.aboutConfirm).contains("sends nothing") == !canDelete)
        review.hasRead = true
        review.confirm()
        try await until {
            switch review.stage {
            case .reading, .sending: false
            default: true
            }
        }
        let isSent = if case .answered = review.stage { true } else { false }
        #expect(isSent == canDelete)
    }

    // MARK: All of a section

    @Test func aSectionIsLeftOutAndTakenBackAsAWhole() async throws {
        let session = try await open()
        try await queue("bench", "tree", in: session)
        await session.leaveOut(true, Batch(session).sections[0].decisions.filter { $0.item == "bench" })
        try await until { Batch(session).chosen == ["tree"] }
        // One is still in, so all of them go out.
        await session.leaveAllOut(of: .months)
        try await until { Batch(session).chosen.isEmpty }
        await session.leaveAllOut(of: .months)
        try await until { Batch(session).chosen.count == 2 }
    }

    /// They have a section of their own, whichever screen they were queued on.
    @Test func rawPhotosAreLeftOutBySomethingOfTheirOwn() async throws {
        let session = try await open()
        try await queue("bench", "raw-1", "raw-2", in: session)
        await session.leaveAllOut(of: nil)
        try await until { session.queue.decisions.values.count(where: \.isLeftOut) == 2 }
        #expect(Batch(session).chosen == ["bench"])
    }

    /// A tick can come up where Keep was, and a double tap there was not meant for it. Ticks by themselves can be
    /// tapped as fast as anyone likes.
    @Test func aTickIgnoresOnlyTheRestOfATapOnSomethingElse() {
        let taps = Taps(), start = ContinuousClock.now
        var ticked = 0
        func tick(after pauses: Double) { taps.pass(at: start + Taps.pause * pauses) { ticked += 1 } }
        tick(after: 0)
        tick(after: 0.1)
        #expect(ticked == 2)
        taps.take(at: start + Taps.pause) {}
        tick(after: 1.5)
        #expect(ticked == 2)
        tick(after: 2)
        #expect(ticked == 3)
    }

    // MARK: Photos of one group

    /// Their type and their date are the same, so by ear they would all be one photo.
    @Test func everyPhotoOfAGroupHasASpokenNameOfItsOwn() async throws {
        let session = try await open()
        let group = try #require(session.queue.groups.first)
        try await until { session.overview.placesInGroup.count == 4 }
        let rows = group.members.compactMap { session.index.rows[$0] }
        #expect(Set(rows.map(\.spokenName)).count == 1)
        #expect(Set(rows.map(session.spokenName)).count == 4)
        let alone = try #require(session.index.rows["bench"])
        #expect(session.spokenName(of: alone) == alone.spokenName)
    }

    /// The group screen counts what is in view, and the same photo has the same number there.
    @Test func aPhotoOutOfViewIsNotCountedInItsGroup() async throws {
        let session = try await open()
        // The index is the first to know. The photos are grouped again a moment later.
        var index = session.index
        index.rows["look-2"] = nil
        let overview = await Overview.of(index, session.queue, session.status, [], gates: session.engine.gates)
        let places = overview.placesInGroup
        #expect(places["look-1"]?.number == 1)
        #expect(places["look-3"]?.number == 2)
        #expect(places["look-4"]?.number == 3)
        #expect(places["look-4"]?.count == 3)
        #expect(places.count == 3)

        index.rows["look-3"] = nil
        index.rows["look-4"] = nil
        let alone = await Overview.of(index, session.queue, session.status, [], gates: session.engine.gates)
        #expect(alone.placesInGroup.isEmpty)
    }

    /// That a photo is held back as the last of its group is said for as long as it is so, and no longer.
    @Test func theLastOfAGroupIsHeldBackUntilAnotherOneIsKept() async throws {
        let session = try await open()
        let group = try #require(session.queue.groups.first)
        await session.queueOthers(in: group)
        #expect(session.heldBack(in: group) == nil)
        await session.delete(group.keeper, from: .groups)
        try await until { session.heldBack(in: group) == group.keeper }
        let other = try #require(group.members.first { $0 != group.keeper })
        await session.keep(other)
        try await until { session.queue.decisions[other] == nil }
        #expect(session.heldBack(in: group) == nil)
        #expect(session.queue.decisions[group.keeper]?.stale == .lastOfGroup)
    }

    /// With both told to wait for the others, neither could ever be queued again.
    @Test func anEarlierKeeperIsNotHeldBackBesideTheOneOfNow() async throws {
        let session = try await open()
        let group = try #require(session.queue.groups.first)
        let next = try #require(group.members.first { $0 != group.keeper })
        for item in group.members { await session.delete(item, from: .groups) }
        await session.makeKeeper(next, in: group.id)
        await session.delete(next, from: .groups)
        try await until { session.queue.stale.count == 2 }
        #expect(session.queue.stale.allSatisfy { $0.stale == .lastOfGroup })
        #expect(session.queue.groups.first.flatMap(session.heldBack) == next)
        await session.delete(group.keeper, from: .groups)
        try await until { session.isQueued(group.keeper) }
    }

    // MARK: The screen

    /// The answer can come while an item from the queue is open, and Done goes back to it. Only an empty queue has
    /// nothing more to offer.
    @Test(.enabled { await OnScreen.isPossible }, arguments: [true, false])
    func doneGoesHomeFromAnEmptyQueueAndNowhereElse(isItemOpen: Bool) async throws {
        let session = try await open()
        try await queue("bench", in: session)
        await session.openReview(over: navigator)
        let review = try #require(session.review)
        review.hasRead = true
        review.confirm()
        try await until { if case .answered = review.stage { session.queue.decisions.isEmpty } else { false } }
        if isItemOpen { navigator.open(.item("tree", .months)) }
        let screen = try await OnScreen(ReviewScreen(review: review).environment(navigator).environment(session))
        defer { screen.close() }
        try await screen.press(UIKeyCommand.inputEscape)
        try await until { session.review == nil }
        #expect(navigator.place == (isItemOpen ? .queue : .home))
        #expect(navigator.path.isEmpty != isItemOpen)
    }

    /// The bar comes up with the first photo that can be sent. Whoever goes through the others is far down by then.
    @Test(.enabled { await OnScreen.isPossible }) func theListKeepsItsPlaceWhenItsBarComesUp() async throws {
        let album = try await Album([(0..<10).map { ItemID("photo-\($0)") }])
        let session = album.session
        let group = try #require(album.groups.first)
        await session.queueOthers(in: group)
        await session.delete(group.keeper, from: .groups)
        try await until { session.queue.needingAnotherLook.count == group.members.count }
        let screen = try await OnScreen(
            NavigationStack { QueueScreen() }
                .environment(album.model).environment(album.navigator).environment(session)
                .frame(width: 393, height: 640))
        defer { screen.close() }
        try await screen.untilDrawn()
        try #require(!screen.takes("\r", .command))
        try #require(screen.lists.first).contentOffset.y = 600
        try await screen.untilDrawn()
        await session.delete(try #require(group.members.last { $0 != group.keeper }), from: .groups)
        try await screen.until("The bar") { screen.takes("\r", .command) }
        try await screen.untilDrawn()
        #expect(try #require(screen.lists.first).contentOffset.y >= 600)
    }
}
