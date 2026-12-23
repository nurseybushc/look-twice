import LookTwiceCore
import Testing
import UIKit

@testable import LookTwice

/// A tap can take its own row away, and the next one comes up under the finger. The second half of a double tap was not
/// meant for that one.
@Suite(.enabled { await OnScreen.isPossible }, .timeLimit(.minutes(5))) struct SettlingTests {
    @Test func aRowOfTheQueueThatHasJustMovedTakesNoTap() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let session = album.session
        await session.queueOthers(in: try #require(album.groups.first))
        album.navigator.go(to: .queue)
        let screen = try await OnScreen(album)
        defer { screen.close() }
        try await settle(screen) {
            if session.isQueued("b") { await session.keep("b") } else { await session.delete("b", from: .groups) }
        }
    }

    @Test func aCardOfSimilarThatHasJustMovedTakesNoTap() async throws {
        let album = try await Album(["a", "b"], ["c", "d"], ["e", "f"])
        album.navigator.go(to: .similar)
        let screen = try await OnScreen(album)
        defer { screen.close() }
        let last = try #require(album.groups.last)
        try await settle(screen) {
            if let first = album.groups.first, first.id != last.id { await album.session.keepWhole(first) }
            for group in album.session.overview.groupsReviewed.compactMap(album.session.group) {
                await album.session.moveBack(group)
            }
        }
    }

    @Test func whatStandsBelowANoticeTakesNoTapWhenTheNoticeHasJustGone() async throws {
        let album = try await Album(["a", "b"])
        let screen = try await OnScreen(album)
        defer { screen.close() }
        try await settle(screen) {
            if let notice = album.session.status.app.notices.first {
                await album.session.engine.dismiss(notice)
            } else {
                album.library.replaceIdentifiers()
            }
        }
    }

    /// Waits until a tap gets to the list, and sees that none does right after a row has gone. Each change begins another
    /// moment, so a slow machine sees one too.
    private func settle(_ screen: OnScreen, _ change: () async -> Void) async throws {
        try await screen.until("A list that takes a tap") { screen.reachesList }
        repeat {
            await change()
            for _ in 0..<20 where screen.reachesList { try await Task.sleep(for: .milliseconds(10)) }
        } while screen.reachesList
        try await screen.until("The end of the moment") { screen.reachesList }
    }
}

extension OnScreen {
    /// Whether a tap in the middle of the list gets to it.
    fileprivate var reachesList: Bool {
        func list(in view: UIView) -> UICollectionView? {
            view as? UICollectionView ?? view.subviews.lazy.compactMap(list).first
        }
        guard let list = list(in: window) else { return false }
        let middle = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        return window.hitTest(middle, with: nil)?.isDescendant(of: list) == true
    }
}
