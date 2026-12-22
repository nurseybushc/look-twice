import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// Similar and the screens of one group, while photos come and go and the user moves around.
@Suite(.enabled { await OnScreen.isPossible }, .timeLimit(.minutes(5))) struct GroupScreensTests {
    /// As when they are deleted in Photos, or access to them is taken away.
    @Test(arguments: [false, true])
    func allPhotosOfAnOpenGroupCanGoAtOnce(isComparing: Bool) async throws {
        let album = try await Album(["a", "b", "c"])
        let group = album.groups[0].id
        album.navigator.go(to: .similar, [isComparing ? .compare(group, "c", "a") : .group(group)])
        let screen = try await OnScreen(album)
        defer { screen.close() }
        try await screen.until { screen.takes("\u{8}") }
        album.library.remove(["a", "b", "c"])
        try await screen.until { album.session.index.rows.isEmpty }
        try await screen.untilDrawn()
        #expect(!screen.takes("\u{8}"))
    }

    /// At two qualities the better picture would look like the better photo.
    @Test func twoPhotosAreComparedAtOneQuality() async throws {
        let album = try await Album(["a", "b", "c"])
        album.pictures.paints = ["a": .magenta, "b": .green, "c": .yellow]
        let group = album.groups[0].id
        album.navigator.go(to: .similar, [.compare(group, "c", "a")])
        let screen = try await OnScreen(album)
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

    /// As when a window is resized. The two layouts have no view in common.
    @Test func aComparisonGoesOnInTheOtherLayout() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        let group = album.groups[0].id
        album.navigator.go(to: .similar, [.compare(group, "d", "a")])
        let screen = try await OnScreen(album)
        defer { screen.close() }
        try await screen.press(UIKeyCommand.inputRightArrow)
        try await screen.untilDrawn()
        #expect(album.navigator.photosInCompare[group] == ["d", "b"])
        screen.window.traitOverrides.horizontalSizeClass = .regular
        try await screen.press(UIKeyCommand.inputRightArrow)
        try await screen.untilDrawn()
        #expect(album.navigator.photosInCompare[group] == ["d", "c"])
    }

    @Test func aCardStaysWhereItIsUntilTheUserComesBackFromAnotherPlace() async throws {
        let album = try await Album(["a", "b", "c"], ["d", "e"])
        album.pictures.paints = ["a": .green, "b": .green, "c": .green, "d": .yellow, "e": .yellow]
        album.pictures.paints.merge(["f": .magenta, "g": .magenta]) { $1 }
        album.navigator.go(to: .similar)
        let screen = try await OnScreen(album)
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
