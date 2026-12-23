import LookTwiceFake
import Testing
import UIKit

@testable import LookTwice
@testable import LookTwiceCore

/// The rows of a list: when they are shown, and that they stay where they are while the user is in it.
@Suite(.timeLimit(.minutes(5))) struct ListRowsTests {
    // MARK: The order

    /// As when the app reads one size after the other by itself, and a larger item comes in.
    @Test func noRowMovesWhileSizesAndItemsComeIn() {
        let rows = ListRows()
        rows.takeIn(["a", "b", "c"])
        rows.takeIn(["new", "c", "a", "b"])
        #expect(rows.order?.ids == ["a", "b", "c", "new"])
    }

    @Test func onceMeasureEndsTheListIsSortedByWhatTheEngineKnowsThen() async throws {
        let session = try await OwnLibrary.inMemory(.full).open()
        // Without its readers the session never hears of the sizes. In the app it is a moment behind.
        await session.engine.start()
        await session.engine.finishWork()
        var index = session.engine.index.state.value
        index.rows["traffic"]?.size = ItemSize(bytes: 10_000_000, source: .measured)
        session.engine.index.state.send(index)

        let rows = ListRows()
        rows.takeIn(["waves", "traffic"])
        await rows.sortAnew(.videos, in: session)
        #expect(rows.order?.ids == ["traffic", "waves"])
    }

    /// Measure can end just as the user taps.
    @Test func theRowsTakeNoTapWhenTheyHaveJustMoved() async throws {
        let session = try await Session.read()
        let rows = ListRows()
        rows.takeIn(["traffic", "waves"])
        let sorting = Task { await rows.sortAnew(.videos, in: session) }
        try await until { rows.order?.ids == ["waves", "traffic"] }
        #expect(rows.isMoving)
        await sorting.value
        #expect(!rows.isMoving)
    }

    // MARK: Where the user is in it

    private func scrolled(to items: ItemID...) -> VisibleRows {
        let visible = VisibleRows()
        visible.showsTop = false
        for item in items { visible.note(item, isVisible: true) }
        return visible
    }

    @Test func anotherOrderLeavesTheUppermostRowOnScreen() {
        #expect(scrolled(to: "b", "c").anchor(from: ["a", "b", "c", "d"], to: ["d", "c", "b", "a"]) == "b")
        // That one is gone.
        #expect(scrolled(to: "b", "c").anchor(from: ["a", "b", "c", "d"], to: ["d", "c", "a"]) == "c")
    }

    @Test func aListInTheSameOrderDoesNotJump() {
        let visible = scrolled(to: "b", "c")
        #expect(visible.anchor(from: ["a", "b", "c"], to: ["a", "b", "c", "new"]) == nil)
        #expect(visible.anchor(from: ["a", "b", "c"], to: ["b", "c"]) == nil)
    }

    @Test func theStartOfAListStaysItsStart() {
        let visible = scrolled(to: "a", "b")
        visible.showsTop = true
        #expect(visible.anchor(from: ["a", "b", "c"], to: ["c", "b", "a"]) == nil)
    }

    // MARK: A tap

    /// It would turn the whole row gray, and open the item when the row leaves the list in that moment.
    @Test(.enabled { await OnScreen.isPossible }, arguments: [Place.videos, .queue])
    func aTapOnAButtonIsNoTapOnItsRow(place: Place) async throws {
        let model = try await OwnPhotos().app()
        await model.start()
        let session = try #require(model.library)
        await session.delete("waves", from: .videos)
        try await until { session.hasWholeLibrary && session.isQueued("waves") }
        model.navigator.go(to: place)
        let screen = try await OnScreen(
            RootView().environment(model).environment(model.navigator).environment(session))
        defer { screen.close() }
        func list() -> UICollectionView? {
            screen.lists.lazy.compactMap { $0 as? UICollectionView }.first { !$0.visibleCells.isEmpty }
        }
        try await screen.until("The rows") { list() != nil }
        let rows = try #require(list())
        for row in rows.indexPathsForVisibleItems {
            let isLink = rows.delegate?.collectionView?(rows, shouldHighlightItemAt: row)
            #expect(isLink == false)
        }
    }

    // MARK: While the library is read

    /// Or the largest items would end up last, and the first ones of a month as well.
    @Test func partOfTheLibraryIsNeverTakenForAllOfIt() async throws {
        let session = try await Session.read()
        let index = session.engine.index.state
        let all = index.value
        var part = all
        part.reading = .init(done: 1, total: all.rows.count)
        part.rows = part.rows.filter { $0.key == "traffic" }
        index.send(part)
        try await until { !session.hasWholeLibrary }

        index.send(all)
        try await until { session.hasWholeLibrary }
        #expect(session.overview.lists[.videos]?.items == ["waves", "traffic"])
        #expect(session.overview.months.months.count == 12)
    }

    /// Without its readers the session never hears of the items. In the app they come in a moment later.
    @Test func aLibraryIsNotEmptyWhileItsItemsAreOnTheirWay() async throws {
        let session = try await OwnLibrary.inMemory(.full).open()
        await session.engine.start()
        session.catchUp()
        #expect(session.isReading)
        try await until { !session.overview.lists.isEmpty }
        #expect(!session.hasWholeLibrary)
    }

    /// As at every start with limited access. The rows are there, so nothing takes their place.
    @Test func aLibraryThatIsReadAgainStaysOnScreen() async throws {
        let session = try await Session.read()
        try await until { session.overview.lists[.videos]?.items.first == "waves" }
        var again = session.engine.index.state.value
        again.reading = .init(done: 0, total: again.rows.count)
        again.rows["traffic"]?.size = ItemSize(bytes: 10_000_000, source: .measured)
        session.engine.index.state.send(again)
        try await until { session.overview.lists[.videos]?.items.first == "traffic" }
        #expect(session.hasWholeLibrary)
        // What the screens say about the library as a whole waits for the end of it.
        #expect(session.isGathering)
    }
}
