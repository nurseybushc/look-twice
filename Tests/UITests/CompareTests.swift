import XCTest

/// Two photos side by side.
final class CompareTests: AppTestCase {
    /// Another photo has other words below it, and more or fewer of them. A second tap must not find another button.
    func testNoButtonMovesWhenAnotherPhotoComesUp() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
        tap("Compare")
        find("2 of 3")
        let before = places
        XCTAssertEqual(before["Delete"]?.count, 2, "Each side has one.")
        press("First picture: next photo")
        find("3 of 3")
        XCTAssertEqual(places, before)
        // This one has the words of a keeper.
        press("Second picture: next photo")
        find("2 of 3")
        XCTAssertEqual(places, before)
    }

    /// Presses a button where it is. `tap` can move the page first to have it in reach, and with it all the others.
    private func press(_ name: String) { app.buttons.matching(named(name)).firstMatch.tap() }

    /// Where each button of the screen is, by its name.
    private var places: [String: [CGRect]] {
        let steps = ["First picture", "Second picture"].flatMap { ["\($0): previous photo", "\($0): next photo"] }
        return (steps + ["Make keeper", "Delete", "Full quality"]).reduce(into: [:]) { places, name in
            places[name] = app.buttons.matching(named(name)).allElementsBoundByIndex.map(\.frame)
        }
    }
}
