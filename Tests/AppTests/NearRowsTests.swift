import SwiftUI
import Testing

@testable import LookTwice

/// Which rows of a long list are there, and how much room the others leave.
@Suite struct NearRowsTests {
    @Test func theRowsUpToAScreenAwayAreThere() {
        let room = Room(sizes: [0: CGSize(width: 300, height: 100)])
        func near(_ top: Double) -> Range<Int> {
            room.rows(of: 50, near: CGRect(x: 0, y: top, width: 300, height: 500))
        }
        #expect(near(-900) == 0..<1)
        #expect(near(0) == 0..<10)
        #expect(near(1000) == 5..<20)
        #expect(near(4900) == 44..<50)
        #expect(near(6000).isEmpty)
    }

    /// Or what is on screen would move as the row goes.
    @Test func aRowThatGoesLeavesItsRoom() {
        var room = Room(sizes: [0: CGSize(width: 300, height: 100), 3: CGSize(width: 300, height: 250)])
        #expect(room.height(of: 2..<5) == 450)
        // In another width it has another height.
        room.sizes[0] = CGSize(width: 600, height: 80)
        #expect(room.height(of: 2..<5) == 240)
    }

    /// Or all of them would be there at once, which can be thousands.
    @Test func noRowIsNearBeforeTheFirstOneHasASize() {
        #expect(Room().rows(of: 50, near: CGRect(x: 0, y: 0, width: 300, height: 500)).isEmpty)
    }

    /// Or a list would stay as wide as it was on a phone that lay on its side.
    @Test func noRowWidensTheList() {
        let rows = NearRows(count: 2) { _ in Color.clear.frame(width: 500, height: 100) }
        #expect(UIHostingController(rootView: rows).sizeThatFits(in: CGSize(width: 300, height: 1000)).width == 300)
    }
}
