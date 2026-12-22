import XCTest

final class LaunchTests: UITestCase {
    /// The build machine has never given access, so the app starts with its sample photos.
    @MainActor
    func testTheAppStartsWithItsSamplePhotos() {
        let app = XCUIApplication()
        // Another test may have gone past the welcome before.
        app.launchArguments = ["-hasSeenWelcome", "NO"]
        app.start()
        XCTAssertTrue(app.staticTexts["Look Twice"].waitForExistence(timeout: 60))
    }
}
