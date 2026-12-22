import LookTwiceCore
import Testing

@testable import LookTwice

/// Which photo of an open group is on screen. The navigator keeps it for the other layout.
@Suite struct OpenGroupTests {
    private let navigator = Navigator()
    private let one = PhotoGroup.ID(members: ["beach-1", "beach-2"])
    private let other = PhotoGroup.ID(members: ["lake-1", "lake-2"])

    init() {
        navigator.go(to: .similar, [.group(one)])
        navigator.go(to: .queue, [.group(other)])
        navigator.photoInGroup = [one: "beach-2", other: "lake-2"]
        navigator.tab = .similar
    }

    @Test func aGroupThatIsClosedForgetsItsPhotoAndNoOther() {
        navigator.back()
        #expect(navigator.photoInGroup == [other: "lake-2"])
    }

    @Test func aGroupThatIsOpenedStartsWhereItsStepSays() {
        navigator.back()
        // Left over, as from a view that went away late.
        navigator.photoInGroup[one] = "beach-2"
        navigator.open(.group(one, at: "beach-1"))
        #expect(navigator.photoInGroup == [other: "lake-2"])
    }

    @Test func whatOpensOnTopOfAGroupLeavesItsPhoto() {
        navigator.open(.compare(one, "beach-2", "beach-1"))
        navigator.tab = .home
        navigator.tab = .similar
        navigator.back()
        #expect(navigator.photoInGroup == [one: "beach-2", other: "lake-2"])
    }
}
