import XCTest

/// Going from one place to another and back, with the tabs or the sidebar.
final class PlaceTests: AppTestCase {
    func testEachPlaceKeepsTheScreenThatIsOpenInIt() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
        find("Make keeper")
        go(to: .months)
        tap("July")
        find("Undo")
        comeBack(to: .similar)
        find("Make keeper")
        comeBack(to: .months)
        find("Undo")
    }

    /// The line about the last tap goes along to the next place, and leaves by itself there too.
    func testTheLineAboutTheLastTapGoesAwayInAnotherPlace() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
        tap("Queue the others")
        tap("Delete")
        find("message")
        comeBack(to: .queue)
        find("message")
        waitUntilGone("message", within: 30)
    }

    /// Chooses a place and stays on whatever is open there.
    private func comeBack(to place: Place) {
        let tabs = app.tabBars.firstMatch
        if let tab = place.tab, tabs.exists {
            tabs.descendants(matching: .any).matching(named(tab)).firstMatch.tap()
        } else {
            tap(place.rawValue, across: 0.1)
        }
    }
}
