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

    /// The places of an iPad take turns in one column. A photo must not come up with the original that was read for the
    /// one before it.
    func testAnItemShowsNothingOfTheOneThatIsOpenInAnotherPlace() {
        let notYetRead = "iOS may first download the original from iCloud."
        open()
        go(to: .livePhotos)
        tap("Delete")
        go(to: .screenshots)
        tap("Screenshot")
        find(notYetRead)
        go(to: .queue)
        tap("Live Photo")
        tap("Full quality")
        waitUntilGone(notYetRead)
        comeBack(to: .screenshots)
        find("Screenshot")
        find(notYetRead)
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
        if tabs.exists {
            // A place without a tab stays open in the one of Home.
            tabs.descendants(matching: .any).matching(named(place.tab ?? "Home")).firstMatch.tap()
        } else {
            tap(place.rawValue, across: 0.1)
        }
    }
}
