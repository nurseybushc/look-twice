import XCTest

/// The screen of one group, and two of its photos side by side. Another photo has other words below it, and more or
/// fewer of them. A second tap must not find another button.
final class GroupTests: AppTestCase {
    func testNoButtonMovesWhenAnotherPhotoComesUp() {
        let steps = ["Previous photo", "Next photo"], actions = ["Make keeper", "Compare", "Delete"]
        let names = steps + actions + ["Queue the others", "Keep all"]
        openPhoto()
        // This one has the words of a keeper.
        find("2 of 3")
        let before = places(of: names)
        press("Next photo")
        find("3 of 3")
        XCTAssertEqual(places(of: names), before)
        press("Previous photo")
        find("2 of 3")
        press("Previous photo")
        find("1 of 3")
        XCTAssertEqual(places(of: names), before)
    }

    func testNoButtonMovesInACompare() {
        let steps = ["First picture", "Second picture"].flatMap { ["\($0): previous photo", "\($0): next photo"] }
        let names = steps + ["Make keeper", "Delete", "Full quality"]
        openPhoto()
        tap("Compare")
        find("2 of 3")
        let before = places(of: names)
        XCTAssertEqual(before["Delete"]?.count, 2, "Each side has one.")
        press("First picture: next photo")
        find("3 of 3")
        XCTAssertEqual(places(of: names), before)
        // This one has the words of a keeper.
        press("Second picture: next photo")
        find("2 of 3")
        XCTAssertEqual(places(of: names), before)
    }

    private func openPhoto() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
    }

    /// Presses a button where it is. `tap` can move the page first to have it in reach, and with it all the others.
    private func press(_ name: String) { app.buttons.matching(named(name)).firstMatch.tap() }

    private func places(of names: [String]) -> [String: [CGRect]] {
        names.reduce(into: [:]) { places, name in
            places[name] = app.buttons.matching(named(name)).allElementsBoundByIndex.map(\.frame)
            XCTAssertNotEqual(places[name], [], "There is no “\(name)”.")
        }
    }
}
