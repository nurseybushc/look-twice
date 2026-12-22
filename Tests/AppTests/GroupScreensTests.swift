import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// Similar and the screens of one group, while photos come and go and the user moves around.
@Suite(.enabled { await OnScreen.isPossible }, .timeLimit(.minutes(5))) struct GroupScreensTests {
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
