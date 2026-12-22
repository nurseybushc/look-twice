import XCTest

/// Turning the device in the middle of something loses neither the place nor the list. A large iPhone changes from
/// tabs to the sidebar on its side, so the whole layout is another one.
final class RotationTests: AppTestCase {
    private var turned: UIDeviceOrientation { isPad ? .portrait : .landscapeLeft }
    private var upright: UIDeviceOrientation { isPad ? .landscapeLeft : .portrait }

    func testAGroupStaysAtItsPhoto() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
        tap("Next photo")
        find("3 of 3")
        tap("Queue the others")
        turn(turned)
        find("3 of 3")
        keep("A group, turned")
        find("2 photos of this group are in the queue.")
        turn(upright)
        find("3 of 3")
        back()
        // Opened again, from one of its photos, the group starts at its keeper.
        go(to: .queue)
        tap("Photo")
        tap("One of 3 similar photos")
        find("2 of 3")
    }

    func testAFinalReviewAndItsQuestionStay() {
        open()
        go(to: .screenshots)
        tap("Delete", within: 20)
        tap("Delete")
        go(to: .queue)
        tap("review")
        find("2 photos")
        turn(turned)
        find("Final review")
        find("2 photos")
        keep("Final review, turned")
        readToTheEnd()
        tap("Confirm")
        XCTAssertTrue(app.alerts.firstMatch.comesUp(), "Photos was not asked.")
        turn(upright)
        keep("The question of Photos, turned back")
        answer("Delete")
        find("Removed 2 photos")
    }
}
