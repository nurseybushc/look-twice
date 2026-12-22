import XCTest

/// The way into the app, with each answer to the question of iOS. Each of these is for an app that was never on the
/// device before: CI takes it off the simulator each time, and a person deletes it by hand.
final class FirstLaunchTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor func testFullAccess() throws {
        let app = launchForTheFirstTime(answering: "Allow Full Access")
        XCTAssertTrue(app.words("You are looking at sample photos").waitForNonExistence(timeout: 60))
        XCTAssertTrue(app.words("Reading your library").waitForNonExistence(timeout: 300), "The scan did not end.")
        XCTAssertFalse(app.words("Only the photos you chose").exists)
        show(app, "Home")

        // The first and the last are always there. iOS does not mark every seeded screenshot as one.
        for (list, kind, isSure) in [
            ("Videos", "Video", true), ("Screen recordings", "Screen recording", false),
            ("Screenshots", "Screenshot", false), ("Live Photos", "Live Photo", true),
        ] {
            app.buttons["Home"].firstMatch.tap()
            for _ in 0..<3 { app.swipeDown() }
            let row = app.scroll(to: app.button(list + ", "))
            guard isSure || row.exists else { continue }
            row.tapOnceThere()
            XCTAssertTrue(app.button(kind + ", ").waitForExistence(timeout: 60), "The list \(list) is empty.")
            show(app, list)
            app.navigationBars.buttons.firstMatch.tap()
        }
        for tab in ["Similar", "Months", "Queue"] {
            app.buttons[tab].firstMatch.tapOnceThere()
            show(app, tab)
        }
    }

    /// The app goes straight to the library it has access to, and a final review goes up to Confirm.
    ///
    /// This is no first launch. It comes after `testFullAccess`, and it is here because only then is there nothing in
    /// the queue.
    @MainActor func testFullAccessThenAFinalReview() throws {
        let app = XCUIApplication.lookTwice(killedAt: "never")
        let contents = try app.launchOnFixtures()
        let isAsked = try app.sendFirstVideo()
        if isAsked {
            // The gate for real deletes is open, so this build asks iOS. Nobody accepts that but a simulator.
            #if targetEnvironment(simulator)
            XCUIApplication.springboard.alerts.button("Delete").tap()
            XCTAssertTrue(app.words("Removed 1").waitForExistence(timeout: 60))
            #else
            XCUIApplication.springboard.alerts.button("Don").tap()
            XCTAssertTrue(app.words("Nothing was deleted").waitForExistence(timeout: 60))
            #endif
        } else {
            XCTAssertTrue(app.words("This version can").exists)
            show(app, "Confirm while the gate is closed")
            app.buttons["Back to the queue"].tap()
            XCTAssertTrue(app.button("Review 1").waitForExistence(timeout: 60), "The decision is no longer queued.")
            XCTAssertEqual(app.staticTexts["facts"].label, contents.line)
        }
    }

    @MainActor func testLimitedAccess() {
        let app = launchForTheFirstTime(answering: "Limit Access") { app in
            // This sheet belongs to iOS, and so do its words and the place where a test finds them.
            let hosts = [app, .springboard]
            let isPhoto = NSPredicate(format: "identifier == 'PXGGridLayout-Info' OR label BEGINSWITH 'Photo, '")
            let picker = hosts.first { $0.images.matching(isPhoto).firstMatch.waitForExistence(timeout: 30) }
            guard let picker else { return XCTFail("The sheet to choose photos has no pictures a test can find.") }
            show(picker, "The sheet of iOS")
            for number in 0..<3 { picker.images.matching(isPhoto).element(boundBy: number).tap() }
            picker.buttons.matching(NSPredicate(format: "label IN {'Done', 'Add', 'Select'}")).firstMatch.tapOnceThere()
        }
        XCTAssertTrue(app.words("Only the photos you chose").waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["Choose more photos"].exists)
        XCTAssertFalse(app.words("You are looking at sample photos").exists)
        show(app, "Limited access")
    }

    @MainActor func testDeclinedAccess() {
        let app = launchForTheFirstTime(answering: "Don")
        XCTAssertTrue(app.buttons["Open the Settings app"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.words("You are looking at sample photos").exists)
        show(app, "No access")
        // iOS asks once, and so does the app.
        app.launch()
        XCTAssertTrue(app.words("You are looking at sample photos").waitForExistence(timeout: 60))
        XCTAssertFalse(XCUIApplication.springboard.alerts.firstMatch.waitForExistence(timeout: 5))
    }

    /// Goes through the welcome and answers iOS, which must not ask any earlier.
    @MainActor private func launchForTheFirstTime(
        answering answer: String, then choose: (XCUIApplication) -> Void = { _ in }
    ) -> XCUIApplication {
        let app = XCUIApplication.lookTwice(isNew: true), iOS = XCUIApplication.springboard
        app.resetAuthorizationStatus(for: .photos)
        app.launch()
        show(app, "Welcome")
        app.buttons["Continue"].firstMatch.tapOnceThere()
        app.buttons["No"].firstMatch.tapOnceThere()
        XCTAssertFalse(iOS.alerts.firstMatch.exists, "iOS asked before the user had read what it is about.")
        app.buttons["Continue"].firstMatch.tapOnceThere()
        iOS.alerts.button(answer).tapOnceThere()
        choose(app)
        return app
    }
}
