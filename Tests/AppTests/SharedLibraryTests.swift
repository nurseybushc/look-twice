import LookTwiceCore
import LookTwiceFake
import Testing

@testable import LookTwice

/// The question whether a delete can reach other people: when it comes up, and whose answer holds.
@Suite(.timeLimit(.minutes(5))) struct SharedLibraryTests {
    /// An app on its user's own library that has not been told yet.
    private func app(_ access: PhotosAccess = .full) async throws -> AppModel {
        let model = try await OwnPhotos(access).app()
        await model.start()
        return model
    }

    // MARK: When it comes up

    @Test func itIsAskedWhereverTheUserIs() async throws {
        let model = try await app()
        #expect(model.needsSharedLibraryAnswer)
        model.navigator.go(to: .queue)
        #expect(model.needsSharedLibraryAnswer)
        model.navigator.go(to: .similar, [.coverage])
        #expect(model.needsSharedLibraryAnswer)

        let engine = try #require(model.library).engine
        await engine.setSharesLibrary(false)
        try await until { !model.needsSharedLibraryAnswer }
        // As when the store was erased.
        await engine.setSharesLibrary(nil)
        try await until { model.needsSharedLibraryAnswer }
    }

    /// It is a sheet itself, and one that waits for itself would close as soon as it opens.
    @Test func itWaitsForWhatIsOnTopAndNotForItself() async throws {
        let model = try await app()
        model.navigator.hasQuestion = true
        #expect(model.needsSharedLibraryAnswer)

        model.navigator.isCovered = true
        #expect(!model.needsSharedLibraryAnswer)
        model.navigator.isCovered = false
        model.navigator.hasSheet = true
        #expect(!model.needsSharedLibraryAnswer)
        model.navigator.hasSheet = false
        model.showsWelcome = true
        #expect(!model.needsSharedLibraryAnswer)
        model.skipWelcome()
        // The question about a protected item.
        await model.library?.delete("harbor", from: .months)
        #expect(model.library?.override != nil)
        #expect(!model.needsSharedLibraryAnswer)
        model.library?.override = nil
        #expect(model.needsSharedLibraryAnswer)
    }

    /// They would go to the screen below it.
    @Test func itKeepsTheKeys() async throws {
        let album = try await Album(["a"])
        let screen = try await OnScreen(SharedLibrarySheet(engine: album.session.engine), in: album.model)
        defer { screen.close() }
        try await screen.until("The question") { !album.navigator.isInFront(nil) }
        screen.close()
        try await screen.until("The screen below") { album.navigator.isInFront(nil) }
    }

    @Test func itIsNotAskedAboutTheSamplePhotos() async throws {
        let model = try await app()
        await model.tour(true)
        #expect(!model.needsSharedLibraryAnswer)
        await model.tour(false)
        #expect(model.needsSharedLibraryAnswer)
        #expect(try await !app(.declined).needsSharedLibraryAnswer)
    }

    // MARK: The answer

    /// What the app has stored goes when the library is another one, and the answer with it.
    @Test func theAnswerIsForTheLibraryThatOpens() async throws {
        let photos = try await OwnPhotos()
        let model = photos.app { photos.library.replaceIdentifiers() }
        await model.start()
        let engine = try #require(model.library).engine
        await engine.finishWork()
        await model.askForAccess(sharesLibrary: true)
        #expect(engine.status.value.app.notices.contains(.libraryReplaced))
        #expect(engine.status.value.app.sharesLibrary == true)
    }
}
