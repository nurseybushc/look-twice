import XCTest

/// The way into the app, with each answer to the question of iOS. Each of these but the second one is for an app that
/// was never on the device before: CI takes it off the simulator each time, and a person deletes it by hand.
final class FirstLaunchTests: PhotosTestCase {
    /// A question that a failed test leaves open stays on the screen when the app is gone, and then XCTest would answer
    /// it for the next test.
    override func tearDown() {
        MainActor.assumeIsolated { if Answer.declined.button.exists { Answer.declined.button.tap() } }
    }

    @MainActor func testFullAccess() throws {
        let app = launchForTheFirstTime(answering: .full)
        XCTAssertTrue(app.words("You are looking at sample photos").waitForNonExistence(timeout: 60))
        XCTAssertTrue(app.words("Reading your library").waitForNonExistence(timeout: 300), "The scan did not end.")
        XCTAssertFalse(app.words("Only the photos you chose").exists)
        show(app, "Home")
        // What the row says depends on how far the comparison has come.
        let scan = NSCompoundPredicate(
            orPredicateWithSubpredicates: ["Comparing photos, ", "Photos compared, "].map { .label(startsWith: $0) })
        look(at: app.buttons.matching(scan).firstMatch, in: app, until: "Compared photos", as: "Compared photos")
        look(at: app.buttons["settings"], in: app, until: "Photos access", as: "Settings")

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
            if list == "Videos" { look(at: app.button("Video, "), in: app, until: "Length", as: "A video") }
            app.navigationBars.buttons.firstMatch.tap()
        }
        for tab in ["Similar", "Months", "Queue"] {
            app.buttons[tab].firstMatch.tapOnceThere()
            show(app, tab)
            if tab == "Similar" {
                // The burst is there whichever gates are open.
                look(at: app.button("Burst photo, "), in: app, until: "Make keeper", as: "A group") {
                    look(at: app.buttons["Compare"], in: app, until: "Second picture: next photo", as: "Compare")
                }
            } else if tab == "Months" {
                look(at: app.button("August, "), in: app, until: "Undo", as: "A month")
            }
        }
    }

    /// Goes one screen further, takes a picture of it, and comes back.
    @MainActor private func look(
        at way: XCUIElement, in app: XCUIApplication, until words: String, as name: String, then goOn: () -> Void = {}
    ) {
        app.scroll(to: way).tapOnceThere()
        XCTAssertTrue(app.words(words).waitForExistence(timeout: 60), "“\(name)” did not come.")
        show(app, name)
        goOn()
        app.navigationBars.buttons.firstMatch.tapOnceThere()
    }

    /// The app goes straight to the library it has access to, and a final review goes up to Confirm.
    ///
    /// This is no first launch. With an open gate it deletes a video of the simulator, so it comes after everything that
    /// compares the library with its files.
    @MainActor func testFullAccessThenAFinalReview() throws {
        let app = XCUIApplication.lookTwice(copyJobs: "whole")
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
        let app = launchForTheFirstTime(answering: .limited) { app in
            // This sheet belongs to iOS, and so do its words and the place where a test finds them.
            let hosts = [app, .springboard]
            let isPhoto = NSPredicate(format: "identifier == 'PXGGridLayout-Info' OR label BEGINSWITH 'Photo, '")
            let picker = hosts.first { $0.images.matching(isPhoto).firstMatch.waitForExistence(timeout: 30) }
            guard let picker else {
                for host in hosts { add(XCTAttachment(string: host.debugDescription)) }
                return XCTFail("The sheet to choose photos has no pictures a test can find.")
            }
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
        let app = launchForTheFirstTime(answering: .declined)
        XCTAssertTrue(app.buttons["Open the Settings app"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.words("You are looking at sample photos").exists)
        show(app, "No access")

        // The app and its help send people to these words, which are not the app's own. iOS opens the page of the app,
        // or the first page of all.
        app.buttons["Open the Settings app"].tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        if !settings.words("Photos").waitForExistence(timeout: 30) {
            show(settings, "The Settings app")
            settings.scroll(to: settings.words("Apps")).tapOnceThere()
            settings.scroll(to: settings.words("Look Twice")).tapOnceThere()
        }
        settings.words("Photos").tapOnceThere()
        XCTAssertTrue(settings.words("Limited Access").waitForExistence(timeout: 60))
        XCTAssertTrue(settings.words("Full Access").exists)
        show(settings, "Photos in the Settings app")

        // iOS asks once, and so does the app. From here on it goes by what it remembers.
        app.start()
        XCTAssertTrue(app.words("You are looking at sample photos").waitForExistence(timeout: 60))
        XCTAssertFalse(XCUIApplication.springboard.alerts.firstMatch.waitForExistence(timeout: 5))
    }

    /// Goes through the welcome and answers iOS, which must not ask any earlier.
    @MainActor private func launchForTheFirstTime(
        answering answer: Answer, then choose: (XCUIApplication) -> Void = { _ in }
    ) -> XCUIApplication {
        let app = XCUIApplication.lookTwice(isNew: true), iOS = XCUIApplication.springboard
        app.resetAuthorizationStatus(for: .photos)
        app.start()
        show(app, "Welcome")
        // A question that comes up later is answered by XCTest itself once it is in the way of a tap.
        XCTAssertFalse(
            iOS.alerts.firstMatch.waitForExistence(timeout: 5), "iOS asked before the user had read what it is about.")
        app.buttons["Continue"].firstMatch.tapOnceThere()
        app.buttons["No"].firstMatch.tapOnceThere()
        XCTAssertFalse(iOS.alerts.firstMatch.exists, "iOS asked before the user had read what it is about.")
        app.buttons["Continue"].firstMatch.tapOnceThere()
        answer.button.tapOnceThere()
        choose(app)
        return app
    }
}

/// What iOS lets the user choose from when it asks for access. It has changed the words before, and it documents the
/// identifiers no more than those, so either will do.
@MainActor private enum Answer: String {
    case full = "identifier == 'kTCCServicePhotos-allow-button' OR label BEGINSWITH 'Allow Full Access'"
    case limited = """
        identifier == 'kTCCServicePhotos-limited-button' OR label BEGINSWITH 'Limit Access' \
        OR label BEGINSWITH 'Select Photos'
        """
    case declined = "identifier == 'kTCCServicePhotos-deny-button' OR label BEGINSWITH 'Don'"

    var button: XCUIElement {
        XCUIApplication.springboard.alerts.buttons.matching(NSPredicate(format: rawValue)).firstMatch
    }
}
