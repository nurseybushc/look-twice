import XCTest

/// All the other tests here start the app on a library in memory. This is the app as it is, on Photos itself.
final class LaunchTests: UITestCase {
    @MainActor
    func testTheAppStartsOnPhotos() {
        let app = XCUIApplication()
        // Another test may have gone past the welcome before.
        app.launchArguments = ["-hasSeenWelcome", "NO"]
        app.start()
        XCTAssertTrue(app.staticTexts["Look Twice"].waitForExistence(timeout: 60))
    }
}
