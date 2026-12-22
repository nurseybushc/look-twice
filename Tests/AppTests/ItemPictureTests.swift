import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// A picture never stands under the name of another photo, and in the end it is there.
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

    private struct Viewer: View {
        let shown: Shown
        let original: Original
        @Environment(Session.self) private var session

        var body: some View {
            ItemViewer(row: session.index.rows[shown.item]!, original: original, zoom: .constant(Zoom()))
        }
    }

    /// Nothing here closes it.
    @Test func anOriginalIsShownForItsPhotoAlone() async throws {
        let album = try await Album(["a", "b"])
        album.pictures.paints = ["a": .green, "b": .yellow]
        let shown = Shown(), original = Original()
        let screen = try await OnScreen(Viewer(shown: shown, original: original).environment(album.session))
        defer { screen.close() }
        original.showFullQuality(of: album.session.index.rows["a"]!, in: album.session)
        try await screen.until { screen.paints() == [album.pictures.original] }

        shown.item = "b"
        try await screen.until { screen.paints() == [.yellow] }
        shown.item = "a"
        try await screen.until { screen.paints() == [album.pictures.original] }
        album.library.edit("a")
        try await screen.until { screen.paints() == [.green] }
    }

    // MARK: Several changes within one frame, of which SwiftUI passes on two

    private struct Settling: View {
        let sides: [Double]
        @State private var step = 0

        var body: some View {
            ItemPicture(item: "a").frame(width: sides[step], height: sides[step])
                .onGeometryChange(for: Double.self) { $0.size.width } action: { _ in
                    if step + 1 < sides.count { step += 1 }
                }
        }
    }

    @Test func aPictureFitsTheSpaceThatALayoutSettlesOn() async throws {
        let album = try await Album(["a", "b"])
        let settling = Settling(sides: [40, 80, 120, 160, 300])
        let screen = try await OnScreen(settling.environment(album.session))
        defer { screen.close() }
        try await screen.untilDrawn()
        #expect(album.pictures.lastLongEdge >= Int(300 * screen.window.traitCollection.displayScale))
    }

    private struct Passing: View {
        @State private var item: ItemID = "a"

        var body: some View {
            ItemPicture(item: item)
                .onChange(of: item == "a", initial: true) { if item == "a" { item = "b" } }
                .onChange(of: item == "b") { if item == "b" { item = "c" } }
                .onChange(of: item == "c") { if item == "c" { item = "d" } }
        }
    }

    @Test func thePictureIsOfTheLastPhoto() async throws {
        let album = try await Album(["a", "b", "c", "d"])
        album.pictures.paints = ["a": .green, "b": .magenta, "c": .cyan, "d": .yellow]
        let screen = try await OnScreen(Passing().environment(album.session))
        defer { screen.close() }
        try await screen.untilDrawn()
        #expect(screen.paints() == [.yellow])
    }
}
