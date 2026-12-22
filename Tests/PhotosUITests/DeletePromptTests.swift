import XCTest

/// What becomes of a list once iOS asks the user about it. All of this needs a build whose gate for real deletes is
/// open. Until then the app has no code to ask with, and these tests are skipped.
final class DeletePromptTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The app is gone before the user has answered, so nobody is told what happened.
    @MainActor func testTheAppDiesWhileIOSAsks() throws {
        let app = XCUIApplication.lookTwice(killedAt: "never")
        let contents = try app.launchOnFixtures()
        try sendFirstVideo(from: app)
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 60))
        show(.springboard, "After the app is gone")
        // iOS can leave its question on the screen. Nobody accepts it here.
        let leftOver = XCUIApplication.springboard.alerts.button("Don")
        if leftOver.exists { leftOver.tap() }

        app.launch()
        XCTAssertTrue(app.words("A request ended without an answer").waitForExistence(timeout: 60))
        XCTAssertEqual(app.staticTexts["facts"].label, contents.line)
        show(app, "The next launch")
    }

    @MainActor func testDontAllowDeletesNothing() throws {
        let app = XCUIApplication.lookTwice(killedAt: "never")
        let contents = try app.launchOnFixtures()
        try sendFirstVideo(from: app)
        XCUIApplication.springboard.alerts.button("Don").tap()
        XCTAssertTrue(app.words("Nothing was deleted").waitForExistence(timeout: 60))
        XCTAssertEqual(app.staticTexts["facts"].label, contents.line)
    }

    @MainActor private func sendFirstVideo(from app: XCUIApplication) throws {
        let isAsked = try app.sendFirstVideo()
        try XCTSkipUnless(isAsked, "The gate for real deletes is closed, so this build cannot ask iOS.")
    }
}

@MainActor extension XCUIApplication {
    /// Queues the first video, goes through the final review and confirms it.
    /// - Returns: whether iOS asks now. Otherwise the app has said that nothing was sent.
    func sendFirstVideo() throws -> Bool {
        open("Videos")
        XCTAssertTrue(button("Video, ").waitForExistence(timeout: 60))
        // What an earlier test left in the queue is in the way of exactly one.
        while buttons["Keep"].firstMatch.exists { buttons["Keep"].firstMatch.tap() }
        buttons["Delete"].firstMatch.tapOnceThere()
        buttons["Queue"].firstMatch.tap()
        button("Review 1").tapOnceThere()
        let confirm = buttons["Confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 60))
        for _ in 0..<10 where buttons["Read on"].exists { buttons["Read on"].tap() }
        XCTAssertTrue(confirm.wait(for: \.isEnabled, toEqual: true, timeout: 10), "The statements have no end.")
        confirm.tap()
        let question = XCUIApplication.springboard.alerts.firstMatch, refusal = words("Nothing was sent")
        for _ in 0..<60 {
            if question.exists { return true }
            if refusal.exists { return false }
            Thread.sleep(forTimeInterval: 1)
        }
        throw XCTestError(.timeoutWhileWaiting)
    }
}

@MainActor extension XCUIElementQuery {
    func button(_ start: String) -> XCUIElement { buttons.matching(.label(startsWith: start)).firstMatch }
}
