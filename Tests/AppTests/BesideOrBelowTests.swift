import SwiftUI
import Testing
import UIKit

@testable import LookTwice

/// Two views that share a line where both have room on it. One is 100 points wide and the other 60, each is 40 high.
@Suite struct BesideOrBelowTests {
    private func height(in width: Double, _ room: BesideOrBelow.Room) -> Double {
        let views = BesideOrBelow(room: room, spacing: 12, lineSpacing: 8) {
            Color.clear.frame(width: 100, height: 40)
            Color.clear.frame(width: 60, height: 40)
        }
        return UIHostingController(rootView: views).sizeThatFits(in: CGSize(width: width, height: 1000)).height
    }

    @Test func whatHasRoomStandsSideBySide() { #expect(height(in: 172, .between) == 40) }

    @Test func whatHasNoRoomGoesBelow() { #expect(height(in: 171, .between) == 88) }

    /// Or the wider one would break its words while the other has room to spare.
    @Test func equalSharesTakeTheWiderOneTwice() {
        #expect(height(in: 212, .shared) == 40)
        #expect(height(in: 211, .shared) == 88)
    }
}
