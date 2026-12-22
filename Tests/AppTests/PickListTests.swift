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

    /// Whoever is about to tap a row would else hit another one.
    @Test func aRowStaysWhereItIsWhileOthersComeAndGo() async throws {
        let desk = try await desk()
        var list = PickList()
        try take(&list, desk)
        #expect(list.all == ["a", "b", "c"])
        list.picked = ["a", "c"]

        try await desk.startCopy(of: "a")
        desk.library.add(.video("d", bytes: 9000))
        try await desk.until { desk.session.overview.lists[.videos]?.items == ["d", "a", "b", "c"] }
        try take(&list, desk)
        #expect(list.all == ["b", "c", "d"])
        #expect(list.picked == ["c"])

        desk.runner.cancel()
        try await desk.until { desk.runner.items.isEmpty }
        try take(&list, desk)
        #expect(list.all == ["b", "c", "d", "a"])
        #expect(list.picked == ["c"])
    }
}
