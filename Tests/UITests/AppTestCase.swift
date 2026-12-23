import XCTest

/// Drives the app in either of its layouts. Its photos are the sample ones in every test, so no library is touched.
///
/// Things are found by their words on screen or, where those are no help, by their identifier. Nothing waits for a
/// fixed time. The first failure stops the test and brings a picture and the tree of everything that was on screen.
@MainActor
class AppTestCase: UITestCase {
    private(set) lazy var app = XCUIApplication()
    /// A class that runs the tests of another one in another look overrides it.
    var look: Look { .standard }
    private var pictured: [String] = []
    /// What the audits found. A walk goes on after a finding, so that one run names them all.
    private var findings: [String] = []
    /// What they said of things that stay as they are.
    private var leftOut: [String] = []

    /// An iPad starts on its side, where the sidebar is in view.
    let isPad = UIDevice.current.userInterfaceIdiom == .pad

    // XCTest calls both on the main actor and does not say so. If one were `async`, a test that stops at its first
    // failure would take the whole run with it.
    nonisolated override func setUp() {
        nonisolated(unsafe) let test = self
        MainActor.assumeIsolated { test.prepare() }
    }

    nonisolated override func tearDown() {
        nonisolated(unsafe) let test = self
        MainActor.assumeIsolated { test.finish() }
    }

    private func prepare() {
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
        continueAfterFailure = false
    }

    private func finish() {
        // There is nothing left to stop.
        continueAfterFailure = true
        if let run = testRun, run.failureCount > 0 {
            // The failure stopped the test, so the screen is still the one it is about.
            keep(XCTAttachment(data: picture, uniformTypeIdentifier: "public.jpeg"), as: "What was on screen")
            keep(XCTAttachment(string: app.debugDescription), as: "Elements")
        }
        if !leftOut.isEmpty {
            keep(XCTAttachment(string: leftOut.joined(separator: "\n")), as: "Left out of the audits")
        }
        if !findings.isEmpty { XCTFail("\(findings.count) findings\n" + findings.joined(separator: "\n")) }
    }

    /// The screen as a JPEG. Everything opens one, and it says which way up the device was held.
    private var picture: Data { XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.8) ?? Data() }

    // MARK: The app

    /// Starts the app anew. The library is in memory, so nothing is left of the start before.
    ///
    /// It keeps no log. XCTest would write several lines into it for every element it looks at and wait until each is
    /// read, which took most of the time of a test.
    func open(_ access: Access = .notAsked, gatesAreOpen: Bool = true, showsWelcome: Bool = false) {
        app.launchEnvironment = [
            "OWN_LIBRARY": access.rawValue, "OS_ACTIVITY_MODE": "disable", "COLORS": look.isDark ? "dark" : "light",
        ]
        if gatesAreOpen {
            app.launchEnvironment["SAMPLE_GATES"] = "strict standard relaxed faces onlyHere utility raw burst copies"
        }
        app.launchArguments =
            ["-hasSeenWelcome", showsWelcome ? "NO" : "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            + look.arguments
        app.start()
    }

    /// Goes to the first screen of a place: by its tab or from Home in the narrow layout, by the sidebar in the wide
    /// one.
    func go(to place: Place, file: StaticString = #filePath, line: UInt = #line) {
        choose(place, file: file, line: line)
        if app.tabBars.firstMatch.exists, place.tab == nil {
            backToStart(of: .home, file, line)
            tap(place.rawValue, file: file, line: line)
        }
        backToStart(of: place, file, line)
    }

    /// Chooses a place and stays on whatever is open there. A place without a tab stays open in the one of Home.
    func choose(_ place: Place, file: StaticString = #filePath, line: UInt = #line) {
        let tabs = app.tabBars.firstMatch
        if tabs.exists {
            tabs.descendants(matching: .any).matching(named(place.tab ?? "Home")).firstMatch.tap()
        } else {
            // The sidebar comes back by itself after a compare, and takes this button away.
            let show = app.buttons.matching(named("Show Sidebar")).firstMatch
            if show.exists, !show.waitForNonExistence(timeout: 3) { show.tap() }
            tap(place.rawValue, across: 0.1, file: file, line: line)
        }
    }

    private func backToStart(of place: Place, _ file: StaticString, _ line: UInt) {
        let bar = app.navigationBars.matching(named(place.title)).firstMatch
        let button = app.navigationBars.buttons.matching(named("BackButton")).firstMatch
        while !bar.exists, button.exists { button.tap() }
        XCTAssertTrue(bar.comesUp(), missing(place.title), file: file, line: line)
    }

    func back(file: StaticString = #filePath, line: UInt = #line) { tap("BackButton", file: file, line: line) }

    /// Turns the device and waits until the app has turned with it.
    func turn(_ orientation: UIDeviceOrientation, file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.orientation = orientation
        XCTAssertTrue(
            app.wait(for: \.isOnItsSide, toEqual: orientation.isLandscape, timeout: 10), "The app did not turn.",
            file: file, line: line)
    }

    // MARK: What is on screen

    /// Finds something by its name, also further down the page.
    /// - Parameter seconds: how long it may take to come up, before the page is searched for it.
    @discardableResult
    func find(
        _ name: String, within seconds: TimeInterval = 3, file: StaticString = #filePath, line: UInt = #line
    ) -> XCUIElement {
        guard let found = search(named(name), seconds, across: 0.7) else {
            XCTFail(missing(name), file: file, line: line)
            return app
        }
        return found
    }

    /// Waits for the card at this place in the month.
    @discardableResult
    func find(card place: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "value BEGINSWITH %@", place + ",")).firstMatch
        XCTAssertTrue(card.comesUp(), "There is no card “\(place)”.", file: file, line: line)
        return card
    }

    /// Presses the first thing of this name that is in reach and not disabled.
    /// - Parameter x: where a finger moves the page, from the leading edge.
    func tap(
        _ name: String, within seconds: TimeInterval = 3, across x: Double = 0.7, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // The words of a photo stand in texts as well, and a tap on one of those does nothing. A row of the sidebar is a
        // text for XCTest, and goes by its identifier.
        let isPressable = NSPredicate(
            format: "isEnabled == true AND (elementType IN %@ OR identifier == %@)",
            [XCUIElement.ElementType.button, .switch].map(\.rawValue), name)
        let wanted = NSCompoundPredicate(andPredicateWithSubpredicates: [named(name), isPressable])
        guard let found = search(wanted, seconds, across: x, toTap: true) else {
            return XCTFail(missing(name), file: file, line: line)
        }
        let frame = found.frame
        if let height = clearHeight(in: frame), !path.contains(frame.midY / app.frame.height) {
            // A bar may be in front of its middle.
            found.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height)).tap()
        } else {
            found.tap()
        }
    }

    func waitUntilGone(
        _ name: String, within seconds: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line
    ) {
        let left = app.descendants(matching: .any).matching(named(name)).firstMatch
        XCTAssertTrue(
            !left.exists || left.waitForNonExistence(timeout: seconds), "“\(name)” is still on screen.", file: file,
            line: line)
    }

    /// Presses a button of the question that is on screen.
    func answer(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.alerts.buttons.matching(named(name)).firstMatch
        XCTAssertTrue(button.comesUp(), missing(name), file: file, line: line)
        button.tap()
    }

    /// Reads the statements of the final review down to their last line. On a large screen all of them are in view.
    func readToTheEnd() {
        find("Final review")
        let button = app.buttons.matching(named("Read on")).firstMatch
        let confirm = app.buttons.matching(named("Confirm")).firstMatch
        let request = app.staticTexts.matching(named("Read the statements to the end first.")).firstMatch
        // With nothing left to read it goes by itself, a moment after the screen came up.
        _ = button.waitForNonExistence(timeout: 1)
        var steps = 0
        // In large text Read on is above the pictures and Confirm below the statements, and a finger does the rest.
        while !confirm.exists || request.exists, steps < 60 {
            // In this order, because the last line can come on screen in between.
            XCTAssertFalse(confirm.exists && confirm.isEnabled && request.exists, "Confirm does not wait.")
            let isInReach = button.exists && isClearOfBars(button) && button.isInReach(on: app)
            if isInReach { button.tap() } else { scroll(1, across: 0.7) }
            steps += 1
        }
        XCTAssertLessThan(steps, 60, "The statements have no end.")
        // Confirm takes no tap in its first moment.
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// Everything of this name: a button, a text, or a row whose name goes on with what else is on it.
    func named(_ name: String) -> NSPredicate {
        let names = look.isDoubled ? [name, "\(name) \(name)"] : [name]
        return NSCompoundPredicate(
            orPredicateWithSubpredicates: names.map {
                NSPredicate(format: "identifier == %@ OR label == %@ OR label BEGINSWITH %@", $0, $0, $0 + ",")
            })
    }

    private func search(
        _ name: NSPredicate, _ seconds: TimeInterval, across x: Double, toTap: Bool = false
    ) -> XCUIElement? {
        let all = app.descendants(matching: .any).matching(name)
        let first = all.firstMatch
        func found(atEnd isEnd: Bool = false) -> XCUIElement? {
            func isRight(_ element: XCUIElement) -> Bool {
                !toTap || (isEnd || isClearOfBars(element)) && element.isInReach(on: app)
            }
            guard first.exists else { return nil }
            return isRight(first) ? first : all.allElementsBoundByIndex.dropFirst().first(where: isRight)
        }
        // Something that is there but out of reach does not come nearer by waiting.
        if first.comesUp(within: seconds), let found = found() { return found }
        // Down to the end of the page and then up to its start, or first up to what is out of reach above.
        let isAbove = first.exists && first.frame.midY < app.frame.midY
        for way in isAbove ? [-1.0, 1.0] : [1.0, -1.0] {
            var before = content
            for _ in 0..<40 {
                scroll(way, across: x)
                if let found = found() { return found }
                let now = content
                if now == before {
                    // The page goes no further, so nothing on it is behind a bar.
                    if let found = found(atEnd: true) { return found }
                    break
                }
                before = now
            }
        }
        return nil
    }

    /// Whether a finger can reach it past the bars. XCTest calls hittable also what has moved behind one, and there the
    /// bar gets the tap.
    private func isClearOfBars(_ element: XCUIElement) -> Bool {
        clearHeight(in: element.frame) != nil || !isOnPage(element)
    }

    /// Where in a frame no bar can be, as a part of its height: in the middle of what lies where the finger moves the
    /// page. No screen has a bar there. nil when too little of the frame does.
    private func clearHeight(in frame: CGRect) -> Double? {
        let screen = app.frame.height
        let top = max(frame.minY, path.lowerBound * screen), bottom = min(frame.maxY, path.upperBound * screen)
        guard bottom - top >= min(20, frame.height) else { return nil }
        return ((top + bottom) / 2 - frame.minY) / frame.height
    }

    /// Whether it moves with the page, which nothing in a bar does.
    private func isOnPage(_ element: XCUIElement) -> Bool {
        guard let thing = try? element.snapshot(), let screen = try? app.snapshot() else { return true }
        return screen.all.contains { page in
            [.scrollView, .collectionView, .table].contains(page.elementType)
                && page.all.contains { $0.label == thing.label && $0.identifier == thing.identifier }
        }
    }

    /// Where the finger moves the page, as parts of the height. It starts at about the middle, because in large text
    /// the actions at the foot take up much of the screen.
    private let path = 0.15...0.55

    /// Moves the page by less than a screen. The finger rests before it leaves, so the page stops with it.
    private func scroll(_ way: Double, across x: Double) {
        let ends = [path.upperBound, path.lowerBound].map {
            app.coordinate(withNormalizedOffset: CGVector(dx: look.isMirrored ? 1 - x : x, dy: $0))
        }
        (way > 0 ? ends[0] : ends[1]).press(
            forDuration: 0.05, thenDragTo: way > 0 ? ends[1] : ends[0], withVelocity: .default,
            thenHoldForDuration: 0.1)
    }

    private var content: NSDictionary? { try? app.snapshot().dictionaryRepresentation as NSDictionary }

    /// The names of everything on screen, so that a failure says in the log what there was instead.
    private func missing(_ name: String) -> String {
        let names = (try? app.snapshot())?.all.map(\.label).filter { !$0.isEmpty } ?? []
        return "“\(name)” can’t be found or pressed. There is: \(names.formatted(.list(type: .and, width: .narrow)))"
    }

    // MARK: What is kept and noted

    /// Keeps a picture of the screen for a person to look at. The names sort in the order of use.
    func keep(_ screen: String) {
        if pictured.last != screen { pictured.append(screen) }
        keep(
            XCTAttachment(data: picture, uniformTypeIdentifier: "public.jpeg"),
            as: String(format: "%02d %@", pictured.count, screen))
    }

    private func keep(_ attachment: XCTAttachment, as name: String) {
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Whether the ground of the screen is dark. Its corner shows nothing else.
    var isOnDark: Bool {
        let corner = CGRect(x: 4, y: 4, width: 1, height: 1)
        var gray: UInt8 = .max
        let pixel = CGContext(
            data: &gray, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue)
        guard let picture = XCUIScreen.main.screenshot().image.cgImage?.cropping(to: corner) else { return false }
        pixel?.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return gray < 128
    }

    /// Notes what an accessibility audit has to say about this screen.
    func audit(_ types: XCUIAccessibilityAuditType, of screen: String) {
        // The line about the last tap goes by itself, and an audit takes longer than it stays.
        waitUntilGone("message", within: 30)
        lazy var bars = (try? app.snapshot())?.all.filter { [.navigationBar, .tabBar].contains($0.elementType) } ?? []
        do {
            try app.performAccessibilityAudit(for: types) { issue in
                if self.isLeftOut(issue, bars: { bars.map(\.frame) }) {
                    self.leftOut.append("\(screen): \(issue.detailedDescription)")
                } else {
                    let element = issue.element.map { "“\($0.label)” at \($0.frame.integral)" } ?? "the screen"
                    self.note("\(issue.compactDescription) for \(element). \(issue.detailedDescription)", on: screen)
                }
                return true
            }
        } catch {
            note("The audit did not run: \(error)", on: screen)
        }
    }

    /// What an audit may say without failing the test. It stays in the result, for a person to read.
    ///
    /// An audit of the words sends the app all twelve text sizes within two seconds. Where the app needs longer to draw
    /// them, as on the few processors of CI, the audit finds words of one size in the room of another. The same list
    /// passes when less is on screen. So `LargestTextTests` measures the words itself, on a screen that stands still.
    private func isLeftOut(_ issue: XCUIAccessibilityAuditIssue, bars: () -> [CGRect]) -> Bool {
        switch issue.auditType {
        case .contrast:
            // The colors are those of iOS itself. In light it draws small gray words at about 3.4 to 1 and the words on
            // its bordered buttons at about 2.9 to 1, and an audit asks for 4.5 to 1. An audit also names black words on
            // white, and not the same ones in each run.
            return true
        case .elementDetection:
            // The words in a photo, and those beside the card of a month, which the card says itself.
            return true
        case .dynamicType:
            // iOS keeps the words in its bars small, and shows them large while a finger rests on them.
            let isInBar = issue.element.map { element in bars().contains { $0.contains(element.frame) } } ?? false
            return isInBar || issue.compactDescription.contains("partially")
        case .textClipped:
            return true
        default:
            return false
        }
    }

    func note(_ finding: String, on screen: String) { findings.append("\(screen): \(finding)") }
}

/// How the app is shown in a run.
struct Look {
    var arguments: [String] = []
    var isDark = false
    /// iOS shows every word that comes from the string catalog twice.
    var isDoubled = false
    /// From right to left.
    var isMirrored = false

    static let standard = Look()
    static let dark = Look(isDark: true)
    static let largestText = Look(
        arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    static let doubledAndMirrored = Look(
        arguments: [
            "-NSDoubleLocalizedStrings", "YES", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection",
            "YES",
        ],
        isDoubled: true, isMirrored: true)
}

/// What the app may see of the user’s own library, as its environment names it. Without any, it shows the sample tour.
enum Access: String {
    case notAsked, declined, restricted, limited, full
}

/// A place in the app. The raw value is the identifier of the ways into it.
enum Place: String {
    case home, similar, months, videos, screenRecordings, screenshots, livePhotos, utility, copies, queue, settings

    var title: String {
        switch self {
        case .home: "Home"
        case .similar: "Similar photos"
        case .months: "Months"
        case .videos: "Videos"
        case .screenRecordings: "Screen recordings"
        case .screenshots: "Screenshots"
        case .livePhotos: "Live Photos"
        case .utility: "Utility images"
        case .copies: "Smaller copies"
        case .queue: "Delete queue"
        case .settings: "Settings"
        }
    }

    /// The name on its tab. The narrow layout has four.
    var tab: String? {
        switch self {
        case .home, .months: title
        case .similar: "Similar"
        case .queue: "Queue"
        default: nil
        }
    }
}

extension XCUIElement {
    var isOnItsSide: Bool { frame.width > frame.height }

    /// Whether it is there or comes up in time. A wait lets a second pass before its first look, so it comes second.
    func comesUp(within seconds: TimeInterval = 10) -> Bool { exists || waitForExistence(timeout: seconds) }
}

extension XCUIElementSnapshot {
    /// This element and everything in it.
    var all: [any XCUIElementSnapshot] { all(but: []) }

    /// The same without elements of these kinds and what is in them.
    func all(but kinds: [XCUIElement.ElementType]) -> [any XCUIElementSnapshot] {
        kinds.contains(elementType) ? [] : [self] + children.flatMap { $0.all(but: kinds) }
    }
}
