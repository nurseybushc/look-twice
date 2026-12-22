import SwiftUI
import Testing

@testable import LookTwice

/// Which part of a picture is on screen.
@Suite(.timeLimit(.minutes(5))) struct ZoomTests {
    private let picture = CGSize(width: 400, height: 300)
    private let space = CGSize(width: 400, height: 600)

    @Test func lookingTowardASideShowsMoreOfItUpToTheEdge() {
        var zoom = Zoom()
        zoom.scale(to: 4)
        // A quarter of the width is on screen, and half of the height.
        zoom.look(toward: .trailing, picture: picture, in: space)
        #expect(zoom.center == UnitPoint(x: 0.625, y: 0.5))
        for _ in 0..<9 { zoom.look(toward: .trailing, picture: picture, in: space) }
        #expect(zoom.center == UnitPoint(x: 0.875, y: 0.5))
        zoom.look(toward: .leading, picture: picture, in: space)
        #expect(zoom.center == UnitPoint(x: 0.75, y: 0.5))
        zoom.look(toward: .top, picture: picture, in: space)
        #expect(zoom.center == UnitPoint(x: 0.75, y: 0.25))
        zoom.look(toward: .bottom, picture: picture, in: space)
        #expect(zoom.center == UnitPoint(x: 0.75, y: 0.5))
    }

    @Test func aPictureThatIsAllOnScreenStaysInTheMiddle() {
        var zoom = Zoom()
        for edge in Edge.allCases { zoom.look(toward: edge, picture: picture, in: space) }
        #expect(zoom.center == .center)
    }

    @Observable final class Shown {
        var zoom = Zoom()
    }

    private struct Screen: View {
        @Bindable var shown: Shown

        var body: some View { Zoomable(name: "", ratio: 1, zoom: $shown.zoom) { Color.gray } }
    }

    /// The arrows by themselves go on to another photo.
    @Test(.enabled { await OnScreen.isPossible }) func keysMoveAZoomedPicture() async throws {
        let shown = Shown()
        let screen = try await OnScreen(Screen(shown: shown))
        defer { screen.close() }
        try await screen.untilDrawn()
        #expect(!screen.takes(UIKeyCommand.inputRightArrow, .alternate))
        shown.zoom.scale(to: 8)
        try await screen.press(UIKeyCommand.inputRightArrow, .alternate)
        #expect(shown.zoom.center.x > 0.5)
        for _ in 0..<2 { try await screen.press(UIKeyCommand.inputLeftArrow, .alternate) }
        #expect(shown.zoom.center.x < 0.5)
        try await screen.press(UIKeyCommand.inputUpArrow, .alternate)
        #expect(shown.zoom.center.y < 0.5)
        for _ in 0..<2 { try await screen.press(UIKeyCommand.inputDownArrow, .alternate) }
        #expect(shown.zoom.center.y > 0.5)
    }
}
