import XCTest

/// The screen of one group.
final class GroupTests: AppTestCase {
    /// Another photo has other words below it, and more or fewer of them. A second tap must not find another button.
    func testNoButtonMovesWhenAnotherPhotoComesUp() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
        // This one has the words of a keeper.
        find("2 of 3")
        let before = places
        press("Next photo")
        find("3 of 3")
        XCTAssertEqual(places, before)
        press("Previous photo")
        find("2 of 3")
        press("Previous photo")
        find("1 of 3")
        XCTAssertEqual(places, before)
    }

    /// Presses a button where it is. `tap` can move the page first to have it in reach, and with it all the others.
    private func press(_ name: String) { app.buttons.matching(named(name)).firstMatch.tap() }

    /// Where each button of the screen is, by its name.
    private var places: [String: CGRect] {
        let steps = ["Previous photo", "Next photo"], actions = ["Make keeper", "Compare", "Delete"]
        return (steps + actions + ["Queue the others", "Keep all"]).reduce(into: [:]) { places, name in
            places[name] = app.buttons.matching(named(name)).firstMatch.frame
        }
    }
}
