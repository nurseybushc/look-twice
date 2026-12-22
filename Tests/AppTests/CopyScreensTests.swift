import LookTwiceFake
import SwiftUI
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// The sheet that makes smaller copies, drawn: what a key does there, what a tap reaches, and what the app looks at.
@Suite(.enabled { await CopyWindow.isPossible }, .timeLimit(.minutes(5))) struct CopyScreensTests {
    private static let enter = "\r"

    // MARK: Before a copy is made

    /// An item without an answer would be left out without a word.
    @Test func makeWaitsUntilEveryChosenItemWasLookedAt() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        desk.files.hold(.look, after: 1)
        let window = try await CopyWindow(MakeCopySheet(items: ["a", "b"]), on: desk)
        defer { window.close() }
        try await desk.until { desk.files.items(.look) == ["a", "b"] }
        try await window.untilDrawn()
        #expect(!window.takes(Self.enter))
        desk.files.letGo(.look)
        try await window.press(Self.enter)
        #expect(desk.runner.items == ["a", "b"])
    }

    @Test func aSecondTapOnMakeStartsNothing() async throws {
        let desk = try await CopyDesk(.video("a"))
        let offers = Offers()
        // A sheet that takes its time to go.
        let window = try await CopyWindow(
            NavigationStack { CopyChoices(items: ["a"], offers: offers) {} }, on: desk)
        defer { window.close() }
        try await window.press(Self.enter)
        try await desk.until { !window.takes(Self.enter) }
        try await window.untilDrawn()
        #expect(!window.takes(Self.enter))
    }

    @Test func theSheetLooksAgainWhenTheUserComesBack() async throws {
        let desk = try await CopyDesk(.video("a", isLarge: false))
        desk.library.setOnDevice(false, "a")
        let app = Phase()
        let window = try await CopyWindow(Sheet(app: app), on: desk)
        defer { window.close() }
        try await desk.until { desk.files.items(.look) == ["a"] }

        // The user opens the video in Photos.
        app.phase = .background
        desk.library.setOnDevice(true, "a")
        try await window.untilDrawn()
        #expect(desk.files.items(.look) == ["a"])
        app.phase = .active
        try await window.press(Self.enter)
        #expect(desk.runner.items == ["a"])
    }

    @Observable final class Phase { var phase = ScenePhase.active }

    private struct Sheet: View {
        let app: Phase
        var body: some View { MakeCopySheet(items: ["a"]).environment(\.scenePhase, app.phase) }
    }

    @Test func thePickerLooksOnlyAtWhatIsOnScreen() async throws {
        let desk = try await CopyDesk((0..<500).map { .video(ItemID("\($0)")) })
        let window = try await CopyWindow(MakeCopySheet(), on: desk)
        defer { window.close() }
        try await desk.until { !desk.files.items(.look).isEmpty }
        for _ in 0..<10 { try await window.untilDrawn() }
        #expect(desk.files.items(.look).count < 50)
    }

    // MARK: Under the finger

    /// The second half of a double tap on Continue would else start the copies of the next screen.
    @Test func aSheetThatHasJustComeUpTakesNoTap() async throws {
        let desk = try await CopyDesk(.video("a"))
        let start = ContinuousClock.now
        let window = try await CopyWindow(MakeCopySheet(items: ["a"]), on: desk)
        defer { window.close() }
        try await desk.until { window.reachesRow }
        #expect(ContinuousClock.now - start >= Taps.pause)
    }

    // MARK: The idle timer

    /// Also while the user looks at the sample photos. On a Mac that is hot the copy would be paused.
    @Test(.enabled { await !PauseLine.isPaused })
    func theScreenStaysOnWhileACopyOfTheUsersOwnIsWritten() async throws {
        let desk = try await CopyDesk(.video("a"))
        let window = try await CopyWindow(LaunchView(), on: desk)
        defer { window.close() }
        func isOn() -> Bool { UIApplication.shared.isIdleTimerDisabled }
        try await window.untilDrawn()
        #expect(!isOn())
        try await desk.startCopy(of: "a")
        try await desk.until { isOn() }
        await desk.model.tour(true)
        for _ in 0..<5 { try await window.untilDrawn() }
        #expect(isOn())

        desk.runner.cancel()
        try await desk.until { !isOn() }
    }
}

/// A screen in a window of its own.
private final class CopyWindow {
    /// Tests that run from a command line have no application around them, and no window to draw in.
    static let isPossible = UIApplication.shared.isKind(of: UIApplication.self)

    private let window: UIWindow
    private let desk: CopyDesk

    init(_ view: some View, on desk: CopyDesk) async throws {
        func scene() -> UIWindowScene? {
            UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        }
        // The application can still be on its way up.
        try await desk.until { scene() != nil }
        self.desk = desk
        window = UIWindow(windowScene: scene()!)
        window.traitOverrides.horizontalSizeClass = .compact
        window.rootViewController = UIHostingController(
            rootView: view.environment(desk.model).environment(desk.navigator).environment(desk.session))
        window.isHidden = false
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }

    /// Until what has changed is drawn. Keys follow by a frame.
    func untilDrawn() async throws { for _ in 0..<3 { try await Task.sleep(for: .milliseconds(20)) } }

    /// Whether a tap on the first row of the list gets there.
    var reachesRow: Bool {
        func list(in view: UIView) -> UICollectionView? {
            view as? UICollectionView ?? view.subviews.lazy.compactMap(list).first
        }
        guard let row = list(in: window)?.cellForItem(at: [0, 0]) else { return false }
        let middle = row.convert(CGPoint(x: row.bounds.midX, y: row.bounds.midY), to: window)
        return window.hitTest(middle, with: nil)?.isDescendant(of: row) == true
    }

    // MARK: Keys

    /// Waits until something on the screen has this key.
    func press(_ key: String, _ modifiers: UIKeyModifierFlags = []) async throws {
        try await untilDrawn()
        try await desk.until { takes(key, modifiers) }
        guard let (command, controller) = command(key, modifiers), let action = command.action else { return }
        _ = (controller.target(forAction: action, withSender: command) as? NSObject)?.perform(action, with: command)
    }

    func takes(_ key: String, _ modifiers: UIKeyModifierFlags = []) -> Bool { command(key, modifiers) != nil }

    private func command(_ key: String, _ modifiers: UIKeyModifierFlags) -> (UIKeyCommand, UIViewController)? {
        func commands(of controller: UIViewController) -> [(UIKeyCommand, UIViewController)] {
            (controller.keyCommands ?? []).map { ($0, controller) } + controller.children.flatMap(commands)
        }
        return window.rootViewController.map(commands)?.first { $0.0.input == key && $0.0.modifierFlags == modifiers }
    }
}
