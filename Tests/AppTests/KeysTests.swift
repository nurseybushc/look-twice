import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// A key does what a tap on its button does at that moment. SwiftUI keeps the action that a key was given first, and
/// with it the photo that was on screen then.
@Suite(.timeLimit(.minutes(5))) struct KeysTests {
    private static let delete = UIKeyCommand.inputDelete

    @Observable final class Shown {
        var number = 0
        var deleted: [Int] = []
    }

    private struct Screen: View {
        let shown: Shown

        var body: some View {
            let number = shown.number
            Button("Delete") { shown.deleted.append(number) }.key(.delete)
        }
    }

    @Test(arguments: [nil, Animation.linear(duration: 2)])
    func aKeyActsOnWhatIsOnScreenNow(animation: Animation?) async throws {
        let shown = Shown()
        let screen = try await OnScreen(Screen(shown: shown))
        defer { screen.close() }
        for number in 0...3 {
            withAnimation(animation) { shown.number = number }
            try await screen.press(Self.delete)
        }
        #expect(shown.deleted == [0, 1, 2, 3])
    }

    /// Or Delete would act on a photo that is out of sight.
    @Test func aKeyLeavesWithItsScreen() async throws {
        let album = try await Album(["a", "b"])
        album.navigator.go(to: .similar, [.group(album.groups[0].id)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { screen.takes(Self.delete) }
        try await screen.untilDrawn()
        album.navigator.tab = .months
        try await screen.untilDrawn()
        #expect(!screen.takes(Self.delete))

        album.navigator.tab = .similar
        try await screen.until { screen.takes(Self.delete) }
        try await screen.untilDrawn()
        album.navigator.back()
        try await screen.untilDrawn()
        #expect(!screen.takes(Self.delete))
    }

    @Test func onTheGroupScreenTheyMeanThePhotoOnScreen() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0].id
        album.navigator.go(to: .similar, [.group(group, at: "a")])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        for _ in 0..<2 { try await screen.press(UIKeyCommand.inputRightArrow) }
        try await screen.press(Self.delete)
        try await screen.until { !album.session.queue.decisions.isEmpty }
        #expect(album.shown == ["c"])
        #expect(Set(album.session.queue.decisions.keys) == ["c"])
    }

    @Test func inAMonthTheyMeanTheItemOnScreen() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let month = try #require(album.session.overview.months.months.first)
        album.navigator.go(to: .months, [.month(month.month, start: month.start)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        let run = album.session.run(of: month)
        func isUp(_ item: ItemID) -> Bool { run.upcoming(in: album.session).first == item }
        try await screen.until { isUp("a") }
        // A tap or a key that comes at once is still about the item before.
        try await Task.sleep(for: Taps.pause * 2)
        try await screen.press("k")
        try await screen.until { isUp("b") }
        try await Task.sleep(for: Taps.pause * 2)
        try await screen.press(Self.delete)
        try await screen.until { isUp("c") }
        #expect(Set(album.session.queue.decisions.keys) == ["b"])
    }

    /// The next photo would come up behind the question about this one else.
    @Test func noKeyWorksWhileTheAppAsksAboutAPhoto() async throws {
        let album = try await Album(["a", "b"])
        album.library.setFavorite(true, "a")
        await album.session.engine.setSharesLibrary(false)
        album.model.skipWelcome()
        try await until {
            album.session.index.rows["a"]?.state.protections == [.favorite] && !album.model.needsSharedLibraryAnswer
        }
        album.navigator.go(to: .similar, [.group(album.groups[0].id, at: "a")])
        let screen = try await OnScreen(LaunchView(), in: album.model)
        defer { screen.close() }
        try await screen.press(Self.delete)
        try await screen.until("The question") { screen.layers == [.question] }
        #expect(!screen.takes(UIKeyCommand.inputRightArrow) && !screen.takes(Self.delete))
        album.session.override = nil
        try await screen.until("The group") { screen.takes(Self.delete) }
    }

    @Test func oneKeyChangesBetweenToReviewAndReviewed() async throws {
        let album = try await Album(["a", "b"])
        album.navigator.go(to: .similar)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        for showsReviewed in [true, false] {
            try await screen.press("r")
            #expect(album.navigator.showsReviewed == showsReviewed)
        }
    }

    @Test(arguments: [("y", true), ("n", false)])
    func theQuestionAboutASharedLibraryIsAnsweredWithAKey(key: String, answer: Bool) async throws {
        let album = try await Album(["a", "b"])
        let engine = album.session.engine
        let screen = try await OnScreen(SharedLibrarySheet(engine: engine), in: album.model)
        defer { screen.close() }
        try await screen.press(key)
        try await screen.press("\r")
        try await screen.until { engine.status.value.app.sharesLibrary == answer }
    }

    /// Nobody asks there, and the final review goes by the answer.
    @Test func inSettingsNoKeyChangesThatAnswer() async throws {
        let album = try await Album(["a", "b"])
        album.navigator.go(to: .settings)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        for _ in 0..<5 { try await screen.untilDrawn() }
        #expect(!screen.takes("y") && !screen.takes("n"))
    }

    @Test func inAComparisonTheyMeanTheSecondPicture() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0].id
        album.navigator.go(to: .similar, [.compare(group, "d", "a")])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        for _ in 0..<2 { try await screen.press(UIKeyCommand.inputRightArrow) }
        try await screen.press(Self.delete)
        try await screen.until { !album.session.queue.decisions.isEmpty }
        #expect(album.shown == ["d", "c"])
        #expect(Set(album.session.queue.decisions.keys) == ["c"])
    }
}
