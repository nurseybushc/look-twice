import LookTwiceCore
import Testing

@testable import LookTwice

/// Where the user is among the groups and in one. Only the navigator knows, because resizing a window can swap every
/// view.
@Suite struct KeptPlaceTests {
    private let navigator = Navigator()
    private let group = PhotoGroup.ID(rawValue: "group")

    @Test func aComparisonIsKeptUntilItIsClosed() {
        navigator.go(to: .similar, [.group(group), .compare(group, "a", "b")])
        navigator.photoInGroup[group] = "c"
        navigator.photosInCompare[group] = ["a", "c"]
        navigator.tab = .queue
        navigator.tab = .similar
        #expect(navigator.photosInCompare[group] == ["a", "c"])
        navigator.back()
        // Opened again, it starts with the photos it is opened for.
        #expect(navigator.photosInCompare[group] == nil)
        #expect(navigator.photoInGroup[group] == "c")
    }

    @Test func reviewedGroupsStayOnShowUntilSimilarIsOpenedAnew() {
        navigator.go(to: .similar)
        navigator.showsReviewed = true
        navigator.open(.group(group))
        navigator.back()
        navigator.tab = .queue
        navigator.tab = .similar
        #expect(navigator.showsReviewed)
        navigator.go(to: .similar)
        #expect(!navigator.showsReviewed)
    }

    /// A list is sorted anew for somebody who comes from another place, and not for somebody who closes a photo.
    @Test func onlyAnotherPlaceMakesItAnotherVisit() {
        navigator.go(to: .similar)
        let first = navigator.visits
        navigator.open(.group(group))
        navigator.back()
        #expect(navigator.visits == first)
        navigator.tab = .queue
        navigator.tab = .similar
        #expect(navigator.visits > first)
    }

    @Test func aDoubleTapOpensOneScreen() {
        navigator.go(to: .similar, [.group(group)])
        for _ in 0..<2 { navigator.open(.compare(group, "a", "b")) }
        #expect(navigator.path == [.group(group), .compare(group, "a", "b")])
    }
}
