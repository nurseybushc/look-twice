import Foundation
import LookTwiceFake
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// How far the user has come in a month. Screens come and go, and these tests call what a screen calls.
@Suite(.timeLimit(.minutes(5))) final class MonthRunTests {
    private let session: Session
    private let library: FakeLibrary
    /// When the last tap came. Each one waits until its photo was seen.
    private var now = ContinuousClock.now

    init() async throws {
        session = try await OwnLibrary.inMemory(.full).open()
        library = try #require(session.pictures.media as? SampleMedia).library
        await session.start()
        await session.engine.finishWork()
        try await until { session.hasWholeLibrary }
    }

    /// Gives up when the time limit cancels the test.
    private func until(_ isSo: () throws -> Bool) async throws {
        while try !isSo() {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    /// A month of 2026 as the screens show it now.
    private func month(_ number: Int) throws -> MonthReview.Month {
        try #require(session.overview.months.months.first { $0.month == YearMonth(year: 2026, month: number) })
    }

    /// Opens a month, or opens it again.
    private func open(_ number: Int) throws -> MonthRun {
        let month = try month(number)
        let run = session.run(of: month)
        run.takeIn(month.left, in: session)
        showNext(of: run)
        return run
    }

    private func onScreen(_ run: MonthRun) -> ItemID? { run.upcoming(in: session).first }

    private func showNext(of run: MonthRun) { run.show(onScreen(run), in: session, at: now) }

    private func tap(_ answer: MonthAnswer, in run: MonthRun) async throws {
        now += Taps.pause * 2
        await run.take(answer, on: try #require(onScreen(run)), in: session, at: now)
        showNext(of: run)
    }

    private func tapReviewAgain(in run: MonthRun) async {
        now += Taps.pause * 2
        await run.startOver(in: session, at: now)
    }

    // MARK: Leaving and coming back

    /// As when the user goes back, turns a large phone, or resizes the window.
    @Test func aMonthThatIsOpenedAgainGoesOnWhereItWas() async throws {
        let first = try open(7)
        try await tap(.keep, in: first)
        try await tap(.delete, in: first)
        try await until { try month(7).reviewed == 2 }

        let again = try open(7)
        #expect(onScreen(again) == "beach-2")
        #expect(again.position(of: "beach-2") == 3)
        #expect(again.order?.count == 9)
        await again.undo(in: session)
        #expect(session.queue.decisions.isEmpty)
        #expect(onScreen(again) == "beach-1")
        await again.undo(in: session)
        #expect(onScreen(again) == "beach-walk")
        #expect(!again.canUndo(in: session))
    }

    /// iOS ends an app in the background whenever it needs the room.
    @Test func undoGoesBackThroughTheAnswersFromBeforeTheAppWasStarted() async throws {
        let before = try open(7)
        try await tap(.keep, in: before)
        try await tap(.delete, in: before)
        try await until { try month(7).reviewed == 2 }

        let month = try month(7)
        let run = MonthRun(month, answered: session.status.app.months[month.month]?.reviewed ?? [])
        run.takeIn(month.left, in: session)
        showNext(of: run)
        #expect(onScreen(run) == "beach-2")
        #expect(run.order?.count == 7)
        await run.undo(in: session)
        #expect(session.queue.decisions.isEmpty)
        #expect(onScreen(run) == "beach-1")
        try await tap(.keep, in: run)
        #expect(onScreen(run) == "beach-2")
        await run.undo(in: session)
        await run.undo(in: session)
        #expect(onScreen(run) == "beach-walk")
        #expect(run.order?.count == 9)
        #expect(!run.canUndo(in: session))
    }

    @Test func eachMonthHasAPlaceOfItsOwn() async throws {
        try await tap(.keep, in: try open(7))
        let june = try open(6)
        #expect(!june.canUndo(in: session))
        #expect(june.position(of: try #require(onScreen(june))) == 1)
    }

    @Test func anAnswerCountsAlsoWhenTheScreenIsGoneBeforeItIsThrough() async throws {
        let run = try open(7)
        now += Taps.pause * 2
        await run.take(.delete, on: "beach-walk", in: session, at: now)
        #expect(run.canUndo(in: session))
        // It has been looked at, also once it is out of the queue.
        await session.keep("beach-walk")
        #expect(session.engine.status.value.app.months[YearMonth(year: 2026, month: 7)]?.reviewed == ["beach-walk"])
    }

    /// The third photo of March was edited, so it is asked about first.
    @Test func theAnswerToAQuestionCountsAlsoWhenTheMonthWasLeftMeanwhile() async throws {
        let run = try open(3)
        try await tap(.keep, in: run)
        try await tap(.keep, in: run)
        try await tap(.delete, in: run)
        #expect(onScreen(run) == "lake-2")
        await session.carryOut(try #require(session.override))
        session.catchUp()

        _ = try open(3)
        #expect(onScreen(run) == "lake-3")
        await run.undo(in: session)
        #expect(session.queue.decisions.isEmpty)
        #expect(onScreen(run) == "lake-2")
        await run.undo(in: session)
        #expect(onScreen(run) == "lake-1")
    }

    @Test func theReviewOfAnotherLibraryBeginsAfresh() async throws {
        try await tap(.keep, in: try open(7))
        let renamed = library.replaceIdentifiers()
        let first = try #require(renamed["beach-walk"])
        try await until { try session.hasWholeLibrary && month(7).left.first == first }
        let run = try open(7)
        #expect(!run.canUndo(in: session))
        #expect(run.position(of: first) == 1)
        #expect(run.order?.count == 9)
    }

    /// The app has forgotten what was reviewed, so there is nothing to take back.
    @Test func aMonthBeginsAfreshOnceAccessWasLost() async throws {
        try await tap(.keep, in: try open(7))
        library.setAccess(.declined)
        try await until { session.overview.months.months.isEmpty }
        library.setAccess(.full)
        try await until { session.hasWholeLibrary && !session.overview.months.months.isEmpty }
        let run = try open(7)
        #expect(!run.canUndo(in: session))
        #expect(onScreen(run) == "beach-walk")
    }

    // MARK: Which photo an answer is about

    /// As when a key still belongs to the button of the photo before.
    @Test func anAnswerAboutAPhotoThatIsNotOnScreenDoesNothing() async throws {
        let run = try open(7)
        try await tap(.keep, in: run)
        now += Taps.pause * 2
        await run.take(.delete, on: "beach-walk", in: session, at: now)
        #expect(session.engine.queue.updates.value.decisions.isEmpty)
        #expect(onScreen(run) == "beach-1")
    }

    /// iOS waits before it repeats a key. By then the next photo has been on screen for a while.
    @Test(arguments: [Duration.milliseconds(50), .milliseconds(400), .milliseconds(500)])
    func aKeyThatIsHeldDownAnswersOnePhoto(repeatsAfter wait: Duration) async throws {
        let run = try open(7)
        now += Taps.pause * 2
        for press in 0..<40 {
            let item = try #require(onScreen(run))
            await run.take(.delete, on: item, in: session, at: now)
            if onScreen(run) != item { showNext(of: run) }
            now += press == 0 ? wait : .milliseconds(50)
        }
        #expect(session.queue.decisions.map(\.key) == ["beach-walk"])
        // The key was let go.
        try await tap(.delete, in: run)
        #expect(session.queue.decisions.count == 2)
    }

    // MARK: Items that come and go

    enum Leaving: CaseIterable { case deleted, hidden, datedToAnotherMonth }

    @Test(arguments: Leaving.allCases)
    func thePlaceMovesWithAPhotoThatLeavesTheMonth(leaving: Leaving) async throws {
        let run = try open(7)
        try await tap(.keep, in: run)
        try await tap(.keep, in: run)
        try await until { try month(7).reviewed == 2 }
        switch leaving {
        case .deleted: library.remove(["beach-walk"])
        case .hidden: library.setHidden(true, "beach-walk")
        case .datedToAnotherMonth: library.setDate(try month(6).start, "beach-walk")
        }
        // That it is no longer reviewed can come in before the news that it is gone.
        try await until { try month(7).reviewed + month(7).left.count == 8 }
        _ = try open(7)
        #expect(onScreen(run) == "beach-2")
        #expect(run.position(of: "beach-2") == 2)
        #expect(run.order?.count == 8)
        // Undo passes over it.
        await run.undo(in: session)
        #expect(onScreen(run) == "beach-1")
        #expect(!run.canUndo(in: session))
    }

    @Test func aPhotoThatComesInLaterGoesToTheEnd() async throws {
        let run = try open(7)
        try await tap(.keep, in: run)
        library.add(LibraryItem(id: "late", capturedAt: try month(7).start))
        try await until { try month(7).left.contains("late") }
        _ = try open(7)
        #expect(onScreen(run) == "beach-1")
        #expect(run.position(of: "beach-1") == 2)
        #expect(run.order?.last == "late")
    }

    // MARK: Undo and Review again

    @Test func undoLeavesTheDecisionOfAnotherScreenAlone() async throws {
        let run = try open(7)
        try await tap(.keep, in: run)
        await session.delete("beach-walk", from: .compare)
        session.catchUp()
        #expect(!run.canUndo(in: session))
        await run.undo(in: session)
        #expect(session.engine.queue.updates.value.decisions["beach-walk"] != nil)
    }

    /// Two quick taps on the last screen of a month.
    @Test func reviewAgainWaitsForAnUndoThatIsUnderWay() async throws {
        let run = try open(9)
        try await tap(.keep, in: run)
        try await tap(.delete, in: run)
        #expect(onScreen(run) == nil)
        // The main actor takes both in this order, so the second one comes before the queue has answered the first.
        let undo = Task { await run.undo(in: session) }
        let again = Task { await tapReviewAgain(in: run) }
        await again.value
        await undo.value
        #expect(onScreen(run) == "recording")
        #expect(run.result(in: session) == .init(kept: 1))
    }

    @Test func reviewAgainPressedTwiceStillShowsTheKeptPhotos() async throws {
        let run = try open(9)
        try await tap(.keep, in: run)
        try await tap(.keep, in: run)
        await tapReviewAgain(in: run)
        session.catchUp()
        await tapReviewAgain(in: run)
        #expect(run.upcoming(in: session) == ["screen-ticket", "recording"])
    }

    /// On a small phone Review again comes up under the finger that has just tapped Keep for the last photo.
    @Test func aDoubleTapOnTheLastPhotoDoesNotStartTheMonthOver() async throws {
        let run = try open(9)
        try await tap(.keep, in: run)
        try await tap(.keep, in: run)
        await run.startOver(in: session, at: now + Taps.pause / 2)
        session.catchUp()
        #expect(run.result(in: session) == .init(kept: 2))
    }

    // MARK: What came of it

    @Test func theEndOfAMonthCountsNothingOfAnotherMonth() async throws {
        await session.delete("bench", from: .months)
        let run = try open(9)
        try await tap(.keep, in: run)
        try await tap(.delete, in: run)
        #expect(session.queue.decisions.count == 2)
        #expect(run.result(in: session) == .init(kept: 1, queued: 1))
    }

    /// Photos was asked about it, so it needs no other look until there is an answer.
    @Test func aPhotoInAnOpenRequestStillCountsAsQueuedOnceItHasChanged() async throws {
        let run = try open(9)
        try await tap(.keep, in: run)
        try await tap(.delete, in: run)
        library.onPrompt { _ in .noAnswer(removing: false) }
        guard case .opened(let list, _) = await session.engine.openReview(of: ["recording"]) else {
            Issue.record("There is no final review.")
            return
        }
        let request = Task { await session.engine.queue.confirm(list.id) }
        defer { request.cancel() }
        try await until { !session.queue.locks.unresolved.isEmpty }
        library.edit("recording")
        try await until { session.queue.decisions["recording"]?.stale != nil }
        #expect(run.result(in: session) == .init(kept: 1, queued: 1))
    }
}
