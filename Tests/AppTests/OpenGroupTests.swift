import LookTwiceCore
import Testing

@testable import LookTwice

/// Which photo of an open group is on screen. The navigator keeps it for the other layout.
@Suite struct OpenGroupTests {
    private let navigator = Navigator()
    private let group = PhotoGroup.ID(members: ["beach-1", "beach-2"])
    private let one: Step
    private let other = Step.group(PhotoGroup.ID(members: ["lake-1", "lake-2"]))

    init() {
        one = .group(group)
        navigator.go(to: .similar, [one])
        navigator.photosShown[one] = ["beach-2"]
        navigator.go(to: .queue, [other])
        navigator.photosShown[other] = ["lake-2"]
        navigator.tab = .similar
    }

    private func photos(in place: Place) -> [Step: [ItemID]] {
        navigator.tab = place
        return navigator.photosShown
    }

    @Test func aGroupThatIsClosedForgetsItsPhotoAndNoOther() {
        navigator.back()
        #expect(photos(in: .similar).isEmpty)
        #expect(photos(in: .queue) == [other: ["lake-2"]])
    }

    @Test func aGroupThatIsOpenedStartsWhereItsStepSays() {
        let step = Step.group(group, at: "beach-1")
        navigator.back()
        // Left over, as from a view that went away late.
        navigator.photosShown[step] = ["beach-2"]
        navigator.open(step)
        #expect(photos(in: .similar).isEmpty)
        #expect(photos(in: .queue) == [other: ["lake-2"]])
    }

    @Test func whatOpensOnTopOfAGroupLeavesItsPhoto() {
        navigator.open(.compare(group, "beach-2", "beach-1"))
        navigator.tab = .home
        navigator.tab = .similar
        navigator.back()
        #expect(photos(in: .similar) == [one: ["beach-2"]])
        #expect(photos(in: .queue) == [other: ["lake-2"]])
    }
}
