import LookTwiceFake
import SwiftUI
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// The screens of the smaller copies, drawn: what a key does there, what a tap reaches, and what the app looks at.
@Suite(.timeLimit(.minutes(5))) struct CopyScreensTests {
    private static let delete = UIKeyCommand.inputDelete
    private static let enter = "\r"

    // MARK: Before a copy is made

    /// An item without an answer would be left out without a word.
    @Test func makeWaitsUntilEveryChosenItemWasLookedAt() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        desk.files.hold(.look, after: 1)
        let window = try await OnScreen(MakeCopySheet(items: ["a", "b"]), in: desk.model)
        defer { window.close() }
        try await until { desk.files.items(.look) == ["a", "b"] }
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
        let window = try await OnScreen(
            NavigationStack { CopyChoices(items: ["a"], offers: offers) {} }, in: desk.model)
        defer { window.close() }
        try await window.press(Self.enter)
        try await until { !window.takes(Self.enter) }
        try await window.untilDrawn()
        #expect(!window.takes(Self.enter))
    }

    @Test func theSheetLooksAgainWhenTheUserComesBack() async throws {
        let desk = try await CopyDesk(.video("a", isLarge: false))
        desk.library.setOnDevice(false, "a")
        let app = Phase()
        let window = try await OnScreen(Sheet(app: app), in: desk.model)
        defer { window.close() }
        try await until { desk.files.items(.look) == ["a"] }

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
        let window = try await OnScreen(MakeCopySheet(items: []), in: desk.model)
        defer { window.close() }
        try await until { !desk.files.items(.look).isEmpty }
        for _ in 0..<10 { try await window.untilDrawn() }
        #expect(desk.files.items(.look).count < 50)
    }

    /// A screen is drawn anew when a phone is turned or a window gets wider, and a sheet of its own would go with it.
    @Test func noScreenHoldsTheSheetItself() async throws {
        let desk = try await CopyDesk(.video("a"))
        let screens: [(AnyView, items: [ItemID])] = [
            (AnyView(ItemScreen(item: "a", source: .videos)), ["a"]), (AnyView(CopiesScreen()), []),
        ]
        for (screen, items) in screens {
            let window = try await OnScreen(NavigationStack { screen }, in: desk.model)
            defer { window.close() }
            try await window.press("n", .command)
            try await until { desk.navigator.asking?.items == items }
            // The items may not be in the library that is on screen next.
            desk.navigator.startOver()
            #expect(desk.navigator.asking == nil)
        }
    }

    /// The app would take the original and the copy of its copy for strangers.
    @Test func aCopyIsOfferedASmallerOneOnlyWithoutItsOriginal() async throws {
        let desk = try await CopyDesk(.video("a"))
        let copy = try await desk.copy("a")
        let window = try await OnScreen(NavigationStack { ItemScreen(item: copy, source: .videos) }, in: desk.model)
        defer { window.close() }
        try await until { window.takes(Self.delete) }
        #expect(!window.takes("n", .command))
        desk.library.remove(["a"])
        try await until { window.takes("n", .command) }
    }

    // MARK: Under the finger

    /// The second half of a double tap on Continue would else start the copies of the next screen.
    @Test func aSheetThatHasJustComeUpTakesNoTap() async throws {
        let desk = try await CopyDesk(.video("a"))
        let start = ContinuousClock.now
        let window = try await OnScreen(MakeCopySheet(items: ["a"]), in: desk.model)
        defer { window.close() }
        try await until { window.reachesList }
        #expect(ContinuousClock.now - start >= Taps.pause)
        #expect(!desk.navigator.isInFront(nil), "The screen below takes no keys meanwhile.")
    }

    /// What is gone from the library leaves the picker.
    @Test func anItemToPickThatHasJustMovedTakesNoTap() async throws {
        var items = (0..<30).map { ItemID("\($0)") }
        let desk = try await CopyDesk(items.map { .video($0) })
        let window = try await OnScreen(MakeCopySheet(items: []), in: desk.model)
        defer { window.close() }
        try await window.untilSettled { if let last = items.popLast() { desk.library.remove([last]) } }
    }

    /// The end of a job puts the next one in its place, with its Cancel under the finger.
    @Test func aRowThatHasJustMovedTakesNoTap() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        try await desk.startCopy(of: "a")
        desk.navigator.go(to: .copies)
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await window.untilSettled {
            if desk.runner.holds("b") { desk.runner.takeOut("b") } else { desk.ask(for: "b") }
        }
    }

    /// The reason why a copy could not be checked makes its row higher. Without its original it has no Check again.
    @Test(arguments: [true, false]) func aRowThatHasJustGrownOrShrunkTakesNoTap(hasOriginal: Bool) async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"), .video("c"))
        var copies: [CopyListEntry] = []
        for item: ItemID in ["a", "b", "c"] {
            copies.append(try await desk.uncheckedCopy(of: item))
            desk.library.setOnDevice(false, item)
        }
        desk.navigator.go(to: .copies)
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await window.untilSettled {
            guard desk.runner.checking.isEmpty, let next = copies.popLast() else { return }
            if hasOriginal {
                desk.runner.checkAgain(next, in: desk.session)
            } else {
                desk.library.remove(Set(next.originals))
            }
        }
    }

    // MARK: The list of copies

    @Test func theCopyUnderWayIsCancelledWithAKey() async throws {
        let desk = try await CopyDesk(.video("a"))
        try await desk.startCopy(of: "a")
        desk.navigator.go(to: .copies)
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await window.press(".", .command)
        try await until { desk.session.locks(on: desk.row("a")).isEmpty }
    }

    @Test func checkAgainGoesOnWhileTheUserIsElsewhere() async throws {
        let desk = try await CopyDesk(.video("a"))
        try await desk.uncheckedCopy(of: "a")
        desk.files.hold(.check)
        desk.navigator.go(to: .copies)
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await window.press("r", .command)
        try await until { !desk.files.items(.check).isEmpty }

        desk.navigator.go(to: .home)
        try await until { !window.takes("n", .command) }
        desk.navigator.go(to: .copies)
        try await until { window.takes("n", .command) }
        #expect(!window.takes("r", .command))
        desk.files.letGo(.check)
        try await until { desk.session.overview.copies.contains(where: \.isReplacement) }
        try await until { desk.runner.checking.isEmpty }
        #expect(desk.session.message?.text == "A smaller copy is ready to compare with its original.")
    }

    /// The list is a moment behind. A key that is held down would else have the copy checked once more.
    @Test func aCheckThatIsOverIsNotOfferedAgain() async throws {
        let desk = try await CopyDesk(.video("a"))
        try await desk.uncheckedCopy(of: "a")
        desk.files.hold(.check)
        desk.navigator.go(to: .copies)
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await window.press("r", .command)
        try await until { !desk.files.items(.check).isEmpty }

        // The list has some rest after each change, so right after one it stays behind for longer.
        desk.library.add(.video("b"))
        try await until { desk.session.overview.lists[.videos]?.items.contains("b") == true }
        desk.files.letGo(.check)
        try await until {
            try #require(!window.takes("r", .command))
            return desk.session.overview.copies.contains(where: \.isReplacement)
        }
    }

    /// The user can be on another screen by then, and would take “its original” for that of what they see there.
    @Test func aCheckThatCouldNotBeMadeSaysWhatOf() async throws {
        let desk = try await CopyDesk(.video("a"))
        try await desk.uncheckedCopy(of: "a")
        desk.library.setOnDevice(false, "a")
        desk.navigator.go(to: .copies)
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await window.press("r", .command)
        try await until { desk.session.message != nil }
        #expect(
            desk.session.message?.text == "A smaller copy could not be checked. "
                + String(localized: CheckAgainRefusal.notOnDevice.line))
        // It can be checked once more.
        try await until { window.takes("r", .command) }
    }

    // MARK: A pair

    /// What is said at the foot of the screen would lie over Play.
    @Test func whatWasSaidLastGoesWhenAPairComesUp() async throws {
        let desk = try await CopyDesk(.video("a"))
        let copy = try await desk.copy("a")
        desk.session.say("A smaller copy is ready to compare with its original.")
        desk.navigator.go(to: .copies, [.copyCompare(copy)])
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await until { window.takes("k", .command) }
        #expect(desk.session.message == nil)
    }

    /// A copy that something has touched is read again. Then Queue the original comes back by itself.
    @Test func aPairThatHasJustComeBackTakesNoTap() async throws {
        let desk = try await CopyDesk(.video("a"))
        let copy = try await desk.copy("a")
        desk.navigator.go(to: .copies, [.copyCompare(copy)])
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await window.untilSettled {
            desk.files.hold(.check)
            desk.library.touch(copy)
            try? await until { !window.takes(Self.delete, .command) }
            desk.files.letGo(.check)
            try? await until { window.takes(Self.delete, .command) }
        }
    }

    @Test func theKeysMeanThePairOnScreen() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        let copies = [try await desk.copy("a"), try await desk.copy("b")]
        desk.navigator.go(to: .copies, [.copyCompare(copies[0])])
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await until { window.takes(Self.delete, .command) }
        desk.navigator.go(to: .copies, [.copyCompare(copies[1])])
        for _ in 0..<5 { try await window.untilDrawn() }
        try await window.press(Self.delete, .command)
        try await until { !desk.session.queue.decisions.isEmpty }
        #expect(Set(desk.session.queue.decisions.keys) == ["b"])

        // What is left of the last tap does nothing.
        try await Task.sleep(for: Taps.pause)
        try await window.press(Self.enter, .command)
        #expect(desk.navigator.place == .queue)
    }

    /// A film or a full picture of the last pair would stand under the name of the next one. The zoom would stay too,
    /// and a key shows that.
    @Test func nothingOfOnePairIsLeftOnTheNext() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        let copies = [try await desk.copy("a"), try await desk.copy("b")]
        desk.navigator.go(to: .copies, [.copyCompare(copies[0])])
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        try await window.press("+", .command)
        try await until { window.takes("-", .command) }
        desk.navigator.go(to: .copies, [.copyCompare(copies[1])])
        try await until { window.takes("+", .command) && !window.takes("-", .command) }
    }

    /// Play and what there is to know about it stand below the pictures. A screen recording is the narrowest video.
    @Test(arguments: OnScreen.phones, [CGSize(width: 1320, height: 2868), CGSize(width: 3840, height: 2160)])
    func aPairIsWhollyInViewOnThisPhone(_ phone: CGSize, pixels: CGSize) async throws {
        var video = LibraryItem.video("a")
        (video.pixelWidth, video.pixelHeight) = (Int(pixels.width), Int(pixels.height))
        let desk = try await CopyDesk(video)
        desk.navigator.go(to: .copies, [.copyCompare(try await desk.copy("a"))])
        let screen = try await OnScreen(in: desk.model)
        defer { screen.close() }
        try await until { screen.takes("k", .command) }
        try await screen.resize(to: phone)
        #expect(try screen.overflow() <= 0)
    }

    /// The words alone fill the screen then, and nobody should queue an original that is out of view. The largest text
    /// needs the whole width, so the copy is further down.
    @Test(arguments: OnScreen.phones, [UIContentSizeCategory.accessibilityLarge, .accessibilityExtraExtraExtraLarge])
    func aPairIsInViewInLargeTextOnThisPhone(_ phone: CGSize, _ text: UIContentSizeCategory) async throws {
        // As narrow as a video gets.
        var video = LibraryItem.video("a")
        (video.pixelWidth, video.pixelHeight) = (1320, 2868)
        let desk = try await CopyDesk(video)
        let copy = try await desk.copy("a")
        desk.pictures.paints = ["a": .magenta, copy: .green]
        desk.navigator.go(to: .copies, [.copyCompare(copy)])
        let screen = try await OnScreen(in: desk.model)
        defer { screen.close() }
        try await screen.resize(to: phone)
        screen.window.traitOverrides.preferredContentSizeCategory = text
        let wanted: [Paint] = text == .accessibilityLarge ? [.magenta, .green] : [.magenta]
        // Nearly 140 points high. There is a spot every four points.
        let least = 130 * 130 * 1320 / 2868 / 16
        try await screen.until("Pictures of that size") {
            let spots = screen.spots()
            return wanted.allSatisfy { paint in spots.count { $0 == paint } >= least }
        }
    }

    /// One above the other, the copy would be out of view. Under a bar with large buttons both would.
    @Test(arguments: [UIContentSizeCategory.large, .accessibilityLarge, .accessibilityExtraExtraExtraLarge])
    func bothPicturesAreInViewOnAPhoneOnItsSide(_ text: UIContentSizeCategory) async throws {
        let desk = try await CopyDesk(.video("a"))
        let copy = try await desk.copy("a")
        desk.pictures.paints = ["a": .magenta, copy: .green]
        desk.navigator.go(to: .copies, [.copyCompare(copy)])
        let screen = try await OnScreen(in: desk.model)
        defer { screen.close() }
        try await screen.resize(to: OnScreen.phoneOnItsSide)
        screen.window.traitOverrides.preferredContentSizeCategory = text
        // Half of each. They are 140 points high there, and there is a spot every four points.
        let half = 140 * 140 * 1920 / 1080 / 16 / 2
        try await screen.until("Both pictures") {
            let spots = screen.spots()
            return [Paint.magenta, .green].allSatisfy { paint in spots.count { $0 == paint } >= half }
        }
        // Wherever its button is.
        try await screen.press(Self.delete, .command)
        try await until { desk.session.isQueued("a") }
    }

    /// iOS repeats a key that is held down.
    @Test func oneLongPressOnKeepBothDoesNotAlsoLeave() async throws {
        let desk = try await CopyDesk(.video("a"))
        let copy = try await desk.copy("a")
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }
        // Two presses that a busy machine has put far apart are not one long press, so this tries again then.
        var isOne = false
        while !isOne {
            await desk.session.queueOriginal(of: copy)
            desk.navigator.go(to: .copies, [.copyCompare(copy)])
            try await window.press("k", .command)
            let first = ContinuousClock.now
            try await until { desk.session.queue.decisions.isEmpty }
            try await window.press("k", .command)
            try await window.untilDrawn()
            isOne = ContinuousClock.now - first < Taps.pause * 2
        }
        #expect(desk.navigator.path == [.copyCompare(copy)])

        try await Task.sleep(for: Taps.pause * 2)
        try await window.press("k", .command)
        try await until { desk.navigator.path.isEmpty }
    }

    @Test func measureReadsTheOriginalOnceAndSaysWhyItKeepsItsEstimate() async throws {
        let desk = try await CopyDesk(.video("a", bytes: nil))
        let copy = try await desk.copy("a")
        // The job has read it once, for itself.
        let reads = desk.files.items(.measure).count
        desk.navigator.go(to: .copies, [.copyCompare(copy)])
        let window = try await OnScreen(in: desk.model)
        defer { window.close() }

        desk.files.hold(.measure, after: reads)
        try await window.press("s")
        // It has given way to what says that a file is read.
        try await until { !window.takes("s") && desk.files.items(.measure).count == reads + 1 }
        desk.library.setOnDevice(false, "a")
        desk.files.letGo(.measure)
        try await until { desk.session.message != nil }
        #expect(desk.session.message?.text == "1 item was not on this device and keeps its estimate.")
    }

    // MARK: The idle timer

    /// Also while the user looks at the sample photos. On a Mac that is hot the copy would be paused.
    @Test(.enabled { await DevicePower.now.pause == nil })
    func theScreenStaysOnWhileACopyOfTheUsersOwnIsWritten() async throws {
        let desk = try await CopyDesk(.video("a"))
        let window = try await OnScreen(LaunchView(), in: desk.model)
        defer { window.close() }
        func isOn() -> Bool { UIApplication.shared.isIdleTimerDisabled }
        try await window.untilDrawn()
        #expect(!isOn())
        try await desk.startCopy(of: "a")
        try await until { isOn() }
        await desk.model.tour(true)
        for _ in 0..<5 { try await window.untilDrawn() }
        #expect(isOn())

        desk.runner.cancel()
        try await until { !isOn() }
    }
}
