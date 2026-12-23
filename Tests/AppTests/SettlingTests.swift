import LookTwiceCore
import Testing

@testable import LookTwice

/// A tap can take its own row away, and the next one comes up under the finger. The second half of a double tap was not
/// meant for that one.
@Suite(.timeLimit(.minutes(5))) struct SettlingTests {
    @Test func aRowOfTheQueueThatHasJustMovedTakesNoTap() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let session = album.session
        await session.queueOthers(in: try #require(album.groups.first))
        album.navigator.go(to: .queue)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.untilSettled {
            if session.isQueued("b") { await session.keep("b") } else { await session.delete("b", from: .groups) }
        }
    }

    @Test func aCardOfSimilarThatHasJustMovedTakesNoTap() async throws {
        let album = try await Album(["a", "b"], ["c", "d"], ["e", "f"])
        album.navigator.go(to: .similar)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        let last = try #require(album.groups.last)
        try await screen.untilSettled {
            if let first = album.groups.first, first.id != last.id { await album.session.keepAll(in: first) }
            for group in album.session.overview.groupsReviewed.compactMap(album.session.group) {
                await album.session.moveBack(group)
            }
        }
    }

    /// Measure can end just as the user taps, and then the list is sorted anew.
    @Test func aListThatMeasureHasJustSortedTakesNoTap() async throws {
        let photos = try await OwnPhotos()
        // They keep their estimates, so Measure can be pressed again.
        for video in ["waves", "traffic"] as [ItemID] { photos.library.setOnDevice(false, video) }
        let model = photos.app()
        await model.start()
        let session = try #require(model.library)
        try await until { session.overview.lists[.videos]?.isRankedByEstimate == true }
        model.navigator.go(to: .videos)
        let screen = try await OnScreen(in: model)
        defer { screen.close() }
        try await screen.untilSettled { try? await screen.press("s") }
    }

    @Test func whatStandsBelowANoticeTakesNoTapWhenTheNoticeHasJustGone() async throws {
        let album = try await Album(["a", "b"])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.untilSettled {
            if let notice = album.session.status.app.notices.first {
                await album.session.engine.dismiss(notice)
            } else {
                album.library.replaceIdentifiers()
            }
        }
    }

    /// The keeper comes up for a photo that is gone, and Delete is about the keeper from then on.
    @Test(arguments: [false, true])
    func aPhotoThatHasJustComeUpInAGroupTakesNoTap(isComparing: Bool) async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0]
        let step = isComparing ? Step.compare(group.id, group.keeper, "b") : .group(group.id, at: "b")
        album.navigator.go(to: .similar, [step])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        let row = album.session.index.rows["b"]
        try await screen.untilSettled { album.changeIndex { $0.rows["b"] = $0.rows["b"] == nil ? row : nil } }
    }
}
