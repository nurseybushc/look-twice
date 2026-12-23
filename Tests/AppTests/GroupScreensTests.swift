import SwiftUI
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// Similar and the screens of one group, while photos come and go and the user moves around.
@Suite(.timeLimit(.minutes(5))) struct GroupScreensTests {
    /// As when they are deleted in Photos, or access to them is taken away. The groups hear of it last.
    @Test(arguments: [false, true])
    func allPhotosOfAnOpenGroupCanGoAtOnce(isComparing: Bool) async throws {
        let album = try await Album(["a", "b", "c"])
        let group = album.groups[0].id
        album.navigator.go(to: .similar, [isComparing ? .compare(group, "c", "a") : .group(group)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { screen.takes(UIKeyCommand.inputDelete) }
        try await screen.untilDrawn()
        album.changeIndex { $0.rows = [:] }
        try await screen.until { album.session.index.rows.isEmpty }
        try await screen.untilDrawn()
        #expect(!screen.takes(UIKeyCommand.inputDelete))
    }

    /// At two qualities the better picture would look like the better photo.
    @Test func twoPhotosAreComparedAtOneQuality() async throws {
        let album = try await Album(["a", "b", "c"])
        album.pictures.paints = ["a": .magenta, "b": .green, "c": .yellow]
        let group = album.groups[0].id
        album.navigator.go(to: .similar, [.compare(group, "c", "a")])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { Set(screen.paints()) == [.yellow, .magenta] }

        try await screen.press("f")
        try await screen.until { screen.paints() == [album.pictures.original] }
        try await screen.press(UIKeyCommand.inputRightArrow)
        try await screen.untilDrawn()
        #expect(!screen.paints().contains(album.pictures.original))
        try await screen.until { Set(screen.paints()) == [.yellow, .green] }

        try await screen.press("f")
        try await screen.until { screen.paints() == [album.pictures.original] }
        album.library.edit("b")
        try await screen.until { album.session.index.rows["b"]?.state.contentChangedAt != nil }
        try await screen.untilDrawn()
        #expect(!screen.paints().contains(album.pictures.original))
    }

    /// The words under both pictures stay clear of the tab bar, also where iOS reports no size and “Estimated” takes a
    /// line of its own.
    @Test(arguments: OnScreen.phones) func aComparisonIsWhollyInViewOnThisPhone(_ phone: CGSize) async throws {
        let album = try await Album(["a", "b", "c"])
        #expect(album.session.index.rows["a"]?.size.isEstimate == true)
        album.navigator.go(to: .similar, [.compare(album.groups[0].id, "a", "b")])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { screen.takes(UIKeyCommand.inputDelete) }
        try await screen.resize(to: phone)
        #expect(try screen.overflow() <= 0)
    }

    /// As when a window is resized. The two layouts have no view in common.
    @Test func aComparisonGoesOnInTheOtherLayout() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0].id
        album.navigator.go(to: .similar, [.compare(group, "d", "a")])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.press(UIKeyCommand.inputRightArrow)
        try await screen.until { album.shown == ["d", "b"] }
        screen.window.traitOverrides.horizontalSizeClass = .regular
        try await screen.press(UIKeyCommand.inputRightArrow)
        try await screen.untilDrawn()
        #expect(album.shown == ["d", "c"])
    }

    /// The queue opens a group at the photo that is queued, and Similar has it open where the user left it. Beside the
    /// sidebar every place is drawn anew.
    @Test(arguments: [false, true])
    func aGroupStaysWhereItIsWhileAnotherPlaceShowsItToo(isComparing: Bool) async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0].id
        func open(at photo: ItemID, in place: Place) {
            album.navigator.go(to: place, [isComparing ? .compare(group, "d", photo) : .group(group, at: photo)])
        }
        open(at: "a", in: .similar)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        screen.window.traitOverrides.horizontalSizeClass = .regular
        try await screen.press(UIKeyCommand.inputRightArrow)
        try await screen.untilDrawn()
        open(at: "c", in: .queue)
        try await screen.untilDrawn()
        album.navigator.chosen = .similar
        try await screen.press(UIKeyCommand.inputDelete)
        try await screen.until { !album.session.queue.decisions.isEmpty }
        #expect(Set(album.session.queue.decisions.keys) == ["b"])
    }

    /// Or Delete would belong to another photo than a moment before, on the side that lost nothing.
    @Test(arguments: [0, 1])
    func aPhotoKeepsItsSideWhenTheOtherOneGoes(side: Int) async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = try #require(album.groups.first)
        let gone = try #require(group.members.first { $0 != group.keeper })
        var pair = [group.keeper, group.keeper]
        pair[side] = gone
        album.navigator.go(to: .similar, [.compare(group.id, pair[0], pair[1])])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        func isRepaired() -> Bool {
            let now = album.shown ?? []
            return now.count == 2 && now[1 - side] == group.keeper && now[side] != gone && now[side] != group.keeper
        }
        try await screen.until { album.shown == pair }
        album.changeIndex { $0.rows[gone] = nil }
        try await screen.until { album.shown != pair }
        #expect(isRepaired())
        album.library.remove([gone])
        try await screen.until { album.navigator.groupNow[group.id]?.members.count == 3 }
        try await screen.untilDrawn()
        #expect(isRepaired())
    }

    /// The keeper would come back to the first side as soon as it left the second.
    @Test func aPhotoThatCameUpForAnotherOneStaysInAComparison() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0]
        album.navigator.go(to: .similar, [.compare(group.id, "b", group.keeper)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { album.shown == ["b", group.keeper] }
        album.library.remove(["b"])
        try await screen.until { album.navigator.groupNow[group.id]?.members == ["a", "c", "d"] }
        try await screen.untilDrawn()
        let first = try #require(album.shown?.first)
        try await screen.press(UIKeyCommand.inputLeftArrow)
        try await screen.until { album.shown?.last != group.keeper }
        try await screen.untilDrawn()
        #expect(album.shown?.first == first)
    }

    @Test func aPhotoThatCameUpForAnotherOneStaysWhenTheKeeperChanges() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0]
        album.navigator.go(to: .similar, [.group(group.id, at: "b")])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { album.shown == ["b"] }
        album.library.remove(["b"])
        try await screen.until { album.navigator.groupNow[group.id]?.members == ["a", "c", "d"] }
        try await screen.until { album.shown == [group.keeper] }
        await album.session.makeKeeper("a", in: album.navigator.groupNow[group.id]!)
        try await screen.until { album.navigator.groupNow[group.id]?.keeper == "a" }
        try await screen.untilDrawn()
        #expect(album.shown == [group.keeper])
    }

    @Test(arguments: ["another tab", "Compare"])
    func aPictureIsStillZoomedForSomebodyWhoComesBack(from place: String) async throws {
        let album = try await Album(["a", "b"])
        album.navigator.go(to: .similar, [.group(album.groups[0].id)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        func isZoomed() -> Bool { screen.takes(UIKeyCommand.inputLeftArrow, .alternate) }
        try await screen.press("+", .command)
        try await screen.until { isZoomed() }
        if place == "Compare" { try await screen.press("c") } else { album.navigator.tab = .queue }
        try await screen.untilDrawn()
        #expect(!isZoomed())
        if place == "Compare" { album.navigator.back() } else { album.navigator.tab = .similar }
        try await screen.untilDrawn()
        #expect(isZoomed())
    }

    /// The cards are a moment behind the groups, and a tap can come in that moment.
    @Test func aCardOpensTheGroupThatItsPhotoIsInByNow() async throws {
        let album = try await Album(["a", "b", "c"])
        let card = album.groups[0].id
        album.navigator.go(to: .similar)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        album.library.remove(["a"])
        try await screen.until { album.session.group(card) == nil }
        album.navigator.open(.group(card, at: "b"))
        try await screen.untilDrawn()
        #expect(screen.takes(UIKeyCommand.inputDelete))
        #expect(album.shown == ["b"])
    }

    @Test func aGroupThatWasPutTogetherAnewStaysOpenInTheOtherLayout() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0].id
        // At its keeper, and not at a photo that would find the group again.
        album.navigator.go(to: .similar, [.group(group)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.press(UIKeyCommand.inputLeftArrow)
        try await screen.until { album.shown == ["c"] }
        album.library.remove(["a"])
        try await screen.until { album.session.message != nil }
        album.session.message = nil
        screen.window.traitOverrides.horizontalSizeClass = .regular
        try await screen.untilDrawn()
        #expect(screen.takes(UIKeyCommand.inputDelete))
        #expect(album.shown == ["c"])
        // Turning a phone changes nothing about the group.
        #expect(album.session.message == nil)
    }

    /// The screen says once that its group is gone. A line that comes after that is about something else.
    @Test func aGroupThatIsGoneTakesNoLaterLineAway() async throws {
        let album = try await Album(["a", "b"], ["c", "d"])
        album.navigator.go(to: .similar, [.group(album.groups[0].id)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { screen.takes(UIKeyCommand.inputDelete) }
        album.library.remove(["a"])
        try await screen.until { album.session.queue.groups.count == 1 }
        try await screen.untilDrawn()
        // A long one, because a line leaves by itself once there was time to read it.
        let line = Message(text: String(repeating: "Something else. ", count: 500))
        album.session.message = line
        album.add(["e", "f"], hour: 1)
        try await screen.until { album.session.queue.groups.count == 2 }
        try await screen.untilDrawn()
        #expect(album.session.message == line)
        // In a tab the screen appears again each time the user comes back.
        for tab in [Place.queue, .similar] {
            album.navigator.tab = tab
            try await screen.untilDrawn()
        }
        #expect(album.session.message == line)
    }

    /// A list builds all of its sections at once. With one for each card, a large library took seconds to open.
    @Test func thousandsOfGroupsOpenAsFastAsAFew() async throws {
        func opening(_ count: Int) async throws -> UInt64 {
            let album = try await Album((0..<count).map { [ItemID(rawValue: "a\($0)"), ItemID(rawValue: "b\($0)")] })
            var best = UInt64.max
            // More than once, because the first one also loads what the others find in memory.
            for _ in 0..<3 {
                // While photos are compared, the queue is ahead of the list, and each group stands elsewhere in it.
                let first = album.session.queue.groups[0].id
                album.changeQueue { $0.groups.append($0.groups.removeFirst()) }
                try await until { album.session.queue.groups[0].id != first }
                // The time this thread has worked. The one on the clock says how busy the machine is.
                let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                let screen = try await OnScreen(SimilarScreen(), in: album.model)
                screen.window.layoutIfNeeded()
                best = min(best, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
                try await screen.untilDrawn()
                screen.close()
            }
            return best
        }
        let few = try await opening(10), many = try await opening(2000)
        #expect(many < few * 3)
    }

    /// Or the end of the list would say that there are no groups, before anybody has looked.
    @Test func similarIsStillLookingWhileTheLibraryIsRead() async throws {
        let album = try await Album(["a"])
        album.navigator.go(to: .similar)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.untilDrawn()
        #expect(!screen.isSpinning)
        album.changeIndex { $0.reading = .init(done: 1, total: 2) }
        try await screen.until { album.session.isReading }
        try await screen.untilDrawn()
        #expect(screen.isSpinning)
    }

    /// It gave way to the others beside it, and again to every line that came below.
    @Test func theKeeperIsAsLargeOnEveryWideCard() async throws {
        let album = try await Album(["a", "b"], ["c", "d", "e", "f", "g"])
        let groups = album.groups
        album.pictures.paints = [groups[0].keeper: .green, groups[1].keeper: .yellow]
        let cards = List(groups) { GroupCard(id: $0.id, isWide: true).frame(width: 320) }
        let screen = try await OnScreen(cards, in: album.model)
        defer { screen.close() }
        func areAlike() -> Bool {
            let spots = screen.spots()
            let sizes = [Paint.green, .yellow].map { paint in spots.count { $0 == paint } }
            return sizes.min()! * 10 > sizes.max()! * 9
        }
        try await screen.until { screen.paints() == [.green, .yellow] }
        try await screen.untilDrawn()
        #expect(areAlike())
        await album.session.queueOthers(in: groups[1])
        try await screen.until { album.session.queue.decisions.count == 4 }
        try await screen.untilDrawn()
        #expect(areAlike())
    }

    /// The groups are a moment ahead of the list. If the card left for that long, the next one would come up under a
    /// finger.
    @Test func aCardStaysWhileItsGroupIsPutTogetherAnew() async throws {
        let album = try await Album(["a", "b", "c"], ["d", "e"])
        album.pictures.paints = ["a": .green, "b": .green, "c": .green, "d": .yellow, "e": .yellow]
        album.navigator.go(to: .similar)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { screen.paints().first == .green }
        album.library.remove(["a"])
        while !album.groups.contains(where: { $0.members == ["b", "c"] }) {
            try #require(screen.paints().first == .green)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func aCardStaysWhereItIsUntilTheUserComesBackFromAnotherPlace() async throws {
        let album = try await Album(["a", "b", "c"], ["d", "e"])
        album.pictures.paints = ["a": .green, "b": .green, "c": .green, "d": .yellow, "e": .yellow]
        album.pictures.paints.merge(["f": .magenta, "g": .magenta]) { $1 }
        album.navigator.go(to: .similar)
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.until { screen.paints().first == .green }

        album.add(["f", "g"], hour: 1)
        try await screen.until { album.groups.count == 3 }
        try await screen.untilDrawn()
        #expect(screen.paints().first == .green)

        // With one photo less a group has another name.
        album.library.remove(["a"])
        try await screen.until { album.groups.contains { $0.members == ["b", "c"] } }
        try await screen.untilDrawn()
        #expect(screen.paints().first == .green)

        album.navigator.open(.group(album.groups[0].id))
        try await screen.untilDrawn()
        album.navigator.back()
        try await screen.untilDrawn()
        #expect(screen.paints().first == .green)

        album.navigator.tab = .months
        try await screen.untilDrawn()
        album.navigator.tab = .similar
        try await screen.until { screen.paints().first == .magenta }
    }
}
