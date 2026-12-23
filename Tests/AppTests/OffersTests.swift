import Foundation
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// What a sheet finds out about its items before a copy is made. The app looks into the file of each, and a look can't
/// be called off.
@Suite(.timeLimit(.minutes(5))) struct OffersTests {
    private let offers = Offers()
    private let sheet = UUID()
    private let listRow = UUID()

    /// Until nothing more would come of the questions so far.
    private func settle(_ desk: CopyDesk, _ item: ItemID) async throws {
        try await desk.until { offers[item] != nil }
        try await Task.sleep(for: .milliseconds(30))
    }

    @Test func itLooksAtOneItemAtATime() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        desk.files.hold(.look)
        // As the rows of the picker do it.
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        offers.ask(about: [desk.row("b")], for: listRow, in: desk.session)
        try await desk.until { !desk.files.items(.look).isEmpty }
        try await Task.sleep(for: .milliseconds(30))
        #expect(desk.files.items(.look) == ["a"])
        desk.files.letGo(.look)
        try await settle(desk, "b")
        #expect(desk.files.items(.look) == ["a", "b"])
    }

    @Test func itPassesOverWhatHasLeftTheScreen() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"), .video("c"))
        desk.files.hold(.look)
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        offers.ask(about: [desk.row("b")], for: listRow, in: desk.session)
        offers.ask(about: [desk.row("c")], for: sheet, in: desk.session)
        offers.passOver(listRow)
        desk.files.letGo(.look)
        try await settle(desk, "c")
        #expect(desk.files.items(.look) == ["a", "c"])
    }

    /// The next screen of a sheet asks before the rows of the last one are gone.
    @Test func aRowThatLeavesTakesNoQuestionOfAnotherWithIt() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        desk.files.hold(.look)
        offers.ask(about: [desk.row("a"), desk.row("b")], for: listRow, in: desk.session)
        offers.ask(about: [desk.row("b")], for: sheet, in: desk.session)
        offers.passOver(listRow)
        desk.files.letGo(.look)
        try await settle(desk, "b")
        #expect(!offers.isOpen(desk.row("b"), in: desk.session))
    }

    @Test func oneLookAnswersEveryoneWhoHasAsked() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b"))
        desk.files.hold(.look)
        offers.ask(about: [desk.row("a"), desk.row("b")], for: listRow, in: desk.session)
        offers.ask(about: [desk.row("b")], for: sheet, in: desk.session)
        desk.files.letGo(.look)
        try await settle(desk, "b")
        #expect(desk.files.items(.look) == ["a", "b"])
    }

    /// A tap that comes right after was meant for another row.
    @Test func aReasonThatComesInHasMovedTheRowsBelow() async throws {
        let desk = try await CopyDesk(.video("a"), .video("b", isLarge: false))
        desk.library.setOnDevice(false, "b")
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        try await settle(desk, "a")
        #expect(offers.lastMove == nil)
        offers.ask(about: [desk.row("b")], for: sheet, in: desk.session)
        try await settle(desk, "b")
        #expect(offers.lastMove != nil)
    }

    // MARK: Asking again

    @Test func anItemIsLookedAtAgainOnlyOnceItHasChanged() async throws {
        let desk = try await CopyDesk(.video("a"))
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        try await settle(desk, "a")
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        try await settle(desk, "a")
        #expect(desk.files.items(.look) == ["a"])

        desk.library.edit("a")
        try await desk.until { desk.row("a").state.isEdited }
        #expect(offers.isOpen(desk.row("a"), in: desk.session))
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        try await desk.until { !offers.isOpen(desk.row("a"), in: desk.session) }
        #expect(try offers["a"]?.get().needsOverride == true)
    }

    /// The user was told to open it in Photos. Once they have, nothing about the item says so.
    @Test func aVideoThatWasNotOnThisDeviceIsLookedAtOnceMore() async throws {
        let desk = try await CopyDesk(.video("a", isLarge: false), .video("b"))
        let rows = [desk.row("a"), desk.row("b")]
        desk.library.setOnDevice(false, "a")
        offers.ask(about: rows, for: sheet, in: desk.session)
        try await settle(desk, "b")
        #expect(offers.reason(for: rows[0], in: desk.session) != nil)

        desk.library.setOnDevice(true, "a")
        offers.askAgain(about: rows, for: sheet, in: desk.session)
        #expect(offers.isOpen(rows[0], in: desk.session))
        try await desk.until { !offers.isOpen(rows[0], in: desk.session) }
        #expect(offers.reason(for: rows[0], in: desk.session) == nil)
        #expect(desk.files.items(.look) == ["a", "b", "a"])
    }

    /// As when an item is back before the app hears that it was gone.
    @Test func aRefusalHoldsForThatMomentOnly() async throws {
        let desk = try await CopyDesk(.video("a"))
        desk.library.holdNotices()
        desk.library.remove(["a"])
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        try await settle(desk, "a")
        #expect(offers.reason(for: desk.row("a"), in: desk.session) == CopyRefusal.unavailable.line)

        desk.library.add(.video("a"))
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        try await desk.until { offers.reason(for: desk.row("a"), in: desk.session) == nil }
    }

    // MARK: Locks

    @Test func theJobThatTheSheetHasStartedAsksForNoOtherLook() async throws {
        let desk = try await CopyDesk(.video("a"))
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        try await settle(desk, "a")
        try await desk.startCopy(of: "a")
        #expect(!offers.isOpen(desk.row("a"), in: desk.session))
    }

    @Test func aLockedItemSaysWhichLockItIs() async throws {
        let desk = try await CopyDesk(.video("a"))
        try await desk.startCopy(of: "a")
        offers.ask(about: [desk.row("a")], for: sheet, in: desk.session)
        try await settle(desk, "a")
        #expect(offers.reason(for: desk.row("a"), in: desk.session) == Lock.copyJob.line)
    }
}
