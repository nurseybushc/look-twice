import Foundation
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// The items that can be picked for a smaller copy.
@Suite(.timeLimit(.minutes(5))) struct PickListTests {
    /// The size of a video tells where it stands in the list.
    private func desk() async throws -> CopyDesk {
        try await CopyDesk(.video("a", bytes: 3000), .video("b", bytes: 2000), .video("c", bytes: 1000))
    }

    private func take(_ list: inout PickList, _ desk: CopyDesk) throws {
        list.take(try #require(PickList.Source(desk.session)), in: desk.session)
    }

    /// Neither the original nor the copy.
    @Test func aPairIsNotListed() async throws {
        let desk = try await desk()
        _ = try await desk.copy("b")
        var list = PickList()
        try take(&list, desk)
        #expect(list.all == ["a", "c"])
    }

    /// Photos can touch a copy at any time, and the app then reads its file again.
    @Test func aPairIsNotListedWhileItsCopyIsReadAgain() async throws {
        let desk = try await desk()
        let copy = try await desk.copy("b")
        desk.files.hold(.check, after: desk.files.items(.check).count)
        desk.library.touch(copy)
        try await desk.until { desk.session.overview.copies.first?.status == .pair(.awaitingDigest) }
        var list = PickList()
        try take(&list, desk)
        #expect(list.all == ["a", "c"])
    }

    /// Whoever is about to tap a row would else hit another one.
    @Test func noRowMovesDownWhileTheSheetIsOpen() async throws {
        let desk = try await desk()
        var list = PickList()
        try take(&list, desk)
        #expect(list.all == ["a", "b", "c"])
        list.tap("a", Offers())
        list.tap("c", Offers())

        try await desk.startCopy(of: "a")
        desk.library.add(.video("d", bytes: 9000))
        try await desk.until { desk.session.overview.lists[.videos]?.items == ["d", "a", "b", "c"] }
        try take(&list, desk)
        #expect(list.all == ["b", "c"])
        #expect(list.picked == ["c"])

        desk.runner.cancel()
        try await desk.until { desk.runner.items.isEmpty }
        try take(&list, desk)
        #expect(list.all == ["b", "c"])
        #expect(list.picked == ["c"])
    }

    /// Where there was nothing, nothing can move.
    @Test func whatComesFirstIsListedAtOnce() async throws {
        let desk = try await CopyDesk()
        var list = PickList()
        try take(&list, desk)
        #expect(list.all.isEmpty)
        desk.library.add(.video("a"))
        try await desk.until { desk.session.overview.lists[.videos]?.items == ["a"] }
        try take(&list, desk)
        #expect(list.all == ["a"])
    }

    // MARK: Picking

    /// A quick tap can come before the file of an item was looked at.
    @Test func whatTurnsOutToHaveAReasonAgainstItDoesNotGoOn() async throws {
        let desk = try await CopyDesk(.video("a", bytes: 2000), .video("b", isLarge: false))
        desk.library.setOnDevice(false, "b")
        let offers = Offers()
        var list = PickList()
        try take(&list, desk)
        list.tap("b", offers)
        list.tap("a", offers)
        #expect(list.chosen(offers, in: desk.session) == ["a", "b"])

        offers.ask(about: [desk.row("b")], for: UUID(), in: desk.session)
        try await desk.until { offers["b"] != nil }
        #expect(list.chosen(offers, in: desk.session) == ["a"])
    }

    /// The tap was meant for the row that was there before a reason came in above it.
    @Test func aTapOnARowThatHasJustMovedPicksNothing() async throws {
        let desk = try await CopyDesk(.video("a", isLarge: false, bytes: 2000), .video("b"))
        desk.library.setOnDevice(false, "a")
        while true {
            let offers = Offers()
            var list = PickList()
            try take(&list, desk)
            offers.ask(about: [desk.row("a")], for: UUID(), in: desk.session)
            try await desk.until { offers.lastMove != nil }
            list.tap("b", offers)
            // On a busy machine that moment can be over by now, and then this tries again.
            guard let moved = offers.lastMove, .now - moved < Taps.pause else { continue }
            #expect(list.picked.isEmpty)

            try await Task.sleep(for: Taps.pause)
            list.tap("b", offers)
            #expect(list.picked == ["b"])
            return
        }
    }
}
