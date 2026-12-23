import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// How the final review is read to its last line, which Confirm waits for.
@Suite(.timeLimit(.minutes(5))) struct ReviewListTests {
    // MARK: Which lines count

    /// Shows a part from this line on and waits until that counts.
    private func show(_ line: Double, of height: Double, in reading: inout Reading) async throws {
        reading.place = .init(height: height, sight: CGRect(x: 0, y: line, width: 400, height: 500))
        try await Task.sleep(until: reading.start)
        reading.look()
    }

    @Test func theLastLineCountsOnlyAfterAllTheOthers() async throws {
        var reading = Reading()
        try await show(-200, of: 1000, in: &reading)
        try await show(500, of: 1000, in: &reading)
        #expect(!reading.isDone)
        try await show(250, of: 1000, in: &reading)
        try await show(500, of: 1000, in: &reading)
        #expect(reading.isDone)
        // In another text size it has other lines.
        try await show(100, of: 600, in: &reading)
        #expect(!reading.isDone)
    }

    /// While the phone is turned, the screen can be as wide as it will be and still as high as it was.
    @Test(arguments: [(300.0, 400.0, 500.0), (400, 800, 500), (400, 400, 600)])
    func whatOnlyOneStepOfTheLayoutShowsIsNotRead(height: Double, width: Double, sight: Double) async throws {
        var reading = Reading()
        try await show(-600, of: 400, in: &reading)
        reading.place = .init(height: height, sight: CGRect(x: 0, y: 0, width: width, height: sight))
        reading.place.sight.origin.y = -700
        try await Task.sleep(until: reading.start)
        reading.look()
        #expect(!reading.isDone)
        // From then on a finger can go as fast as it likes.
        for line in [-200.0, 0, 100] { reading.place.sight.origin.y = line }
        #expect(reading.isDone)
    }

    // MARK: On the screen

    /// The final review of this many photos on a screen as wide as a phone.
    private func open(_ count: Int, height: Double) async throws -> (Session, OnScreen) {
        let album = try await Album((0..<count).map { [ItemID("photo-\($0)"), ItemID("keeper-\($0)")] })
        for group in album.groups { await album.session.queueOthers(in: group) }
        while album.session.queue.decisions.count < count { try await Task.sleep(for: .milliseconds(10)) }
        album.navigator.go(to: .queue)
        await album.session.openReview(over: album.navigator)
        let review = try #require(album.session.review)
        // As the cover does that it comes up in.
        album.navigator.isCovered = true
        let screen = try await OnScreen(
            ReviewScreen(review: review)
                .environment(album.model).environment(album.navigator).environment(album.session)
                .frame(width: 375, height: height))
        try await screen.until("The list") { screen.lists.first.map { $0.contentSize.height > 0 } ?? false }
        return (album.session, screen)
    }

    /// How far a list can still go down.
    private func rest(of list: UIScrollView) -> Double {
        list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height - list.contentOffset.y
    }

    /// As a finger does it, a little with every frame.
    private func scrollToTheEnd(of list: UIScrollView) async throws {
        while rest(of: list) > 0 {
            let next = list.contentOffset.y + min(50, rest(of: list))
            list.contentOffset.y = next
            try await Task.sleep(for: .milliseconds(16))
            // Once all is read, the line that asks for it goes, and the list is shorter.
            try #require(list.contentOffset.y > next - 50 || rest(of: list) <= 0, "The list was thrown back.")
        }
    }

    @Test(.enabled { await OnScreen.isPossible }) func whatIsAllInViewIsReadWithoutATap() async throws {
        let (session, screen) = try await open(1, height: 1200)
        defer { screen.close() }
        try await screen.until("The end of the wait") { session.review?.hasRead == true }
    }

    /// The last statements would lie under it and count as read.
    @Test(.enabled { await OnScreen.isPossible }) func noLineAboutAnotherScreenLiesOverTheList() async throws {
        let (session, screen) = try await open(1, height: 600)
        defer { screen.close() }
        session.say("3 sizes are exact now.")
        try await screen.untilDrawn()
        let list = screen.lists[0]
        let foot = CGPoint(x: list.bounds.midX, y: list.bounds.maxY - list.adjustedContentInset.bottom - 30)
        #expect(screen.window.hitTest(list.convert(foot, to: nil), with: nil)?.isDescendant(of: list) == true)
    }

    /// It takes a moment until lines count, and that is over before a finger is at the statements.
    @Test(.enabled { await OnScreen.isPossible }) func whoScrollsAtOnceReadsToo() async throws {
        let (session, screen) = try await open(40, height: 560)
        defer { screen.close() }
        let list = screen.lists[0]
        try await screen.until("The room of the pictures") { list.contentSize.height > 1000 }
        try await scrollToTheEnd(of: list)
        try await screen.until("The end of the statements") { session.review?.hasRead == true }
    }

    /// The statements alone are several screens long there, as they are in the largest text on any phone. A list that
    /// forgets the height of its pictures on the way throws the finger back to them.
    @Test(.enabled { await OnScreen.isPossible }) func theEndIsInReachOnTheSmallestScreen() async throws {
        let (session, screen) = try await open(4, height: 300)
        defer { screen.close() }
        screen.window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        try await screen.untilDrawn()
        let list = screen.lists[0]
        try await scrollToTheEnd(of: list)
        try await screen.until("The end of the statements") { session.review?.hasRead == true }
        // Confirm has no bar here. Read on, above the pictures, now leads to it, and it can come up under the finger.
        list.contentOffset.y = 0
        try await screen.press("\r", .command)
        session.taps.take { Issue.record("Confirm takes the rest of a double tap.") }
        try await screen.until("Confirm, with nothing but the margin below it") { rest(of: list) <= 16 }
    }
}
