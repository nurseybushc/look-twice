import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// How the final review is read to its last line, which Confirm waits for.
@Suite(.timeLimit(.minutes(5))) struct ReviewListTests {
    /// The final review of this many photos on a screen as wide as a phone.
    private func open(_ count: Int, height: Double) async throws -> (Session, OnScreen) {
        let album = try await Album((0..<count).map { [ItemID("photo-\($0)"), ItemID("keeper-\($0)")] })
        for group in album.groups { await album.session.queueOthers(in: group) }
        while album.session.queue.decisions.count < count { try await Task.sleep(for: .milliseconds(10)) }
        album.navigator.go(to: .queue)
        await album.session.openReview(over: album.navigator)
        let review = try #require(album.session.review)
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
