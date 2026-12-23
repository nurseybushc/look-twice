import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// What the final review takes for read. It is drawn, because what counts is what was on the screen.
@Suite(.enabled { await OnScreen.isPossible }, .timeLimit(.minutes(5))) struct ReadingTests {
    /// The list is laid out in steps, and in between the statements can lie where the pictures will be.
    @Test(arguments: [4, 7, 10]) func confirmWaitsUntilEveryLineHasStoodOnTheScreen(count: Int) async throws {
        let album = try await Album([(0...count).map { ItemID("photo-\($0)") }])
        await album.session.queueOthers(in: try #require(album.groups.first))
        while album.session.queue.decisions.count < count { try await Task.sleep(for: .milliseconds(10)) }
        album.navigator.go(to: .queue)
        await album.session.openReview(over: album.navigator)
        let review = try #require(album.session.review)
        let screen = try await OnScreen(
            ReviewScreen(review: review)
                .environment(album.model).environment(album.navigator).environment(album.session)
                // Too low for all of the statements at once.
                .frame(width: 393, height: 560))
        defer { screen.close() }

        try await screen.until("The list") { !screen.lists.isEmpty }
        let list = try #require(screen.lists.first)
        // The statements come last, above the margin.
        let margin = 16.0
        let height = UIHostingController(rootView: Statements(review: review).environment(album.session))
            .sizeThatFits(in: CGSize(width: list.contentSize.width - 2 * margin, height: .infinity)).height
        var seen = 0.0
        /// Counts the lines from the first one on, with none left out.
        func look() async throws {
            try await screen.untilAtRest()
            let room = list.bounds.inset(by: list.adjustedContentInset)
            let first = room.minY - (list.contentSize.height - margin - height)
            if first <= seen + 1 { seen = max(seen, first + room.height) }
        }
        try await look()
        while seen < height - 1 {
            try #require(!review.hasRead)
            let before = seen
            try await screen.press("\r", .command)
            try await look()
            try #require(seen > before, "Read on went past a line that nobody has seen.")
        }
        try await screen.until("The end of the wait") { review.hasRead }
    }
}

/// As they are in the list, but alone.
private struct Statements: View {
    let review: FinalReview
    @AccessibilityFocusState private var heard: ReviewPart?

    var body: some View { StatementList(review: review, heard: $heard) }
}

extension OnScreen {
    /// Everything that scrolls.
    var lists: [UIScrollView] {
        func lists(in view: UIView) -> [UIScrollView] {
            [view as? UIScrollView].compactMap(\.self) + view.subviews.flatMap(lists)
        }
        return lists(in: window)
    }

    /// Until nothing scrolls by itself any more, and no list gets another length.
    fileprivate func untilAtRest() async throws {
        var last: [CGRect] = []
        var looks = 0
        while looks < 10 {
            try await Task.sleep(for: .milliseconds(20))
            let now = lists.map { CGRect(origin: $0.contentOffset, size: $0.contentSize) }
            looks = now == last ? looks + 1 : 0
            last = now
        }
    }
}
