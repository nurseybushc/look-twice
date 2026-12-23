import LookTwiceCore
import LookTwiceFake
import Testing

@testable import LookTwice

/// What is asked before a protected item is queued, and in the tour before the samples are deleted.
@Suite(.timeLimit(.minutes(5))) struct QuestionTests {
    @Test func itNamesTheItemItIsAbout() async throws {
        let session = try await OwnPhotos().session()
        await session.start()
        await session.engine.finishWork()
        try await until { session.index.rows["harbor"] != nil }
        await session.delete("harbor", from: .months)
        let override = try #require(session.override)
        let name = try #require(session.index.rows["harbor"]).spokenName
        #expect(session.question(override).hasPrefix(name + "\n"))

        await session.carryOut(override)
        #expect(session.engine.queue.updates.value.decisions["harbor"]?.overridden == [.favorite])
    }

    /// A month counts its photos in its own way, and would seem to show another one. A list doesn’t count them.
    @Test func itGivesTheNumberInTheGroupOnlyWhereTheScreenDoes() async throws {
        let session = try await Album(["a", "b"]).session
        let photo = try #require(session.index.rows["b"])
        let numbered = session.spokenName(of: photo)
        try #require(numbered != photo.spokenName)
        for source in DecisionSource.allCases {
            let name = [.groups, .compare].contains(source) ? numbered : photo.spokenName
            let question = session.question(Override(item: "b", source: source, protections: [.favorite]))
            #expect(question.hasPrefix(name + "\n"), "\(source)")
        }
    }

    /// The original goes, and the copy is what stays.
    @Test func forAnOriginalWithACopyItNamesTheOriginal() async throws {
        var photos = try await OwnPhotos()
        photos.gates.copyJobs = true
        photos.library.setFavorite(true, "ferry-1")
        let session = try await photos.session()
        await session.start()
        await session.engine.finishWork()
        let copy = try #require(try await session.engine.copies.make(.still, of: "ferry-1").copy)
        try await until { session.index.rows[copy] != nil }
        await session.queueOriginal(of: copy)
        let override = try #require(session.override)
        let rows = session.index.rows
        let names = (original: try #require(rows["ferry-1"]).spokenName, copy: try #require(rows[copy]).spokenName)
        try #require(names.original != names.copy)
        #expect(session.question(override).hasPrefix(names.original + "\n"))

        await session.carryOut(override)
        let decision = try #require(session.engine.queue.updates.value.decisions["ferry-1"])
        #expect(decision.replacedBy?.item == copy)
        #expect(decision.overridden == [.favorite])
    }

    /// The tour goes by the gates of the app, and shows its question before the user has seen the one of iOS.
    @Test func theTourPromisesTheQuestionOfIOSOnlyInAVersionThatDeletes() async throws {
        var photos = try await OwnPhotos()
        #expect(try await !photos.session().aboutOwnDeletes.key.contains("iOS asks"))
        photos.gates.realDeletes = true
        #expect(try await photos.session().aboutOwnDeletes.key.contains("iOS asks"))
    }
}
