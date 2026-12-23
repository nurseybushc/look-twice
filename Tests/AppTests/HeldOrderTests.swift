import LookTwiceCore
import Testing

@testable import LookTwice

/// Rows and cards stay where they are while the user is in a list.
@Suite struct HeldOrderTests {
    @Test func whatIsNewGoesToTheEndAndWhatIsGoneLeaves() {
        var order = HeldOrder<ItemID>()
        order.take(["a", "b", "c"])
        order.take(["d", "c", "b"])
        #expect(order.ids == ["b", "c", "d"])
    }

    /// As when Photos hands out sizes one by one, and a list sorted by size would turn around.
    @Test func anotherOrderMovesNothing() {
        var order = HeldOrder<ItemID>()
        order.take(["a", "b", "c"])
        order.take(["c", "a", "b"])
        #expect(order.ids == ["a", "b", "c"])
    }

    /// A tap is held up for a moment after each move, and something new at the end is no reason for that.
    @Test func onlyARowThatGivesItsPlaceToAnotherCountsAsAMove() {
        var order = HeldOrder<ItemID>()
        order.take(["a", "b"])
        order.take(["c", "b", "a"])
        #expect(order.moves == 0)
        order.take(["b", "c"])
        #expect(order.moves == 1)
    }

    @Test func aGroupPutTogetherAnewTakesThePlaceOfTheOneItsPhotosWereIn() {
        let photos: [String: [ItemID]] = [
            "first": ["a", "b"], "second": ["c", "d", "e"], "third": ["f", "g"], "second again": ["c", "e"],
        ]
        var order = HeldOrder<String>()
        order.take(["first", "second", "third"]) { photos[$0]! }
        order.take(["second again", "first", "third"]) { photos[$0]! }
        #expect(order.ids == ["first", "second again", "third"])
    }

    @Test func aGroupThatWasSplitKeepsItsPlaceForOneHalfAndTheOtherGoesToTheEnd() {
        let photos: [String: [ItemID]] = [
            "whole": ["a", "b", "c", "d"], "next": ["e", "f"], "newer": ["c", "d"], "older": ["a", "b"],
        ]
        var order = HeldOrder<String>()
        order.take(["whole", "next"]) { photos[$0]! }
        order.take(["newer", "older", "next"]) { photos[$0]! }
        #expect(order.ids == ["older", "next", "newer"])
    }

    @Test func twoGroupsThatBecameOneAreShownOnce() {
        let photos: [String: [ItemID]] = [
            "first": ["a", "b"], "between": ["x", "y"], "second": ["c", "d"], "both": ["a", "b", "c", "d"],
        ]
        var order = HeldOrder<String>()
        order.take(["first", "between", "second"]) { photos[$0]! }
        order.take(["both", "between"]) { photos[$0]! }
        #expect(order.ids == ["both", "between"])
    }

    /// The photos a group had are known from when it came in, because the group itself is gone by then.
    @Test func aGroupCanBePutTogetherAnewMoreThanOnce() {
        var photos: [String: [ItemID]] = ["one": ["a", "b", "c"], "other": ["x", "y"]]
        var order = HeldOrder<String>()
        order.take(["one", "other"]) { photos[$0]! }
        photos = ["two": ["b", "c", "d"], "other": ["x", "y"]]
        order.take(["other", "two"]) { photos[$0]! }
        photos = ["three": ["d", "e"], "other": ["x", "y"]]
        order.take(["other", "three"]) { photos[$0]! }
        #expect(order.ids == ["three", "other"])
    }
}
