import LookTwiceCore
import Testing

@testable import LookTwice

/// Where the user is among the groups and in one. Only the navigator knows, because resizing a window can swap every
/// view.
@Suite struct KeptPlaceTests {
    private let navigator = Navigator()
    private let group = PhotoGroup.ID(rawValue: "group")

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
}
