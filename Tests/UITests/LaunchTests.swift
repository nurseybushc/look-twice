import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    func testAppLaunchesAndCountsTheMadeUpPhotos() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["6 items"].waitForExistence(timeout: 60))
    }
}
