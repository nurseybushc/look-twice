import LookTwiceFake
import Testing
import UIKit

@testable import LookTwice
@testable import LookTwiceCore

/// What comes up over the screens: the final review, the copy sheet and the questions. iOS drops whatever is to come up
/// together with something else, and the app would go on waiting for it.
@Suite(.timeLimit(.minutes(5))) struct LayersTests {
    /// The whole app, with one photo it queues at once and two favorites it asks about.
    private func open() async throws -> (Album, OnScreen) {
        let album = try await Album(["bench"], ["tree"], ["lake"])
        for favorite in ["tree", "lake"] as [ItemID] { album.library.setFavorite(true, favorite) }
        await album.session.engine.setSharesLibrary(false)
        album.model.skipWelcome()
        album.navigator.go(to: .queue)
        try await until {
            album.session.index.rows["lake"]?.state.protections == [.favorite] && !album.model.needsSharedLibraryAnswer
        }
        return (album, try await OnScreen(LaunchView(), in: album.model))
    }

    /// Photos can answer at any time. After a second the question is up, and before that it is on its way.
    @Test(arguments: [0, 200, 1000]) func anAnswerOfPhotosComesUpOnceTheQuestionIsAnswered(delay: Int) async throws {
        let (album, screen) = try await open()
        defer { screen.close() }
        let (session, navigator) = (album.session, album.navigator)
        let choices = AsyncStream.makeStream(of: PromptChoice.self)
        album.library.onPrompt { _ in await choices.stream.first { _ in true } ?? .dontAllow }
        await session.delete("bench", from: .months)
        await session.openReview(over: navigator)
        let review = try #require(session.review)
        review.hasRead = true
        review.confirm()
        try await until { session.queue.unresolved != nil }
        try await screen.until("The wait") { screen.layers == [.cover] }
        await review.leave()
        try await screen.until("The queue") { screen.layers.isEmpty && navigator.isClear }

        await session.delete("tree", from: .months)
        try await Task.sleep(for: .milliseconds(delay))
        choices.continuation.yield(.delete)
        try await until { session.review === review }
        try await screen.until("The question") { screen.layers == [.question] }
        // It stays there until the user has answered it.
        try await Task.sleep(for: .milliseconds(500))
        #expect(screen.layers == [.question])
        #expect(session.override?.item == "tree")
        session.override = nil
        try await screen.until("The answer of Photos") { screen.layers == [.cover] }

        // And the app goes on.
        await review.leave()
        try await screen.until("The queue again") { screen.layers.isEmpty && navigator.isClear }
        await session.delete("lake", from: .months)
        try await screen.until("The next question") { screen.layers == [.question] }
    }

    /// A window can be made narrower or wider at any time, also while the question is still on its way.
    @Test(arguments: [200, 1000], [UIUserInterfaceSizeClass.compact, .regular])
    func aQuestionStaysWhenTheLayoutsSwap(delay: Int, to width: UIUserInterfaceSizeClass) async throws {
        let (album, screen) = try await open()
        defer { screen.close() }
        screen.window.traitOverrides.horizontalSizeClass = width == .compact ? .regular : .compact
        try await screen.untilDrawn()
        await album.session.delete("tree", from: .months)
        try await Task.sleep(for: .milliseconds(delay))
        screen.window.traitOverrides.horizontalSizeClass = width
        try await Task.sleep(for: .milliseconds(500))
        try await screen.until("The question") { screen.layers == [.question] }
        #expect(album.session.override?.item == "tree")
    }

    /// Each stage of a review has its button where the last one had its own, and Photos can answer just as the user taps
    /// Close. Nobody would learn what became of the photos.
    @Test func whatComesUpInAReviewTakesNoTapAtOnce() async throws {
        let (album, screen) = try await open()
        defer { screen.close() }
        let (session, navigator) = (album.session, album.navigator)
        let choices = AsyncStream.makeStream(of: PromptChoice.self)
        album.library.onPrompt { _ in await choices.stream.first { _ in true } ?? .dontAllow }
        await session.delete("bench", from: .months)
        /// Waits until a tap half a pause after this would do nothing.
        func holdsTaps(_ what: String, after change: () async -> Void) async throws {
            // What came up last holds nothing back any more.
            try await Task.sleep(for: Taps.pause)
            let start = ContinuousClock.now
            func isHeld() -> Bool {
                var isTaken = false
                session.taps.pass(at: start + Taps.pause / 2) { isTaken = true }
                return !isTaken
            }
            #expect(!isHeld())
            await change()
            try await screen.until(what, isHeld)
        }
        try await holdsTaps("The list") { await session.openReview(over: navigator) }
        let review = try #require(session.review)
        try await screen.until("Confirm") { review.hasRead }
        try await holdsTaps("The wait") { review.confirm() }
        try await until { session.queue.unresolved != nil }
        try await holdsTaps("The answer of Photos") { choices.continuation.yield(.delete) }
        #expect(review.stage != .sending)
    }

    /// As when the key for a smaller copy is pressed right after the one for Delete.
    @Test func theCopySheetDoesNotComeUpWithAQuestion() async throws {
        let (album, screen) = try await open()
        defer { screen.close() }
        let (session, navigator) = (album.session, album.navigator)
        await session.delete("tree", from: .months)
        session.askAboutCopies(of: [], over: navigator)
        try await screen.until("The question") { screen.layers == [.question] }
        session.override = nil
        try await screen.until("The queue") { screen.layers.isEmpty }
        #expect(navigator.isClear && navigator.asking == nil)
        session.askAboutCopies(of: [], over: navigator)
        try await screen.until("The sheet") { screen.layers == [.sheet] }
    }

    /// The queue can be busy when the user taps Delete, and the sheet is a tap away.
    @Test(arguments: [0, 200, 1000]) func aQuestionComesUpOnceTheCopySheetHasGone(delay: Int) async throws {
        let (album, screen) = try await open()
        defer { screen.close() }
        album.navigator.asking = CopyQuestion(items: [])
        try await Task.sleep(for: .milliseconds(delay))
        await album.session.delete("tree", from: .months)
        try await screen.until("The sheet") { screen.layers == [.sheet] }
        album.navigator.asking = nil
        try await screen.until("The question") { screen.layers == [.question] }
        #expect(album.session.override?.item == "tree")
    }
}
