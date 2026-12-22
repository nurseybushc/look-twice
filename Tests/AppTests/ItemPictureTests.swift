import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// A picture never stands under the name of another photo.
@Suite(.enabled { await OnScreen.isPossible }, .timeLimit(.minutes(5))) struct ItemPictureTests {
    @Observable final class Shown {
        var item: ItemID = "a"
    }

    private struct Screen: View {
        let shown: Shown

        var body: some View { ItemPicture(item: shown.item) }
    }

    @Test func theLastPictureLeavesWithItsPhoto() async throws {
        let album = try await Album(["a", "b"])
        album.pictures.paints = ["a": .green, "b": .yellow]
        album.pictures.late = ["b"]
        let shown = Shown()
        let screen = try await OnScreen(Screen(shown: shown).environment(album.session))
        defer { screen.close() }
        try await screen.until { screen.paints() == [.green] }
        shown.item = "b"
        try await screen.untilDrawn()
        #expect(screen.paints() == [])
        album.pictures.late = []
        try await screen.until { screen.paints() == [.yellow] }
    }

    @Test func aSmallerPictureOfTheSamePhotoStandsInForALateOne() async throws {
        let album = try await Album(["a", "b"])
        album.pictures.paints = ["a": .green, "b": .yellow]
        _ = await album.session.pictures.thumbnail(of: album.session.index.rows["b"]!, longEdge: 64)
        album.pictures.late = ["b"]
        let shown = Shown()
        let screen = try await OnScreen(Screen(shown: shown).environment(album.session))
        defer { screen.close() }
        try await screen.until { screen.paints() == [.green] }
        shown.item = "b"
        try await screen.untilDrawn()
        #expect(screen.paints() == [.yellow])
    }
}
