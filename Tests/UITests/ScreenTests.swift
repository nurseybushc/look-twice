import XCTest

/// Every screen once, in the order of use, in four walks that do not depend on each other. Each screen is found,
/// photographed and audited.
class ScreenTests: AppTestCase {
    /// What the walks go through. The two that show the sample photos differ in what Home says about them.
    var access: Access { .notAsked }
    var lists: [Place] { [.videos, .screenRecordings, .screenshots, .livePhotos, .utility] }

    func visit(_ screen: String) {
        keep(screen)
        audit(isPad ? layout : .all, of: screen)
    }

    /// What can differ from one layout to the other. The colors and how the words grow are the same on both devices, so
    /// the iPhone answers for them.
    let layout: XCUIAccessibilityAuditType = [.hitRegion, .sufficientElementDescription, .textClipped, .trait]

    func test1WelcomeAndTheLists() {
        open(showsWelcome: true)
        find("Look Twice", within: 60)
        visit("Welcome")
        tap("Continue")
        find("Do you use an iCloud Shared Photo Library?")
        visit("Your photos")
        tap("No")
        tap("Continue")

        find("Photos compared", within: 20)
        visit("Home")
        tap("Photos compared")
        find("What this means")
        visit("Compared photos")
        for list in lists {
            go(to: list)
            find("Delete")
            visit(list.title)
        }
        tap("Photo")
        find("Date")
        visit("An item")
        go(to: .settings)
        find("Photos access")
        visit("Settings")
    }

    func test2GroupsAndMonths() {
        open(access)
        go(to: .similar)
        find("Queue the others", within: 20)
        visit("Similar photos")
        tap("Photo")
        find("Make keeper")
        visit("A group")
        tap("Compare")
        find("Second picture: next photo")
        visit("Compare")
        back()

        go(to: .months)
        find("August")
        visit("Months")
        tap("August")
        // At the foot of the screen it is in view wherever the page is.
        XCTAssertGreaterThan(find("Undo").frame.midY, app.frame.midY)
        visit("A month")
        back()
        tap("January")
        tap("Keep")
        find("Review again")
        visit("The end of a month")
    }

    func test3TheQueueAndTheFinalReview() {
        open(access)
        go(to: .similar)
        // The first photo of a card is its keeper. Deleting it takes away what the others rested on.
        tap("Photo", within: 20)
        tap("Queue the others")
        tap("Delete")
        find("Needs another look")
        back()
        // The first card has nothing more to queue now, so this is the second one's.
        tap("Queue the others")
        go(to: .months)
        tap("January")
        tap("Delete")
        tap("Open the delete queue")
        find("From similar photos")
        visit("Delete queue")

        tap("review")
        find("Take a second look")
        visit("Final review, its start")
        tap("Show the photos")
        find("Second look")
        visit("Second look")
        back()
        tap("Photo")
        find("Exact")
        visit("An item of the list")
        back()
        readToTheEnd()
        visit("Final review, its end")
        tap("Confirm")
        find("Waiting for Photos")
        visit("The question of Photos")
        answer("Delete")
        find("These were sample photos. Nothing in your own library was touched.")
        // Whoever followed the steps into Recently Deleted after the tour would erase photos of their own.
        XCTAssertFalse(app.staticTexts.matching(named("What you removed may still take up space")).firstMatch.exists)
        visit("The result")
        tap("Done")
        find("Needs another look")
    }

    func test4SmallerCopies() {
        open(access)
        go(to: .copies)
        find("No smaller copies yet")
        visit("Smaller copies, none yet")
        tap("Make smaller copies")
        find("Choose items")
        let items = ["Screen recording", "Live Photo", "Video"]
        for item in items { tap(item) }
        visit("Choose items")
        tap("continue")
        find("Before you start")
        visit("Before you start")
        tap("make")
        find("Being made")
        keep("A copy being made")
        waitUntilGone("Being made", within: 60)
        find("Ready to compare")
        visit("Smaller copies")
        for item in items {
            if item != items.first { back() }
            tap(item)
            find("Original and copy")
            visit("\(item) and its copy")
        }
        tap("Queue the original")
        find("The original is in the delete queue")
        visit("An original in the queue")
        tap("See the queue")
        find("From smaller copies")
    }
}

/// The same screens at the largest text size.
final class LargestTextTests: ScreenTests {
    override var look: Look { .largestText }
    override var lists: [Place] { [.videos, .utility] }

    override func visit(_ screen: String) {
        keep(screen)
        audit(layout, of: screen)
        measureTheWords(on: screen)
    }

    /// Notes the words that have not grown all the way. In ordinary body text a letter takes up some 190 square points.
    /// Here it is about 1,000 or more in every style of iOS, and 700 in body text that stops three sizes earlier.
    private func measureTheWords(on screen: String) {
        let tree = try? app.snapshot()
        func words(but kinds: [XCUIElement.ElementType] = []) -> [any XCUIElementSnapshot] {
            (tree?.all(but: kinds) ?? []).filter { $0.elementType == .staticText && !$0.label.isEmpty }
        }
        if words().isEmpty { note("There are no words to measure.", on: screen) }
        // iOS keeps the words small in its own bars and questions. There may be no others: a row that is one button has
        // them in its name.
        for text in words(but: [.navigationBar, .tabBar, .alert]) {
            // A row of Home shows a number by itself and says what it counts as well.
            let number = screen == "Home" ? text.label.wholeMatch(of: #/(\d+) \p{L}+/#)?.1 : nil
            if text.frame.width * text.frame.height < 800 * Double(number?.count ?? text.label.count) {
                note("“\(text.label)” is small, at \(text.frame.integral).", on: screen)
            }
        }
    }
}

/// The same screens in dark. That changes colors and nothing else, so they are only photographed, for a person to see.
final class DarkTests: ScreenTests {
    override var look: Look { .dark }

    override func visit(_ screen: String) {
        keep(screen)
        if !isOnDark { note("It is not dark.", on: screen) }
    }
}

/// The same screens with every word doubled and the layout turned around, as in a long language and in one that is
/// read from right to left.
final class DoubledWordsTests: ScreenTests {
    override var look: Look { .doubledAndMirrored }
    override var access: Access { .declined }
    override var lists: [Place] { [.videos, .utility] }

    nonisolated override func setUpWithError() throws {
        try MainActor.assumeIsolated {
            // An iPad has room for long words. One walk shows that its sidebar turns around as well.
            try XCTSkipIf(isPad && !name.contains("test2"), "The iPhone answers for this walk.")
        }
    }

    override func visit(_ screen: String) {
        keep(screen)
        audit(.textClipped, of: screen)
        // The first element is the app with its name, which is the same in every language.
        guard let all = try? app.snapshot().all else { return note("There is nothing to read.", on: screen) }
        for text in Set(all.dropFirst().flatMap { [$0.label, $0.value as? String ?? ""] }).sorted()
        where !isDoubled(text) {
            note("“\(text)” can’t be translated.", on: screen)
        }
        if let back = all.first(where: { $0.identifier == "BackButton" }), back.frame.midX < all[0].frame.midX {
            note("The layout is not turned around.", on: screen)
        }
    }

    /// Whether every word is there twice. A word that is not does not come from the string catalog.
    private func isDoubled(_ text: String) -> Bool {
        // An album has the name that its owner gave it.
        let words = text.replacing("Shared trip", with: "").split { !$0.isLetter }.map(String.init)
        let ours = words.filter { !fromSystem.contains($0) }
        return Dictionary(grouping: ours, by: \.self).values.allSatisfy { $0.count.isMultiple(of: 2) }
    }

    /// The words in dates, sizes and lengths, which iOS has in every language and does not double, and what is left
    /// of a placeholder for a number.
    private let fromSystem: Set<String> = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        return Set(calendar.monthSymbols + calendar.shortMonthSymbols)
            .union(["at", "AM", "PM", "and", "kB", "MB", "seconds", "lld"])
    }()
}
