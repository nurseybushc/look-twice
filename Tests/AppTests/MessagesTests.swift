import SwiftUI
import Testing

@testable import LookTwice

/// The line at the foot of a screen, about what the last tap did.
@Suite(.timeLimit(.minutes(5))) struct MessagesTests {
    /// It fades in and out. The screen often changes in the same moment, and what the user sees has to be where a tap
    /// finds it.
    @Test func nothingElseMovesWithTheLine() async throws {
        let session = try await Album(["a"]).session
        let screen = try await OnScreen(Page().environment(session))
        defer { screen.close() }
        try await screen.untilDrawn()
        let before = screen.spots().count
        try #require(before > 0)
        session.say("The group is under Reviewed now.")
        try await screen.untilDrawn()
        // An animation is not nearly there yet.
        #expect(screen.spots().count < before * 3 / 5)
    }
}

/// Half as high as soon as there is a line.
private struct Page: View {
    @Environment(Session.self) private var session

    var body: some View {
        Color(red: 1, green: 0, blue: 1)
            .frame(height: session.message == nil ? 400 : 200)
            .frame(maxHeight: .infinity)
            .messages()
    }
}
