import XCTest

/// Going from one place to another and back, with the tabs or the sidebar.
final class PlaceTests: AppTestCase {
    func testEachPlaceKeepsTheScreenThatIsOpenInIt() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
        find("Make keeper")
        choose(.months)
        tap("July")
        find("Undo")
        choose(.similar)
        find("Make keeper")
        choose(.months)
        find("Undo")
    }

    /// The places of an iPad take turns in one column. A photo must not come up with the original that was read for the
    /// one before it.
    func testAnItemShowsNothingOfTheOneThatIsOpenInAnotherPlace() {
        let notYetRead = "iOS may first download the original from iCloud."
        open()
        go(to: .livePhotos)
        tap("Delete")
        find("Keep")
        go(to: .screenshots)
        tap("Screenshot")
        find(notYetRead)
        choose(.queue)
        tap("Live Photo")
        tap("Full quality")
        waitUntilGone(notYetRead)
        choose(.screenshots)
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
        choose(.queue)
        find("message")
        waitUntilGone("message", within: 30)
    }
}
