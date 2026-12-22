import XCTest

// What the tests of this bundle have in common: how they start the app and how they find what it says.

class PhotosTestCase: XCTestCase {
    /// Ends the app of the test before. Starting it anew would do that too, but there XCTest gives up after a minute.
    /// In the first minutes of a simulator iOS draws its wallpapers, and then the news of the end can take longer.
    ///
    /// Neither this nor a `tearDown` is `async` here. Then XCTest would end the whole run where a test stops at its
    /// first failure.
    override func setUp() {
        MainActor.assumeIsolated {
            let app = XCUIApplication()
            XCTExpectFailure("The news of the end comes late.", options: .nonStrict()) { app.terminate() }
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 180), "The app of the test before did not end.")
        }
        // Set any earlier, an expected failure would stop the test, and the test would count as passed.
        continueAfterFailure = false
    }
}

@MainActor extension XCUIApplication {
    /// iOS asks its questions here, outside the app.
    static let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Look Twice in English, because a test goes by what is on the screen.
    /// - Parameters:
    ///   - isNew: it starts with the welcome, as on the first launch.
    ///   - moment: where a copy job ends the app. With `never` none does. Either way the app says what the library
    ///     holds, unless that is not a library for tests.
    static func lookTwice(isNew: Bool = false, killedAt moment: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-hasSeenWelcome", isNew ? "NO" : "YES",
        ]
        // It keeps no log, because XCTest writes far too much into it. `AppTestCase` says more.
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launchEnvironment["LOOK_TWICE_KILL_COPY_JOB"] = moment
        app.launchEnvironment["FIXTURES"] = ProcessInfo.processInfo.environment["FIXTURES"]
        return app
    }

    /// Starts the app on its user's own library. Stops the test unless every item in there is a fixture.
    func launchOnFixtures(file: StaticString = #filePath, line: UInt = #line) throws -> Contents {
        launch()
        let facts = staticTexts["facts"]
        XCTAssertTrue(facts.waitForExistence(timeout: 60), "The app did not open the library.", file: file, line: line)
        let contents = try XCTUnwrap(Contents(facts.label), facts.label, file: file, line: line)
        answerAboutSharedLibrary(file: file, line: line)
        return contents
    }

    /// The app asks this in its welcome, which these tests leave out. Then it asks once, as soon as it is open, and
    /// that can be before the library is read. Until there is an answer nothing else can be tapped.
    private func answerAboutSharedLibrary(file: StaticString, line: UInt) {
        let isEither = NSCompoundPredicate(
            orPredicateWithSubpredicates: [.label(startsWith: "Months, "), NSPredicate(format: "label == 'No'")])
        XCTAssertTrue(
            buttons.matching(isEither).firstMatch.waitForExistence(timeout: 120), "The app did not open.", file: file,
            line: line)
        // Home can be there for a moment before the question is.
        if buttons["No"].waitForExistence(timeout: 5) {
            buttons["No"].tap()
            buttons["Continue"].tap()
            XCTAssertTrue(
                buttons["No"].waitForNonExistence(timeout: 10), "The question stayed.", file: file, line: line)
        }
        XCTAssertTrue(button("Months, ").waitForExistence(timeout: 120), "Home did not come.", file: file, line: line)
        XCTAssertTrue(
            words("Reading your library").waitForNonExistence(timeout: 300), "The scan did not end.", file: file,
            line: line)
    }

    /// The first button that says this, or starts with it. A row of a list is a button too.
    func button(_ start: String) -> XCUIElement { buttons.matching(.label(startsWith: start)).firstMatch }

    /// Anything that says this or starts with it.
    func words(_ start: String) -> XCUIElement {
        descendants(matching: .any).matching(.label(startsWith: start)).firstMatch
    }

    /// Goes down a list until this is on the screen. A list makes its rows only when they come near it.
    @discardableResult func scroll(to element: XCUIElement) -> XCUIElement {
        for _ in 0..<8 where !(element.exists && element.isHittable) { swipeUp() }
        return element
    }

    /// Opens a list or a feature from Home.
    func open(_ row: String, file: StaticString = #filePath, line: UInt = #line) {
        buttons["Home"].firstMatch.tapOnceThere(file: file, line: line)
        scroll(to: button(row + ", ")).tapOnceThere(file: file, line: line)
    }
}

/// What the app says about the library when it runs for a test.
struct Contents: Equatable {
    var items: Int
    var copies: Int
    var temporaryFiles: Int

    /// Reads `56 items, 2 of them copies, 0 temporary files`. nil for anything else, which is why the library is none
    /// for tests.
    init?(_ line: String) {
        let numbers = line.split { !$0.isNumber }.compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        (items, copies, temporaryFiles) = (numbers[0], numbers[1], numbers[2])
        guard line == self.line else { return nil }
    }

    var line: String { "\(items) items, \(copies) of them copies, \(temporaryFiles) temporary files" }
}

@MainActor extension XCUIElement {
    /// Every step waits this long, because a simulator in CI can be slow.
    func tapOnceThere(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: 60), "\(self) did not come.", file: file, line: line)
        tap()
    }
}

extension NSPredicate {
    /// A symbol in front of the words may put its own name before them.
    static func label(startsWith start: String) -> NSPredicate {
        NSPredicate(format: "label BEGINSWITH %@ OR label CONTAINS %@", start, ", " + start)
    }
}

@MainActor extension XCTestCase {
    /// Keeps a picture of the screen with the results, also when all is well.
    func show(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
