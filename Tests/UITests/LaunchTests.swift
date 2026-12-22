import XCTest

final class LaunchTests: XCTestCase {
    /// The build machine has never given access, so the app starts with its sample photos.
    @MainActor
    func testTheAppStartsWithItsSamplePhotos() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Look Twice"].waitForExistence(timeout: 60))
    }
}
