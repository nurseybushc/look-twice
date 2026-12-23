import AVFoundation
import XCTest

/// The app dies in the middle of a copy job, at each step of it. The next launch has to find what was saved, remove the
/// temporary file, leave the library as it is and queue nothing.
///
/// They run in the order of their names. The last two each leave a copy of a Live Photo behind, and the app offers no
/// second one. So for another run, delete the app and its copies first.
final class CopyKillTests: PhotosTestCase {
    /// A video takes long enough to be caught in the middle. Not every simulator can write one.
    @MainActor func testStep1WhileExporting() throws {
        let canWrite = AVAssetExportSession.allExportPresets().contains(AVAssetExportPresetHEVC1920x1080)
        try kill(at: "exporting", copying: canWrite ? "Video" : "Live Photo")
    }
    @MainActor func testStep2BeforeTheSaveRequest() throws { try kill(at: "beforeSave") }
    @MainActor func testStep3BeforeItsNameIsWrittenDown() throws { try kill(at: "beforeIdentifier") }
    @MainActor func testStep4AfterItsNameIsWrittenDown() throws { try kill(at: "afterIdentifier") }
    @MainActor func testStep5RightAfterTheSave() throws { try kill(at: "afterSave", isSaved: true) }
    @MainActor func testStep6BeforeTheCheck() throws { try kill(at: "beforeCheck", isSaved: true) }

    @MainActor private func kill(at moment: String, copying kind: String = "Live Photo", isSaved: Bool = false) throws {
        let app = XCUIApplication.lookTwice(copyJobs: moment)
        var contents = try app.launchOnFixtures()
        app.open("Smaller copies")
        app.buttons["Make smaller copies"].firstMatch.tapOnceThere()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 60))
        // The list behind this one can hold rows of the same kind.
        let isNoCopy = NSPredicate(format: "NOT label CONTAINS ', Original, '")
        let rows = app.buttons.matching(.label(startsWith: kind + ", ")).matching(isNoCopy)
        app.scroll(to: rows.firstMatch).tapOnceThere()
        app.button("Continue with 1").tapOnceThere()
        app.button("Make 1 copy").tapOnceThere()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 180), "The job never came to the moment \(moment).")

        let next = XCUIApplication.lookTwice(copyJobs: "whole")
        _ = try next.launchOnFixtures()
        // A saved copy is in the library, whatever the app had time to write down about it.
        if isSaved {
            contents.items += 1
            contents.copies += 1
        }
        contents.temporaryFiles = 0
        let facts = next.staticTexts["facts"]
        let isSettled = facts.wait(for: \.label, toEqual: contents.line, timeout: 60)
        XCTAssertTrue(isSettled, "The app found \(facts.label) instead of \(contents.line).")

        next.open("Smaller copies")
        // Rows with a copy and its original. Only these tests have made copies here, so every copy has to have one.
        let ready = next.buttons.matching(
            NSPredicate(format: "label CONTAINS ', Original, ' AND label CONTAINS ', Copy, '"))
        if isSaved {
            let last = ready.element(boundBy: contents.copies - 1)
            XCTAssertTrue(last.waitForExistence(timeout: 120), "The saved copy was not checked.")
        } else {
            XCTAssertTrue(next.scroll(to: next.words("Interrupted")).waitForExistence(timeout: 60))
        }
        XCTAssertEqual(ready.count, contents.copies)
        show(next, "After a kill at \(moment)")
        if isSaved {
            ready.firstMatch.tap()
            XCTAssertTrue(next.words("Original and copy").waitForExistence(timeout: 60), "The two can’t be compared.")
            show(next, "A copy beside its original")
        }

        next.buttons["Queue"].firstMatch.tap()
        XCTAssertTrue(next.words("Nothing is queued").waitForExistence(timeout: 60))
    }
}
