import LookTwiceCore
import Testing

@testable import LookTwice

/// Where the user is among the groups and in one. Only the navigator knows, because resizing a window can swap every
/// view.
@Suite struct KeptPlaceTests {
    private let navigator = Navigator()
    private let group = PhotoGroup.ID(rawValue: "group")
    private let other = Step.group(PhotoGroup.ID(rawValue: "other"))

    @Test func aComparisonIsKeptUntilItIsClosed() {
        let comparison = Step.compare(group, "a", "b")
        navigator.go(to: .similar, [.group(group)])
        navigator.photosShown[.group(group)] = ["c"]
        navigator.open(comparison)
        navigator.photosShown[comparison] = ["a", "c"]
        navigator.tab = .queue
        navigator.tab = .similar
        #expect(navigator.photosShown[comparison] == ["a", "c"])
        navigator.back()
        // Opened again, it starts with the photos it is opened for.
        #expect(navigator.photosShown == [Step.group(group): ["c"]])
    }

    @Test func aGroupThatIsClosedForgetsItsPhotoAndNoOther() {
        openAnotherGroup()
        navigator.open(.group(group))
        navigator.photosShown[.group(group)] = ["b"]
        navigator.back()
        #expect(navigator.photosShown.isEmpty)
        #expect(photosOfTheOther == ["d"])
    }

    @Test func aGroupThatIsOpenedStartsWhereItsStepSays() {
        openAnotherGroup()
        let step = Step.group(group, at: "a")
        // Left over, as from a view that went away late.
        navigator.photosShown[step] = ["b"]
        navigator.open(step)
        #expect(navigator.photosShown.isEmpty)
        #expect(photosOfTheOther == ["d"])
    }

    /// Opens it from the queue, and goes on to Similar.
    private func openAnotherGroup() {
        navigator.go(to: .queue, [other])
        navigator.photosShown[other] = ["d"]
        navigator.go(to: .similar)
    }

    private var photosOfTheOther: [ItemID]? {
        navigator.tab = .queue
        return navigator.photosShown[other]
    }

    /// The queue opens a group at the photo that is queued, and Similar can have the same group open at another one.
    @Test func eachPlaceKeepsItsOwnPhotoOfAGroup() {
        let step = Step.group(group, at: "a")
        navigator.go(to: .similar, [step])
        navigator.photosShown[step] = ["b"]
        navigator.go(to: .queue, [step])
        #expect(navigator.photosShown[step] == nil)
        navigator.photosShown[step] = ["c"]
        navigator.back()
        navigator.chosen = .similar
        #expect(navigator.photosShown[step] == ["b"])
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

    /// In the sidebar as in the tabs.
    @Test func anotherPlaceLeavesSimilarAsItIs() {
        navigator.chosen = .similar
        navigator.showsReviewed = true
        navigator.chosen = .queue
        navigator.chosen = .similar
        #expect(navigator.showsReviewed)
        navigator.chosen = .similar
        #expect(!navigator.showsReviewed)
    }

    /// Grouped again, a group has another name than its step.
    @Test func whatBecameOfAGroupIsKnownUntilItIsOpenedAnew() {
        let now = PhotoGroup(kind: .burst("burst"), members: ["a", "b"], ranking: ["a", "b"], lostOn: [:])
        navigator.go(to: .similar, [.group(group)])
        navigator.groupNow[group] = now
        navigator.chosen = .queue
        navigator.chosen = .similar
        #expect(navigator.groupNow[group] == now)
        // Its screen is still on its way out.
        navigator.back()
        #expect(navigator.groupNow[group] == now)
        navigator.open(.group(group))
        #expect(navigator.groupNow[group] == nil)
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

    /// A link does not ask the navigator. It adds its step to the path of the stack it is in.
    @Test func aDoubleTapOnALinkOpensOneScreen() {
        for _ in 0..<2 { navigator.path.append(.coverage) }
        #expect(navigator.path == [.coverage])
        navigator.back()
        for _ in 0..<2 { navigator[pathOf: .home].append(.place(.videos)) }
        for _ in 0..<2 { navigator[pathOf: .home].append(.item("a", .videos)) }
        #expect(navigator[pathOf: .home] == [.place(.videos), .item("a", .videos)])
        for _ in 0..<2 { navigator[pathOf: .months].append(.coverage) }
        #expect(navigator[pathOf: .months] == [.coverage])
    }
}
