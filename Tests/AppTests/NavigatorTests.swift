import Testing

@testable import LookTwice

/// Where the user is, in both layouts.
@Suite struct NavigatorTests {
    private let navigator = Navigator()

    @Test func aPlaceWithoutATabOpensOnTopOfHome() {
        navigator.go(to: .videos)
        #expect(navigator.tab == .home)
        #expect(navigator[pathOf: .home] == [.place(.videos)])
    }

    @Test func backLeavesTheScreenOnTopAndThenThePlace() {
        navigator.go(to: .videos, [.item("film", .videos)])
        navigator.back()
        #expect(navigator.place == .videos)
        #expect(navigator.path.isEmpty)
        navigator.back()
        #expect(navigator.place == .home)
        #expect(navigator[pathOf: .home].isEmpty)
    }

    @Test func backStaysInAPlaceThatHasATab() {
        navigator.go(to: .queue)
        navigator.back()
        #expect(navigator.place == .queue)
    }

    /// As when a phone is turned, or a window is made narrow.
    @Test func theOtherLayoutShowsTheSameScreen() {
        navigator.go(to: .videos)
        navigator.open(.item("film", .videos))
        #expect(navigator[pathOf: .home] == [.place(.videos), .item("film", .videos)])
        #expect(navigator.path == [.item("film", .videos)])
    }

    @Test func aTabKeepsItsPlaceWhileAnotherIsOnScreen() {
        navigator.go(to: .videos)
        navigator.tab = .queue
        #expect(navigator.place == .queue)
        navigator.tab = .home
        #expect(navigator.place == .videos)
    }

    @Test func choosingThePresentPlaceAgainGoesBackToItsStart() {
        navigator.go(to: .months, [.coverage])
        navigator.chosen = .months
        #expect(navigator.path.isEmpty)
    }
}
