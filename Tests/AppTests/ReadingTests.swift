import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// What the final review takes for read. It is drawn, because what counts is what was on the screen.
@Suite(.enabled { await OnScreen.isPossible }, .timeLimit(.minutes(5))) struct ReadingTests {
    /// The list is laid out in steps, and in between the statements can lie where the pictures will be.
    @Test(arguments: [4, 7, 10]) func statementsHigherThanTheScreenAreNotReadAtOnce(count: Int) async throws {
        let album = try await Album([(0...count).map { ItemID("photo-\($0)") }])
        await album.session.queueOthers(in: try #require(album.groups.first))
        while album.session.queue.decisions.count < count { try await Task.sleep(for: .milliseconds(10)) }
        album.navigator.go(to: .queue)
        await album.session.openReview(over: album.navigator)
        let review = try #require(album.session.review)
        let screen = try await OnScreen(
            ReviewScreen(review: review)
                .environment(album.model).environment(album.navigator).environment(album.session)
                // Between the title and the buttons there is room for most of the statements, but not for all.
                .frame(width: 393, height: 640))
        defer { screen.close() }
        try await screen.untilAtRest()
        // The first Read on goes past the pictures, to the top of the statements.
        try await screen.press("\r", .command)
        try await screen.untilAtRest()
        try #require(!review.hasRead)
        // Each further one goes on from the last line that was on the screen, down to their end.
        while !review.hasRead {
            try await screen.press("\r", .command)
            try await screen.untilAtRest()
        }
    }
}

extension OnScreen {
    /// Until nothing scrolls by itself any more, and no list gets another length.
    fileprivate func untilAtRest() async throws {
        func lists(_ view: UIView) -> [UIScrollView] {
            view.subviews.flatMap(lists) + [view as? UIScrollView].compactMap(\.self)
        }
        var last: [CGRect] = []
        var looks = 0
        while looks < 10 {
            try await Task.sleep(for: .milliseconds(20))
            let now = lists(window).map { CGRect(origin: $0.contentOffset, size: $0.contentSize) }
            looks = now == last ? looks + 1 : 0
            last = now
        }
    }
}
