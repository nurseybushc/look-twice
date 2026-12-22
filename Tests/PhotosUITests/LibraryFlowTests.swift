import XCTest

/// The app on a real Photos library: a simulator's in CI, or a test device's when a person runs it.
final class LibraryFlowTests: PhotosTestCase {
    /// iOS is asked for access only after the user has read what it is for.
    @MainActor
    func testTheAppStartsWithoutAskingForAccess() {
        let app = XCUIApplication()
        app.start()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 60))
        XCTAssertFalse(XCUIApplication.springboard.alerts.firstMatch.waitForExistence(timeout: 5))
    }
}
